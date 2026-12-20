package com.vectevo.deep_sky_server.blob;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Comparator;
import java.util.Optional;
import java.util.stream.Stream;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

/**
 * Filesystem store for encrypted blobs under {@code <blobDir>/<coupleId>/<blobId>.bin} (`S5-SRV-01`, `ADR-0014`).
 * Uses strict UUID path resolution and atomic write-then-rename.
 */
@Component
public class BlobFilesystemStore {

	private final Path rootDir;

	@Autowired
	public BlobFilesystemStore(BlobProperties properties) {
		this(properties.blobDir());
	}

	BlobFilesystemStore(Path rootDir) {
		this.rootDir = rootDir.toAbsolutePath().normalize();
	}

	public void writeAtomically(UUID coupleId, UUID blobId, byte[] ciphertext) {
		Path target = resolveBlobPath(coupleId, blobId);
		Path parent = target.getParent();
		Path tempFile = null;
		try {
			Files.createDirectories(parent);
			tempFile = Files.createTempFile(parent, blobId.toString() + ".", ".tmp");
			Files.write(tempFile, ciphertext);
			try {
				Files.move(tempFile, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
			} catch (AtomicMoveNotSupportedException ex) {
				Files.move(tempFile, target, StandardCopyOption.REPLACE_EXISTING);
			}
		} catch (IOException ex) {
			if (tempFile != null) {
				try {
					Files.deleteIfExists(tempFile);
				} catch (IOException ignored) {
					// best-effort temp cleanup
				}
			}
			throw new UncheckedIOException("Failed to write encrypted blob to filesystem", ex);
		}
	}

	public Optional<byte[]> read(UUID coupleId, UUID blobId) {
		Path target = resolveBlobPath(coupleId, blobId);
		if (!Files.isRegularFile(target)) {
			return Optional.empty();
		}
		try {
			return Optional.of(Files.readAllBytes(target));
		} catch (IOException ex) {
			throw new UncheckedIOException("Failed to read encrypted blob from filesystem", ex);
		}
	}

	public void deleteIfExists(UUID coupleId, UUID blobId) {
		Path target = resolveBlobPath(coupleId, blobId);
		try {
			Files.deleteIfExists(target);
		} catch (IOException ex) {
			throw new UncheckedIOException("Failed to delete encrypted blob from filesystem", ex);
		}
	}

	/**
	 * Recursively removes {@code <blobDir>/<coupleId>/} using the same UUID-only, root-contained
	 * path validation as {@link #resolveBlobPath}. Missing directory is a no-op (`AU-20`).
	 */
	public void deleteCoupleDirectory(UUID coupleId) {
		Path dir = resolveCoupleDir(coupleId);
		if (!Files.isDirectory(dir, java.nio.file.LinkOption.NOFOLLOW_LINKS)) {
			return;
		}
		try (Stream<Path> walk = Files.walk(dir)) {
			for (Path p : (Iterable<Path>) walk.sorted(Comparator.reverseOrder())::iterator) {
				Files.deleteIfExists(p);
			}
		} catch (IOException ex) {
			throw new UncheckedIOException("Failed to delete couple blob directory", ex);
		}
	}

	Path resolveCoupleDir(UUID coupleId) {
		if (coupleId == null) {
			throw new IllegalArgumentException("coupleId is required");
		}
		Path resolved = rootDir.resolve(coupleId.toString()).normalize();
		if (!resolved.startsWith(rootDir) || resolved.equals(rootDir)) {
			throw new IllegalArgumentException("Resolved couple path escapes blob root directory");
		}
		return resolved;
	}

	Path resolveBlobPath(UUID coupleId, UUID blobId) {
		if (coupleId == null || blobId == null) {
			throw new IllegalArgumentException("coupleId and blobId are required");
		}
		Path resolved = rootDir
				.resolve(coupleId.toString())
				.resolve(blobId + ".bin")
				.normalize();
		if (!resolved.startsWith(rootDir)) {
			throw new IllegalArgumentException("Resolved blob path escapes blob root directory");
		}
		return resolved;
	}
}
