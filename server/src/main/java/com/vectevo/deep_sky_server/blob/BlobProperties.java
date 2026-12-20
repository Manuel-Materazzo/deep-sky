package com.vectevo.deep_sky_server.blob;

import java.nio.file.Path;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/**
 * Configuration properties for encrypted binary blob storage (`S5-SRV-01`, `AD-07`, `ADR-0014`).
 * Kept inside the `blob` module to preserve `ADR-0004` package boundaries.
 */
@Component
public class BlobProperties {

	private final Path blobDir;
	private final long maxBlobBytes;
	private final long maxCoupleStorageBytes;

	public BlobProperties(
			@Value("${deepsky.blobs.dir:${java.io.tmpdir}/deepsky-blobs}") String blobDir,
			@Value("${deepsky.quotas.max-blob-bytes:10485760}") long maxBlobBytes,
			@Value("${deepsky.quotas.max-couple-storage-bytes:1073741824}") long maxCoupleStorageBytes) {
		this.blobDir = Path.of(blobDir).toAbsolutePath().normalize();
		this.maxBlobBytes = maxBlobBytes;
		this.maxCoupleStorageBytes = maxCoupleStorageBytes;
	}

	public Path blobDir() {
		return blobDir;
	}

	public long maxBlobBytes() {
		return maxBlobBytes;
	}

	public long maxCoupleStorageBytes() {
		return maxCoupleStorageBytes;
	}
}
