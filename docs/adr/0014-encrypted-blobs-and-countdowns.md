# ADR-0014: Encrypted Blob Storage and Countdown Contract

- **Status:** Accepted (`PD-11`, sponsor-confirmed 2026-11-29)
- **Date:** 2026-11-29
- **Reference IDs:** `F-06`, `F-16`, `S-01`, `S-02`, `S-05`, `AD-06`, `AD-07`, `AR-03`, `AR-04`, `G5-04`, `G5-06`, `N-07`, `PD-19`, `ADR-0001`, `ADR-0004`, `ADR-0005`, `ADR-0012`, `ADR-0013`, `S5-CTR-01`

## Context

Sprint `S3-5` (*Countdown*, `F-06`) introduces shared upcoming moments with an optional 16:9 cover photo, a shared *"Things to do together"* checklist, a discreet partner wakeup push on create/edit, and strictly on-device milestone reminders.

Until `S3-5`, the backend stored only JSON-encoded E2EE envelopes (`encrypted_envelopes`) in PostgreSQL. Storing binary media inside PostgreSQL rows or envelope JSON would bloat the database, exceed envelope size limits, and hurt backup/restore times on modest self-hosted ARM VMs (`ADR-0009`). At the same time, upcoming sprints `S3-6` (*Turn-based drawing*) and `S3-7` (*Time capsule*) also require authenticated, couple-isolated, quota-enforced encrypted binary storage (`AD-07`, `AR-03`).

Additionally, local countdown reminders must fire reliably (including after reboot and during Doze) without leaking any countdown title, location, or notes onto the lock screen or into plaintext Android `SharedPreferences` (only the opaque id, kind, and trigger timestamp are persisted, `S-01`, `S-02`).

## Decision

### 1. Server Encrypted Blob Module (`com.vectevo.deep_sky_server.blob`)

- **Database schema (`V8__encrypted_blobs.sql`):**
  Creates `encrypted_blobs` with columns:
  - `id` (`UUID`, primary key — client-generated `blobId`)
  - `couple_id` (`UUID`, `NOT NULL`, FK to `couples(id) ON DELETE CASCADE`)
  - `uploader_device_id` (`UUID`, `NOT NULL`, FK to `devices(id)`)
  - `key_epoch` (`INT`, `NOT NULL`, `CHECK (key_epoch >= 1)`)
  - `nonce` (`BYTEA`, `NOT NULL`, `CHECK (octet_length(nonce) = 24)`)
  - `sha256_ciphertext` (`VARCHAR(64)`, `NOT NULL`)
  - `size_bytes` (`BIGINT`, `NOT NULL`, `CHECK (size_bytes > 0)`)
  - `created_at` (`TIMESTAMPTZ`, `NOT NULL`, default `now()`)
  - Index `(couple_id, created_at)` for quota aggregation and cleanup.
- **Filesystem layout & atomic writes (`AD-07`):**
  Ciphertext bytes are stored outside PostgreSQL under `<blobDir>/<coupleId>/<blobId>.bin` (default `DEEPSKY_BLOB_DIR=/var/lib/deepsky/blobs`, mounted to the `blob_data` Docker volume in `deploy/docker-compose.yml`).
  - `blobId` and `coupleId` are strictly validated `UUID` values; resolved paths are verified to remain inside `<blobDir>` (preventing path traversal).
  - Writes go to a temporary file in `<blobDir>/<coupleId>/` followed by atomic move (`StandardCopyOption.ATOMIC_MOVE`, falling back to `REPLACE_EXISTING` on filesystems without atomic rename).
- **HTTP Endpoints (all behind `DeviceAuthFilter` + `ROLE_APPROVED_DEVICE`, `AR-04`, `G5-04`):**
  - `PUT /api/v1/blobs/{blobId}` (`Content-Type: application/octet-stream`):
    - Required headers: `X-Blob-Key-Epoch` (positive integer), `X-Blob-Nonce` (base64url-encoded 24-byte XChaCha20-Poly1305 nonce).
    - Enforces `DEEPSKY_MAX_BLOB_BYTES` (default `10 MiB`, returning `413 Payload Too Large` when exceeded — `RequestBodySizeLimitFilter` and `DeviceAuthFilter` permit up to `maxBlobBytes` specifically on `PUT /api/v1/blobs/*` while keeping `1 MiB` for all other API routes).
    - Enforces per-couple storage quota `DEEPSKY_MAX_COUPLE_STORAGE_BYTES` (default `1 GiB`, returning `507 Insufficient Storage` with `COUPLE_STORAGE_QUOTA_EXCEEDED` when exceeded; counts both stored envelopes and blobs for the couple, and applies uniformly to both `PUT /api/v1/blobs/{blobId}` and `POST /api/v1/sync/envelopes`).
    - Idempotent when `blobId` already exists for the **same** `couple_id` with identical `sha256_ciphertext`; returns `409 Conflict` if the same `blobId` is uploaded with different ciphertext or collides across couples (without leaking foreign couple existence).
    - Returns `201 Created` (or `200 OK` on idempotent replay) with JSON `{ blobId, keyEpoch, sizeBytes, sha256Ciphertext, createdAt }`.
  - `GET /api/v1/blobs/{blobId}`:
    - Enforces `couple_id` match (`404 Not Found` if missing or owned by another couple).
    - Supports `If-None-Match` against `ETag: "<sha256_ciphertext>"` (`304 Not Modified`).
    - Streams raw ciphertext (`application/octet-stream`) with `ETag`, `Cache-Control: private, max-age=31536000, immutable`, `X-Blob-Key-Epoch`, and `X-Blob-Nonce`.
  - `DELETE /api/v1/blobs/{blobId}`:
    - Enforces `couple_id` match (`404 Not Found` if missing or foreign).
    - Deletes both the DB metadata row and the filesystem `.bin` file so couple storage quota is immediately reclaimed (`204 No Content`).

### 2. Client Blob Cryptography & Cache (`S-01`, `S-05`, `AD-06`, `G5-06`, `ADR-0012`)

- **Media sanitization before encryption (`S-05`):**
  Countdown cover photos are selected via the native Android Photo Picker (zero storage permissions) or desktop file picker, center-cropped/resized locally to at most `1280×720` (16:9) JPEG respecting EXIF orientation, and re-encoded with **all EXIF and GPS metadata stripped** before encryption.
- **AEAD scheme:**
  - Subkey derivation: `HKDF-SHA256(ikm = epochSecret[keyEpoch], info = "deep-sky:blob:v1", length = 32)`.
  - Cipher: `XChaCha20-Poly1305` with a fresh cryptographically random 24-byte nonce per blob.
  - Associated Data (AAD): UTF-8 bytes of `"${coupleId}|${blobId}|${keyEpoch}"`.
  - Ciphertext stored/uploaded is `ciphertext || tag` (standard AEAD output); `nonce`, `keyEpoch`, and `sha256Ciphertext` are stored in the referencing `EncryptedBlobRef` inside the E2EE event payload AND verified on download.
- **Epoch rotation compatibility (`ADR-0012`):**
  Blobs carry their `keyEpoch`. Decryption resolves `epochSecret` for `ref.keyEpoch` from `epochSecrets` / `recovery_keyring`, so historical cover photos remain readable after a device revocation rotates the active `keyEpoch`.
- **Bounded local cache (`AD-06`, `G5-06`):**
  Cover photo **ciphertext** (`ciphertext || tag`) is cached on disk in app-private cache storage (`cacheDir/deep_sky_blobs` on Android, `%LOCALAPPDATA%\DeepSky\blobs_cache` on Windows; excluded from Android Auto Backup via `allowBackup="false"` and backup extraction rules), bounded by a 32 MiB disk cap, decrypted on read using the E2EE `EncryptedBlobRef` (with plaintext held in memory only), and wiped immediately on unpair or device revocation regardless of whether any blob was loaded in the current session.

### 3. Countdown E2EE Events & Snapshot (`F-06`, `PD-19`, `ADR-0013`)

Defined in `docs/scene-state-contract.md` (`v1.3`):
- `eventType: "countdown_upsert"` (`schemaVersion = 1`) with `countdownId`, `title` (max 60 chars), `emoji`, optional `location` (max 80 chars, manual text only, zero GPS `S-05`), `targetAtUtc` (ISO-8601 UTC), optional `coverBlob` (`EncryptedBlobRef`), `todos` (`[{ id, text, done, updatedAtUtc }]`), `updatedAtUtc`, and `authorMemberSlot`.
  - Partner push: uploaded with `wakeupHint: "wakeup.new_moment"` when creating or editing countdown metadata; uploaded with `wakeupHint: "none"` for todo-only toggles (`P-02`).
- `eventType: "countdown_delete"` (`schemaVersion = 1`) with `countdownId`, `deletedAtUtc`, and `authorMemberSlot`, uploaded with `wakeupHint: "none"`.
- Deterministic replay into additive `CoupleRoomSnapshot.countdowns` (sorted by `targetAtUtc` ascending). Metadata uses last-writer-wins, while `todos` items are merged per item `id` by `updatedAtUtc` (`R35-08`). Home displays the nearest upcoming countdown (`targetAtUtc > now`) or a celebratory state (`<= 24h` past `targetAtUtc`).

### 4. On-Device Countdown Reminders (`F-16`, `S-01`, `S-02`, `N-07`)

- Two local reminders per upcoming countdown: **1 day before** (`targetAtUtc - 24h`) and **at event time** (`targetAtUtc`), scheduled strictly on-device via Android `AlarmManager.setAndAllowWhileIdle` (avoiding `SCHEDULE_EXACT_ALARM` permission friction) with `RECEIVE_BOOT_COMPLETED` rescheduling.
- Android `SharedPreferences` stores **only** opaque `{ id, triggerAtEpochMs, kind }` (`"day_before"` | `"event_time"`). Countdown titles, locations, emojis, and todos are **never** written to Android `SharedPreferences` or passed to the OS alarm subsystem (`S-01`, `S-02`).
- Notifications fire on `deep_sky_gentle_gestures` (badge-free), respect local quiet hours (`setSilent(true)` on Android; suppressed on Windows desktop tray notifications), use the mirrored in-app `languageCode` (`N-07`), expose strictly generic lock-screen text (`S-02`), and attach the `"home"` tap route. Unpairing or revoking a device cancels all pending alarms and clears persisted reminder metadata.

## Alternatives Considered

- **Store cover photos as base64 inside `encrypted_envelopes`:** Rejected — bloats PostgreSQL, slows sync pagination, and breaks reuse for larger drawings (`S3-6`) and time-capsule media (`S3-7`).
- **Store encrypted blobs in PostgreSQL `BYTEA` / Large Objects:** Rejected — increases DB memory/backup footprint on ARM VMs (`ADR-0009`); `deploy/docker-compose.yml` already provisions the dedicated `blob_data` volume (`AD-07`).
- **Server-scheduled push reminders for countdowns:** Rejected — would require revealing `targetAtUtc` to the server, violating `S-01` (server knows zero countdown dates or content).

## Consequences

- `S3-5`, `S3-6`, and `S3-7` share one audited, quota-enforced, couple-isolated encrypted blob pipeline.
- Self-hosters must include the `blob_data` Docker volume in their backup routine (`docs/backup-restore.md`).
- `RequestBodySizeLimitFilter` and `DeviceAuthFilter` must be verified by security tests to ensure the elevated `maxBlobBytes` limit applies **exclusively** to `PUT /api/v1/blobs/{blobId}`.
