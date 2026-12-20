package com.vectevo.deep_sky_server.blob;

import com.vectevo.deep_sky_server.pairing.DeviceAuthLookup;
import com.vectevo.deep_sky_server.shared.DevicePrincipal;
import com.vectevo.deep_sky_server.shared.Ed25519SignatureVerifier;
import com.vectevo.deep_sky_server.shared.StaleKeyEpochException;
import com.vectevo.deep_sky_server.shared.StorageQuotaExceededException;
import java.time.Instant;
import java.util.NoSuchElementException;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/**
 * Couple-isolated, quota-enforced encrypted binary blob service (`S5-SRV-01`, `AD-07`, `AR-04`, `G5-04`, `ADR-0014`).
 */
@Service
public class BlobService {

	private static final Logger log = LoggerFactory.getLogger(BlobService.class);

	private final EncryptedBlobRepository blobRepository;
	private final BlobFilesystemStore filesystemStore;
	private final DeviceAuthLookup deviceAuthLookup;
	private final long maxBlobBytes;
	private final long maxCoupleStorageBytes;

	public BlobService(
			EncryptedBlobRepository blobRepository,
			BlobFilesystemStore filesystemStore,
			DeviceAuthLookup deviceAuthLookup,
			BlobProperties properties) {
		this.blobRepository = blobRepository;
		this.filesystemStore = filesystemStore;
		this.deviceAuthLookup = deviceAuthLookup;
		this.maxBlobBytes = properties.maxBlobBytes();
		this.maxCoupleStorageBytes = properties.maxCoupleStorageBytes();
	}

	public record BlobUploadResult(
			UUID blobId,
			int keyEpoch,
			long sizeBytes,
			String sha256Ciphertext,
			Instant createdAt,
			boolean created) {}

	public record BlobDownload(
			UUID blobId,
			int keyEpoch,
			String nonceB64,
			String sha256Ciphertext,
			byte[] ciphertext) {}

	@Transactional
	public BlobUploadResult putBlob(
			DevicePrincipal principal,
			UUID blobId,
			int keyEpoch,
			String nonceB64,
			byte[] ciphertext) {
		if (blobId == null) {
			throw new IllegalArgumentException("blobId is required");
		}
		if (keyEpoch < 1) {
			throw new IllegalArgumentException("keyEpoch must be >= 1");
		}
		if (deviceAuthLookup != null) {
			int currentCoupleEpoch = Math.max(1, deviceAuthLookup.getCurrentKeyEpoch(principal.coupleId()));
			if (keyEpoch < currentCoupleEpoch) {
				throw new StaleKeyEpochException(currentCoupleEpoch);
			}
			if (keyEpoch > currentCoupleEpoch) {
				throw new IllegalArgumentException(
						"keyEpoch (" + keyEpoch + ") exceeds couple currentKeyEpoch (" + currentCoupleEpoch + ")");
			}
		}

		byte[] nonce = Ed25519SignatureVerifier.decodeBase64Url(nonceB64, 24, "X-Blob-Nonce");
		if (ciphertext == null || ciphertext.length <= 16) {
			throw new IllegalArgumentException("Ciphertext too short");
		}
		if (ciphertext.length > maxBlobBytes) {
			throw new StorageQuotaExceededException(
					"BLOB_TOO_LARGE", "Encrypted blob exceeds maximum allowed size", 413);
		}

		String sha256Hex = Ed25519SignatureVerifier.sha256Hex(ciphertext);
		var existingOpt = blobRepository.findById(blobId);
		if (existingOpt.isPresent()) {
			EncryptedBlobEntity existing = existingOpt.get();
			if (existing.getCoupleId().equals(principal.coupleId())
					&& existing.getSha256Ciphertext().equals(sha256Hex)) {
				return new BlobUploadResult(
						existing.getId(),
						existing.getKeyEpoch(),
						existing.getSizeBytes(),
						existing.getSha256Ciphertext(),
						existing.getCreatedAt(),
						false);
			}
			throw new IllegalStateException("Blob ID conflict");
		}

		long sizeBytes = ciphertext.length;
		Instant now = Instant.now();
		int inserted = blobRepository.insertIfAbsent(
				blobId,
				principal.coupleId(),
				principal.deviceId(),
				keyEpoch,
				nonce,
				sha256Hex,
				sizeBytes,
				now);
		if (inserted == 0) {
			EncryptedBlobEntity raced = blobRepository.findById(blobId).orElseThrow();
			if (raced.getCoupleId().equals(principal.coupleId())
					&& raced.getSha256Ciphertext().equals(sha256Hex)) {
				return new BlobUploadResult(
						raced.getId(),
						raced.getKeyEpoch(),
						raced.getSizeBytes(),
						raced.getSha256Ciphertext(),
						raced.getCreatedAt(),
						false);
			}
			throw new IllegalStateException("Blob ID conflict");
		}

		if (deviceAuthLookup != null
				&& !deviceAuthLookup.tryReserveStorageBytes(principal.coupleId(), sizeBytes, maxCoupleStorageBytes)) {
			throw new StorageQuotaExceededException(
					"COUPLE_STORAGE_QUOTA_EXCEEDED", "Couple storage quota exceeded", 507);
		}

		filesystemStore.writeAtomically(principal.coupleId(), blobId, ciphertext);
		return new BlobUploadResult(blobId, keyEpoch, sizeBytes, sha256Hex, now, true);
	}

	@Transactional(readOnly = true)
	public BlobDownload getBlob(DevicePrincipal principal, UUID blobId) {
		EncryptedBlobEntity entity = blobRepository.findByIdAndCoupleId(blobId, principal.coupleId())
				.orElseThrow(() -> new NoSuchElementException("Blob not found"));
		byte[] ciphertext = filesystemStore.read(principal.coupleId(), blobId)
				.orElseThrow(() -> new NoSuchElementException("Blob content not found"));
		return new BlobDownload(
				entity.getId(),
				entity.getKeyEpoch(),
				Ed25519SignatureVerifier.encodeBase64Url(entity.getNonce()),
				entity.getSha256Ciphertext(),
				ciphertext);
	}

	@Transactional
	public void deleteBlob(DevicePrincipal principal, UUID blobId) {
		EncryptedBlobEntity entity = blobRepository.findByIdAndCoupleId(blobId, principal.coupleId())
				.orElseThrow(() -> new NoSuchElementException("Blob not found"));
		blobRepository.delete(entity);
		if (deviceAuthLookup != null) {
			deviceAuthLookup.releaseStorageBytes(principal.coupleId(), entity.getSizeBytes());
		}
		UUID coupleId = principal.coupleId();
		if (TransactionSynchronizationManager.isSynchronizationActive()) {
			TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
				@Override
				public void afterCommit() {
					try {
						filesystemStore.deleteIfExists(coupleId, blobId);
					} catch (RuntimeException ex) {
						log.warn("Failed to delete blob file after commit: {}", ex.getMessage());
					}
				}
			});
		} else {
			filesystemStore.deleteIfExists(coupleId, blobId);
		}
	}
}
