package com.vectevo.deep_sky_server.blob;

import com.vectevo.deep_sky_server.shared.CoupleBlobPurger;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/**
 * Removes a couple's blob rows and ciphertext directory for the AU-20 retention purge
 * (`AU-20`, `S5-SRV-01`, `ADR-0014`). Files are deleted only after the transaction commits so a
 * rollback never loses ciphertext that the database still references.
 */
@Component
class CoupleBlobStoragePurger implements CoupleBlobPurger {

	private static final Logger log = LoggerFactory.getLogger(CoupleBlobStoragePurger.class);

	private final EncryptedBlobRepository blobRepository;
	private final BlobFilesystemStore filesystemStore;

	CoupleBlobStoragePurger(EncryptedBlobRepository blobRepository, BlobFilesystemStore filesystemStore) {
		this.blobRepository = blobRepository;
		this.filesystemStore = filesystemStore;
	}

	@Override
	public void purgeCoupleBlobs(UUID coupleId) {
		if (coupleId == null) {
			throw new IllegalArgumentException("coupleId is required");
		}
		blobRepository.deleteByCoupleIdNative(coupleId);
		if (TransactionSynchronizationManager.isSynchronizationActive()) {
			TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
				@Override
				public void afterCommit() {
					try {
						filesystemStore.deleteCoupleDirectory(coupleId);
					} catch (RuntimeException ex) {
						log.warn("Failed to delete purged couple blob directory: {}", ex.getMessage());
					}
				}
			});
		} else {
			filesystemStore.deleteCoupleDirectory(coupleId);
		}
	}
}
