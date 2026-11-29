# S3-3 / S3-4 Independent Review, 2026-11-29

- **Tasks:** `S3-SEC-01` (security and privacy verification on `S3-3`) and `S4-SEC-01` (security and privacy verification on `S3-4`), plus the Testcontainers integration run left open in `S3-SRV-01`.
- **Reviewer:** an AI review agent (Claude) working in a separate session from the one that wrote `S3-SRV-01`, `S3-AND-01`, `S3-APP-01`, `S3-APP-02`, `S4-APP-01`, and `S4-APP-02` (Development Plan 2.1). The sponsor should confirm that this separation meets `PD-11` for these sprints.
- **Branch / commit:** `development` @ `8abec1c`
- **Reference IDs:** `P-02`, `P-07`, `S-01`, `S-02`, `S-05`, `F-03`, `F-04`, `F-16`, `F-19`, `F-20`, `N-03`, `N-07`, `PD-19`, `CA-15`, `IR-02`, `AR-04`, `G5-04`, `ADR-0006`, `ADR-0013`
- **Verdict:** Every `S3-SEC-01` and `S4-SEC-01` check **passes**. `IR-02` and `CA-15` are closed in code. There are 2 low findings, 1 nit, and 5 info items. None of them blocks closing the two security tasks. The sponsor should decide `R34-01`/`R34-02` before the partner's phone moves to *stable*, because a wrong slot choice silently stops pushes between the partners. **Update (same day):** all open findings except `R34-I2`/`R34-I4` were fixed and re-verified (§8). One new nit, `R34-04`, is open.

## 1. Scope and method

**Reviewed (read in full or the full `9ed1102..8abec1c` diff):**

- Server: `V7__device_member_slot.sql`, `PairingService` (slot assignment, `updateOwnDevice`, `normalizeMemberSlot`), `PairingController`, `DeviceAuthLookup`, `shared.DeviceMemberSlotLookup`, `PushService.dispatchPartnerWakeup`, `SyncController`/`SyncService.validateWakeupHint`, `SecurityConfig` route roles, `GlobalExceptionHandler`, `FcmHttpV1PushProvider` payload.
- Android: `DeepSkyFirebaseMessagingService`, `RuntimeFirebaseCoordinator` (channel, quiet hours, language), `PlatformBridgePlugin` (new bridge methods, notification route), `strings.xml` (EN/IT), `AndroidManifest.xml` backup flags.
- Client: `couple_api_client.dart`, `pairing_and_sync_repository.dart` (`sendEncryptedEvent`, decrypt and quarantine loop), `e2ee_models.dart`, `native_bridge.dart`, the `S3-3`/`S3-4` parts of `deep_sky_controller.dart`, `local_scene_view_state.dart`, `scene_state_mapper.dart`, `couple_room_snapshot.dart`, `mood_preset.dart`, the slot chooser in `space_setup_page.dart`, and the attribution in `thought_history_sheet.dart`. The `S3-4` copy in `deep_sky_strings.dart` was checked for counters and receipts.
- `n-1` baseline: `9ed1102` versions of `scene_state_mapper.dart` and `thought_history_sheet.dart`.
- Grep sweep for `quietHours*`, `languageCode`, `dismissedUpdateVersionCode`, `LocalSceneViewState` across `lib/data`, `lib/domain`, `lib/platform`, and the Kotlin sources, and for logging calls in `lib/` and `android/app/src/main`.

**Executed:**

| Check | Result |
| :-- | :-- |
| `cd server && ./mvnw -B verify` (Docker 29.9.2, Testcontainers `postgres:17-alpine`) | **BUILD SUCCESS**, 50 tests, 0 failures, 0 skipped. Flyway applied `V1`..`V7` (`7 - device member slot`) on a real Postgres 17. This closes the *"Testcontainers Postgres integration tests pending Docker runtime"* note on `S3-SRV-01` |
| `flutter analyze` | No issues found |
| `flutter test` | 129 tests, all passed |
| `dart format --output=none --set-exit-if-changed lib test` | 63 files, 0 changed (see `R34-I4` for `.`) |
| `flutter build apk --debug` | Built `app-debug.apk` |
| `python scripts/validate_content.py` | 4 manifests validated |
| `python scripts/check-licenses.py` | PASSED (82 Dart, 172 Maven) |
| `sh scripts/check-secrets.sh` | Secret scan passed (tracked) |
| `docker compose -f server/docker-compose.yaml config --quiet` | OK |
| Temporary probe tests written by the reviewer (deleted after use, not committed) | Both passed; they confirmed the privacy checks below and reproduced `R34-03` (section 4) |

**Not reviewed:** the 3-phase light animation, the drifting mood emoji rendering, and other purely visual code in `HybridSceneCanvas`; the `MoodComposerSheet` layout beyond copy; golden image content; `ApkUpdateService` download and install internals (unchanged since `S2`, only the new background trigger was reviewed). The physical two-phone checks (`S3-QA-01`, `S4-QA-01`) remain with the sponsor.

## 2. Verdict on the `S3-SEC-01` checks

| `S3-SEC-01` check | Verdict | Evidence |
| :-- | :-- | :-- |
| Quiet hours, `languageCode`, and `dismissedUpdateVersionCode` never leave the device (`P-07`, `S-05`) | **Pass** | These fields exist only in `LocalSceneViewState` (secure storage) and in Android `SharedPreferences` (`deep_sky` prefs, `allowBackup="false"` plus extraction rules). No reference in `couple_api_client.dart`, `pairing_and_sync_repository.dart`, `e2ee_models.dart`, or the push client. `CoupleRoomSnapshot` never serializes them. **Probe A** ran a *paired* flow (`initialize`, thought, preset mood, custom mood, quiet-hours change, language change, sync) with sentinel values seeded. No URL, header, outer body, or **decrypted plaintext** contained the keys or the sentinel values. |
| `wakeupHint` allowlist rejects `wakeup.pairing_request` and arbitrary strings (`CA-15`) | **Pass** | `SyncService.validateWakeupHint` runs before channel validation and storage. It accepts only `"none"` or an exact, case-sensitive member of `PushService.CLIENT_TRIGGERABLE_KEYS` (immutable `Set.of`, without `pairing_request`) after `trim()`. Anything else throws `IllegalArgumentException`, which `GlobalExceptionHandler` maps to `400`. Unit tests cover `pairing_request`, `wakeup.unknown`, and blank. `SNAPSHOT` never publishes. |
| FCM payloads stay data-only, without names or notes (`S-02`) | **Pass** | `FcmHttpV1PushProvider` sends only `{l10nKey, event: "wakeup", ts}`. `onMessageReceived` resolves the body from `l10nKey` alone and ignores any display fields. The title is always `Deep Sky`. The new EN/IT copy is generic (*"A gentle light is on in your home."*, *"A pairing request is waiting for your confirmation."*). Probe A confirmed that the note text never appears outside the ciphertext. |
| `memberSlot` updates are couple-isolated (`AR-04`, `G5-04`) | **Pass** (see `R34-01`) | `PATCH /api/v1/pairing/devices/me` has no device id in the path. `updateOwnDevice` loads `principal.deviceId()` only and rejects a couple mismatch or a revoked device. `targetMemberSlot` and `memberSlot` go through `normalizeMemberSlot` (`A`/`B` only, otherwise `400`). `DeviceMemberSlotLookup` is keyed by the event's `coupleId`, which comes from the authenticated principal. |
| `IR-02` closed | **Pass** | Attribution in `SceneStateMapper.isEntryAuthoredByLocalUser`, `ThoughtHistorySheet` (`:474`), and `partnerDisplayLabel` follows `ADR-0013`: `authorMemberSlot`, then the `devices` slot map, then the device id. The replaced-phone tests are green. See `R34-I2` for a legacy residual. |
| `CA-15` closed (exactly one push per gesture) | **Pass** | `sendThinkingOfYou` no longer calls `/push/wakeup`. Probe A saw zero `/push/wakeup` requests and exactly one `wakeupHint` per envelope (`thinking_of_you`, `new_moment`, `new_moment`). `n-1` clients keep their double push until they upgrade, as `ADR-0013` documents. |

## 3. Verdict on the `S4-SEC-01` checks

| `S4-SEC-01` check | Verdict | Evidence |
| :-- | :-- | :-- |
| Mood preset, emoji, and custom label exist only inside AEAD ciphertext (`S-01`) | **Pass** | Probe A asserted that each mood upload's outer JSON has exactly `{envelopeId, channel, keyEpoch, nonceB64, ciphertextB64, wakeupHint}`, and that `presetKey`, `cuddly`, the custom label, and both emojis appear nowhere outside the ciphertext. Decrypting with the couple key gave `eventType: mood_of_the_day`, `authorMemberSlot: "A"`, and bodies `{presetKey: cuddly, emoji: 🧸}` and `{presetKey: custom, emoji: 🦊, customLabel: …}`, with no other body keys (no note field, `P-01`). |
| `wakeup.new_moment` shows no mood content on the lock screen (`S-02`) | **Pass** | Generic body *"Something new appeared under your sky."* / *"Qualcosa di nuovo è apparso sotto il vostro cielo."*, resolved locally from `l10nKey`. It is silent during quiet hours and posts on `deep_sky_gentle_gestures` with `setShowBadge(false)`. |
| No read receipts and no streak or absence counters (`P-02`, `P-07`) | **Pass** | The mood state carries no seen or ack fields, and the mapper derives only today's latest mood per partner. Relative time on the echo card describes the partner's own action, not when anyone saw it. The new copy has no day counts, missed-day wording, or streaks. The only counter is the `N/12` character count while typing. |
| `n-1` compatibility holds (`PD-19`) | **Pass** | The `S3-2` client (`9ed1102`) filters history and lamp state to `eventType == 'thinking_of_you'`, so mood envelopes are ignored there. `todayMoods` is additive. A malformed envelope is quarantined per envelope (`decryptBatch`), so one bad envelope cannot break sync. No server change was made. `pd19_compatibility_test.dart` is green. |

## 4. Findings

| ID | Severity | Status | Finding |
| :-- | :-- | :-- | :-- |
| R34-01 | Low | Fixed 2026-11-29 (§8) | `memberSlot` can be overwritten at any time, including by a not-yet-approved device |
| R34-02 | Low | Fixed 2026-11-29 (§8), design sign-off pending | A wrong slot choice cannot be corrected in the app, and it silently stops pushes between partners |
| R34-03 | Nit | Fixed 2026-11-29 (§8) | The receiver does not normalize the mood `emoji` field |
| R34-I1 | Info | Fixed 2026-11-29 (§8) | Two author-written privacy assertions are vacuous |
| R34-I2 | Info | Documented here | Legacy residual: revoked devices with a `NULL` slot stay attributed by device id |
| R34-I3 | Info | Fixed 2026-11-29 (§8) | An exported `MainActivity` lets any local app trigger a forced sync |
| R34-I4 | Info | Documented here | `dart format … .` crashes on Windows because of a long path in `build/` |
| R34-I5 | Info | Fixed 2026-11-29 (§8) | `sync` now depends on `push.PushService` for the allowlist |
| R34-04 | Nit | Open (§8) | The fallback-card slot warning can fire for both slots when this phone has a placeholder label |

### R34-01: `memberSlot` can be overwritten at any time, including by an unapproved device

- **Where:** `SecurityConfig.java:44-45` (`PATCH /api/v1/pairing/devices/me` → `hasRole("DEVICE")`), `PairingService.updateOwnDevice`.
- **Problem:** The route was opened to unapproved devices in `d5c1eaa` for the device label only. It now also sets `memberSlot`, and there is no rule that the slot may only be set while it is `NULL`. A freshly enrolled device that has not yet passed SAS can therefore change its slot, and so can any device later on.
- **Impact:** No data leaves the couple. An unapproved device still cannot read or upload envelopes, and `authorMemberSlot` inside the ciphertext is self-asserted in any case. What changes is routing: `PushService` skips targets that share the sender's slot, so a device that moves into the partner's slot stops receiving that partner's gestures and is skipped by them. Attribution on that phone is also inverted.
- **Fix options (sponsor):** (a) Require `ROLE_APPROVED_DEVICE` when the body contains `memberSlot` (the label can stay on `ROLE_DEVICE`). (b) Accept `memberSlot` only while the stored value is `NULL`, and add an explicit correction path (`R34-02`). (c) Both. Rejecting a "duplicate" slot is **not** viable, because a person's own second phone legitimately shares the slot.

### R34-02: A wrong slot choice cannot be corrected and fails silently

- **Where:** `space_setup_page.dart` (chooser shown only while `identity.memberSlot == null`), `home_shell_page.dart:1395` (`needsMemberSlotFallback`, same condition).
- **Problem:** After recovery, *"Which one of you is this phone?"* is a one-time choice. It is shown with the names of the devices in each slot, which is a good mitigation. If the user still picks the partner's slot, no screen allows a correction. The visible symptoms (own thoughts shown as the partner's, no notifications in either direction) look like bugs, not like a setting.
- **Fix (needs design, `IR-02`):** Add a small *"This phone belongs to …"* row in the `Us` tab or in Settings. Alternatively, warn in the chooser when the selected slot already belongs to a non-revoked device whose label differs from the name being entered. Together with `R34-01`(b), this keeps one deliberate path for changing the slot.

### R34-03: The receiver does not normalize the mood `emoji` field (Nit)

- **Where:** `SceneStateMapper._parseMoodArtifact`.
- **Problem:** The sender clamps the emoji to one grapheme (`MoodPreset.normalizeCustomEmoji`) and the label to 12 characters. The receiver clamps the label again, but keeps `emoji` as any non-empty string. **Probe B** fed a 260-character string, and it was accepted as the partner's emoji.
- **Impact:** Only a couple device can produce such an envelope (AEAD), so the realistic cause is a buggy or future client. A long string would break the Mood Bar pill, the echo card, and the drifting-emoji accent.
- **Fix:** On receive, apply `MoodEmojiUtils.extractSingleEmoji`, fall back to the preset emoji when it fails, and drop the mood when neither applies. Add a mapper test.

### R34-I1: Two author-written privacy assertions are vacuous

- `content_pack_security_test.dart:1554` (*"S3-SEC-01 / P-07 / S-05 …"*) builds an **unpaired, uninitialized** controller, so `httpCalls == 0` holds regardless of the code under test.
- `s3_4_mood_of_the_day_test.dart:324` asserts that `ciphertextB64` does not contain `cuddly`. Base64 of AEAD output can never contain it, so the assertion cannot fail.
- **Recommendation:** Commit a regression test equivalent to Probe A (paired flow, sentinel prefs, exact outer-key set, decryption of every upload). The code is correct today; this test is what keeps it correct.

### R34-I2: Legacy residual of `IR-02`

`V7` leaves `RECOVERY_KEY` devices with `NULL`, and only the device itself can set its slot. A phone that was recovered before `V7` and later revoked therefore keeps `NULL` forever, and its old thoughts fall back to device-id attribution (shown as the partner's on the new phone). This is a narrow edge case, consistent with `ADR-0013`'s *"unresolvable legacy rows remain NULL"*. It is recorded here so that it is not re-reported as a regression.

### R34-I3: An exported `MainActivity` lets any local app trigger a forced sync

`PlatformBridgePlugin.handleIntent` accepts the `deep_sky_notification_route` extra from any intent that reaches the exported launcher activity. The route value is ignored apart from not being empty. The effect is limited to navigating to `Home` plus `syncOnResumeSilently(force: true)`, which bypasses the 10 s throttle. No data goes in or out. **Optional hardening:** require `action == ACTION_NOTIFICATION_TAP`, and keep a short minimum interval even for forced syncs.

### R34-I4: `dart format` on `.` crashes on Windows

`dart format --output=none --set-exit-if-changed .` aborts with `PathNotFoundException` inside `build/flutter_secure_storage/.transforms/…`, which exceeds the Windows path limit, and exits `1`. Formatting `lib test` is clean. CI on Linux is unaffected. Local runs on Windows can use `dart format … lib test`, or run after `flutter clean`.

### R34-I5: `sync` now depends on `push.PushService` for the allowlist

`SyncService` imports `push.PushService` only for `CLIENT_TRIGGERABLE_KEYS`. ArchUnit allows this because there is no cycle. Moving the key sets to `shared` (next to `PartnerWakeupRequestedEvent`) would keep `sync` independent of `push`.

## 5. Reproduction notes

The reviewer added `test/security/zz_review_probe_test.dart`, ran it (`flutter test`, 2 of 2 passed), and deleted it. The working tree carries no test changes.

- **Probe A:** a paired `DeepSkyController` (`memberSlot: 'A'`) with `LocalSceneViewState(quietHoursEnabled: true, start 1313, end 313, languageCode: 'en', dismissedUpdateVersionCode: 98765)` and a recording `MockClient`. It ran `initialize`, `sendThinkingOfYou(note)`, `setMoodOfTheDay(preset: cuddly)`, `setMoodOfTheDay(custom 🦊 / label)`, `setQuietHours(1212, 212)`, `setLanguageCode('it')`, and `refreshSync`. It then asserted that no request URL, header, or body (and no decrypted plaintext) contains the forbidden keys or sentinels. It also asserted the exact outer upload keys, the hints `[thinking_of_you, new_moment, new_moment]`, the absence of `/push/wakeup`, the decrypted mood bodies, and `authorMemberSlot == 'A'`.
- **Probe B:** `SceneStateMapper.derive` with odd mood bodies. Non-string `presetKey`/`emoji` were ignored without throwing. A 500-character `customLabel` was clamped to 12. A 260-character `emoji` was accepted (`R34-03`). A partner mood that claims `B` was attributed to the partner.

## 6. What is solid

- The `wakeupHint` allowlist is exact and validated before storage. `pairing_request` stays server-only, and `SNAPSHOT` never wakes anyone.
- Push targeting keeps `pairing_request` on all other devices, so enrolling your own second phone still wakes your first one.
- `V7` is additive and conservative, and it applied cleanly on Postgres 17 under Testcontainers.
- Moods are fully E2EE with a minimal body. Receive-side parsing is defensive (type checks, label clamp), and envelopes are quarantined one at a time.
- Device-local preferences stay strictly local, and the native mirror sanitizes its input (`coerceIn`, language `it`/`en` only).
- The notification channel migration removes the old high-importance channel, disables the badge, and uses `IMPORTANCE_DEFAULT`. Quiet hours use `setSilent(true)` instead of dropping the notification.

## 7. Plan updates (applied 2026-11-29)

- `S3-SEC-01` and `S4-SEC-01` checks ticked in `../plans/m3-operative-plan.md`, citing this report.
- The `S3-SRV-01` note on Testcontainers was updated: the integration run is now green.
- `R34-01`/`R34-02` were added as a sponsor decision item under `S3-SEC-01`. The two-phone physical tests and the release tasks stay open.

## 8. Follow-up: fixes and re-verification (2026-11-29)

The sponsor asked for the findings to be fixed. A separate agent wrote the fixes; this reviewer did not write them and re-verified them by reading the full diff and re-running the checks.

| ID | Fix | Re-verification |
| :-- | :-- | :-- |
| R34-01 | Option (a). `PairingService.updateOwnDevice` returns `403` when a non-blank `memberSlot` comes from a device with `approved() == false`, before any change. Label-only updates stay on `ROLE_DEVICE`. `ADR-0013` has a dated amendment. | **Verified.** `PairingServiceUnitTest.unapprovedDeviceCannotSetMemberSlotButCanStillUpdateLabel` covers the 403 with nothing changed, the label-only path, and an approved slot change. `PD-19`: the `9ed1102` client sends no `memberSlot`. `RECOVERY_KEY` devices are approved on creation, so the post-recovery chooser still works. |
| R34-02 | "This phone belongs to …" row in Settings (paired, slot known, approved, not revoked), then a chooser with names per slot, then a confirmation that says what a wrong choice does. A calm warning is shown when the chosen slot already belongs to another person's device: in the Settings chooser, the setup chooser, and the home fallback card. IT/EN copy and Semantics labels. The repository now saves a deliberate slot change locally only after the server accepts it. | **Verified** in code and in `r34_member_slot_correction_test.dart` (6 tests). New UI that was not designed beforehand: the sponsor should sign off the copy and layout and check it on the phones during `S3-QA-01`. See `R34-04`. |
| R34-03 | `_parseMoodArtifact` keeps one emoji grapheme (`MoodEmojiUtils.extractSingleEmoji`), else falls back to the preset emoji, else drops the mood. | **Verified.** New mapper tests: 260-character string, multi-emoji string, junk emoji on a preset, custom mood without a valid emoji. |
| R34-I1 | New `test/security/local_prefs_privacy_regression_test.dart`, equivalent to Probe A. The vacuous `httpCalls == 0` check was removed, and the `cuddly` assertion was replaced by decrypting the upload. | **Verified.** The test runs a paired controller, checks plaintext after decryption, checks the exact outer key set and hints, and checks there is no `/push/wakeup` call. The fixing agent reports a mutation check (a leaked `quietHoursEnabled` made the test fail). |
| R34-I3 | `PlatformBridgePlugin.handleIntent` accepts the route extra only when `action == ACTION_NOTIFICATION_TAP`, which the service already sets on its PendingIntent. Forced silent syncs keep a 3 s minimum interval (10 s otherwise). | **Verified.** New `silent_sync_min_interval_test.dart`. |
| R34-I5 | The key sets moved to `shared.WakeupKeys`. `sync` no longer imports `push`. | **Verified.** `ArchitectureTest` is green. |

**Re-run by the reviewer:** `./mvnw -B verify` BUILD SUCCESS, 51 tests, 0 failures (Testcontainers Postgres 17). `flutter analyze`: no issues. `dart format --output=none --set-exit-if-changed lib test`: 66 files, 0 changed. `flutter test`: 138 passed. The fixing agent also built `flutter build apk --debug`.

### R34-04: The fallback-card warning can fire for both slots (Nit, new)

- **Where:** `home_shell_page.dart` (fallback card), `DeepSkyController.slotConflictLabel`.
- **Problem:** The fallback card compares each slot's device labels against `identity.deviceLabel`. If this phone still has a placeholder label (for example *"Primary phone"*), every slot held by a named device produces a warning. The user then sees a warning under both choices, which gives no guidance.
- **Fix:** Pass an empty name when `identity.deviceLabel` is a placeholder (reuse `_isPlaceholderDeviceLabel`), so the warning is shown only when there is a real name to compare.

