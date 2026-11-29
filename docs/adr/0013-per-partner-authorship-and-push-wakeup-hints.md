# ADR-0013: Per-Partner Authorship (`memberSlot`) and Explicit Push Wakeup Hints

- **Status:** Accepted (`PD-11`)
- **Date:** 2026-11-28
- **Reference IDs:** `IR-02`, `CA-15`, `F-03`, `F-16`, `F-20`, `P-02`, `P-03`, `P-07`, `S-01`, `S-02`, `S-05`, `PD-19`, `S3-CTR-01`

## Context

Two architectural gaps were deferred from earlier audits to `S3-3`:

1. **Device-based authorship (`IR-02`, `s3-2-independent-review-2026-11-22.md`):** Clients currently classify thoughts as "mine" vs. "partner's" by checking `authorDeviceId != localDeviceId`. After a phone replacement via Recovery Key (`F-20`) or cross-device enrollment, the user's own earlier thoughts authored by their previous `deviceId` are attributed to the partner in `ThoughtHistorySheet`, re-light the local `floor_lamp`, and surface `"<Partner> thought of you"` on the user's new phone. In addition, `partnerDisplayLabel` picks the first non-revoked foreign device, which can pick the user's own previous phone while it is still active.
2. **Hardcoded `EVENT` push wakeup & double-push (`CA-15`, `audit-2026-11-16.md`):**
   - `SyncService.storeEnvelope` unconditionally publishes `PartnerWakeupRequestedEvent(..., "wakeup.thinking_of_you")` for every `EVENT` envelope regardless of semantic event type (blocking `S3-4` Mood and `S3-5` Countdown from distinguishing or suppressing wakeups).
   - Meanwhile, `DeepSkyController.sendThinkingOfYou` calls `POST /api/v1/sync/envelopes` **and** subsequently calls `POST /api/v1/push/wakeup`, causing every *"Thinking of you"* gesture to dispatch **two** FCM wakeup notifications to the partner.

## Decision

### Part 1: Per-Partner `memberSlot` (`A` / `B`) for Authorship and Push Targeting (`IR-02`)

1. **Database Schema (`V7__device_member_slot.sql`):**
   - Add nullable `member_slot VARCHAR(1) NULL CHECK (member_slot IN ('A', 'B'))` to `devices`.
   - Add nullable `target_member_slot VARCHAR(1) NULL CHECK (target_member_slot IN ('A', 'B'))` to `pairing_invites`.
   - Conservative backfill for existing rows:
     - `enrolled_via = 'INVITE_INIT'` -> `'A'`;
     - `enrolled_via = 'INVITE_JOIN'` -> `'B'`;
     - `enrolled_via = 'ENROLLMENT'` -> inherit the creator device's `member_slot` when resolvable through `pairing_invites`;
     - `RECOVERY_KEY` or unresolvable legacy rows remain `NULL` so the user confirms identity once on-device.

2. **Slot Assignment Rules (`PairingService`):**
   - `createInitialInvite`: assigns `'A'` to the initiating device.
   - `acceptInvite` for `INITIAL_PAIRING`: assigns `'B'` to the joining device.
   - `POST /api/v1/pairing/enrollment-invites`: accepts an optional request body `{ "targetMemberSlot": "A" | "B" }`. When omitted (`n-1` clients per `PD-19`), defaults to the creator device's `member_slot`. Stores the value on `pairing_invites.target_member_slot`, and `acceptInvite` for `DEVICE_ENROLLMENT` copies it onto the newly enrolled device. This allows either partner to enroll a replacement phone for themselves **or** for a partner who lost their phone.
   - `completeRecovery`: creates the recovered device with `member_slot = NULL`. During the post-recovery setup step (*"Which one of you is this phone?"*), the user selects their slot, which is saved via `PATCH /api/v1/pairing/devices/me` (accepting optional `memberSlot`, validated to `'A'` or `'B'` and scoped to the authenticated device inside its own couple).

3. **API & E2EE Payload Contracts (`PD-19`):**
   - Expose `memberSlot` (`"A"`, `"B"`, or `null`) in `DeviceView`/`DeviceSummary`, `CreateInviteResult`, `AcceptInviteResult`, and `LocalDeviceIdentity`.
   - Keep `DecryptedEnvelopePayload.schemaVersion = 1` with an additive optional field `authorMemberSlot` (`"A"` | `"B"` | `null`). New clients include `authorMemberSlot` whenever `identity.memberSlot != null`.
   - **Attribution & `n-1` fallback:** Clients determine `isMe` by comparing `payload.authorMemberSlot == localIdentity.memberSlot` when both are non-null. For legacy events lacking `authorMemberSlot`, clients resolve `senderDeviceId` / `authorDeviceId` against the couple's `devices` list (`deviceId -> memberSlot`) when available, falling back to `authorDeviceId == localDeviceId` only when unresolvable. `partnerDisplayLabel` prefers non-revoked devices whose `memberSlot` differs from `localIdentity.memberSlot`.

4. **Push Targeting (`PushService.dispatchPartnerWakeup`):**
   - Look up `senderMemberSlot` from `devices` when available.
   - For gesture wakeups (`wakeup.thinking_of_you`, `wakeup.generic`, `wakeup.new_moment`, `wakeup.capsule_ready`, `wakeup.daily_prompt`), exclude both `senderDeviceId` **and** any target device sharing the sender's non-null `memberSlot` (so a user's own secondary phone is not notified when they send a thought). Legacy `null`-slot devices fall back to `!deviceId.equals(senderDeviceId)`.
   - **Exception for `wakeup.pairing_request`:** Do **not** filter by `memberSlot` (exclude only `senderDeviceId`) so enrolling your own second phone still wakes your existing phone for SAS verification.

### Part 2: Explicit `wakeupHint` and Single Push per Gesture (`CA-15`)

1. **Upload Contract (`POST /api/v1/sync/envelopes`):**
   - Extend `SyncController.UploadEnvelopeRequest` with an optional `String wakeupHint` field.
   - Allowed values:
     - `null` (omitted);
     - `"none"` (explicitly suppress wakeup);
     - any key in `PushService.CLIENT_TRIGGERABLE_KEYS` (`wakeup.generic`, `wakeup.thinking_of_you`, `wakeup.new_moment`, `wakeup.capsule_ready`, `wakeup.daily_prompt`).
   - Any other value — including privileged `"wakeup.pairing_request"` — is rejected with `400 Bad Request`.

2. **Server Dispatch & `n-1` Compatibility (`PD-19`):**
   - For `channel == "EVENT"`: if `wakeupHint` is `null`, default to `"wakeup.thinking_of_you"` so `S3-2` (`n-1`) clients continue working unchanged. If `wakeupHint` is `"none"`, publish no wakeup event. Otherwise publish `PartnerWakeupRequestedEvent` with the validated `wakeupHint`.
   - For `channel == "SNAPSHOT"`: never publish a wakeup event regardless of `wakeupHint`.

3. **Client Single-Push Fix:**
   - Remove the redundant `PushApiClient.sendPartnerWakeup` call from `DeepSkyController.sendThinkingOfYou()`.
   - Pass `wakeupHint: 'wakeup.thinking_of_you'` in `sendEncryptedEvent` so each thought produces exactly **one** post-commit FCM wakeup.
   - Keep `POST /api/v1/push/wakeup` (already rate-limited and restricted to `CLIENT_TRIGGERABLE_KEYS` per `CA-09`) intact for `n-1` compatibility.

## Alternatives Considered

- **Derive authorship locally without a server column (`authorPublicKey` / local device-list only):**
  - *Pros:* Zero server schema migration.
  - *Cons:* Fails when a user replaces a phone via Recovery Key (`F-20`) without the old phone present, because the new phone has no local record of which historical `deviceId`s belonged to its owner, and the server cannot avoid buzzing the sender's other devices.
- **Assign a random UUID `memberId` per partner:**
  - *Pros:* No fixed `'A'`/`'B'` enum.
  - *Cons:* Harder to reason about in SQL backfills and UI selection; `'A'`/`'B'` is a 1-bit opaque slot carrying zero names, gender, or personal data (`S-01`).
- **Remove server-side wakeup dispatch from `SyncService` and rely solely on `/api/v1/push/wakeup`:**
  - *Pros:* Simpler `SyncService`.
  - *Cons:* Breaks atomic post-commit guarantee (`CA-07`): if the client crashes or loses network between uploading the envelope and calling `/push/wakeup`, the partner is never woken; also breaks `n-1` clients that rely on `SyncService` dispatch.

## Consequences

- **Privacy & Security (`S-01`, `S-02`, `P-07`):** `memberSlot` is an opaque `'A'`/`'B'` tag with no personal identifiers or names on the server. `authorMemberSlot` lives inside the AEAD ciphertext. `wakeupHint` is validated against `CLIENT_TRIGGERABLE_KEYS` and exposes only the generic wakeup category (never plaintext notes or sender names).
- **Backward Compatibility (`PD-19`):** Existing `S3-2` clients (`n-1`) omit `targetMemberSlot`, `memberSlot`, `authorMemberSlot`, and `wakeupHint`, and continue functioning without breakage.
- **Follow-up Tasks (`S3-3`):** Implement in `S3-SRV-01` (`V7__device_member_slot.sql`, `PairingService`, `PushService`, `SyncController`/`SyncService`) and `S3-APP-01` (client models, attribution, enrollment/recovery UI, single-push cleanup), verified by `S3-SEC-01` and `S3-QA-01`.

## Amendment (2026-11-29, R34-01)

`PATCH /api/v1/pairing/devices/me` stays on `ROLE_DEVICE` so an enrolled device can still update its **label** before SAS approval. A request that carries a non-blank `memberSlot` from a device that is not yet approved (`DevicePrincipal.approved() == false`) is now rejected with `403 Forbidden` and changes nothing. Approved devices (including `RECOVERY_KEY` devices, which are approved immediately) may still set or change their slot; this is the deliberate correction path used by the in-app "This phone belongs to ..." setting (`R34-02`). Rejecting duplicate slots remains non-viable, because a person's second phone legitimately shares the slot. `PD-19`: no `n-1` client (`9ed1102`) sends `memberSlot` at all, and the current client only sends it from the post-recovery chooser (device already approved).

The wakeup key allowlists (`CLIENT_TRIGGERABLE_KEYS`, `SUPPORTED_KEYS`) moved from `push.PushService` to `shared.WakeupKeys` so `sync` no longer depends on `push` (`R34-I5`); behavior is unchanged.
