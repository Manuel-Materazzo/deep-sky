package com.vectevo.deep_sky_server.blob;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "encrypted_blobs")
class EncryptedBlobEntity {

	@Id
	private UUID id;

	@Column(name = "couple_id", nullable = false)
	private UUID coupleId;

	@Column(name = "uploader_device_id", nullable = false)
	private UUID uploaderDeviceId;

	@Column(name = "key_epoch", nullable = false)
	private int keyEpoch;

	@Column(name = "nonce", nullable = false)
	private byte[] nonce;

	@Column(name = "sha256_ciphertext", nullable = false, length = 64)
	private String sha256Ciphertext;

	@Column(name = "size_bytes", nullable = false)
	private long sizeBytes;

	@Column(name = "created_at", nullable = false)
	private Instant createdAt;

	protected EncryptedBlobEntity() {}

	EncryptedBlobEntity(
			UUID id,
			UUID coupleId,
			UUID uploaderDeviceId,
			int keyEpoch,
			byte[] nonce,
			String sha256Ciphertext,
			long sizeBytes,
			Instant createdAt) {
		this.id = id;
		this.coupleId = coupleId;
		this.uploaderDeviceId = uploaderDeviceId;
		this.keyEpoch = keyEpoch;
		this.nonce = nonce;
		this.sha256Ciphertext = sha256Ciphertext;
		this.sizeBytes = sizeBytes;
		this.createdAt = createdAt;
	}

	UUID getId() {
		return id;
	}

	UUID getCoupleId() {
		return coupleId;
	}

	UUID getUploaderDeviceId() {
		return uploaderDeviceId;
	}

	int getKeyEpoch() {
		return keyEpoch;
	}

	byte[] getNonce() {
		return nonce;
	}

	String getSha256Ciphertext() {
		return sha256Ciphertext;
	}

	long getSizeBytes() {
		return sizeBytes;
	}

	Instant getCreatedAt() {
		return createdAt;
	}
}
