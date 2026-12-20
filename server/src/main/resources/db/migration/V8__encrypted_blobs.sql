-- S5-SRV-01 / ADR-0014: Encrypted binary blob metadata (ciphertext stored on filesystem volume).

CREATE TABLE encrypted_blobs (
    id UUID PRIMARY KEY,
    couple_id UUID NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    uploader_device_id UUID NOT NULL REFERENCES devices(id),
    key_epoch INT NOT NULL CHECK (key_epoch >= 1),
    nonce BYTEA NOT NULL CHECK (octet_length(nonce) = 24),
    sha256_ciphertext VARCHAR(64) NOT NULL,
    size_bytes BIGINT NOT NULL CHECK (size_bytes > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_encrypted_blobs_couple_created
    ON encrypted_blobs (couple_id, created_at);
