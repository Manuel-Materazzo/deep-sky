package com.vectevo.deep_sky_server.blob;

import java.time.Instant;
import java.util.Optional;
import java.util.UUID;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

interface EncryptedBlobRepository extends JpaRepository<EncryptedBlobEntity, UUID> {

	Optional<EncryptedBlobEntity> findByIdAndCoupleId(UUID id, UUID coupleId);

	@Modifying
	@Query(
			value = "INSERT INTO encrypted_blobs "
					+ "(id, couple_id, uploader_device_id, key_epoch, nonce, sha256_ciphertext, size_bytes, created_at) "
					+ "VALUES (:id, :coupleId, :uploaderDeviceId, :keyEpoch, :nonce, :sha256Ciphertext, :sizeBytes, :createdAt) "
					+ "ON CONFLICT (id) DO NOTHING",
			nativeQuery = true)
	int insertIfAbsent(
			@Param("id") UUID id,
			@Param("coupleId") UUID coupleId,
			@Param("uploaderDeviceId") UUID uploaderDeviceId,
			@Param("keyEpoch") int keyEpoch,
			@Param("nonce") byte[] nonce,
			@Param("sha256Ciphertext") String sha256Ciphertext,
			@Param("sizeBytes") long sizeBytes,
			@Param("createdAt") Instant createdAt);

	@Modifying
	@Query(value = "DELETE FROM encrypted_blobs WHERE couple_id = :coupleId", nativeQuery = true)
	void deleteByCoupleIdNative(@Param("coupleId") UUID coupleId);
}
