# S3-5 Independent Review, 2026-11-30

- **Task:** `S5-SEC-01` (non-author security and privacy verification on `S3-5`), plus a check of the `S5-QA-01` automated evidence.
- **Reviewer:** an AI review agent (Claude), working in a separate session from the one that wrote `S5-SRV-01`, `S5-AND-01`, `S5-APP-01`, and `S5-APP-02` (Development Plan 2.1). The sponsor should confirm that this separation meets `PD-11` for this sprint.
- **Branch / commit:** `development` @ `90eeb81` (reviewed range `8f8d30c..90eeb81`: `f4afa9e`, `d34bb64`, `9d5076a`, `15db33e`, `90eeb81`)
- **Reference IDs:** `F-06`, `F-16`, `P-02`, `S-01`, `S-02`, `S-05`, `N-03`, `N-07`, `AD-06`, `AD-07`, `AR-03`, `AR-04`, `G5-04`, `G5-06`, `AU-20`, `PD-19`, `ADR-0001`, `ADR-0012`, `ADR-0013`, `ADR-0014`
- **Verdict:** `S5-SEC-01` **does not pass yet**. There is 1 blocker: the server **cannot start** with the `blob` module (`R35-01`). There are also 2 high findings: the `S3-5` integration test has never run successfully (`R35-02`), and the `AU-20` retention purge fails as soon as a couple has stored a blob (`R35-03`). Couple isolation, path safety, quotas, AEAD and AAD, epoch handling, reminder privacy, and lock-screen copy all hold where they could be verified. The client and Android sides have 3 medium findings about how decrypted photos are cached and how desktop photos are cleaned (`R35-04`..`R35-06`). `S5-REL-01` (deploy) must not start until `R35-01` and `R35-03` are fixed and `./mvnw -B verify` is green.

## 1. Scope and method

**Reviewed (read in full or the full diff):**

- Server: `V8__encrypted_blobs.sql`, `BlobController`, `BlobService`, `BlobFilesystemStore`, `BlobProperties`, `EncryptedBlobEntity`/`Repository`, changes to `DeviceAuthFilter`, `RequestBodySizeLimitFilter`, `SecurityConfig`, `StorageQuotaExceededException`, `GlobalExceptionHandler`, `CoupleRepository`, `DeviceAuthLookup`, plus `PairingCleanupService` (retention interaction), `SyncService` (quota path), `application.yaml`, `deploy/docker-compose.yml`. Tests: `BlobServiceUnitTest`, `BlobControllerWebMvcTest`, `BlobIntegrationTest`.
- Android: `CountdownPhotoProcessor`, `CountdownReminderCoordinator`, `CountdownReminderReceiver`, `CountdownBootReceiver`, `PlatformBridgePlugin` (new methods), `AndroidManifest.xml`, EN/IT `strings.xml`, `backup_rules.xml`, `data_extraction_rules.xml`.
- Windows: `windows/runner/flutter_window.cpp` platform channel (`pickCountdownCoverPhoto`, `getBlobCacheRootDir`, `showLocalNotification`).
- Client: `blob_api_client.dart`, `encrypted_blob_service.dart`, `deep_sky_crypto.dart` (blob primitives), `countdown_models.dart`, `native_bridge.dart`, the `S3-5` parts of `deep_sky_controller.dart`, `scene_state_mapper.dart`, `couple_room_snapshot.dart`. The widgets were checked only for copy, counters, urgency cues, motion, and offline gating.
- Docs: `ADR-0014`, `scene-state-contract.md` `v1.3`, `m3-operative-plan.md` §9.

**Executed:**

| Check | Result |
| :-- | :-- |
| `cd server && ./mvnw -B verify` (Docker 29.9.2, Testcontainers `postgres:17-alpine`) | **BUILD FAILURE**: 59 tests, 9 errors. Every `@SpringBootTest` class (`DeepSkyServerApplicationTests`, `Sp01PushIntegrationTest`, `Sp02PairingAndSyncIntegrationTest`, `BlobIntegrationTest`) fails with *"Failed to instantiate `BlobFilesystemStore`: No default constructor found"* (`R35-01`). The 50 non-context tests pass. |
| Same run with a temporary `@Autowired` on `BlobFilesystemStore(BlobProperties)` (reverted) | Context loads and `DeepSkyServerApplicationTests` passes. `BlobIntegrationTest` still fails in setup: invite creation returns `400` (`R35-02`). |
| Same, with the invite field names also corrected temporarily (reverted) | `BlobIntegrationTest` **passes** (upload `201`, replay `200`, `GET` + `ETag`, `304`, cross-couple `404`/`409`/`404`, delete `204`, then `404`). |
| Reviewer probe `ProbeReviewS35PurgeTest` (Testcontainers; temporary, not committed) | Reproduced `R35-03`: `purgeUnpairedCouples` throws `DataIntegrityViolationException` (*violates foreign key constraint `encrypted_blobs_uploader_device_id_fkey`*). The couple and its blob row remain. |
| `flutter analyze` | No issues found |
| `dart format --output=none --set-exit-if-changed lib test` | 74 files, 0 changed |
| `flutter test` | 147 tests, all passed |

All temporary changes were reverted. `git status` shows only the pre-existing untracked `test/golden/failures/` folder (`R35-I4`).

**Not reviewed:** widget layout and goldens beyond the checks above; `HybridSceneCanvas`; Kotlin push service (unchanged since `S3-4`); the two-phone physical checks (`S5-QA-01`), which remain with the sponsor.

## 2. Verdict on the `S5-SEC-01` checks

| `S5-SEC-01` check | Verdict | Evidence |
| :-- | :-- | :-- |
| `PUT`/`GET`/`DELETE /api/v1/blobs/{blobId}` require an approved device | **Pass (code + WebMvc)**, blocked at runtime by `R35-01` | `SecurityConfig` sends every non-listed route to `hasRole("APPROVED_DEVICE")`, and `/api/v1/blobs/**` is not in the allowlists. `BlobControllerWebMvcTest.unapprovedDeviceIsRejectedWith403OnAllBlobEndpoints` is green. |
| Couple isolation (no cross-couple IDOR) | **Pass** | `GET`/`DELETE` use `findByIdAndCoupleId(blobId, principal.coupleId())`, and a foreign blob gives `404`. `PUT` on a foreign `blobId` gives `409` with a generic body. The filesystem path is built from `principal.coupleId()` only. The integration test passes once `R35-01`/`R35-02` are fixed locally. A `409` versus `201` difference reveals only that a random v4 UUID exists (`R35-I1`). |
| UUID-only path safety (no path traversal) | **Pass** | `BlobController.parseUuid` gives `400` on any non-UUID. `BlobFilesystemStore.resolveBlobPath` resolves `UUID.toString()` values, normalizes, and checks `startsWith(rootDir)`. `RequestBodySizeLimitFilter.isBlobUploadRequest` rejects tails that contain `/`. |
| Per-blob and per-couple quotas | **Pass (code + unit)** | Ciphertext above `maxBlobBytes` gives `413` (and `RequestBodySizeLimitFilter`/`DeviceAuthFilter` also cap the body). The couple quota uses the atomic `tryReserveStorageBytes` shared with envelopes; on failure it throws `507`, which rolls back the inserted row before any file is written. `DELETE` releases the bytes. There is no HTTP-level test that the 10 MiB limit applies *only* to `PUT /api/v1/blobs/*`, which the `ADR-0014` Consequences require (`R35-02`). Changing the envelope status from `413` to `507` is an undocumented contract change (`R35-10`). |
| Cover photo EXIF/GPS stripped before encryption (`S-05`) | **Pass on Android / Fail on Windows** | Android: `CountdownPhotoProcessor` decodes to a `Bitmap` and re-encodes with `Bitmap.compress(JPEG)`, so no EXIF, XMP, or GPS segment survives. Orientation is applied from EXIF before re-encoding, then the image is center-cropped to 16:9 and scaled to at most 1280×720. Windows: `PickImageFileBytes` returns the **raw file bytes** without stripping or resizing (`R35-06`). |
| XChaCha20-Poly1305 with authenticated AAD, epoch rotation compatibility (`ADR-0012`) | **Pass** | Subkey `HKDF-SHA256(epochSecret, info="deep-sky:blob:v1")`, a fresh random 24-byte nonce from the AEAD, AAD `coupleId|blobId|keyEpoch`, and `ciphertext‖tag`. On download, the SHA-256 of the ciphertext is checked against the E2EE `EncryptedBlobRef` before decryption. The nonce comes from the authenticated ref, not from the server header. `_resolveEpochSecret` uses `ref.keyEpoch` from `epochSecrets`, falling back to the recovery seed for epoch 1. The server rejects stale or future epochs on `PUT`. `encrypted_blob_service_test.dart` covers wrong-key, tampered-AAD, and epoch 1/2 cases. |
| Local blob cache excluded from Android Auto Backup (`AD-06`, `G5-06`) | **Pass**, but see `R35-04`/`R35-05` | `cacheDir` is never part of Auto Backup, and in any case `allowBackup="false"` plus both rule files exclude every domain. **However**, the cache holds *decrypted* JPEGs in plaintext (`R35-04`), and the wipe on unpair or revocation can be skipped (`R35-05`). |
| Reminder `SharedPreferences` store no titles, locations, or notes (`S-01`) | **Pass** (see `R35-09`) | `deep_sky_countdown_reminders/reminders_json` holds only `{id: "<countdownId>:<kind>", triggerAtEpochMs, kind}`. The bridge passes nothing more, and the `PendingIntent` extras hold only id and kind. `triggerAtEpochMs` does reveal the date, which conflicts with the wording of `S5-D04` (`R35-09`). |
| Local and FCM notifications show only generic lock-screen text (`S-02`) | **Pass** | Title is `push_title_generic`. Body is `countdown_reminder_day_before`/`_event_time` (EN/IT, no title, place, or date), on `deep_sky_gentle_gestures`, with `setSilent(true)` during quiet hours and a localized context from the mirrored `languageCode`. The FCM path is unchanged (`wakeup.new_moment`, generic). Windows tray texts are generic too. |
| `n-1` compatibility (`PD-19`) | **Pass** | The `S3-4` mapper ignores unknown `eventType`s. `countdowns` is additive in the snapshot JSON (omitted when empty). `pd19_compatibility_test.dart` is green. There is a forward-compatibility edge in the new parser (`R35-13`). |

## 3. Findings

| ID | Severity | Status | Finding |
| :-- | :-- | :-- | :-- |
| R35-01 | **Blocker** | Fixed in `61d1de4` (§8) | The server cannot start: Spring cannot instantiate `BlobFilesystemStore` |
| R35-02 | High | Fixed in `61d1de4` (§8) | `BlobIntegrationTest` has never run successfully, and the `S5-QA-01` evidence overstates coverage |
| R35-03 | High | Fixed in `61d1de4` (§8) | The `AU-20` retention purge fails, for **every** expired couple, once one of them has a blob. Blob files are never purged |
| R35-04 | Medium | Fixed in `85d573d` (§9) | Decrypted cover photos are cached on disk in plaintext, which `AD-06` does not allow |
| R35-05 | Medium | Fixed in `85d573d` (§9) | The blob cache wipe on unpair or revocation silently does nothing if the blob service was not used in this session |
| R35-06 | Medium | Fixed in `85d573d` (§9) | Windows cover photos are uploaded raw: EXIF/GPS is not stripped and there is no crop or resize |
| R35-07 | Low | Fixed in `85d573d` (§9) | Windows desktop notifications fire for todo-only partner saves (`P-02`) |
| R35-08 | Low | Fixed in `4e985db`; legacy residual `R35-15` fixed after it (§10) | Whole-object last-writer-wins silently reverts a partner's concurrent changes and can point to a deleted cover |
| R35-09 | Low | Fixed in `85d573d` (§9) | The reminder date is stored in plaintext prefs, against the wording of `S5-D04` and the ADR Context |
| R35-10 | Low | Fixed in `85d573d` (§9) | The envelope quota error changed from `413` to `507` without an ADR, and the client shows it as a generic server error |
| R35-11 | Nit | Fixed in `85d573d` (§9) | Reminder `PendingIntent`s can collide (32,768 request-code buckets; extras ignored by `filterEquals`) |
| R35-12 | Nit | Fixed in `85d573d` + `4e985db` (§10) | Orphaned blobs, and the file is deleted before the DB transaction commits |
| R35-13 | Nit | Fixed in `85d573d` (§9) | A non-string `location` in a `countdown_upsert` throws out of `SceneStateMapper.derive` |
| R35-I1 | Info | Documented | `409` versus `201` on `PUT` reveals that a UUID exists in another couple |
| R35-I2 | Info | Documented | An unapproved device can make the server buffer 10 MiB before getting `403` |
| R35-I3 | Info | Documented | Disk cache eviction is FIFO by mtime, not LRU; the controller-level cover cache is unbounded |
| R35-I4 | Info | Documented | A stale untracked `test/golden/failures/` folder is left in the working tree |

### R35-01: The server cannot start (`BlobFilesystemStore` constructor ambiguity)

- **Where:** `server/src/main/java/com/vectevo/deep_sky_server/blob/BlobFilesystemStore.java:22` and `:26`.
- **Problem:** The `@Component` has two constructors, a public `(BlobProperties)` and a package-private `(Path)` for tests, and neither is `@Autowired`. Spring then looks for a no-arg constructor and fails: *"Failed to instantiate [BlobFilesystemStore]: No default constructor found"*. The whole `ApplicationContext` fails, so the production server **does not boot** with `d34bb64`. The plan's *"20/20 passing"* (`S5-QA-01`) comes from `./mvnw test` with no Docker, where every context-loading test is skipped or not run.
- **Evidence:** `./mvnw -B verify` gives 9 errors across all 4 `@SpringBootTest` classes, including the pre-existing `Sp01`/`Sp02` suites. Adding `@Autowired` to the public constructor locally makes `DeepSkyServerApplicationTests` pass again.
- **Fix:** Annotate `public BlobFilesystemStore(BlobProperties)` with `@Autowired`, or turn the `Path` constructor into a static test factory. Re-run `./mvnw -B verify` with Docker before the `S5-QA-01` checkbox is ticked again.

### R35-02: `BlobIntegrationTest` has never passed, and the evidence overstates coverage

- **Where:** `server/src/test/java/com/vectevo/deep_sky_server/BlobIntegrationTest.java:146-149`; `m3-operative-plan.md` §9.3 `S5-QA-01`.
- **Problem:** `createCoupleAndDevice` posts `displayName`, `authPublicKeyB64`, and `kemPublicKeyB64`, but `CreateInviteRequest` requires `deviceLabel`, `deviceAuthPublicKeyB64`, and `deviceKemPublicKeyB64`, so setup gets `400`. Once `R35-01` is fixed, the test still fails. With the field names corrected locally, it passes. The plan also says the test covers *"quotas"*, but no integration or WebMvc test exercises `413`/`507` over HTTP. No test checks that the raised body limit applies **only** to `PUT /api/v1/blobs/{id}`, although the `ADR-0014` Consequences explicitly require one.
- **Fix:** Correct the field names. Add an HTTP test where a body over 1 MiB on `POST /api/v1/sync/envelopes` (and on `PUT /api/v1/blobs/x/y`) gets `413`, while the same size on `PUT /api/v1/blobs/{uuid}` is accepted. Add one HTTP-level test for the couple quota (`507`). Correct the `S5-QA-01` text.

### R35-03: The `AU-20` retention purge breaks once a couple has a blob

- **Where:** `V8__encrypted_blobs.sql:6` (`uploader_device_id … REFERENCES devices(id)`, no `ON DELETE`); `PairingCleanupService.purgeUnpairedCouples` (`:140`) and `purgeOrphanNeverPairedCouples` (`:118`).
- **Problem:** The purge deletes envelopes, key deliveries, challenges, invites, and then **devices** before couples. It never touches `encrypted_blobs`, so the device delete violates `encrypted_blobs_uploader_device_id_fkey`. The `ON DELETE CASCADE` on `couple_id` never runs, because the statement fails first. The method is a single `@Transactional` over the whole batch, so **one** expired couple with a cover photo rolls back the purge of **all** expired couples on the instance, on every run. Even once the FK is fixed, nothing deletes `<blobDir>/<coupleId>/*.bin`, so ciphertext files outlive the retention promise forever.
- **Evidence:** Reviewer probe (Testcontainers, Postgres 17): upload one blob, set `unpaired_at` 400 days back, call `purgeUnpairedCouples`. Result: `DataIntegrityViolationException … encrypted_blobs_uploader_device_id_fkey`, with `blobRows=1` and `coupleRows=1` afterwards.
- **Fix:** In both purge paths, delete the couple's `encrypted_blobs` rows before the devices (or change the FK to `ON DELETE CASCADE` / `SET NULL` in a new `V9__` migration). After the transaction commits, delete `<blobDir>/<coupleId>/` with a helper in the `blob` module (exposed through `shared`, to keep `ArchitectureTest` boundaries). Consider purging per couple rather than per batch, so that one failure cannot block the rest. Add the probe scenario as a permanent integration test.

### R35-04: Decrypted cover photos are cached in plaintext on disk

- **Where:** `encrypted_blob_service.dart` `_putInCache` (`:186`), called with the **plaintext** after upload (`:68`) and after download (`:107`); cache roots are Android `cacheDir/deep_sky_blobs` and Windows `%LOCALAPPDATA%\DeepSky\blobs_cache`.
- **Problem:** `AD-06` says that for offline caching of images and events, *"local encryption with a derived key stored in the keystore is adopted"*, and it forbids plaintext snapshots on disk. The event cache follows this (`EncryptedLocalCache`). The blob cache writes the decrypted JPEG as-is. `ADR-0014` §2 says only *"app-private cache storage"*, so it quietly weakens `AD-06` without saying so. On Android the sandbox limits exposure to root, backups (already excluded), or a forensic image. On Windows, any process running as the user can read the folder.
- **Fix (recommended):** Cache the **ciphertext** that was downloaded or uploaded. It is already E2EE under the blob key, so it needs no new key. Decrypt on read, which costs very little at about 200 KB. The in-memory cache can keep plaintext. **Alternative:** encrypt the cache with the `EncryptedLocalCache` key. Either way, `ADR-0014` §2 should state the choice. If the sponsor keeps plaintext, that needs an explicit `AD-06` exception.

### R35-05: The cache wipe on unpair or revocation can be skipped

- **Where:** `deep_sky_controller.dart:614`, `:2095`, `:2118` (`_blobService?.clearLocalCache()`); `_blobService` is created lazily only in `_getBlobService` (`:1824`).
- **Problem:** `_blobService` stays `null` until a cover is loaded or uploaded in the current app session. The disk cache, however, persists across sessions. Some examples: a cold start where the shown countdown has no cover but earlier covers are cached; the revocation banner and local reset before Home loads a cover; unpairing from Settings right after launch. In each case the decrypted photos stay on disk after unpair or revocation, against `ADR-0014` §2 (*"wiped immediately on unpair or device revocation"*), `AD-06`, and `G5-06`.
- **Fix:** Make the wipe independent of the lazy service. Resolve `getBlobCacheRootDir()` and delete it directly, or create the service eagerly when the identity loads. Add a controller test: start with a seeded cache file, unpair without loading any cover, then assert the file is gone.

### R35-06: Windows cover photos are uploaded raw (no EXIF/GPS strip, no resize)

- **Where:** `windows/runner/flutter_window.cpp:42-69` (`PickImageFileBytes`), reached through `pickCountdownCoverPhoto`.
- **Problem:** The Windows picker returns the original file bytes, up to 10 MiB. A phone photo copied to a PC keeps its EXIF GPS coordinates, camera serial, and timestamps. These are encrypted and sent to the partner's device, against `S-05` and against `ADR-0014` §2, which states that the *"desktop file picker"* path is cropped, resized, and EXIF-stripped. Side effects: the partner's phone downloads and decodes images of up to 10 MiB, which `ResizeImage` limits only after decoding. A file of exactly 10 MiB, plus the 16-byte tag, gets `413` from the server.
- **Fix:** Run the same pipeline on desktop before encryption: decode, apply orientation, crop to 16:9, scale to at most 1280×720, re-encode as JPEG. This can be done in Dart with an MIT/BSD-compatible image library (check with `check-licenses.py`) or with WIC in the runner. Until then, hide the photo option on Windows.

### R35-07: Windows desktop notifications fire for todo-only partner saves

- **Where:** `deep_sky_controller.dart:~690-725` (`_checkWindowsLocalRemindersAndSync`, `:709`).
- **Problem:** Any new partner `countdown_upsert` triggers a tray notification (*"new moment"*). Saves with no metadata change, such as checking a todo, are sent with `wakeupHint: "none"`, so the FCM path stays quiet (`P-02`, `ADR-0014` §3). The Windows path ignores that intent, because the hint is not kept in the decrypted cache. Two smaller differences from Android: during quiet hours, Windows reminders are **dropped** rather than shown silently, and they fire only if the app is running within the 120-second window.
- **Fix:** On Windows, notify only for the first `countdown_upsert` of a `countdownId` or when metadata differs from the previous version, or keep the outer `wakeupHint` in `CachedEventEntry`. Document the quiet-hours difference.

### R35-08: Whole-object last-writer-wins reverts a partner's concurrent changes

- **Where:** `CountdownEditorSheet._handleSave`, `DeepSkyController.upsertCountdown`, `scene-state-contract.md` (*"replacing by `countdownId`"*).
- **Problem:** Each save sends the whole countdown as it was when the sheet opened (todos included). If the partner checks a todo, renames the countdown, or replaces the cover meanwhile, the later save silently reverts it. If the partner had replaced the cover, the stale save references the old blob, which was already deleted, so the cover breaks for both. A stale save after a partner's delete brings the countdown back. Concurrent edits are the normal case for a *shared* checklist. `toggleCountdownTodo` exists but is never called.
- **Options (sponsor):** (a) Merge `todos` per item by `updatedAtUtc` in the mapper, and keep LWW for metadata. (b) Refresh sync right before save and warn calmly if `seq` changed. (c) Defer the server-side delete of a replaced cover until no live countdown references it. Option (a) is cheap and keeps the contract additive (`PD-19`).

### R35-09: The reminder date is in plaintext prefs, against the `S5-D04` wording

- **Where:** `CountdownReminderCoordinator.saveStored`; `m3-operative-plan.md` `S5-D04` (*"Zero title/location/date … stored in plaintext Android prefs"*); `ADR-0014` Context (*"without leaking any countdown title, location, or date … into plaintext Android `SharedPreferences`"*) versus `ADR-0014` §4 (which allows `triggerAtEpochMs`).
- **Problem:** For `event_time`, `triggerAtEpochMs` *is* `targetAtUtc`. Exposure is low (app-private prefs, backup excluded, and `AlarmManager` must know the time anyway), but the documents contradict each other.
- **Fix:** Amend `S5-D04` and the ADR Context to say *"no title, location, or notes; only the opaque id and trigger time"*. Optionally add `countdown_reminders` to the unpair wipe check in `S5-QA-01`.

### R35-10: The envelope quota status changed from `413` to `507` without an ADR

- **Where:** `StorageQuotaExceededException.java:15` (the 2-argument constructor now maps `COUPLE_STORAGE_QUOTA_EXCEEDED` to `507`), used by `SyncService` (`:161`, `:195`).
- **Problem:** `POST /api/v1/sync/envelopes` used to return `413` when the couple quota was full. It now returns `507`. `ADR-0014` documents `507` only for blob `PUT`. `ADR-0001` requires an ADR for API contract changes. `_messageForError` maps `413` to `payloadTooLargeError`, but maps `507` to `serverErrorGeneric` (*"server error"*), for both the current and `n-1` clients, and for blob uploads too.
- **Fix:** Document the change in `ADR-0014` (or keep `413` for envelopes). Map `507` (`COUPLE_STORAGE_QUOTA_EXCEEDED`) to a calm IT/EN *"your shared space is full"* message.

### R35-11: Reminder `PendingIntent` collisions

- **Where:** `CountdownReminderCoordinator.stableRequestCode` (`:157`, `60000 + (hashCode & 0x7FFF)`); `CountdownReminderReceiver` notification id (`4200 + (hashCode & 0x3FF)`).
- **Problem:** `Intent.filterEquals` ignores extras, so two reminder ids that share a request code share one `PendingIntent`. Scheduling the second replaces the first alarm, and `cancelAlarm` on one cancels both. The chance is small with a few countdowns, but the comment *"non-colliding"* is wrong.
- **Fix:** Set a unique `intent.data = Uri.parse("deepsky-reminder://$id")` so that `filterEquals` tells the intents apart. Keep the request code as a hint only.

### R35-12: Orphaned blobs, and the file is deleted before the commit

- `upsertCountdown` uploads the blob, then sends the event. If the event send fails (offline flip, `409`, `426`), the blob stays and uses quota forever. No GC path exists.
- `BlobService.deleteBlob` deletes the file inside the transaction, before commit. If the commit fails, the row remains but `GET` gets `404 "Blob content not found"`, and the quota is not released. Delete the file after commit (`TransactionSynchronization.afterCommit`).

### R35-13: A non-string `location` breaks `SceneStateMapper.derive`

- **Where:** `scene_state_mapper.dart` `_parseCountdownUpsert` (`body['location'] as String?`). `derive` is not wrapped by the caller (`deep_sky_controller.dart:594`).
- **Problem:** A future client (`n+1`) that sends `location` as an object, or a buggy envelope, throws `TypeError` from the replay loop. Home derivation then breaks for every event, not just that one. The todo and blob fields are already parsed defensively, but `location` is not.
- **Fix:** Use `body['location'] is String ? … : null`, and add a malformed-envelope test like the mood one.

### Info

- **R35-I1:** A `PUT` with a `blobId` that exists in another couple returns `409`; a new one returns `201`. This reveals only that a random v4 UUID exists, so it is negligible.
- **R35-I2:** `DeviceAuthFilter` reads up to `maxBlobBytes` (10 MiB) before Spring Security checks the `APPROVED_DEVICE` role. An enrolled but unapproved device can therefore make the server buffer 10 MiB per request before getting `403`. Rejecting unapproved devices on the blob route before reading the body would remove this.
- **R35-I3:** `_evictDiskCacheIfNeeded` sorts by `modified`, and reads never update it, so eviction is FIFO, not LRU. `DeepSkyController._countdownCoverBytesCache` has no bound (small in practice).
- **R35-I4:** `test/golden/failures/` (2026-11-29 23:05) is a leftover of the golden update in `90eeb81`: the failing `testImage` sizes match the committed goldens. Delete it, or add it to `.gitignore`.

## 4. What holds well

- The server never sees countdown content. The title, emoji, location, date, todos, and blob reference live only inside the AEAD envelope, and the blob row stores only epoch, nonce, hash, and size.
- Blob AAD binds `coupleId`, `blobId`, and `keyEpoch`. The client checks the ciphertext hash against the E2EE ref *before* decryption, and takes the nonce from the authenticated ref instead of the server header.
- The Android image pipeline is careful: bounded `inSampleSize`, orientation applied before re-encoding, and recycling on every path.
- The reminder design keeps all content off the OS: only id and kind go into extras and prefs, the receiver is not exported, the boot receiver only reschedules, and unpair cancels everything.
- The copy has no streaks, counters, or urgency: the ticker is `Xg • Xh • Xm`, the reminder copy is gentle, and the past-moment lifecycle is calm.

## 5. Recommended order

1. `R35-01`, then `R35-02`, until `./mvnw -B verify` is green with Docker.
2. `R35-03`, with a permanent integration test, before `S5-REL-01` and before any couple that has a cover photo unpairs.
3. `R35-05` and `R35-06`; then a sponsor decision on `R35-04` and `R35-08`.
4. The rest can follow in `S3-5b`.

## 6. Sponsor decisions requested

- **`R35-04`:** cache ciphertext (recommended), or encrypt the cache with the local key, or accept plaintext as an explicit `AD-06` exception.
- **`R35-08`:** per-todo merge (recommended), refresh before save, or keep LWW and document it.
- **`R35-06` interim:** hide the photo option on Windows until the cleaning pipeline exists, or block `S5-REL-01` on it.

## 7. Client verification results

| Check | Result |
| :-- | :-- |
| `flutter analyze` | No issues found |
| `dart format --output=none --set-exit-if-changed lib test` | 74 files, 0 changed |
| `flutter test` | 147 tests, all passed (matches the `S5-QA-01` claim) |

The client suite being green does not cover `R35-04`, `R35-05`, `R35-07`, `R35-08`, or `R35-13`: no current test exercises those paths.

## 8. Fix verification (2026-11-30)

A separate subagent fixed `R35-01`..`R35-03` in the working tree. The reviewer read the diff and re-ran the suite. These changes are **not yet committed**.

| Finding | Change | Verified |
| :-- | :-- | :-- |
| R35-01 | `@Autowired` on `BlobFilesystemStore(BlobProperties)`. The package-private `(Path)` constructor is kept for unit tests | The context loads, and all four `@SpringBootTest` classes pass |
| R35-02 | `BlobIntegrationTest` uses `deviceLabel`/`deviceAuthPublicKeyB64`/`deviceKemPublicKeyB64`. New HTTP tests: a body over 1 MiB gets `413` on `POST /sync/envelopes`, on `PUT /blobs/{uuid}/y`, on `PUT /blobs/x/y`, and on `POST /blobs/{uuid}`; 1 MiB + 4 KiB on `PUT /blobs/{uuid}` gets `201`. New `BlobQuotaIntegrationTest`: the third blob gets `507` with `COUPLE_STORAGE_QUOTA_EXCEEDED` | Green. The 10 MiB cap itself is still covered only by `BlobServiceUnitTest` |
| R35-03 | New `shared.CoupleBlobPurger`, implemented by `blob.CoupleBlobStoragePurger`. It deletes the couple's `encrypted_blobs` rows in the caller's transaction and deletes `<blobDir>/<coupleId>/` in `afterCommit` (UUID-only, path kept under the blob root). Both `PairingCleanupService` purge paths call it before deleting devices. No migration was needed | New `BlobRetentionPurgeIntegrationTest` (unpaired path with a second couple that has no blob, plus the orphan never-paired path): rows, `.bin` file, and folder are gone. `ArchitectureTest` is green |

**Run:** `cd server && ./mvnw -B verify` gives **64 tests, 0 failures, 0 errors, 0 skipped, BUILD SUCCESS** (it was 59 tests with 9 errors before).

**Residual nit (`R35-14`, open):** if `deleteCoupleDirectory` throws in `afterCommit`, the exception reaches the scheduled caller after the DB commit. That couple's files are then never retried, and later `afterCommit` callbacks in the same batch may be skipped. Catching and logging inside the callback (no IDs in logs, `S-07`), plus a periodic sweep for folders with no matching couple, would close this. It is low risk.

`R35-04` onward remain open. `S5-SEC-01` can be re-assessed once those, or the sponsor's decisions on them, are recorded.

## 9. Second fix verification (2026-11-30, `85d573d`)

The reviewer read the whole `ac60605..85d573d` diff and re-ran every check on `85d573d`.

| Check | Result |
| :-- | :-- |
| `flutter analyze` | No issues found |
| `dart format --output=none --set-exit-if-changed lib test` | 77 files, 0 changed |
| `flutter test` | 151 tests, all passed |
| `python scripts/check-licenses.py` | PASSED (82 Dart, 172 Maven). The new direct dependency `image` is MIT |
| `cd server && ./mvnw -B verify` (Docker, Postgres 17) | 64 tests, 0 failures, 0 errors, BUILD SUCCESS |

| Finding | Change | Verdict |
| :-- | :-- | :-- |
| R35-04 | The disk cache now stores `ciphertext‖tag`. It is decrypted on read with the E2EE ref (hash checked first). An unreadable entry is deleted. Plaintext stays in memory only. `ADR-0014` §2 is updated | **Fixed.** The test checks that the file on disk equals the server ciphertext, does not equal the plaintext, and that a cold service instance can decrypt it |
| R35-05 | `_clearBlobCacheDirectory()` resolves `getBlobCacheRootDir()` and deletes it whether or not the service exists. It is used on revocation, local reset, and unpair | **Fixed.** `r35_blob_cache_wipe_test.dart` covers unpair without any cover loaded |
| R35-06 | Windows runs `CoverPhotoProcessor` (Dart `image`: decode, `bakeOrientation`, 16:9 crop, ≤ 1280×720, `exif.clear()`, JPEG q85) in `Isolate.run`. Android is unchanged | **Fixed.** The test builds a JPEG with GPS and orientation 6, then checks there is no APP1 marker, the EXIF is empty, and the output is 16:9 within bounds. Residual nit: a decode failure is swallowed silently by `_pickPhoto` with no calm notice |
| R35-07 | A Windows tray notice for `countdown_upsert` only when it is the first upsert for that id, follows a delete, or changes title/emoji/location/date/cover. Quiet-hours suppression on Windows is documented in `ADR-0014` §4 | **Fixed** |
| R35-08 | The mapper merges `todos` per item `id` by `updatedAtUtc`. The newer event decides which items exist, and metadata stays last-writer-wins (documented in `ADR-0014` §3). The editor bumps `updatedAtUtc` on toggle | **Partly fixed.** A concurrent check or uncheck now survives a stale save. **Still open, for the sponsor to accept or fix:** (a) a todo the partner **added** at the same time is dropped by a stale save, because the newer event decides which items exist; (b) a stale save after a partner's delete still brings the countdown back; (c) a stale save after the partner replaced the cover still references the deleted blob. All three require two people editing the same countdown within one sync interval |
| R35-09 | The ADR Context and `S5-D04` now say *"no title, location, or notes; only opaque id, kind, and trigger time"* | **Fixed** |
| R35-10 | `ADR-0014` §1 now documents `507` + `COUPLE_STORAGE_QUOTA_EXCEEDED` for both envelopes and blobs. The client maps `507` to a calm IT/EN *"shared space is full"* message | **Fixed** |
| R35-11 | The reminder `Intent` now carries `data = deepsky-reminder://<id>` | **Fixed.** Info: alarms scheduled by earlier dev builds (no data URI) are not matched by the new cancel, so they may fire once more after the update. The shared notification id collapses the duplicate. Pre-release only |
| R35-12 | `BlobService.deleteBlob` removes the file in `afterCommit` (catch and log) | **Partly fixed.** An upload followed by a failed event send still leaves an orphaned blob that uses quota (no GC) |
| R35-13 | `location` is parsed only when it is a `String` | **Fixed.** Covered by the merge test |
| R35-14 | Both `afterCommit` callbacks catch and log with a constant message (no IDs, `S-07`) | **Fixed.** A failed directory delete is still never retried. A periodic sweep would close this (info) |

**Process note (sponsor):** `85d573d` also ticks the S3-3 exit item *"All `S3-*` tasks closed"* and three S3-4 release items (`S4-REL-01` preview/stable APK, field notes, two-phone verification). These have nothing to do with `R35-*` and cannot be checked from the repo, since the observation log is a private diary (§12). The sponsor should confirm them. A separate `Docs(plan)` commit would keep the audit trail clean.

**`S5-SEC-01` verdict after `85d573d`:** every `S5-SEC-01` check now **passes**. What remains is the `R35-08` residuals (a)–(c), the `R35-12` orphaned-upload path, and the Info items. None is a security or privacy defect. The sponsor should accept or schedule them (for example in `S3-5b`) and confirm the process note. Only the two-phone test (`S5-QA-01`) stands before `S5-REL-01`.

## 10. Third fix verification (2026-11-30, `4e985db`)

The reviewer read the whole `85d573d..4e985db` diff (client only; no server files changed) and re-ran the client checks.

| Check | Result |
| :-- | :-- |
| `flutter analyze` | No issues found |
| `dart format --output=none --set-exit-if-changed lib test` | 77 files, 0 changed |
| `flutter test` | 153 tests, all passed |
| `./mvnw -B verify` | Not re-run: no server changes since `85d573d` (64/64 green in §9) |

| Item | Change | Verdict |
| :-- | :-- | :-- |
| R35-08 (a) concurrent todo additions | The merge is now the **union** of both lists, minus explicit tombstones. The editor sends `deletedTodoIds` for the items it removes, and the mapper keeps tombstones per countdown across the whole log | **Fixed**, except for legacy events (`R35-15`) |
| R35-08 (b) resurrection after delete | `countdown_delete` is now final: every `countdown_upsert` for that id is ignored regardless of `seq`. Before an edit, `upsertCountdown` refreshes sync and stops with a calm *"removed by your partner"* message if the countdown is gone | **Fixed** |
| R35-08 (c) stale cover reference | The mapper keeps track of replaced `blobId`s and keeps the current cover when a newer event references a replaced one. The controller refreshes before saving and uses the latest cover when this save does not change the photo | **Fixed.** Nit: if a stale editor **removes** the cover after the partner set a new one, the partner's new blob stays on the server as an orphan (it uses quota, nothing breaks) |
| R35-12 orphaned upload | If the event send fails, the freshly uploaded blob is deleted (best effort) and the error is re-thrown | **Fixed.** Info: if the send actually reached the server but the reply was lost (timeout), the blob is deleted while the event references it, so the cover shows the gradient fallback. It is rare and nothing is corrupted |
| R35-06 nit (silent decode error) | `_pickPhoto` now shows a calm IT/EN inline error | **Fixed** |
| R35-15 (new, Low) | See below | Fixed after `4e985db` (option a, see below) |

### R35-15: Todos removed by earlier S3-5 builds come back

- **Where:** `scene_state_mapper.dart` `_mergeTodosByUpdatedAtUtc` (union step), together with `countdown_upsert` events written by builds before `4e985db`.
- **Problem:** Builds `90eeb81`..`85d573d` remove a todo by leaving it out of the list, without sending `deletedTodoIds`. The new union merge puts such items back from the earlier state. Once a new client saves the countdown again, the item is written back for both partners.
- **Evidence:** A reviewer probe (temporary test, deleted afterwards) replayed `seq 1: todos [x, y]` and then `seq 2: todos [y]` with no tombstone. The result was `[y, x]`.
- **Impact:** This only affects data written by pre-`4e985db` S3-5 builds. `S5-REL-01` has not shipped, so today that means dev or *preview* test countdowns only. It would become a real `PD-19` issue if any S3-5 build older than `4e985db` reaches a partner's phone.
- **Fix options:** (a) Always write `deletedTodoIds` (an empty list too), and only add missing items to the union when the newer event carries that key. Older events then keep the old membership behaviour. This is cheap, keeps the contract additive, and is recommended. (b) Accept the issue, make sure only builds `≥ 4e985db` are released, and delete test countdowns created before then. Either way, add `deletedTodoIds` to `scene-state-contract.md` `v1.3`: it is a new payload field (`ADR-0001`, `PD-19`).

**`S5-SEC-01` verdict after `4e985db`:** still **pass**. `R35-15` is a data-consistency issue, not a security or privacy one. Before `S5-REL-01`, the sponsor should pick option (a) or (b) and confirm the §9 process note.

**`R35-15` resolution (2026-11-30, option a):** `SharedCountdown.toEventBodyJson` now always writes `deletedTodoIds`, an empty list included. `SceneStateMapper` adds items found only in the other version to the union only when the newer event carries that key (`_declaresTodoTombstones`). For a legacy event without the key, its `todos` list still decides which items exist. The field is documented in `scene-state-contract.md`. A regression test in `s3_5_countdown_test.dart` covers the legacy removal, the modern concurrent addition, and the outgoing key. Results: `flutter analyze` clean, `dart format` 0 changes, `flutter test` 154/154. **Separation note:** the reviewer wrote this fix, so under Development Plan 2.1 someone other than the reviewer should re-check it.
