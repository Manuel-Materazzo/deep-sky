package com.vectevo.deep_sky_server.shared;

import java.util.UUID;

/**
 * ArchUnit-safe boundary exposed to {@code pairing} and implemented by {@code blob} so the AU-20
 * retention purge can remove a couple's encrypted blob rows and ciphertext files without a
 * package cycle ({@code ADR-0004}, {@code ADR-0014}, {@code S5-SRV-01}).
 */
public interface CoupleBlobPurger {

	/**
	 * Deletes all {@code encrypted_blobs} rows of the couple within the caller's transaction and
	 * schedules removal of the couple's ciphertext directory after the transaction commits.
	 * Must be called before the couple's devices are deleted (FK {@code uploader_device_id}).
	 */
	void purgeCoupleBlobs(UUID coupleId);
}
