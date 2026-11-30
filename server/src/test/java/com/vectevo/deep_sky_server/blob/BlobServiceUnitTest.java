package com.vectevo.deep_sky_server.blob;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.vectevo.deep_sky_server.pairing.DeviceAuthLookup;
import com.vectevo.deep_sky_server.shared.DevicePrincipal;
import com.vectevo.deep_sky_server.shared.Ed25519SignatureVerifier;
import com.vectevo.deep_sky_server.shared.StaleKeyEpochException;
import com.vectevo.deep_sky_server.shared.StorageQuotaExceededException;
import java.nio.file.Path;
import java.time.Instant;
import java.util.NoSuchElementException;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/**
 * Unit tests for {@link BlobService} and {@link BlobFilesystemStore} (`S5-SRV-01`, `ADR-0014`).
 */
class BlobServiceUnitTest {

	@TempDir
	Path tempDir;

	private EncryptedBlobRepository blobRepository;
	private BlobFilesystemStore filesystemStore;
	private DeviceAuthLookup deviceAuthLookup;
	private BlobService blobService;

	private UUID coupleA;
	private UUID coupleB;
	private DevicePrincipal principalA;
	private DevicePrincipal principalB;
	private String validNonceB64;

	@BeforeEach
	void setUp() {
		blobRepository = mock(EncryptedBlobRepository.class);
		filesystemStore = new BlobFilesystemStore(tempDir);
		deviceAuthLookup = mock(DeviceAuthLookup.class);
		BlobProperties props = new BlobProperties(tempDir.toString(), 4096, 8192);
		blobService = new BlobService(blobRepository, filesystemStore, deviceAuthLookup, props);

		coupleA = UUID.randomUUID();
		coupleB = UUID.randomUUID();
		principalA = new DevicePrincipal(coupleA, UUID.randomUUID(), true);
		principalB = new DevicePrincipal(coupleB, UUID.randomUUID(), true);
		validNonceB64 = Ed25519SignatureVerifier.encodeBase64Url(new byte[24]);

		when(deviceAuthLookup.getCurrentKeyEpoch(any())).thenReturn(1);
		when(deviceAuthLookup.tryReserveStorageBytes(any(), anyLong(), anyLong())).thenReturn(true);
	}

	@Test
	void putGetAndDeleteRoundTripWorksAndReclaimsQuota() {
		UUID blobId = UUID.randomUUID();
		byte[] ciphertext = new byte[128];
		ciphertext[0] = 42;
		String expectedSha = Ed25519SignatureVerifier.sha256Hex(ciphertext);

		when(blobRepository.findById(blobId)).thenReturn(Optional.empty());
		when(blobRepository.insertIfAbsent(
				eq(blobId), eq(coupleA), eq(principalA.deviceId()), eq(1), any(), eq(expectedSha), eq(128L), any()))
				.thenReturn(1);

		BlobService.BlobUploadResult upload =
				blobService.putBlob(principalA, blobId, 1, validNonceB64, ciphertext);
		assertThat(upload.created()).isTrue();
		assertThat(upload.sizeBytes()).isEqualTo(128L);
		assertThat(upload.sha256Ciphertext()).isEqualTo(expectedSha);

		EncryptedBlobEntity storedEntity = new EncryptedBlobEntity(
				blobId, coupleA, principalA.deviceId(), 1, new byte[24], expectedSha, 128L, Instant.now());
		when(blobRepository.findByIdAndCoupleId(blobId, coupleA)).thenReturn(Optional.of(storedEntity));
		when(blobRepository.findByIdAndCoupleId(blobId, coupleB)).thenReturn(Optional.empty());

		BlobService.BlobDownload download = blobService.getBlob(principalA, blobId);
		assertThat(download.ciphertext()).isEqualTo(ciphertext);
		assertThat(download.sha256Ciphertext()).isEqualTo(expectedSha);

		// Cross-couple GET must fail with 404
		assertThatThrownBy(() -> blobService.getBlob(principalB, blobId))
				.isInstanceOf(NoSuchElementException.class);

		// Cross-couple DELETE must fail with 404
		assertThatThrownBy(() -> blobService.deleteBlob(principalB, blobId))
				.isInstanceOf(NoSuchElementException.class);

		// Owner DELETE removes DB row, disk file, and releases quota
		blobService.deleteBlob(principalA, blobId);
		verify(blobRepository).delete(storedEntity);
		verify(deviceAuthLookup).releaseStorageBytes(coupleA, 128L);
		assertThat(filesystemStore.read(coupleA, blobId)).isEmpty();
	}

	@Test
	void idempotentReplayReturnsExistingAndConflictRejectsDifferentOrForeignBlob() {
		UUID blobId = UUID.randomUUID();
		byte[] ciphertext = new byte[64];
		String sha = Ed25519SignatureVerifier.sha256Hex(ciphertext);
		EncryptedBlobEntity existing = new EncryptedBlobEntity(
				blobId, coupleA, principalA.deviceId(), 1, new byte[24], sha, 64L, Instant.now());
		when(blobRepository.findById(blobId)).thenReturn(Optional.of(existing));

		// Same couple + same sha => idempotent
		BlobService.BlobUploadResult replay =
				blobService.putBlob(principalA, blobId, 1, validNonceB64, ciphertext);
		assertThat(replay.created()).isFalse();

		// Same couple + different ciphertext => 409 Conflict
		byte[] other = new byte[64];
		other[0] = 99;
		assertThatThrownBy(() -> blobService.putBlob(principalA, blobId, 1, validNonceB64, other))
				.isInstanceOf(IllegalStateException.class);

		// Foreign couple with same blobId => 409 Conflict without leaking existence
		assertThatThrownBy(() -> blobService.putBlob(principalB, blobId, 1, validNonceB64, ciphertext))
				.isInstanceOf(IllegalStateException.class);
	}

	@Test
	void enforcesBlobSizeAndCoupleStorageQuotas() {
		UUID blobId = UUID.randomUUID();

		// Oversized single blob => 413
		assertThatThrownBy(() -> blobService.putBlob(principalA, blobId, 1, validNonceB64, new byte[5000]))
				.isInstanceOf(StorageQuotaExceededException.class)
				.satisfies(ex -> {
					StorageQuotaExceededException sqe = (StorageQuotaExceededException) ex;
					assertThat(sqe.getErrorCode()).isEqualTo("BLOB_TOO_LARGE");
					assertThat(sqe.getHttpStatus()).isEqualTo(413);
				});

		// Couple quota exceeded => 507
		when(blobRepository.findById(blobId)).thenReturn(Optional.empty());
		when(blobRepository.insertIfAbsent(any(), any(), any(), anyInt(), any(), anyString(), anyLong(), any()))
				.thenReturn(1);
		when(deviceAuthLookup.tryReserveStorageBytes(eq(coupleA), eq(2048L), eq(8192L))).thenReturn(false);

		assertThatThrownBy(() -> blobService.putBlob(principalA, blobId, 1, validNonceB64, new byte[2048]))
				.isInstanceOf(StorageQuotaExceededException.class)
				.satisfies(ex -> {
					StorageQuotaExceededException sqe = (StorageQuotaExceededException) ex;
					assertThat(sqe.getErrorCode()).isEqualTo("COUPLE_STORAGE_QUOTA_EXCEEDED");
					assertThat(sqe.getHttpStatus()).isEqualTo(507);
				});
	}

	@Test
	void rejectsStaleOrFutureKeyEpochAndShortCiphertext() {
		UUID blobId = UUID.randomUUID();
		when(deviceAuthLookup.getCurrentKeyEpoch(coupleA)).thenReturn(2);

		assertThatThrownBy(() -> blobService.putBlob(principalA, blobId, 1, validNonceB64, new byte[64]))
				.isInstanceOf(StaleKeyEpochException.class);
		assertThatThrownBy(() -> blobService.putBlob(principalA, blobId, 3, validNonceB64, new byte[64]))
				.isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> blobService.putBlob(principalA, blobId, 2, validNonceB64, new byte[16]))
				.isInstanceOf(IllegalArgumentException.class);
	}
}
