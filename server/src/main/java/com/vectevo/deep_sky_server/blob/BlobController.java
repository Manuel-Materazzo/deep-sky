package com.vectevo.deep_sky_server.blob;

import com.vectevo.deep_sky_server.shared.DevicePrincipal;
import java.time.Instant;
import java.util.UUID;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Authenticated, couple-isolated encrypted binary blob endpoints (`S5-SRV-01`, `AR-03`, `AR-04`, `ADR-0014`).
 */
@RestController
@RequestMapping("/api/v1/blobs")
public class BlobController {

	private final BlobService blobService;

	public BlobController(BlobService blobService) {
		this.blobService = blobService;
	}

	public record BlobUploadResponse(
			UUID blobId,
			int keyEpoch,
			long sizeBytes,
			String sha256Ciphertext,
			Instant createdAt) {}

	@PutMapping(
			value = "/{blobId}",
			consumes = MediaType.APPLICATION_OCTET_STREAM_VALUE,
			produces = MediaType.APPLICATION_JSON_VALUE)
	public ResponseEntity<BlobUploadResponse> putBlob(
			@AuthenticationPrincipal DevicePrincipal principal,
			@PathVariable("blobId") String rawBlobId,
			@RequestHeader("X-Blob-Key-Epoch") int keyEpoch,
			@RequestHeader("X-Blob-Nonce") String nonceB64,
			@RequestBody byte[] ciphertext) {
		UUID blobId = parseUuid(rawBlobId);
		BlobService.BlobUploadResult result =
				blobService.putBlob(principal, blobId, keyEpoch, nonceB64, ciphertext);
		HttpStatus status = result.created() ? HttpStatus.CREATED : HttpStatus.OK;
		return ResponseEntity.status(status)
				.body(new BlobUploadResponse(
						result.blobId(),
						result.keyEpoch(),
						result.sizeBytes(),
						result.sha256Ciphertext(),
						result.createdAt()));
	}

	@GetMapping(value = "/{blobId}", produces = MediaType.APPLICATION_OCTET_STREAM_VALUE)
	public ResponseEntity<byte[]> getBlob(
			@AuthenticationPrincipal DevicePrincipal principal,
			@PathVariable("blobId") String rawBlobId,
			@RequestHeader(value = HttpHeaders.IF_NONE_MATCH, required = false) String ifNoneMatch) {
		UUID blobId = parseUuid(rawBlobId);
		BlobService.BlobDownload download = blobService.getBlob(principal, blobId);
		String etag = "\"" + download.sha256Ciphertext() + "\"";
		if (ifNoneMatch != null && ifNoneMatch.trim().equals(etag)) {
			return ResponseEntity.status(HttpStatus.NOT_MODIFIED)
					.eTag(etag)
					.header(HttpHeaders.CACHE_CONTROL, "private, max-age=31536000, immutable")
					.header("X-Blob-Key-Epoch", Integer.toString(download.keyEpoch()))
					.header("X-Blob-Nonce", download.nonceB64())
					.build();
		}
		return ResponseEntity.ok()
				.contentType(MediaType.APPLICATION_OCTET_STREAM)
				.eTag(etag)
				.header(HttpHeaders.CACHE_CONTROL, "private, max-age=31536000, immutable")
				.header("X-Blob-Key-Epoch", Integer.toString(download.keyEpoch()))
				.header("X-Blob-Nonce", download.nonceB64())
				.body(download.ciphertext());
	}

	@DeleteMapping("/{blobId}")
	public ResponseEntity<Void> deleteBlob(
			@AuthenticationPrincipal DevicePrincipal principal,
			@PathVariable("blobId") String rawBlobId) {
		UUID blobId = parseUuid(rawBlobId);
		blobService.deleteBlob(principal, blobId);
		return ResponseEntity.noContent().build();
	}

	private static UUID parseUuid(String raw) {
		try {
			return UUID.fromString(raw);
		} catch (IllegalArgumentException ex) {
			throw new IllegalArgumentException("Invalid blobId UUID");
		}
	}
}
