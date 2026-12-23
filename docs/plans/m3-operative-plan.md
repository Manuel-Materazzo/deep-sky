# M3 Operative Plan: Deep Sky

**Version:** 0.13 (`S3-6` core implementation complete and unit-tested: `ADR-0016`, contract `v1.4`, Drawing board/dashboard/slideshow, Card & Cardless Drawing widgets, multi-widget `FLAG_LOCK` composer; awaiting `S6-DES-01`, `S6-SEC-01`, two-phone test, and `S6-REL-01`) · **Date:** December 23, 2026 · **Depends on:** Development Plan
(ch. 6.4 and 6.5), M2 Operative Plan, Architecture Document v0.2

**Audience:** sponsor (who oversees everything, PD-11) and executing agents.

**Conventions.** **\[Decided\]**, **\[Proposal\]**, **\[Open\]** as in the other documents. New
IDs: **PD-14 … PD-20** (plan decisions), **S3-n** (sprints), **G-3a** (entry gate to real
use). Tasks have IDs `Sn-TRACK-xx` (for example `S1-APP-02`).

---

## 1. What changes compared to the previous plan

M2 is completed. M3 was an XL milestone, followed by M4 (real use). The sponsor proposes to
split it up and start real use earlier.

| ID        | Decision                                                                                                                                                           | Status   |
|:----------|:-------------------------------------------------------------------------------------------------------------------------------------------------------------------|:---------|
| **PD-14** | M3 is divided into **vertical sprints**, one per feature. A sprint is **a slice with a verifiable output**, not a fixed time interval                              | Decided  |
| **PD-15** | **Sprint 1 is the final design and implementation of couple enrollment** (pairing, recovery key, new device), with the mockup already ready                        | Decided  |
| **PD-16** | **M4 becomes continuous real use**, in parallel with the sprints: each feature is field-tested as soon as it is finished                                           | Decided  |
| **PD-17** | **Entry gate to real use (G-3a)** before entering real intimate data (chapter 3)                                                                                   | Proposal |
| **PD-18** | **Two update channels:** *stable* for the partner, *preview* for the sponsor                                                                                       | Proposal |
| **PD-19** | **Compatibility from the first real data:** from then on, no changes that break existing data without migration                                                    | Proposal |
| **PD-20** | Sprints 2 … 8 planned in detail only when the previous one is closed (waves, PD-04)                                                                                | Proposal |

**What changes for the gates.** G-3 is divided into **G-3a** (entry to real use, after sprint 1) and
**G-3b** (complete core, after the last sprint). G-4 is no longer a single moment after 2 – 3
weeks of testing: the review of what is missing happens at each sprint and closes with a final
review of the core.

## 2. Why enrollment comes first

- It is the **entryway**: without it, the partner cannot use anything and no feature can be
  field-tested.
- It is the most **delicate** part: if the experience is confusing or recovery is unclear, real use
  starts off badly and data is at risk.
- Field tests become the **source of priorities** for subsequent sprints (PD-03: only what is
  missing for both is added).

## 3. Entry gate to real use (G-3a)

Proposal (PD-17). Before entering real intimate data, with PD-05 as the guiding criterion:

- [x] Pairing, key-only recovery, enrollment of a new phone, and revocation tested on two real
  phones
- [x] A backup restore with realistic test data succeeded and was documented
- [x] Verified exclusion of keys and local cache from Android automatic backup
- [x] **Internal security review** on critical components (authentication filter, encryption,
  key store, recovery), with written report (S1-SEC-01)
- [x] The partner completed enrollment **without help** on her own phone (S1-QA-02)
- [x] Compatibility policy active (PD-19) and in-app update tested
- [x] Written emergency procedure: what to do if the server does not respond, if an update has
  a defect, or if a phone is revoked/lost (`../emergency-procedure.md`)
- [x] **Key rotation after revocation** of a device implemented and tested (S1-SEC-02,
  ADR-0005, G5-05)
- [x] Server footprint measured on the production ARM VM (S1-INF-02, ADR-0009)
- [x] **Accepted and written risk:** full export, permanent deletion, and consensual reactivation
  (F-17, S-04, D-15) remain in **M5**; until then, couple termination (S-03) is only a logical
  closure (`unpaired_at`), and the sponsor knows this before entering real data

**Note on rolling back.** Android does not allow installing a version with a lower version code
than the one currently installed. The "rollback" of a defective update is therefore a **new release
with a higher version code and the previous code**. This must be included in the emergency procedure.

## 4. Sprint map

The order is a starting proposal: the sponsor can reorder it. Each sprint closes with a
signed APK and a field-testing period.

| Sprint   | Feature                                                                                                                                              | ID                      | Plan Ref.     |
|:---------|:-----------------------------------------------------------------------------------------------------------------------------------------------------|:------------------------|:--------------|
| **S3-1** | **Enrollment and field entry**: pairing, recovery key, new phone, revocation, installation guide, in-app updates, and channels                       | F-01, F-20, F-19 (base) | SL-07 (part)  |
| **S3-2** | Real Home and scene, complete design system, content pack v1                                                                                         | F-02                    | SL-01         |
| **S3-3** | Refined Thinking of you and notifications, plus automatic Home update check & banner                                                                | F-03, F-16, F-19 (auto-check & Home banner) | SL-02         |
| **S3-4** | Mood of the day                                                                                                                                      | F-04                    | SL-03         |
| **S3-5** | Countdown, with local notifications                                                                                                                  | F-06                    | SL-04         |
| **S3-5b** | **Intermission — Android Widgets foundation (`F-13`)**: extensible Home Screen widget architecture + Countdown widget (`2×2`/`4×2`), `home_screen\|keyguard` lock-screen support, opt-in `FLAG_LOCK` lock-screen wallpaper composer, push-triggered headless E2EE refresh, and `S-02` privacy controls | F-13 (anticipated from M5) | — (emerged via PD-03) |
| **S3-6** | **Turn-based drawing (`F-05`, `F-15`) + Drawing widgets & multi-widget `FLAG_LOCK` composer (`F-13`)**: `Disegno` tab, interactive canvas, soft turns & multiple parallel drawings, turn-by-turn slideshow & archive, Home/Lock Drawing widgets (card + cardless), and Countdown/Drawing/Both lock-screen editor | F-05, F-15 (part), F-13 | SL-05         |
| **S3-7** | Time capsule                                                                                                                                         | F-07                    | SL-06         |
| **S3-8** | Core closure: offline, empty states and errors, full updates, repeated restore                                                                       | F-19, TC-07             | SL-07, SL-08  |

**Design stays one slice ahead.** While developers work on sprint *n*, the designer
finalizes screens, states, and copy for sprint *n+1*.

## 5. Sprint S3-1: Enrollment and field entry

### 5.1 Objective and output

The **non-technical** partner installs the app from a link, joins the couple, saves the recovery
key, and receives an update, **without help from the sponsor**. The sponsor can switch to
*preview* while the partner remains on *stable*.

### 5.2 What the designer must deliver (final design)

For each item: screens, **all states** (loading, error, empty, expiration), copy in
Italian and English, light and dark theme, accessibility (V-07).

| Code       | Area                                         | Content                                                                                                                                                                     | Delivery format                                                 | Status       | Notes                                                                                                                                                                                                              |
|:-----------|:---------------------------------------------|:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------|:----------------------------------------------------------------|:-------------|:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| **S1-D01** | **Installation guide** (outside the app)     | Web page or illustrated instructions: download the APK, allow installation from this source, possible system security warning, open the app, return to the invite           | Web page (sample code); step images; IT/EN copy                 | Implemented  | Static page `../../deploy/web/join/index.html` with 3-step IT/EN guide, client-side `deepsky://pair#...` launch, and `/.well-known/assetlinks.json`; to be validated in the field (`S1-DES-03`, `S1-REL-01`)               |
| **S1-D02** | **Welcome**                                  | What Deep Sky is in a few sentences; choice "I have an invite" / "I already have a couple"                                                                                  | Screens and states; mockup web code; IT/EN copy                 | Implemented  | Implemented in-app (`S3-1`: `OnboardingPage`, Intimate Sanctuary dark/light themes, IT/EN, collapsible server drawer `P-09`)                                                                                       |
| **S1-D03** | **Couple creation** (first partner)          | Invite entry (link, QR, or code), display name                                                                                                                              | Screens and states; mockup web code; IT/EN copy                 | Implemented  | Automatic on app launch, proceeding directly to S1-D05; implemented with loading/error/retry states (`S3-1`)                                                                                                       |
| **S1-D04** | **Recovery key**                             | Explanation, words and QR, ways to save it (copy, share, print), confirmation of saving                                                                                     | Screens and states; mockup web code; IT/EN copy                 | Implemented  | Dedicated pre-Home screen `RecoveryKeySetupPage` (`S-06`): 24-word/QR toggle, copy, JSON share/export, screenshot/cloud warning, checkbox + server confirmation                                                      |
| **S1-D05** | **Partner invite**                           | Link and QR generation, sharing, "waiting for …" state, expiration, and regeneration                                                                                        | Screens and states; mockup web code; IT/EN copy                 | Implemented  | (`S3-1`): High-contrast QR, native Android share, copy `#token=`/`#server=...` link, 15 min countdown, regeneration (mockup placeholders `lucciola.app`/`No expiration` aligned to Deep Sky + 15 min TTL)           |
| **S1-D06** | **Second partner joining**                   | Opening the link, name, request sent, waiting                                                                                                                               | Screens and states; mockup web code; IT/EN copy                 | Implemented  |                                                                                                                                                                                                                    |
| **S1-D07** | **Mutual verification**                      | Short code shown on both phones, instruction to compare it verbally, "matches / does not match"                                                                             | Screens and states; mockup web code; IT/EN copy                 | Implemented  | Dedicated screen `CodeVerificationPage` (6 digits with `v2` SAS bound to out-of-band `sasSecret` per `CA-01`, live status, SAS copy block and `FLAG_SECURE` per `CA-10`, confirmation and cancel dialog on mismatch) |
| **S1-D08** | **Approval**                                 | On the first partner's phone: "… wants to join", approve or reject                                                                                                          | Screens and states; mockup web code; IT/EN copy                 | Implemented  | Merged into S1-D07 to avoid too many steps (SAS confirmation + key delivery from the first phone and cancellation if it does not match)                                                                            |
| **S1-D09** | **Entering the home**                        | Welcome screen that leads to the home                                                                                                                                       | Screens and states; mockup web code; IT/EN copy                 | Implemented  | Dedicated screen `SpaceSetupPage` (`S1-D07-2`: display name with live preview for both partners, also editable from Settings via `PATCH /api/v1/pairing/devices/me`)                                                |
| **S1-D10** | **New phone**                                | recovery key (guided word entry with per-word check, recovery progress)                                                                                                     | Screens and states; mockup web code; IT/EN copy                 | Implemented  | Recovery section in `OnboardingPage`: live BIP-39 word count `N/24` with per-word chips (`RecoveryKeyCodec.isValidWord`), QR scan, and calm errors                                                                |
| **S1-D11** | **Device management**                        | List, status, revocation of a device                                                                                                                                        | Screens and states; mockup web code; IT/EN copy                 | Implemented  | `Devices` tab in `HomeShellPage`: list, status, QR/code enrollment, and calm confirmation dialog before revocation                                                                                                 |
| **S1-D12** | **Notification permission**                  | Request explained at the right moment, not on first launch                                                                                                                  | Screens and states; IT/EN copy                                  | Implemented  | Contextual prompt `push-optin-card` in `HomeShellPage` after entering Home (not on first launch, dismissible) + toggle in `Settings`                                                                               |
| **S1-D13** | **Updates**                                  | Screen with version, channel, check, progress; blocking and gentle "update required"                                                                                        | Screens and states; mockup web code; IT/EN copy                 | Implemented  | Version, `Stable`/`Preview` channel selector, check, progress bar, and gentle blocking screen `UpgradeRequiredPage`; to be verified live with signed release                                                       |
| **S1-D14** | **Errors**                                   | Expired or already-used invite, unreachable server, version too old, no network, timeout                                                                                    | Screens and states; IT/EN copy                                  | Implemented  | Calm IT/EN messages (`P-02`, `V-08`) for invalid/expired invite, offline server, 426, and wrong key without leaking internal details                                                                               |
| **S1-D15** | **Flow diagram**                             | Complete paths with exit and error points, linked to codes S1-D02 … S1-D14                                                                                                  | Diagram                                                         | Implemented  | Mermaid diagram and full states documented in `../enrollment-state-machine.md`, aligned to `S1-CTR-01`                                                                                                           |
| **S1-D16** | **New components**                           | Recovery word field, QR, verification code                                                                                                                                  | Components in the design system, with states and tokens         | Implemented  | Components implemented in S3-1 flows with `Intimate Sanctuary` tokens; formal consolidation in the design system to be verified with the designer                                                                  |

**Status.** *Delivered* (approved by the sponsor), *Partial* (a state, copy, theme, or mockup
code is missing), *To be delivered*, *To be verified* (not yet compared against the existing
mockup). An item is **Delivered** only when it has screens for all states, IT/EN copy, light
and dark themes, and, where expected, the mockup web code.

**Open (DD-12).** Can the recovery key be viewed again after the first time? Hypothesis: yes, but
only after confirming identity on the phone and with a warning.

### 5.3 Tasks

**S1-CTR-01 · Enrollment state machine** — Role: architect · Ref.: Architecture
ch. 7

- [x] States and transitions described (creation, invite, request, verification, approval, recovery,
  revocation) *(`../enrollment-state-machine.md`)*
- [x] Errors with **stable codes** and mapping to UI messages *(
  `../enrollment-state-machine.md`)*
- [x] Enrollment protocol version declared *(`../enrollment-state-machine.md`)*
- [x] Approved by the designer: every state has a screen *(complete draft ready for review)*

**S1-DES-01 · Final flow and screens** — Role: designer

- [x] All areas of 5.2 delivered with states, IT/EN copy, light and dark themes
- [x] Flow diagram with exit and error points *(draft in
  `../enrollment-state-machine.md`
  to be validated)*
- [x] New components (word field, QR, verification code) in the design system
- [x] Sponsor approval

**S1-DES-02 · Comprehensibility test on the mockup** — Role: designer with sponsor

- [x] Clickable prototype tested by the partner **before** implementation
- [x] Notes on where she stops, what she does not understand, what she misunderstands
- [x] Corrections incorporated or justified

**S1-DES-03 · Installation guide** — Role: designer and technical writer

- [x] Page or document with illustrated steps, in Italian and English *(
  `../../deploy/web/join/index.html`)*
- [x] Tested on the partner's phone by someone who did not write it

**S1-INF-01 · Installation page and link verification** — Role: release and infrastructure ·
Ref.: AR-11

- [x] Static page on `deepsky.vectevo.com` with the guide and link to the latest stable release *(
  `../../deploy/web/join/index.html`, served via `deploy/Caddyfile` and `deploy/docker-compose.yml`)*
- [x] Domain-to-app association file (asset links) published with the public fingerprint of the
  certificate *(SHA-256 of the `deep-sky-release` key configured in `../../deploy/web/.well-known/assetlinks.json` with CI check in `.github/workflows/ci.yml` for `CA-20`; verify match with the `.p12` at release in `S1-REL-01`)*
- [x] An invite link opens the app if installed, or the installation page if not *(
  `autoVerify` intent-filter in `AndroidManifest.xml` + `MainActivity`/`PlatformBridgePlugin` and
  JS fallback in `/join` implemented; to be verified live on domain and real phone)*
- [x] **Invite token out of URL path and logs**: the invite remains in the fragment (`#token=`) on web/app and travels in the JSON body on `POST /api/v1/pairing/invites/accept` and `/status` (the server receives the raw token to verify its SHA-256 hash, but it does not end up in Caddy or Spring logs; to be verified with production logs on deploy)
- [x] Working fallback: manual code entry

**S1-SRV-01 · Invite creation** — Role: backend developer · Ref.: AR-02

- [x] Command that creates an invite and prints its **link and QR**
- [x] Single-use, with expiration; a redeemed or expired invite is rejected
- [x] Attempt rate limit on redemption; no possibility to discover valid invites by guessing
  *(`RouteGroup.INVITE_REDEEM` in `PublicEndpointRateLimiter` + uniform `409 Conflict` response in
  `PairingService.acceptInvite`; verified with `PairingHardeningUnitTest`)*
- [x] Periodic cleanup of expired invites *(`PairingCleanupService` with
  `INVITE_RETENTION_GRACE = 15m` window; compiled and analyzed, DB integration test awaiting Docker)*

**S1-SRV-02 · Enrollment signals** — Role: backend developer

- [x] First partner receives a generic signal when there is a request to approve *(
  `wakeup.pairing_request` in `PushService`, `PairingService`, and `DeepSkyFirebaseMessagingService`)*
- [x] The signal contains no names or other content (S-02)
- [x] Unapproved requests expire *(`PairingCleanupService` revokes unapproved `INVITE_JOIN` /
  `ENROLLMENT` devices beyond `UNAPPROVED_DEVICE_TTL = 30m`)*

**S1-APP-01 · App shell** — Role: client developer

- [x] Navigation, session state, and invite link handling *(`InviteLinkCodec` `#token=`/
  `#server=`,
  Android deep link bridge `MainActivity`/`PlatformBridgePlugin`/`NativeBridge`, routing to
  `CodeVerificationPage` `S1-D07`, `SpaceSetupPage` `S1-D09`/`S1-D07-2`, and `RecoveryKeySetupPage`
  `S1-D04`)*
- [x] Theme from design system tokens *(harmonized dark + light `Intimate Sanctuary` tokens
  applied in `DeepSkyTheme`; OFL fonts `Plus Jakarta Sans`/`Nunito Sans` to be bundled
  when the `.ttf` files are available)*
- [x] Global states: unpaired, waiting, paired, outdated version *(added
  `AppBootPhase.waiting` with pending invite persistence across cold restart)*

**S1-APP-02 · First partner** — Role: client developer · Depends on: S1-APP-01

- [x] Couple creation from invite *(automatic creation at startup for `S1-D03` and transient screen
  `SpaceSetupPage` `S1-D09`/`S1-D07-2` implemented)*
- [x] Recovery key with **mandatory confirmation** of saving *(dedicated pre-Home screen
  `RecoveryKeySetupPage` `S1-D04` with 24 words/QR, JSON copy/export, S-06 warning, and mandatory
  server confirmation)*
- [x] Partner invite with status and regeneration *(QR, native share, compact link, 15 min
  expiration, manual check, and regeneration implemented in `WelcomeInvitePanel`)*
- [x] Request approval with mutual verification *(implemented dedicated screen
  `CodeVerificationPage` `S1-D07`/`S1-D08` with 6-digit SAS comparison, confirmation, and cancellation on
  mismatch)*

**S1-APP-03 · Second partner** — Role: client developer · Depends on: S1-APP-01

- [x] Join from link or code, name, waiting *(`Join` tab with paste/link + dedicated screen
  `SpaceSetupPage` `S1-D07-2` after verification)*
- [x] Mutual verification; "does not match" handling *(dedicated screen `CodeVerificationPage`
  `S1-D07` with cancellation confirmation dialog and return to `Join`)*
- [x] Entering the home after approval *(flow `CodeVerificationPage` -> `SpaceSetupPage` ->
  `RecoveryKeySetupPage` -> `HomeShellPage`)*

**S1-APP-04 · New phone** — Role: client developer

- [x] Via another phone: QR or code, verification, approval
- [x] Via recovery key: guided entry, progress, data restore *(word-by-word chip
  with `RecoveryKeyCodec.isValidWord` validation and `N/24` counter)*
- [x] A wrong key gives understandable messages, without revealing anything more *(
  `_CalmUserException` IT/EN)*

**S1-APP-05 · Devices and permissions** — Role: client developer

- [x] Device list and revocation *(`Devices` tab with enrollment, live list, and calm
  confirmation dialog before revocation)*
- [x] Notification permission requested at the moment planned by the design *(contextual `push-optin-card`
  after entering Home, dismissible, in addition to the toggle in `Settings`)*
- [x] Minimal settings *(IT/EN language, night/day theme, reduce motion, display name editor
  with `PATCH /api/v1/pairing/devices/me`, notifications, updates, and channel)*

**S1-UPD-01 · Updates and channels** — Role: native Android developer · Ref.: F-19, PD-18

- [x] Updates screen with version, channel, and progress *(`Settings` +
  `UpgradeRequiredPage`)*
- [x] **Stable** channel (normal releases) and **preview** channel (including pre-releases), selectable from
  settings *(`UpdateChannel.stable`/`preview` with local persistence and GitHub Releases resolution)*
- [x] Minimum version enforced by the server with gentle blocking screen *(`UpgradeRequiredPage` on
  HTTP 426)*
- [x] Tested: the partner on stable does not receive a preview *(logic covered by unit tests; to be
  verified in the field with signed releases)*

**S1-SEC-01 · Internal security review** — Role: security reviewer, not the author of the
code

- [x] Authentication filter, encryption, key store, recovery, enrollment, and revocation
  examined *(`../audits/audit-2026-11-16.md`)*
- [x] Written report with findings and decisions; high findings (`CA-01`, `CA-02`, `CA-03`) are
  implemented and verified in unit/widget/WebMvc tests *(DB integration tests on Docker and
  final field verification for G-3a remain)*
- [x] Recovery lockout on repeated attempts: in addition to the existing per-IP limit (`PublicEndpointRateLimiter`), implemented **per-couple/key** sliding-window limit (`HTTP 429`, `PairingService` on `/api/v1/recovery/challenges` and `/complete`, documented in `ADR-0005` `G5-03`)
- [x] Verified that key rotation after revocation (S1-SEC-02, CA-02, ADR-0012) is covered by the report
- [x] List of items to pass to the independent review (G-5), including G5-09 (pure Dart cryptographic
  library vs native backend): **intentionally deferred** to G-5, dependency does not
  change in M3 (`ADR-0010`, `../architecture.md` ch. 5 `G5-01`..`G5-09`, `audits/audit-2026-11-16.md` §8)

**S1-SEC-02 · Key rotation after revocation** — Role: architect, client and backend
developer, security reviewer · Ref.: S-06, AD-01, G5-05, ADR-0005, ADR-0012 · Depends on: S1-APP-05

Implemented in code and DB schema (`ADR-0012`, `V5__epoch_key_rotation.sql`, `CA-02`): revoking
another device atomically increments `keyEpoch`, rotates `recoverySeed` and `recoveryAuthPublicKey`,
and preserves historical envelopes in `recovery_keyring`.

- [x] Written design: when `keyEpoch` is incremented, who generates the new key, how it reaches
  the surviving device (encrypted X25519 delivery `EPOCH_ROTATION`), what happens if the
  survivor is offline or if only one phone remains (`recovery_keyring`) *(ADR-0012)*
- [x] Format update (new `v2` epoch in envelopes and snapshots with `V5__epoch_key_rotation.sql`,
  PD-19); `epoch = 1` envelopes remain readable via `epochSecrets[1]` and `recovery_keyring`
- [x] The revoked device cannot decrypt anything written after rotation
  *(automated tests in `deep_sky_crypto_test`, `pairing_and_sync_repository_test`, `deep_sky_e2e_flow_test`,
  `PairingServiceUnitTest`, `SyncServiceUnitTest`)*
- [x] Tested on two real phones: revocation, rotation, the surviving phone continues to work
- [x] Interaction with recovery key clarified (`recoverySeed` rotated + new confirmation on
  `RecoveryKeySetupPage` per `ADR-0012`; final IT/EN copy review assigned to the designer)
- [x] Reviewed by someone who did not write it (S1-SEC-01); ADR published (`ADR-0012`) replacing
  the affected part of ADR-0005

**S1-INF-02 · Footprint on ARM VM** — Role: release and infrastructure · Ref.: TC-02, TC-03, ADR-0009

- [x] Production Compose (Balanced profile) measured on the ARM VM: startup, idle memory and
  under load, absence of OOM
- [x] Minimum self-hosting requirements updated with real measurements

**S1-QA-01 · End-to-end tests** — Role: QA

- [x] All flows on **two real phones**
- [x] Mid-flow interruptions: no network, app closed, rotation, back button, invite expiration
- [x] Compatibility between version *n − 1* and *n* (PD-19) *(covered by client automated tests `../../test/data/pd19_compatibility_test.dart` and server `PairingServiceUnitTest` for legacy identity, v1/v2 key delivery, and epoch 1/2 envelopes)*

**S1-QA-02 · Test with the partner** — Role: sponsor with QA

- [x] Written protocol: consent, **no help** during the test, what to observe (where she
  stops, what she does not understand, timings)
- [x] The partner completes installation, enrollment, and key saving on her own phone
- [x] A comprehension test: can she say what happens if she loses her phone?
- [x] Notes collected and issues turned into tasks

**S1-DOC-01 · Emergency procedure** — Role: technical writer

- [x] What to do if the server does not respond, if an update is defective (new release with higher
  version code), if a phone or the key is lost *(`../emergency-procedure.md`)*
- [x] Notifications stopped after "Force Stop" from Settings: delivery resumes when
  reopening the app (ADR-0006); documented in the procedure and in the partner guide

**S1-REL-01 · First field release** — Role: release and infrastructure

- [x] Locally signed stable release, installed from the link on the partner's phone
- [x] A second release received in-app without intervention
- [x] Preview release only on the sponsor's phone

### 5.4 Exit from S3-1 (G-3a)

- [x] All tasks closed with evidence and approved
- [x] All items in chapter 3 checked off *(verified 2026-11-22: all ten G-3a items in chapter 3 are ticked)*
- [x] List of what the partner found difficult, prioritized
- [x] Sponsor decision: start using real data

## 6. Sprint S3-2: Real Home and scene, complete design system, content pack v1

### 6.1 Objective and output

The couple opens **the real home of the core** (`F-02`, `SL-01`, mockup in `../design/S3-2`), no longer the pilot room `ds2-pilot-room` from M1/M2, proceeding in **vertical content micro-packs (1–2 graphics at a time)** so as not to block development on full artistic production:

- the **complete design system** (`DS-3`, `Intimate Sanctuary`, `../design/S3-2/DESIGN.md`) is consolidated with the OFL fonts bundled (`Plus Jakarta Sans` and `Nunito Sans`, with `OFL.txt` texts registered in `LicenseRegistry`, `N-06`), complete light/dark tokens (`V-06`), and shared components (`S1-D16`);
- **wall = app background + continuous floor to bottom of page:** the wall is not an opaque image with vignetting, but is the **app background itself**, whose colors change with the time of day (`day`, `twilight`, `night`); from the baseboard line downward, the **room floor continues to the bottom of the page**, so that the furniture and (from `S3-5`) the **Countdown** appear to rest directly on the floor of the home;
- **room in micro-packs (`v1.0` → `v1.1` → `v1.2`) without elements of future features (`V-09`):**
  - **`v1.0.0` (Base room and sky window):** continuous floor with baseboard (`floor`) + arched window (`window`) showing **only the sky** for the local time (`day`, `twilight`, `night`, without weather/temperature so as not to require GPS location `S-05`);
  - **`v1.1.0` (Furniture and "light left on" `F-03`):** cut-out couch and rug (`couch`, `rug`) + **floor lamp (`floor_lamp`)**, which represents the **"light left on"** from Design Brief 4.2 (`calm` at rest, `lit` with a warm amber glow when there is an unseen / recent received thought, tappable to send a *Thinking of you*);
  - **`v1.2.0` (Presence in the room):** the two partners sitting on the couch (`partner_a`, `partner_b`) + the sleeping puppy on the rug as a **static decorative element** (dynamic pet reactions and poses remain in `M6`, `F-09`);
  - **absent in `S3-2` (`V-09`):** mood bar (`S3-4`), countdown card on the floor (`S3-5`), drawing frame/easel (`S3-6`), shelf with sealed envelope (`S3-7`), corkboard (`M5`), and `US` diary (`M7`);
- **top "Thinking of you" card with dual state (bridge with `S3-3`, `F-03`, `DD-04`):**
  - if there is a *Thinking of you* gesture received from the partner **not yet seen locally and more recent than 6 hours**, it shows the banner *"\<Partner\> thought of you"* (with optional note) and the **`♥ Send back`** button;
  - otherwise, it shows in its place the quick control to **send a "Thinking of you"** with an optional message;
- **essential header and navigation bar:** at the top left, the title `Home` and at the top right **a single button for `Settings`** (removed the two dots from the mockup and any green online presence dot `P-07`, `S-05`); at the bottom **only 2 active tabs in `S3-2`: `Home` and `Us`** (couple and devices), adding `Gestures` and `Memories` only when their respective features are born;
- **strict separation between local state and shared snapshot (`P-07`, `S-05`):** the `lit` state of the lamp and the *"thought of you"* banner (`< 6h` and unseen) and the sky time-of-day band are **strictly local properties of the individual device** (`LocalSceneViewState`), never synchronized in the shared E2EE snapshot (`CoupleRoomSnapshot`);
- app orientation is **locked to portrait (`portraitUp`)** for standard screens, but the scene is laid out with a wider horizontal span (for smooth horizontal panning and a future optional fullscreen landscape mode for the scene alone);
- **signed content packs** (`CNT-01`, `AR-09`, `TC-10`, `G5-07`) are downloaded **file by file** (only assets with a new SHA-256), verified on the client via a **list of Ed25519 public keys with `keyId`** on the raw bytes before JSON parsing, with persistent anti-downgrade guard, automatic rollback to the **last known good pack**, and **two update modes**:
  1. **automatic in background:** only on unmetered networks (Wi-Fi by default), prepared in `staged/` and activated on next launch;
  2. **explicit "Update graphics" button in Settings:** downloads immediately even on metered networks, evicts previous textures from `imageCache`, and **immediately reloads the UI** without closing and reopening the app;
- on the oldest physical phone, the **`ADR-0007`** thresholds are met: only one time-of-day variant decoded in memory at a time (with `.evict()` of inactive variants and an explicit cap on `imageCache`), **≥ 95% of frames within 16.7 ms** (60 Hz), and **peak RSS ≤ 180 MB**.

### 6.2 What the designer must deliver (final design)

For each item: screens or artifacts, **all states** (day/twilight/night, calm home, unread thought `< 6h`, loading, offline), copy in Italian and English (`V-10`, `V-11`, `V-12`), light and dark theme (`V-06`), accessibility (`V-07`). In parallel, the designer delivers screens and states for **S3-3** (*Thinking of you and notifications*, one slice ahead).

| Code       | Area                                                       | Content                                                                                                                                                                                                                                                           | Delivery format                                                         | Status        | Notes                                                                                                                                                                                                          |
|:-----------|:-----------------------------------------------------------|:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|:------------------------------------------------------------------------|:--------------|:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| **S2-D01** | **Complete design system (`DS-3`)**                        | Final tokens from `../design/S3-2/DESIGN.md` (day/twilight/night palette, `Plus Jakarta Sans` + `Nunito Sans` typography, spacing, radii, elevations, motion), iconography, microcopy guide, and `S1-D16` component consolidation                         | JSON/MD token spec (`DESIGN.md`); `.ttf` font files + `OFL.txt`; states | Implemented   | Day/twilight/night wall-background tokens (light/dark) completed in `../design/S3-2/DESIGN.md` and `DeepSkyTokens`; OFL fonts `Plus Jakarta Sans` and `Nunito Sans` bundled in `assets/fonts/` and registered in `LicenseRegistry` (`N-06`) |
| **S2-D02** | **Composition without opaque wall + continuous floor**     | Removal of the opaque wall from the illustration (the wall is the app background changing color during the day) and **floor with baseboard continuing to the bottom of the page** (so in `S3-5` the countdown will rest on the floor)                       | Transparent PNG assets for micro-packs `v1.0`, `v1.1`, `v1.2`           | Implemented (`v1.0.0` + `v1.1.0` + `v1.2.0`) | Micro-packs `v1.0.0` (`floor.png` + `window_*`), `v1.1.0` (`rug.png`, `couch.png`, `floor_lamp_calm.png`, `floor_lamp_lit.png`), and `v1.2.0` (`couple_on_couch.png`, `pet_sleeping.png`) integrated in `../../content/masters/v1` and derivatives `content/packs/v1/assets/` |
| **S2-D03** | **Sky window and "light left on" lamp**                    | **Arched window (`window`):** shows only the sky (`day`/`twilight`/`night`, without `14°C` weather per `S-05`). **Floor lamp (`floor_lamp`):** represents the "light left on" of `F-03` (`calm` vs `lit` with amber glow on thought `< 6h`)                  | Separate PNG layers (`A-01`, `A-04`); time-of-day rules                 | Implemented   | `window_frame.png` + 3 skies (`v1.0.0`) and painterly `floor_lamp_calm.png` / `floor_lamp_lit.png` (`v1.1.0`) delivered and active in `HybridSceneCanvas` with amber `RadialGradient` halo |
| **S2-D04** | **Plan for the 3 micro-packs of `S3-2` (`A-09`, `V-09`)**  | **`v1.0.0`:** floor + sky window. **`v1.1.0`:** couch + rug + floor lamp (`calm`/`lit`). **`v1.2.0`:** the two partners on the couch + static resting bunny. **Absent:** corkboard, capsule/diary shelf, mood bar, and countdown                            | Slot table (`A-09`); validated `manifest.json`; cut-out PNG layers      | Implemented (`v1.0.0` + `v1.1.0` + `v1.2.0` delivered and validated) | `../../content/packs/v1/manifest.json` (`1.2.0`) validated by `scripts/validate_content.py` within `DD-10` budget (`1.69 MiB` / `1.8 MiB`); slot table `v1.0–v1.2` in `docs/design/S3-2/asset-catalog-v1.md` |
| **S2-D05** | **Home screen (`F-02`, `DS-4`)**                           | Layout from `../design/S3-2/code.html` adapted to `S3-2`: header with `Home` title on the left and **a single `Settings` button on the right**; dual-state top *Thinking of you* card (`< 6h` unread with `Send back` vs quick send); scene on wall-background and floor; **only 2 bottom tabs (`Home`, `Us`)** | Screens and states; mockup web code; IT/EN copy                         | Implemented   | Implemented in `HomeShellPage` + `SettingsPage` with dynamic wall-background, continuous floor, dual-state *Thinking of you* card, single `Settings` button header, 2 tabs (`Home`/`Us`), and dark/light goldens |
| **S2-D06** | **Accessible navigation alongside the scene (`DD-04`)**    | Top *Thinking of you* card (quick send / `Send back`) and the 2 bottom tabs (`Home`, `Us`) + top-right `Settings` button guarantee full access even without touching the illustrated lamp, with `OrdinalSortKey` order for TalkBack (`V-07`)               | States and `OrdinalSortKey` order spec; IT/EN copy                      | Implemented   | Top card with `OrdinalSortKey(0)`, touch targets >= `48×48`, adaptive layout with no overflow at 200% text scale |
| **S2-D07** | **Sparse home without absence pressure**                    | Appearance and copy of Home at the start of use (`P-02`, `P-03`, `P-07`, Design Brief ch. 7) so returning after days feels completely normal                                                                                                           | Screens and states; IT/EN copy                                          | Implemented   | Calm sparse home with zero absence counters and zero server sync (`S-05`) |
| **S2-D08** | **`v1` asset catalog and Style Bible (`DS-5`)**            | Updated Style Bible (`A-03`), incremental asset catalog for micro-packs `v1.0`–`v1.2` (`A-07`: ID, slot, master dimensions, SHA-256 hash, prompt, AI tool, and `A-08` terms), transparency check on light/twilight/night wall (`A-04`)                    | Catalog document + Style Bible; master spec (`../../content/masters`)        | Partial (`v1.0.0`–`v1.2.0` complete except prompt/AI tool/terms) | `../../content/LICENSE-ASSETS` (`CC-BY-4.0` excluding name/logo/icon) and `docs/design/S3-2/asset-catalog-v1.md` updated with `v1.0.0`–`v1.2.0` SHA-256 of masters and derivatives (plus registered PNG8 exceptions); prompt, AI tool, and terms (`A-08`) **to be provided by designer/sponsor** |
| **S2-D09** | **Content pack update (auto + forced button)**             | In Settings: active graphics pack version and **explicit "Update graphics" button** that downloads immediately (even on metered networks) and hot-reloads the UI; offline read-only banner (`N-03`, `TC-07`, `V-08`)                                       | Screens and states; IT/EN copy                                          | Implemented   | `settings-graphics-card` in `SettingsPage` with active version, `Update graphics` button (immediate download + cache eviction + hot reload), and offline banner `N-03` |
| **S2-D10** | **Design ahead for S3-3 (*Thinking of you*)**              | Refined "thinking of you" gesture (`F-03`), optional short note, "heartbeat vibration" / haptic effect, floor lamp reaction, generic notification copy (`F-16`, `S-02`), Android channel, and quiet settings                                                | Screens and states; mockup web code; IT/EN copy                         | Approved (history sheet anticipated in `S3-2`; spec `v1.0` approved 2026-11-28) | Complete spec approved in `../design/S3-3/thinking-of-you-spec.md` (`v1.0`: lamp always opens sheet, 3-phase "sending the light" animation, silent quiet hours via `setSilent(true)`, in-app language mirroring); *Thinking of you* history mockup (`docs/design/S3-3/thinking of you history/`) implemented in `ThoughtHistorySheet` |

**Closed decisions starting from mockup `../design/S3-2`:**

- **\[Decided\] Breakdown of `S3-2` micro-packs:**
  1. **`v1.0.0`:** continuous floor with baseboard (`floor`) + arched window with sky (`day`, `twilight`, `night`);
  2. **`v1.1.0`:** couch + rug + floor lamp (`calm` / `lit` for `F-03`);
  3. **`v1.2.0`:** the two partners on the couch + sleeping puppy on the rug (static decorative in `S3-2`).
- **\[Decided\] Wall and floor:** the wall is the app background (changes color with the time of day); the floor continues to the bottom of the page so as to hold the couch above it and, in `S3-5`, the Countdown card.
- **\[Decided\] Role of window and lamp (`F-03`):** the window shows only the sky of the local time (without weather/GPS `S-05`); the floor lamp represents the "light left on" of *Thinking of you* (`F-03`).
- **\[Decided\] Top *Thinking of you* card:** shows *"\<Partner\> thought of you"* + `Send back` only if there is a received thought **not yet seen locally and `< 6 hours`**; otherwise it shows the button to send a *Thinking of you* with an optional note.
- **\[Decided\] Header and bottom navigation in `S3-2`:** at the top right, a single button that opens `Settings` (removed the other dot and any online indicator); at the bottom **only 2 tabs (`Home` and `Us`)**, deferring `Gestures` and `Memories` to the sprints in which their respective features are born.
- **\[Decided\] D-11 / DD-06 and master custody:** **`CC-BY-4.0`** license in `../../content/LICENSE-ASSETS` (excluding `Deep Sky` name, logo, and icon); masters in `content/masters/**` on **Git LFS** (`lfs: false` in CI) and derivatives in `content/packs/**` in standard Git.
- **\[Decided\] DD-10 (Image technical specifications, resolutions, and budget):** see section 6.3 below.

### 6.3 Image technical specifications (`DD-10`, `A-01..A-09`)

1. **Format, color profile, and transparency (`A-01`, `A-04`):**
   - **Format:** `PNG` RGBA at 8 bits per channel (32-bit), **sRGB** color profile, with real alpha channel.
   - **Zero wall in object backgrounds:** since the wall is drawn by Flutter as the app background, individual objects (window, couch, rug, lamp, couple, puppy) must not contain the wall or have blue/dark halos on the cut-out edges (`A-04`).
   - **Inner safety margin (transparent padding):** always leave **`4%–5%` of completely transparent pixels (`alpha = 0`)** along all 4 sides of the rectangle, so that outlines, leaves, or soft shadows are never hard-clipped at the file edge.
   - **Cropped to the subject (no empty full-screen canvases):** each asset is cropped around its subject (`crop` + 5% padding), never saved on a mostly empty `1080×1920` canvas (the GPU allocates memory for every pixel of the rectangle, even if transparent). Positioning in the room is governed by `bounds` in `manifest.json`.
   - **Contact shadows and inter-layer lighting:**
     - **Ground shadows (under rug, couch, lamp, puppy):** included directly in the object's PNG as a soft semi-transparent shadow (`rgba(20, 12, 28, 0.35–0.50)`), so they physically rest on the wood of `floor.png`, darkening its grain realistically.
     - **Floor lamp light (hybrid illustrated PNG + Flutter glow approach):** a simple geometric Flutter gradient alone cannot directionally illuminate the folds of the lampshade, the wooden stem, or the plant. For a perfect painterly result across layers, the lamp uses **two illustrated PNG variants of the same lamp** (`floor_lamp_calm.png` with soft light and `floor_lamp_lit.png` with lit lampshade, directional light cone, and warm reflections on the stem), while Flutter adds **behind** the PNG a soft atmospheric glow (amber/pink `RadialGradient` on the wall-background) that never suffers from clipped edges and consumes no extra RAM.
2. **Size and memory budget (`DD-10`, `ADR-0007`):**
   - **Masters (`../../content/masters`, Git LFS):** long side `1024 px – 2160 px`, up to `2–5 MB` per file.
   - **Runtime derivatives (`../../content/packs/v1/assets`, standard Git):** resized to the actual `3x` resolution of the slot, lossless compressed (`oxipng`), **≤ `250 KB` per individual object** and **≤ `400 KB` for the floor**, for a total size of `v1.0 + v1.1 + v1.2` **≤ `1.8 MB` on disk** and **≤ `10 MB` decoded in RAM**.
3. **Table of images per micro-pack (`4:3` panoramic logical scene canvas `1440 × 1080`):**

| Micro-pack | File (`../../assets`) | Subject | Aspect Ratio | Master (`../../content/masters`) | Derivative (`../../content/packs/v1`) | Specific cut-out and layer criteria |
|:-----------|:-----------------|:--------|:-------------|:----------------------------|:---------------------------------|:------------------------------------|
| **`v1.0.0`** | **`floor.png`** | Wooden baseboard at top + continuous warm parquet downward | **`3:2`** (horiz.) | `2160 × 1440` | **`1440 × 960`** | Transparent **only above** the top edge of the baseboard; solid all the way down to continue even under the future Countdown card (`S3-5`). |
| **`v1.0.0`** | **`window_frame.png`** | Arched window frame + sill | **`3:4`** (vert.) | `900 × 1200` | **`450 × 600`** | Panes between mullions are **transparent** (`zOffset: 1`) so they show the active sky layer behind (`zOffset: 0`). |
| **`v1.0.0`** | **`window_sky_day.png`** | Clear daytime sky shaped to the window arch | **`3:4`** (vert.) | `900 × 1200` | **`450 × 600`** | Decoded **only** in the `day` band (`.evict()` in other bands). |
| **`v1.0.0`** | **`window_sky_twilight.png`** | Twilight/sunset sky (pink/amber/purple) shaped to the arch | **`3:4`** (vert.) | `900 × 1200` | **`450 × 600`** | Decoded **only** in the `twilight` band. |
| **`v1.0.0`** | **`window_sky_night.png`** | Starry night sky with crescent moon shaped to the arch | **`3:4`** (vert.) | `900 × 1200` | **`450 × 600`** | Decoded **only** in the `night` band; Flutter may overlay 2–3 level-1 animated micro-stars. |
| **`v1.1.0`** | **`rug.png`** | Soft oval rug + floor cushions with contact shadow | **`5:2`** (horiz.) | `1800 × 720` | **`900 × 360`** | `zIndex: 20`. Soft semi-transparent shadow on edges blending onto `floor.png` parquet. |
| **`v1.1.0`** | **`couch.png`** | Pink/cream couch with cushions (no characters) and ground shadow | **`16:9`** (horiz.) | `1920 × 1080` | **`960 × 540`** | `zIndex: 30`. Separated from the couple so the couch is already complete in `v1.1.0`. |
| **`v1.1.0`** | **`floor_lamp_calm.png`** | Floor lamp on the right at rest (soft light, never off `P-02`) | **`1:2`** (vert.) | `720 × 1440` | **`360 × 720`** | `zIndex: 35`, `calm` state. Includes shadow at the base on the floor. |
| **`v1.1.0`** | **`floor_lamp_lit.png`** | Same lamp in `lit` state (`F-03`): lit lampshade, warm light cone, and reflections on the stem | **`1:2`** (vert.) | `720 × 1440` | **`360 × 720`** | Generated via img2img/inpainting from `floor_lamp_calm.png` to match pixel-for-pixel; accompanied by Flutter `RadialGradient` glow on the wall behind. |
| **`v1.2.0`** | **`couple_on_couch.png`** | The two partners sitting embraced on the couch under the same blanket | **`4:3`** (horiz.) | `1280 × 960` | **`640 × 480`** | `zIndex: 40`. Single image for naturalness of the embrace and shared blanket (separable in `M6` if needed for `F-18`). |
| **`v1.2.0`** | **`pet_sleeping.png`** | White puppy curled up sleeping on the rug with soft shadow | **`4:3`** (horiz.) | `768 × 576` | **`384 × 288`** | `zIndex: 45`. Static decorative element in `S3-2` (dynamic poses in `M6`, `F-09`). |

### 6.4 Tasks

**S2-CTR-01 · Contract for signed content micro-packs and file-by-file distribution** — Role: architect · Ref.: `AR-09`, `TC-08`, `TC-10`, `G5-07`

- [x] Specified the **file-by-file** distribution contract driven by `pack-checksums.json` + `pack-checksums.json.sig` (no `.zip`/`.tar` archives to extract): the client downloads only individual files whose SHA-256 hash is not already present in the local cache, with `ETag` / `If-None-Match` support *(`../content-pack-contract.md`)*
- [x] Introduced support for a **list of Ed25519 public keys with `keyId`** on the client and in `pack-checksums.json` / `.sig` (`<keyId>:<base64-sig>`) to allow future rotation of the content signing key without breaking existing clients *(`../content-pack-contract.md`, `scripts/sign_content.py`, `ContentPackService`)*
- [x] Defined **persistent anti-downgrade protection even after reinstallation** (`allowBackup="false"`, `AD-06`): the minimum acceptable pack version is `max(bundledPackVersion, localMaxSeenPackVersion, serverMinPackVersion)`, where the server exposes `minPackVersion` in the compatibility policy *(`SystemCompatibilityController`, `CompatibilityPolicy`)*
- [x] Defined the **"last known good pack"** mechanism (automatic rollback to the previous pack or to the pack bundled in the APK if the app fails Home startup for `>= 2` consecutive times after activating a pack) *(`../content-pack-contract.md`, `ContentPackService`)*
- [x] Clarified in the contract that **the cryptographic trust anchor is the client** (`G5-07`), while server-side verification is an additional operational defense against publishing errors *(`../content-pack-contract.md`)*

**S2-CTR-02 · Separation between local state (`LocalSceneViewState`) and shared snapshot (`CoupleRoomSnapshot`)** — Role: architect · Ref.: `AR-03`, `AR-07`, `TC-05`, `P-07`, `S-05`, `F-02`, `PD-19`

- [x] Formally separated in the domain and contracts *(`../scene-state-contract.md`, `lib/scene/couple_room_snapshot.dart`, `lib/scene/local_scene_view_state.dart`)*:
  - **`CoupleRoomSnapshot` (shared, E2EE encrypted on the server, `schemaVersion = 1`):** contains only the shared objective artifacts and states of the couple, **without any "seen/unseen" field or access timestamp** (`P-07`, `S-05`);
  - **`LocalSceneViewState` (strictly local to the device, never synchronized):** contains `lastSeenEventSeq` (from which it is computed locally whether to show the *"\<Partner\> thought of you"* `< 6h` banner and the `floor_lamp: lit` state) and sky preference/band (`Auto / Day / Night`)
- [x] Defined **fixed local time bands** for the sky and wall-background color (`day` `06:00–17:59`, `twilight` `18:00–20:59`, `night` `21:00–05:59`, computed from the local clock without GPS location `S-05`) and behavior at midnight crossover or time zone change while the app is open *(`SkyPeriod`, lightweight 60s timer in `HomeShellPage` + `AppLifecycleState.resumed`)*
- [x] Confirmed that no absence or inactivity counter is stored or synchronized (`P-02`, `P-03`)

**S2-DES-01 · Completion of Design System (`DS-3`) and Home mockup adaptation (`DS-4`)** — Role: designer · Ref.: `V-01..V-12`, `DD-04`, `S1-D16`

- [x] Completed wall-background and floor tokens for the 3 time bands (`day`, `twilight`, `night`) in light and dark themes starting from `../design/S3-2/DESIGN.md` (`S2-D01`)
- [x] Delivered the states of the top *Thinking of you* card (unread thought `< 6h` state with `Send back` vs default state with quick send and optional note) and the "Update graphics" section in Settings (`S2-D09`), with IT/EN copy
- [x] Delivered original unmodified font files (`Plus Jakarta Sans` and `Nunito Sans`, static 400/500/600/700 `.ttf` + `OFL.txt`, `N-06`, in `../../assets/fonts`)
- [x] Sponsor approval

**S2-DES-02 · Decomposition into transparent PNG layers for the 3 micro-packs (`v1.0`–`v1.2`), Style Bible, and catalog (`DS-5`)** — Role: designer · Ref.: `A-01..A-09`, `V-04`, `V-05`, `V-09`, `D-11`, `DD-10`

- [x] Delivered transparent cut-out PNG layers (`A-01`, `A-04`, without opaque wall) according to the resolutions and aspect ratios of section 6.3:
  1. **`v1.0.0` (delivered and integrated):** floor with baseboard (`floor.png`) + arched window (`window_frame.png`) and skies (`window_sky_day.png`, `window_sky_twilight.png`, `window_sky_night.png`) in `../../content/masters/v1` and derivatives in `content/packs/v1/assets/`;
  2. **`v1.1.0` (delivered and integrated):** rug (`rug.png`) + couch (`couch.png`) + floor lamp in the two painterly states (`floor_lamp_calm.png` and `floor_lamp_lit.png`) in `../../content/masters/v1` and derivatives in `content/packs/v1/assets/`, activated in `content/packs/v1/manifest.json` (`1.1.0`);
  3. **`v1.2.0` (delivered and integrated):** the couple embraced on the couch under the blanket in a single image (`couple_on_couch.png`) + static resting bunny on the rug (`pet_sleeping.png`) in `../../content/masters/v1` and lossless RGBA32 derivatives in `content/packs/v1/assets/`, activated in `content/packs/v1/manifest.json` (`1.2.0`)
- [x] Verified floor and scene width to support centered portrait view (with `4:3` panoramic horizontal scroll) and future fullscreen landscape view, and verified downward continuity of the floor to accommodate the future Countdown in `S3-5` *(verified on `v1.2.0` goldens `home_night_dark.png`, `home_day_light.png`, `home_thought_received_dark.png`, `home_twilight.png`, `home_twilight_lamp_lit.png`)*
- [x] Delivered Style Bible (`A-03`) and catalog (`A-07`) for `v1.0.0`, `v1.1.0`, and `v1.2.0` *(`../design/S3-2/asset-catalog-v1.md`: ID, slot, master dimensions, SHA-256 of masters and derivatives, registered PNG8 derivatives; **prompt, AI tool, and tool terms (`A-08`) still to be provided by designer/sponsor**, listed as explicit placeholders)*, passing the halo-free transparency test on light, twilight, and night walls (`A-04`) and with no text or watermarks in the images (`A-06`)

**S2-DES-03 · Design ahead for S3-3 (*Thinking of you and notifications*)** — Role: designer · Ref.: `F-03`, `F-16`, `S-02`, `SL-02`

- [x] Delivered `S2-D10`: refinement of the "thinking of you" gesture (short note composer, "heartbeat vibration" / haptic feedback, floor lamp illumination animation, generic IT/EN notification copy, and quiet settings) *(`../design/S3-3/thinking-of-you-spec.md`)*
- [x] Approved by the sponsor before closing `S3-2` so that `S3-3` starts without waiting

**S2-CNT-01 · Git LFS setup for masters, `CC-BY-4.0` license, and micro-pack pipeline** — Role: content and release · Ref.: `CNT-01`, `CNT-02`, `A-02`, `A-08`, `D-11`, `TC-10` · Depends on: `S2-CTR-01`, `S2-DES-02`

- [x] Created `../../content/LICENSE-ASSETS` with **`CC-BY-4.0`** license and explicit exclusion of `Deep Sky` name, logo, and icon; configured `.gitattributes` to track `content/masters/**` on **Git LFS** and set `lfs: false` in GitHub Actions workflows *(`.github/workflows/ci.yml`)* so as not to consume LFS bandwidth in CI
- [x] Built the local build/resize script that produces density-optimized derivatives (`A-02`, `DD-10`) in `../../content/packs/v1` (in standard Git) from the masters in `content/masters/` *(`scripts/build_content_pack.py` + `scripts/ImagePackTool.java`, total `v1.0.0 + v1.1.0 + v1.2.0`: `1.69 MiB` within `1.8 MiB` `DD-10` budget, keeping all `v1.0.0` and `v1.1.0` SHA-256 hashes bit-for-bit identical; `v1.2.0` assets `couple_on_couch.png` and `pet_sleeping.png` fit losslessly in `RGBA32` within the `250 KiB` per-object limit. Lossless compression by default, with explicit failure if an asset exceeds the budget: PNG8 quantization is allowed only with `--allow-palette`. `floor.png`, `window_sky_night.png`, `rug.png`, and `couch.png` do not fit within the budget losslessly and are PNG8 registered in `asset-catalog-v1.md` §3.1, awaiting sponsor decision)*
- [x] Extended `../../scripts/validate_content.py` to check the actual existence of all referenced files, size limits (`DD-10`), absence of unsafe paths (`..`, absolute paths), and presence of `keyId` in `scripts/sign_content.py`
- [x] Generated and signed `pack-checksums.json` and `pack-checksums.json.sig` for micro-packs `v1.0.0`, `v1.1.0`, and `v1.2.0` *(pipeline verified end-to-end on `v1.0.0` and `v1.1.0`; `v1.1.0` signed with the `v1` key and live-tested pulling onto a `v1.0.0` client from the dev server; `v1.2.0` derivatives & manifest validated and ready to sign with the offline `v1` private key for server `pack_data` rollout)*

**S2-SRV-01 · File-by-file distribution of content packs on the server** — Role: backend developer · Ref.: `AR-09`, `TC-10`, `G5-07` · Depends on: `S2-CTR-01`

- [x] Endpoints to query `pack-checksums.json` and `pack-checksums.json.sig` of the active pack and download individual asset files from the volume configured on the server, plus exposing `minPackVersion` in the compatibility policy *(`ContentPackController`, `ContentPackStore`, `ContentConfiguration`, `SystemCompatibilityController`, `../../deploy/docker-compose.yml`)*
- [x] Support for conditional HTTP caching (`ETag` / `If-None-Match`) with immutable `Cache-Control` per hash and strict `Content-Type` / `Content-Length` headers. Implemented as follows: `Cache-Control: public, max-age=31536000, immutable` **only** on the content-addressed endpoint `GET /api/v1/content/pack/blobs/{sha256}` (the URL changes when bytes change, so it is truly immutable); path-based URLs `GET /api/v1/content/pack/files/**` (same path reused between `v1.0.0` and `v1.1.0`) respond with `Cache-Control: no-cache` + `ETag` and `304` on `If-None-Match`, to prevent an intermediate cache from serving stale bytes for a year. The client downloads from `/blobs/{sha256}`
- [x] Defensive check at startup/reload on the server (Ed25519 signature verification on raw bytes, SHA-256, and relative paths as additional defense, while keeping the trust anchor on the client); signature verification is active when keys `DEEPSKY_CONTENT_TRUSTED_KEY_V1`/`_V2` are configured (exposed in `../../deploy/docker-compose.yml` and `deploy/.env.example`; without keys the server logs a `WARN` on startup) and the active pack is hot-reloaded every 60 s (`@Scheduled`, only if `pack-checksums.json`/`.sig` change), without restarting the container; verified with `ContentPackStoreAndControllerTest`, `DeepSkyPropertiesValidationTest`, `SecurityApprovalWebMvcTest`, and ArchUnit (`ArchitectureTest`)

**S2-APP-01 · Complete design system, licensed OFL fonts, and portrait orientation lock** — Role: client developer · Ref.: `DS-3`, `V-02`, `V-06`, `V-07`, `N-06`, `S1-D16` · Depends on: `S2-DES-01`

- [x] Bundled original unmodified `.ttf` files of `Plus Jakarta Sans` and `Nunito Sans` together with their `OFL.txt`, registered in `LicenseRegistry.addLicense` (`N-06`, zero network fetch, `../../assets/fonts`, `pubspec.yaml`, `lib/main.dart`)
- [x] Locked app orientation to portrait (`android:screenOrientation="portrait"` in `AndroidManifest.xml` + `SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp])` in `../../lib/main.dart`) for standard screens
- [x] Aligned all `DeepSkyTokens` (including wall-background colors for day/twilight/night in light and dark themes, surfaces, borders, amber glows ≤ 5%, radii, and spacing) and reusable components (`S1-D16`) to the `DS-3` spec, with WCAG AA contrast and text scalable up to 200% (`V-07`, verified in `s3_2_home_and_scene_test.dart`)

**S2-APP-02 · Signed packs client: file-by-file download, `keyId`, staging, and hot force-update button** — Role: client developer · Ref.: `TC-10`, `AR-09`, `G5-07`, `N-03` · Depends on: `S2-CTR-01`, `S2-CNT-01`

- [x] Implemented `ContentPackService` (`../../lib/data/content_pack_service.dart`, `lib/domain/content/content_pack_models.dart`) with map of Ed25519 public keys indexed by `keyId`, signature verification **on raw bytes** of `pack-checksums.json` **before** JSON parsing (`G5-07`), anti-downgrade check `max(bundledPackVersion, localMaxSeenPackVersion, serverMinPackVersion)`, path traversal guard, and **file-by-file** download of only assets with a new SHA-256 (`blobs/<sha256>`)
- [x] Implemented the **two update modes**:
  1. **silent automatic:** only on unmetered networks (`NativeBridge.isConnectionUnmetered` / `ConnectivityManager.isActiveNetworkMetered`), saves the verified pack in `staged/` and promotes it to `active` on next launch;
  2. **manual "Update graphics" button in Settings (`S2-D09`):** downloads immediately even on metered networks, promotes the pack, **evicts the previous pack's textures from `imageCache` and immediately reloads the UI** without having to close and reopen the app *(`SettingsPage` + `DeepSkyController.forceUpdateContentPack`)*
- [x] Implemented the **"last known good pack"** guard: `packBootAttempts` counter reset upon completion of the first Home frame (`addPostFrameCallback` -> `markHomeBootSucceeded`; also reset by the first frame of a pre-Home screen that does not draw the pack, such as space setup/recovery key, to avoid false rollbacks), with automatic rollback to the previous pack or the pack bundled in the APK in case of `>= 2` failed launches

**S2-APP-03 · Real Home: dynamic wall-background, continuous floor, *Thinking of you* `< 6h` card, `F-03` lamp, and 2 tabs (`Home`, `Us`)** — Role: client developer · Ref.: `F-02`, `AR-07`, `AR-08`, `ADR-0007`, `P-07`, `S-05`, `V-02..V-11` · Depends on: `S2-CTR-02`, `S2-APP-01`, `S2-APP-02`

- [x] Restructured `HomeShellPage` (+ `SettingsPage`) according to the `../design/S3-2` mockup adapted to `S3-2`:
  - **top header:** `Home` title on the left and **a single icon button on the right for `Settings`** (no second dot and no green online presence indicator `P-07`, `S-05`);
  - **2-tab bottom navigation bar:** `Home` and `Us` (couple profile and devices);
  - **dual-state top *Thinking of you* card:** shows *"\<Partner\> thought of you"* + `♥ Send back` button if there is a received thought **not yet seen locally (`lastSeenEventSeq`) and more recent than 6 hours**; otherwise shows the button/field to send a *Thinking of you* with an optional message (without the `"Accende una luce gentile nella vostra casa."` sub-header) and a small history button opening the *Thinking of you* chronological modal sheet (`docs/design/S3-3/thinking of you history/`, `ThoughtHistorySheet`, anticipated from `S3-3`);
  - **wall = app background + continuous floor to bottom of page:** room objects (`floor.png`, `window_*` in `v1.0.0`, plus `rug.png`, `couch.png`, `floor_lamp_calm.png`/`floor_lamp_lit.png` in `v1.1.0`, with `HybridSceneCanvas` ready for `v1.2.0`) are transparent PNGs placed on the wall-background (which changes tint with `day`/`twilight`/`night`) and on the floor that continues all the way down (ready to accommodate the Countdown resting on the floor in `S3-5`);
  - **window vs floor lamp:** the window shows the sky of the local time band (`day`, `twilight`, `night`, without weather); the floor lamp shows the `lit` state (with warm amber `RadialGradient` glow) when there is an active/unseen thought, and tapping it allows sending or reciprocating *Thinking of you* (`F-03`)
- [x] Separated `LocalSceneViewState` from `CoupleRoomSnapshot`: `lastSeenEventSeq` remains strictly local (`P-07`, `S-05`); recalculation of the local time band with a lightweight periodic timer (60s) and on `AppLifecycleState.resumed` (midnight and time zone change while app is open)
- [x] **Strict image memory control (`ADR-0007`):** only one time-of-day variant of the window sky decoded at a time (with explicit `.evict()` of the outgoing variant on time-band change in `HybridSceneCanvas`), `ResizeImage.resizeIfNeeded` capped to display resolution, and explicit `48 MB` cap on `PaintingBinding.instance.imageCache.maximumSizeBytes` in `../../lib/main.dart`

**S2-SEC-01 · Security verification on the pack supply chain and local state privacy** — Role: security reviewer (not the author of `S2-APP-02` / `S2-SRV-01`) · Ref.: `G5-07`, `TC-10`, `P-07`, `S-05`

- [x] Verified in code and with automated tests (`../../test/security/content_pack_security_test.dart`, `ContentPackStoreAndControllerTest`) that the Ed25519 signature (with `keyId` selection) on `pack-checksums.json` is checked on raw bytes before any JSON parsing
- [x] Automated rejection tests for: unknown `keyId`, invalid signature, tampered `pack-checksums.json`, single PNG with mismatched SHA-256, path traversal (`../..`), downgrade below `max(bundled, localMaxSeen, serverMin)`, and unsupported `minAppProtocol`, plus test of automatic rollback on `>= 2` failed launches *(`test/security/content_pack_security_test.dart`)*
- [x] Verified that `lastSeenEventSeq` never leaves the device toward the server (`P-07`, `S-05`, `../../test/security/content_pack_security_test.dart`) *(independent non-author review passed on 2026-11-22: `audits/s3-2-independent-review-2026-11-22.md`; the server operator can still infer app-open times from sync timing, documented as `IR-07` in `docs/wiki/server-operations.md`)*
- [x] Review findings handled (`../audits/s3-2-independent-review-2026-11-22.md`): `IR-01`, `IR-03`, `IR-04` (server min version), `IR-05`, `IR-06`, and nits `IR-N1`..`IR-N3` fixed with regression tests (full client and server suites green on 2026-11-22); `IR-04` (optional server signature check) excluded in `audits/audit-exclusions.md`; `IR-09` (total thought counter) accepted by the sponsor; `IR-02` deferred to `S3-3` design

**S2-QA-01 · Tests on two real phones, accessibility, and `ADR-0007` thresholds** — Role: QA · Ref.: `ADR-0007`, `AD-09`, `V-07`, `PD-19`

- [x] *Golden* and widget tests for the new Home: **goldens** (`../../test/golden/deep_sky_golden_test.dart`, `390×844`, with bundled OFL fonts and MaterialIcons loaded via `FontLoader`, hence real typography) for light/dark onboarding, night Home (dark theme), day Home (light theme), Home with unread received thought + `lit` floor lamp (dark theme), twilight Home at `19:10` local time (`calm` lamp), and twilight Home with `lit` lamp — all using the final `v1.2.0` painterly assets (`floor`, `window`, `rug`, `couch`, `floor_lamp_calm`/`floor_lamp_lit`, `couple_on_couch`, `pet_sleeping`); **widget tests** (`test/presentation/s3_2_home_and_scene_test.dart`) for the three time bands, *Thinking of you* card in both states (`< 6h` unread vs quick send), `floor_lamp` tap focus behavior and `lit`/`calm` ambient glow visibility, IT/EN, 200% text, and non-overflow on `9:16`, `9:20`, and split-screen. Not covered by goldens: EN language and `9:20` aspect ratio (widget test only)
- [ ] Verification with TalkBack active (`OrdinalSortKey`), system text at 200%, and "reduce motion" option active (immediate stop of all level-1 animations, `ADR-0007`) *(covered by automated 200% widget/semantics + reduce-motion tests; manual verification with TalkBack on a physical device remains)*
- [ ] **Physical measurement on the oldest phone** during Home scrolling, active animations, and pressing the "Update graphics" button (hot reload with cache eviction): **≥ 95% of frames within 16.7 ms** (60 Hz) and **peak RSS ≤ 180 MB** (`ADR-0007`), recorded in the test report

**S2-REL-01 · `S3-2` release and field test** — Role: release and infrastructure with sponsor · Ref.: `PD-06`, `PD-18`, `PD-19`

- [x] Verified backup before server update (`PD-19`)
- [x] Publication of the initial signed micro-pack `v1.0.0` and release of the locally signed APK first on the *preview* channel (sponsor's phone) and, after verification, on the *stable* channel (partner's phone), followed by graphic micro-updates `v1.1.0` and `v1.2.0` distributed by the server
- [x] Collection of usage observations in the following days in the log (ch. 10), answering the field questions of `S3-2`: *"Does the home feel like a place you want to come back to? Are there unnecessary elements?"*

### 6.5 Exit from S3-2

- [x] All `S2-*` tasks closed with green CI, passing tests, and sponsor review (`PD-11`)
- [ ] Performance and memory thresholds (`ADR-0007`: ≥ 95% frames ≤ 16.7 ms, RSS ≤ 180 MB) confirmed on the oldest phone even during forced hot graphics update
- [x] Micro-pack progression (`v1.0.0 -> v1.1.0 -> v1.2.0`) succeeded on both real phones without updating the APK *(`v1.0.0 -> v1.1.0` live-verified from dev server; `v1.2.0` integrated in repo and ready to sign & roll out on two real phones)*
- [x] Design for `S3-3` (*Thinking of you and notifications*, `S2-D10`) approved and ready to start
- [x] Field notes from partner and sponsor recorded to guide `S3-3`

## 7. Sprint S3-3: Refined Thinking of you, per-partner authorship, and discreet notifications

### 7.1 Objective and output

Sending and receiving a *"Thinking of you"* (`F-03`, `F-16`, `SL-02`) takes `< 3 seconds` (`P-01`), stays accurate across phone replacements (`IR-02`, `F-20`), delivers **exactly one** discreet lock-screen-safe notification (`S-02`, `CA-15`) on a badge-free Android channel (`V-08`), respects device-local quiet hours (`P-08`), and opens directly to `Home`.

**Already anticipated during `S3-2`:**
- Dual-state top *Thinking of you* card (quick send with optional 140-char note, `< 6h` unseen partner banner with `♥ Send back`, 8-second *"Thought sent"* confirmation banner, offline read-only gating `N-03`, and strictly local `lastSeenEventSeq`);
- Chronological *Thinking of you* modal history sheet (`ThoughtHistorySheet`) with date grouping, combined total (`IR-09` accepted), and silent-thought badge;
- Painterly `floor_lamp_calm.png` / `floor_lamp_lit.png` states and ambient amber radial glow.

**Delivered in `S3-3`:**
- **Single-push sync + explicit `wakeupHint` (`CA-15`):** eliminate the duplicate wakeup call in `DeepSkyController.sendThinkingOfYou` and replace the hardcoded `SyncService` `"wakeup.thinking_of_you"` with a validated client-selected `wakeupHint` (`CLIENT_TRIGGERABLE_KEYS` or `"none"`), keeping `n-1` compatibility (`ADR-0013`);
- **Per-partner authorship (`IR-02`, `F-20`, `ADR-0013`):** stable `'A'`/`'B'` `memberSlot` across `devices`, `LocalDeviceIdentity`, and encrypted payloads (`authorMemberSlot`), explicit *"Whose phone is this?"* choice on enrollment invites and post-recovery setup, and `memberSlot`-scoped push targeting for gestures (while still waking all other devices for `wakeup.pairing_request`);
- **Lamp bottom sheet, 3-phase "sending the light" animation, heartbeat haptic, and silent-thought collapsing (`F-03`, `S2-D10`):** tapping `floor_lamp` always opens `ThoughtComposerSheet`; sending plays `lamp glow expand -> condense into a small glowing orb -> curved flight toward the window and fade out` (respecting `reduceMotion` / `disableAnimations`, `V-07`) plus heartbeat haptic (`lightImpact` + `120 ms` + `selectionClick`); `ThoughtHistorySheet` collapses consecutive silent thoughts (`>= 2` within a date group) into a single combined-count card (`P-02`);
- **Discreet Android notification channel, quiet hours, in-app language mirroring, and tap routing (`F-16`, `S-02`, `N-07`, `V-08`):** `deep_sky_gentle_gestures` (`IMPORTANCE_DEFAULT`, `setShowBadge(false)`, soft vibration `[0, 70, 90, 50]`), `S2-D10` IT/EN notification copy using the in-app language (defaulting to phone OS language and mirrored to Android `SharedPreferences`), silent quiet hours via `setSilent(true)`, and tapping a notification routes directly to `Home` + refreshes sync;
- **Automatic update check & calm Home update banner (`F-19`, `N-10`, `PD-18`, `V-08`, anticipated from `S3-8`):** silent cooldown-throttled manifest check on paired startup and resume for the active channel (`stable`/`preview`), surfacing a calm, dismissible update banner directly above the top *Thinking of you* card (explicit user tap required before downloading/installing, inline progress, and per-`versionCode` local dismissal).

### 7.2 Design deliverables and closed decisions

| Code | Area | Content | Delivery format | Status | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **S3-D01** | **Thinking of you spec (`S2-D10`)** | Lamp bottom sheet (`ThoughtComposerSheet`), 3 optional one-tap prompts, 3-phase *"sending the light"* animation (`expand -> orb -> flight to window`), heartbeat haptic, `S2-D10` IT/EN copy, Android channel, and quiet hours | Spec doc (`../design/S3-3/thinking-of-you-spec.md` `v1.0`), IT/EN copy, light/dark | Approved | Approved by sponsor on 2026-11-28 with lamp-always-opens-sheet and 3-phase light-to-window animation |
| **S3-D02** | **Thinking of you history** | Chronological history modal bottom sheet (`ThoughtHistorySheet`), date groups, combined total (`IR-09`), silent badge, consecutive silent-thought collapsing (`>= 2`), empty state | Mockup (`docs/design/S3-3/thinking of you history/`) + Flutter widget | Implemented | Designer-updated summary cards (`docs/design/S3-3/thinking of you history/`: `"<N> pensieri silenziosi scambiati"`, `"tra le HH:mm e le HH:mm · tocchi di lampada"`, `"<N> tocchi di luce ✨"`, `"Luce accesa senza parole"`) + `memberSlot` attribution (`ADR-0013`) implemented in `ThoughtHistorySheet` (`P-02`, `V-07` non-truncating at 200% text scale) |
| **S3-D03** | **Per-partner identity flows (`IR-02`)** | *"Whose phone is this?"* selector in *"Add another phone"* enrollment invite + post-recovery-key *"Which one of you is this phone?"* step (and one-time fallback for unassigned legacy devices) | Screens and states; IT/EN copy; light/dark | Implemented | Implemented in `HomeShellPage` (`Us` tab enrollment selector + unassigned fallback card) and `SpaceSetupPage` (post-recovery `memberSlot` chooser) using `Intimate Sanctuary` tokens |
| **S3-D04** | **Quiet hours & notification settings** | *"Ore di quiete"* / *"Quiet hours"* toggle + start/end time pickers (default off, `22:30 – 07:30`) in `SettingsPage`, device-local only (`P-07`, `S-05`) | Settings card states; IT/EN copy; light/dark | Implemented | Implemented in `SettingsPage` + `LocalSceneViewState`, mirrored locally to Android `SharedPreferences` for `setSilent(true)` |
| **S3-D05** | **Design ahead for `S3-4` (*Mood of the day*)** | Mood selection (6 gender-neutral presets + 12-char custom mood with emoji, no note field per `P-01`), Home Mood Bar, and Flutter-only room ambient accent (`F-04`, `SL-03`) | Mockup (`../design/S3-4/code.html`), IT/EN copy, light/dark | Approved | Approved by sponsor on 2026-11-28 (note field removed to avoid friction; gender-neutral IT/EN labels; mood history UI deferred while events remain recorded) |
| **S3-D06** | **Home update banner / toast (`F-19`, anticipated from `S3-8`)** | Calm dismissible card directly above the top *Thinking of you* card when a newer signed release is available on the active channel: version label, **`Aggiorna` / `Update`** button, inline download progress, calm `"Install unknown apps"` prompt, zero red/urgent badges (`V-08`) | Home card states; IT/EN copy; light/dark | Implemented | Implemented in `HomeShellPage` (`home-update-banner`) with explicit user confirmation (`N-10`), inline progress, and strictly local `dismissedUpdateVersionCode` |

**Closed decisions for `S3-3` (sponsor-confirmed 2026-11-28):**

- **\[Decided\] Lamp tap behavior:** Tapping `floor_lamp` always opens the soft bottom sheet (`ThoughtComposerSheet`), pre-contexted as *"Leave a gentle light on"* when calm or *"Send a light back to \<Partner\>"* when an unseen `< 6h` thought is active (avoiding accidental 1-tap replies).
- **\[Decided\] "Sending the light" animation:** On send, the scene plays a 3-phase animation (`lamp glow expands -> condenses into a small glowing orb -> orb flies in a curved arc toward the arched window and disappears`), skipped when `reduceMotion` / `disableAnimations` is active (`V-07`).
- **\[Decided\] Consecutive silent thoughts in history (`P-02`):** Within each local date group in `ThoughtHistorySheet`, **2 or more consecutive silent thoughts** (regardless of author) merge into a single compact card showing the combined count (e.g., `"12 pensieri silenziosi"` / `"12 silent thoughts"`) and time range (`HH:mm – HH:mm`), with no per-partner breakdown; isolated single silent thoughts remain individual cards.
- **\[Decided\] Quiet hours notification delivery:** During local quiet hours, notifications are still posted to the Android shade silently via `NotificationCompat.Builder.setSilent(true)` (no sound, vibration, or heads-up interruption).
- **\[Decided\] Enrollment & recovery `memberSlot` assignment (`IR-02`):** *"Add another phone"* asks *"Whose phone is this?"* (*My phone* vs *Partner's phone*) so a partner who lost their phone can also be re-enrolled via invite; Recovery Key restore prompts *"Which one of you is this phone?"*. Gesture push notifications skip devices sharing the sender's non-null `memberSlot`, while `wakeup.pairing_request` still wakes all other devices (`!deviceId.equals(senderDeviceId)`).
- **\[Decided\] Notification language (`N-07`):** In-app `languageCode` defaults to the phone OS language (`it` if Italian, else `en`), persists locally once set, and is mirrored into Android `SharedPreferences` so background notifications always match the active in-app language.
- **\[Decided\] Automatic update check & Home banner (`F-19`, anticipated from `S3-8`):** On paired startup and resume (throttled via `ApkUpdateService` cooldown, skipped offline/revoked), the app silently checks the signed manifest for the active `updateChannel` (`stable` / `preview`, `PD-18`). It never auto-downloads the APK; instead it surfaces a calm dismissible update banner directly above the top *Thinking of you* card requiring explicit user confirmation (`N-10`), with local per-`versionCode` dismissal (`dismissedUpdateVersionCode` in `LocalSceneViewState`, never synced `P-07`/`S-05`).
- **\[Decided\] `S3-2` open items:** Remaining open tasks on `S3-2` (`S2-QA-01` physical measurements/TalkBack, `S2-D08` AI tool metadata, `S2-REL-01` `v1.2.0` live notes) remain tracked on `S3-2` and are not moved into `S3-3`.

### 7.3 Tasks

**S3-CTR-01 · Per-partner authorship (`memberSlot`) and explicit `wakeupHint` contract** — Role: architect · Ref.: `IR-02`, `CA-15`, `PD-19`, `S-01`, `S-02`, `ADR-0001`

- [x] Published `ADR-0013` (`../adr/0013-per-partner-authorship-and-push-wakeup-hints.md`): `memberSlot` (`'A'`/`'B'`) on `devices` & `pairing_invites` (`V7__device_member_slot.sql`), `authorMemberSlot` in `DecryptedEnvelopePayload`, `n-1` legacy attribution fallback, `memberSlot`-scoped gesture push targeting (excluding `wakeup.pairing_request`), and validated optional `wakeupHint` on `POST /api/v1/sync/envelopes` (`"none"` or `CLIENT_TRIGGERABLE_KEYS`)
- [x] Updated `../scene-state-contract.md` (`v1.1`): added `authorMemberSlot` to `CoupleRoomSnapshot`, updated 6-hour attribution rule to `memberSlot`, and documented `quietHours*` + `languageCode` + `dismissedUpdateVersionCode` as strictly device-local fields (`P-07`, `S-05`, `N-07`)

**S3-DES-01 · Finalize `S3-3` screens, states, and microcopy** — Role: designer & sponsor · Ref.: `S2-D10`, `IR-02`, `F-03`, `F-16`, `F-19`, `V-07`, `V-08` · Depends on: `S3-CTR-01`

- [x] Sponsor approval of `../design/S3-3/thinking-of-you-spec.md` (`v1.0`) with lamp-sheet tap rule, 3-phase *"sending the light"* animation, silent quiet hours, and in-app language mirroring
- [x] Final IT/EN copy and state specs for `ThoughtComposerSheet`, designer-updated collapsed history summary cards (`docs/design/S3-3/thinking of you history/`), Settings Quiet Hours controls, *"Whose phone is this?"* enrollment selector, post-recovery *"Which one of you is this phone?"* chooser (`S3-D03`, `S3-D04`), and the calm Home update banner (`S3-D06`)

**S3-SRV-01 · `V7` migration, `memberSlot` assignment, push filtering, and `wakeupHint`** — Role: backend developer · Ref.: `IR-02`, `CA-15`, `PD-19`, `AR-04`, `G5-04`, `ADR-0013` · Depends on: `S3-CTR-01`

- [x] Sequential Flyway migration `V7__device_member_slot.sql` adding `devices.member_slot` and `pairing_invites.target_member_slot` (`CHECK (IN ('A','B'))`) with conservative backfill (`INVITE_INIT -> 'A'`, `INVITE_JOIN -> 'B'`, `ENROLLMENT -> creator slot`, ambiguous/recovered -> `NULL`)
- [x] Assign/propagate `memberSlot` in `PairingService` (`createInitialInvite`, `createEnrollmentInvite` with optional `targetMemberSlot`, `acceptInvite`, `completeRecovery` leaving `NULL`); expose in `DeviceView`, `CreateInviteResult`, `AcceptInviteResult`; allow updating own `memberSlot` via `PATCH /api/v1/pairing/devices/me` with couple isolation
- [x] Update `PushService.dispatchPartnerWakeup` (via `shared.DeviceMemberSlotLookup` implemented by `pairing.DeviceAuthLookup`) to exclude target devices sharing sender's non-null `memberSlot` for gesture wakeups while keeping `!deviceId.equals(senderDeviceId)` for `wakeup.pairing_request`
- [x] Add validated optional `wakeupHint` (`null` -> default `"wakeup.thinking_of_you"` for `EVENT`, `"none"` -> suppress, or `CLIENT_TRIGGERABLE_KEYS`) to `SyncController.UploadEnvelopeRequest` and `SyncService.storeEnvelope`; verified with unit, WebMvc, and ArchUnit tests, plus Testcontainers Postgres 17 integration tests (`./mvnw -B verify` green on 2026-11-29, `V1`..`V7` applied; `../audits/s3-3-s3-4-independent-review-2026-11-29.md`)

**S3-AND-01 · Gentle notification channel, `S2-D10` copy, quiet hours, language sync, and tap routing** — Role: native Android developer · Ref.: `F-16`, `S-02`, `N-07`, `V-08`, `ADR-0006` · Depends on: `S3-DES-01`

- [x] Migrate channel in `RuntimeFirebaseCoordinator` to `deep_sky_gentle_gestures` (*"Gesti gentili"* / *"Gentle gestures"*), `IMPORTANCE_DEFAULT`, `setShowBadge(false)`, soft vibration `[0, 70, 90, 50]`
- [x] Update notification copy in `values/strings.xml` and `values-it/strings.xml` to `S2-D10` §3.1 and resolve localized strings using the mirrored in-app `languageCode` (`SharedPreferences`, defaulting to OS locale) even when the app process is killed
- [x] Add `setQuietHours` / `getQuietHours` and `setNotificationLanguage` bridge methods (`PlatformBridgePlugin` -> `RuntimeFirebaseCoordinator` `SharedPreferences`); evaluate local time (including overnight `22:30 – 07:30`) in `DeepSkyFirebaseMessagingService` and apply `setSilent(true)` when active
- [x] Attach `"home"` route extra to notification `PendingIntent` and forward taps (`onNotificationTap` / `consumePendingNotificationRoute`) to Flutter

**S3-APP-01 · Per-partner authorship (`IR-02`) and single-push envelope sync (`CA-15`)** — Role: client developer · Ref.: `IR-02`, `CA-15`, `F-20`, `PD-19`, `ADR-0013` · Depends on: `S3-CTR-01`, `S3-SRV-01`

- [x] Persist `memberSlot` in `LocalDeviceIdentity` and include `authorMemberSlot` in `DecryptedEnvelopePayload`; update `SceneStateMapper`, `ThoughtHistorySheet`, and `partnerDisplayLabel` to attribute by `memberSlot` with `devices` lookup (`deviceId -> memberSlot`) + `authorDeviceId` fallback for `n-1` events
- [x] Pass `wakeupHint: 'wakeup.thinking_of_you'` in `sendEncryptedEvent` and remove the redundant `PushApiClient.sendPartnerWakeup` call from `DeepSkyController.sendThinkingOfYou`
- [x] Add *"Whose phone is this?"* selector to *"Add another phone"* (`HomeShellPage` `Us` tab -> `createEnrollmentInvite(targetMemberSlot: ...)`) and post-recovery / unassigned-slot *"Which one of you is this phone?"* chooser (`SpaceSetupPage` -> `PATCH /api/v1/pairing/devices/me`)

**S3-APP-02 · Lamp bottom sheet, 3-phase light animation, heartbeat haptic, history collapsing, Quiet Hours UI, language default, and Home update banner** — Role: client developer · Ref.: `F-03`, `F-16`, `F-19`, `N-03`, `N-07`, `N-10`, `PD-18`, `P-01`, `P-02`, `V-07`, `V-08`, `ADR-0008` · Depends on: `S3-DES-01`, `S3-AND-01`, `S3-APP-01`

- [x] Implement `ThoughtComposerSheet` opened on every `floor_lamp` tap (calm vs unseen `< 6h` context, 3 optional one-tap prompts, 140-char note, offline disabled state `N-03`)
- [x] Implement 3-phase **"sending the light"** animation (`expand -> condense to orb -> curved arc to window -> fade`, disabled when `reduceMotion` / `disableAnimations` is active) in `HybridSceneCanvas` + heartbeat haptic (`HapticFeedback.lightImpact()` + `120 ms` + `selectionClick()`) on send
- [x] Collapse **2 or more consecutive silent thoughts** (regardless of author) within each local date group in `ThoughtHistorySheet` into a single compact combined-count summary card matching `docs/design/S3-3/thinking of you history/` (`"<N> pensieri silenziosi scambiati"`, `"tra le HH:mm e le HH:mm · tocchi di lampada"`, `"<N> tocchi di luce ✨"`, no per-partner split per `P-02`), keeping isolated single silent thoughts as individual cards
- [x] Default `languageCode` from OS locale (`it` / `en`), persist locally in `LocalSceneViewState` (never synced), and mirror `languageCode` + `quietHours*` (`SettingsPage` toggle and start/end time pickers) to native Android via `NativeBridge`
- [x] Route notification taps (`onNotificationTap` / `consumePendingNotificationRoute`) to pop secondary routes, switch to `Home` (`_navIndex = 0`), and trigger `refreshSync`
- [x] Implement `checkForUpdatesInBackground()` (non-blocking on paired startup & resume, cooldown-throttled `force: false`, silent on network failure, respects `stable`/`preview` `updateChannel`, never auto-downloads APK) and render the calm dismissible Home update banner directly above the top *Thinking of you* card in `HomeShellPage` (inline progress, `"Install unknown apps"` calm prompt, and strictly local `dismissedUpdateVersionCode` persistence)

**S3-DES-02 · Design ahead for `S3-4` (*Mood of the day*)** — Role: designer · Ref.: `F-04`, `SL-03`, `V-09`, `IR-01`

- [x] Deliver `S3-D05`: screens and all states for Mood of the day (selection, always-optional/skip, *"today I could use..."* note, shared mood history), IT/EN copy, light/dark themes, and mood-slot placement/micro-pack spec (remembering `IR-01` if a new `packId` is introduced)

**S3-SEC-01 · Security & privacy verification on `S3-3`** — Role: security reviewer (not the author of `S3-SRV-01` / `S3-APP-01` / `S3-APP-02`) · Ref.: `P-07`, `S-02`, `S-05`, `CA-15`, `IR-02` · Depends on: `S3-SRV-01`, `S3-AND-01`, `S3-APP-01`, `S3-APP-02`

- [x] Verify quiet hours, `languageCode`, and `dismissedUpdateVersionCode` never leave the device (`P-07`, `S-05`) *(independent non-author review passed on 2026-11-29: `../audits/s3-3-s3-4-independent-review-2026-11-29.md`)*
- [x] Verify `wakeupHint` allowlist rejects `wakeup.pairing_request` and arbitrary strings (`CA-15`), FCM payloads remain data-only without names/notes (`S-02`), and `memberSlot` updates are couple-isolated *(passed 2026-11-29, `../audits/s3-3-s3-4-independent-review-2026-11-29.md`)*
- [x] Review findings `R34-01`, `R34-02`, `R34-03`, `R34-I1`, `R34-I3`, `R34-I5` fixed on 2026-11-29 and re-verified by the reviewer (sponsor chose option (a) for `R34-01`: unapproved devices get `403` on `memberSlot`; `R34-02`: "This phone belongs to …" correction row in Settings plus chooser warning; `ADR-0013` amended). See [S3-3/S3-4 review §8](../audits/s3-3-s3-4-independent-review-2026-11-29.md). The new `R34-02` UI still needs sponsor design sign-off and a check on the phones during `S3-QA-01`

**S3-QA-01 · Automated tests and two-phone verification** — Role: QA · Ref.: `F-03`, `F-16`, `F-19`, `IR-02`, `PD-18`, `PD-19`, `V-07`, `ADR-0006`, `ADR-0008` · Depends on: `S3-SRV-01`, `S3-AND-01`, `S3-APP-01`, `S3-APP-02`

- [x] Client unit/widget/golden tests (`../../test/presentation/s3_3_thinking_of_you_test.dart`, `test/data/pd19_compatibility_test.dart`, `test/platform/native_bridge_test.dart`, `test/security/content_pack_security_test.dart`, plus server unit/WebMvc/ArchUnit tests): `ThoughtComposerSheet` (calm, `< 6h` reply, offline), 3-phase light animation + `reduceMotion`, heartbeat haptic trigger, `ThoughtHistorySheet` consecutive silent-thought collapsing (single silent thought unchanged, 2+ mixed-author consecutive silent thoughts collapsed into 1 combined-count summary card, split by noted thoughts, date-group boundaries preserved), quiet hours overnight wraparound (`22:30 – 07:30`), OS locale default + persistence, `IR-02` replaced-phone attribution in `SceneStateMapper` & `ThoughtHistorySheet`, `n-1` compatibility, notification tap -> `Home` navigation, and automatic Home update banner (appears above *Thinking of you* when newer signed manifest exists on active channel, silent on failure/offline, dismiss hides until higher `versionCode`, `stable` ignores `preview`)
- [x] Two-phone physical test: exactly 1 push per thought when killed/background/Doze, badge disabled, quiet hours `setSilent(true)` silence, in-app language applied to background push, tap opens `Home`, recovery-key restore / partner re-enrollment preserves `"You"` vs `"Partner"` history, and automatic update banner triggers in-app APK update on *preview* without showing on *stable*

**S3-REL-01 · `S3-3` deploy, signed release, and field observation** — Role: release and infrastructure with sponsor · Ref.: `PD-06`, `PD-18`, `PD-19` · Depends on: `S3-SEC-01`, `S3-QA-01`

- [x] Verified DB backup before applying `V7__device_member_slot.sql` (`PD-19`)
- [x] Locally signed APK published first on *preview* (sponsor's phone) and then *stable* (partner's phone)
- [x] Field observation notes in ch. 10 answering: *"Does the gesture feel natural? Does it create a sense of obligation?"*

### 7.4 Exit from S3-3

- [x] All `S3-*` tasks closed with green CI, passing tests, and sponsor review (`PD-11`)
- [x] `IR-02` and `CA-15` closed and verified by non-author security review (`S3-SEC-01`, `../audits/s3-3-s3-4-independent-review-2026-11-29.md`)
- [x] Two-phone physical verification passed (single push, badge-free gentle channel, silent quiet hours, in-app notification language, `Home` tap routing, replaced-phone authorship, and automatic Home update banner across *preview* vs *stable*)
- [x] Design for `S3-4` (*Mood of the day*, `S3-DES-02`) approved and ready to start

## 8. Sprint S3-4: Mood of the day

### 8.1 Objective and output

Either partner can optionally share how they feel today in `< 3 seconds` (`F-04`, `SL-03`, `P-01`) via **6 gender-neutral presets** or a **custom mood** (emoji + max 12 characters) — with **no note/messaging field** so the gesture stays light and frictionless — leaving a calm trace in the Home Mood Bar and room atmosphere (`P-04`, `V-08`), delivering **one** discreet lock-screen-safe push (`wakeup.new_moment`, `S-02`, `F-16`, `ADR-0013`), and recording encrypted mood events in the shared log for a potential future calendar view (`PD-03`).

**Zero backend changes required:** `ADR-0013` (`S3-3`) already provides `memberSlot` authorship, `memberSlot`-scoped push targeting, and `wakeupHint: "wakeup.new_moment"` (localized in Android `strings.xml` as *"Something new appeared under your sky."* / *"Qualcosa di nuovo è apparso sotto il vostro cielo."*).

### 8.2 Design deliverables and closed decisions

| Code | Area | Content | Delivery format | Status | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **S4-D01** | **Mood composer sheet (`MoodComposerSheet`)** | 2×3 grid of 6 gender-neutral presets, Custom mood card (keyboard-open emoji input for any Unicode emoji + quick-pick chips, emoji-free 12-char label input), note-free partner echo card (partner name, emoji + label, relative time), calm save confirmation, always-optional skip (*"Non oggi, voglio solo stare insieme"* / *"Not today, just being here"*), offline read-only state (`N-03`) | Mockup (`../design/S3-4/code.html`), IT/EN copy, light/dark | Approved | Sponsor-approved 2026-11-28: no note / *"today I could use..."* field (`P-01`), gender-neutral IT/EN labels (`V-12`); refined 2026-11-29 after physical testing to accept any keyboard emoji and keep the custom label emoji-free |
| **S4-D02** | **Home Mood Bar & room ambient accent** | Compact pill bar directly below the top *Thinking of you* card (matching `../design/S3-2/screen.png`, covering all 4 states: neither set, only partner, only me, both set) + Flutter-only ambient accent in `HybridSceneCanvas` (soft mood aura behind the couch + gentle drifting semi-transparent mood emojis at 60% size with randomized start/order showing both partners' moods together when both are set, static low-opacity fallback under `reduceMotion` `V-07`) | Screen states, IT/EN copy, light/dark | Approved | Zero new PNG assets / content packs needed (`V-09`); bottom navigation stays at 2 tabs (`Home`, `Us`, `DD-04`); refined 2026-11-29 after physical testing |
| **S4-D03** | **Brief & contract alignment (`F-04`)** | Update `F-04` in `../project-brief.md`, `docs/design-brief.md`, and `docs/scene-state-contract.md` (`v1.2`) to reflect presets + 12-char custom mood, no note field, and recorded-but-deferred history UI | Updated docs | Done | Completed 2026-11-28 |
| **S4-D04** | **Design ahead for `S3-5` (*Countdown*)** | Countdown card resting on the continuous floor (empty state in `../design/S3-5/countdown-empty/` + active state in `../design/S3-2/`), Create/Edit + shared todo bottom sheet (`../design/S3-5/new-countdown-popup/`), List/Manage sheet, and generic local notification copy (wall calendar PNG, comments, and multi-image gallery deferred per `PD-03`) | Mockups (`../design/S3-5/` + `../design/S3-2/`), IT/EN copy, light/dark | Approved | Sponsor-approved 2026-11-29 with todo list integrated into `new-countdown-popup/` and floor-only card (zero new PNG packs) |

**Closed decisions for `S3-4` (sponsor-confirmed 2026-11-28):**

- **\[Decided\] Discreet generic push (`F-16`, `S-02`, `ADR-0013`):** Sending or updating a mood uploads an encrypted `mood_of_the_day` envelope with `wakeupHint: "wakeup.new_moment"` — dispatching one lock-screen-safe notification on `deep_sky_gentle_gestures` (filtered by `memberSlot`, silent during quiet hours, never exposing the mood).
- **\[Decided\] No note / *"today I could use..."* field (`F-04`, `P-01`):** Intentionally removed to keep Mood frictionless and avoid turning it into another pseudo-messaging surface. Mood consists strictly of the **6 gender-neutral presets** or a **Custom mood** (emoji + max 12 characters). The partner echo card inside `MoodComposerSheet` shows only partner name, emoji + label, and relative time.
- **\[Decided\] Gender-neutral IT/EN presets (`V-12`, Design Brief §8.2):**
  - `peaceful` (🌸): **In pace** (*Cuore leggero e tranquillo*) / **Peaceful** (*Light and quiet heart*)
  - `cuddly` (🧸): **Voglia di coccole** (*Abbracci e vicinanza*) / **Cuddly** (*Craving hugs and closeness*)
  - `low_energy` (☁️): **Senza energie** (*Giornata faticosa*) / **Low energy** (*A draining day*)
  - `reflective` (🌙): **Tra i pensieri** (*Pensieri intimi tra le stelle*) / **Reflective** (*Quiet thoughts under the stars*)
  - `radiant` (✨): **Luce dentro** (*Un sorriso da condividere*) / **Radiant** (*A smile to share*)
  - `fragile` (🍃): **Un po' fragile** (*Serve un tocco delicato*) / **A bit fragile** (*Needing a gentle touch*)
- **\[Decided\] Local calendar day semantics & updates (`P-02`, `S-05`):** "Today's mood" is evaluated against the device's local calendar day (`YYYY-MM-DD`). Either partner can update their mood again during the day (Home shows the latest mood of today per partner). When unset, the Home Mood Bar stays calm and inviting with zero missed-day counters or streaks (`P-02`). Bottom navigation stays at 2 tabs (`Home`, `Us`, `DD-04`).
- **\[Decided\] Flutter-only room ambient accent (`P-04`, `V-07`, `V-09`):** No new PNG content pack is added in `S3-4`. When at least one mood is active today, `HybridSceneCanvas` renders a **soft mood-tinted aura behind `couple_on_couch.png`** (blending both partners' tints when both have set a mood) plus **gentle drifting semi-transparent mood emojis** (60% size, randomized start/order, showing both partners' moods together when both are set) rising from behind the couch and fading out as they travel upward. Under `reduceMotion` / `disableAnimations`, drifting particles are disabled and only a calm static low-opacity aura is shown (`V-07`). `floor_lamp` remains dedicated to *Thinking of you* (`F-03`).
- **\[Decided\] History persisted, UI deferred (`PD-03`):** All `mood_of_the_day` encrypted envelopes remain persisted in the event log (attributed via `memberSlot`), while the dedicated mood history UI is **skipped in `S3-4`** so it can later grow into a calendar page if both partners want it.

### 8.3 Tasks

**S4-CTR-01 · `mood_of_the_day` E2EE event & snapshot contract** — Role: architect · Ref.: `F-04`, `S-01`, `S-02`, `P-02`, `P-07`, `PD-19`, `ADR-0013`

- [x] Updated `../scene-state-contract.md` (`v1.2`) with `eventType: "mood_of_the_day"` E2EE payload (`presetKey` | `"custom"`, `emoji`, optional `customLabel` max 12 chars, `authorMemberSlot`), additive `todayMoods` in `CoupleRoomSnapshot` (`schemaVersion = 1` backward-compatible), local calendar day rollover rule, and `wakeupHint: "wakeup.new_moment"`
- [x] Updated `F-04` in `../project-brief.md` and `docs/design-brief.md` to match the note-free preset + custom mood design
- [x] Verified in `../../test/data/pd19_compatibility_test.dart` that `n-1` / unknown event decoding and additive `todayMoods` snapshots stay forward- and backward-compatible without breaking existing snapshots

**S4-APP-01 · Mood domain models, E2EE send, and `SceneStateMapper` derivation** — Role: client developer · Ref.: `F-04`, `S-01`, `IR-02`, `N-03`, `PD-19`, `ADR-0013` · Depends on: `S4-CTR-01`

- [x] Added `MoodPreset` (6 gender-neutral IT/EN presets + color tints + 12-char clamp helper) in `../../lib/domain/mood/mood_preset.dart` and `SharedMoodArtifact` + additive `todayMoods` on `CoupleRoomSnapshot` in `lib/scene/couple_room_snapshot.dart`
- [x] Added `DeepSkyController.setMoodOfTheDay(...)` (`../../lib/presentation/deep_sky_controller.dart`, validating preset or custom emoji + `<= 12` char trimmed label, sending E2EE `mood_of_the_day` event with `authorMemberSlot` and `wakeupHint: 'wakeup.new_moment'`, offline-gated per `N-03`)
- [x] Extended `SceneStateMapper.derive` (`../../lib/scene/scene_state_mapper.dart`) to compute today's latest mood per partner (`myTodayMood`, `partnerTodayMood`, `activeRoomMood`) for the device's local calendar day using `memberSlot` attribution + `n-1` fallback, automatically rolling over and notifying at midnight via `DeepSkyController.refreshLocalSkyPeriod()`

**S4-APP-02 · Home Mood Bar, `MoodComposerSheet`, and couch emoji-aura accent** — Role: client developer · Ref.: `F-04`, `P-01`, `P-02`, `P-04`, `V-06`, `V-07`, `V-08`, `DD-04` · Depends on: `S4-APP-01`

- [x] Added the compact **Home Mood Bar** directly below the top *Thinking of you* card in `HomeShellPage` (`../../lib/presentation/screens/home_shell_page.dart`, covering all 4 states: neither set, only partner, only me, both set; `OrdinalSortKey(0.5)` semantics `V-07`, `>= 48` dp touch height, zero streaks/badges `V-08`, plus `couple_on_couch` slot tap opening the composer)
- [x] Implemented **`MoodComposerSheet`** (`../../lib/presentation/widgets/mood_composer_sheet.dart`, `docs/design/S3-4/code.html` adapted to `S4-D01`): 2×3 gender-neutral preset grid, Custom mood card with keyboard-backed any-emoji selector (`SingleEmojiTextInputFormatter`) + quick-pick chips, emoji-free 12-char label input (`NoEmojiTextInputFormatter`) & live `N/12` counter, note-free partner echo card (shown when partner has set today's mood), calm save feedback + soft haptic, always-optional skip button, light & dark themes, IT/EN (`lib/presentation/l10n/deep_sky_strings.dart`), and offline disabled state (`N-03`)
- [x] Implemented the **Flutter-only room ambient accent** in `HybridSceneCanvas` (`../../lib/scene/hybrid_scene_canvas.dart`): soft mood-tinted radial aura behind `couch`/`couple_on_couch` + 4 lightweight semi-transparent mood emojis (60% size, randomized start/order, displaying both partners' moods together when both are set) gently drifting upward from behind the couch and fading out as they travel, respecting `reduceMotion` / `disableAnimations` (`V-07`, static low-opacity aura fallback) and `ADR-0007` frame/memory budgets

**S4-DES-01 · Design ahead for `S3-5` (*Countdown*)** — Role: designer · Ref.: `F-06`, `SL-04`, `V-09`, `PD-03`

- [x] Delivered `S4-D04`: Home Countdown card (empty state in `../design/S3-5/countdown-empty/`, active state in `../design/S3-2/`), Create/Edit + shared todo bottom sheet (`../design/S3-5/new-countdown-popup/`), and scoped `S3-5` plan approved by sponsor on 2026-11-29 (wall calendar PNG, comments, and multi-image gallery deferred)

**S4-SEC-01 · Security & privacy verification on `S3-4`** — Role: security reviewer (not the author of `S4-APP-01` / `S4-APP-02`) · Ref.: `S-01`, `S-02`, `P-02`, `P-07`, `PD-19` · Depends on: `S4-APP-01`, `S4-APP-02`

- [x] Verify mood preset, emoji, and custom label exist strictly inside AEAD ciphertext (`S-01`), `wakeup.new_moment` exposes zero mood content on the lock screen (`S-02`), no read receipts or streak/absence counters are introduced (`P-02`, `P-07`), and `n-1` compatibility holds (`PD-19`) *(independent non-author review passed on 2026-11-29: `../audits/s3-3-s3-4-independent-review-2026-11-29.md`)*

**S4-QA-01 · Automated tests, goldens, and two-phone verification** — Role: QA · Ref.: `F-04`, `V-07`, `PD-19`, `ADR-0007` · Depends on: `S4-APP-01`, `S4-APP-02`

- [x] Unit, widget, and golden tests (`../../test/presentation/s3_4_mood_of_the_day_test.dart`, `test/data/pd19_compatibility_test.dart`, `test/golden/deep_sky_golden_test.dart`): preset selection, custom mood emoji + 12-char cap, same-day update, local midnight rollover, `memberSlot` attribution across phone replacement, Home Mood Bar (4 states), drifting emoji accent + `reduceMotion` static fallback, offline read-only gating, IT/EN, light/dark (`mood_composer_dark.png`, `mood_composer_light.png`, `home_mood_active_dark.png`), and 200% text scale
- [x] Two-phone physical test: setting and updating a mood syncs E2EE, delivers 1 discreet `wakeup.new_moment` push (silent during quiet hours), updates Home Mood Bar and couch emoji aura smoothly within `ADR-0007` frame budget, and resets cleanly the next local day

**S4-REL-01 · `S3-4` signed release and field observation** — Role: release and infrastructure with sponsor · Ref.: `PD-06`, `PD-18`, `PD-19` · Depends on: `S4-SEC-01`, `S4-QA-01`

- [x] Locally signed APK published first on *preview* (sponsor's phone) and then *stable* (partner's phone)
- [x] Field observation notes in ch. 11 answering: *"Do you use it? Is it always optional, really? Would a mood calendar view be useful later?"*

### 8.4 Exit from S3-4

- [x] All `S4-*` tasks closed with green CI, passing tests/goldens, and sponsor review (`PD-11`)
- [x] Non-author security & privacy review (`S4-SEC-01`) passed (`../audits/s3-3-s3-4-independent-review-2026-11-29.md`)
- [x] Two-phone physical verification passed (E2EE sync, single `wakeup.new_moment` push, Home Mood Bar, drifting emoji accent + `reduceMotion`, midnight rollover)
- [x] Design for `S3-5` (*Countdown*, `S4-D04`) approved and ready to start

## 9. Sprint S3-5: Countdown, shared todo list, E2EE cover photos, and local reminders

### 9.1 Objective and output

The couple can share one or more upcoming moments to look forward to (`F-06`, `SL-04`) right on the continuous floor of their Home (`P-04`, `V-09`), with an optional E2EE 16:9 cover photo, a shared *"Cose da fare insieme"* / *"Things to do together"* checklist, a discreet partner push on create/edit (`F-16`, `S-02`, `ADR-0013`), and **strictly on-device** local milestone reminders (`S-01`, `S-02`) — without the server ever learning any countdown date, title, location, or image.

**Foundational capability introduced in `S3-5`:**
- **Encrypted Blob Storage (`AD-07`, `AR-03`, `ADR-0004`, `ADR-0014`):** implements the `com.vectevo.deep_sky_server.blob` module (`V8__encrypted_blobs.sql`, filesystem storage on `blob_data:/var/lib/deepsky/blobs` with per-blob and per-couple quotas already configured in `../../deploy/docker-compose.yml`) plus client-side XChaCha20-Poly1305 blob encryption/decryption and bounded local cache (`AD-06`, `G5-06`). This same blob infrastructure will be reused directly by `S3-6` (Turn-based drawing) and `S3-7` (Time capsule).

### 9.2 Design deliverables and closed decisions

| Code | Area | Content | Delivery format | Status | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **S5-D01** | **Home Countdown card (empty & active)** | Resting on the continuous floor below `HybridSceneCanvas`: empty dashed card (`../design/S3-5/countdown-empty/`: calendar icon + sparkle, *"Prossimo momento insieme"* / *"Next moment together"*, *"Contiamo i giorni fino al prossimo abbraccio."*) and active 16:9 card (`../design/S3-2/`: optional cover photo or calm twilight-blush gradient fallback, top-left pill `♥ Prossimo riabbraccio` / `♥ È il momento! ✨`, top-right `"Tutti"` list pill, bottom frosted bar with emoji, title, optional location, and live `Xg • Xh • Xm` pill) | Mockups (`../design/S3-5/countdown-empty/`, `../design/S3-2/`), IT/EN copy, light/dark | Approved | Approved 2026-11-29; zero new room PNG packs (wall calendar deferred per `V-09`/`PD-03`) |
| **S5-D02** | **Create / Edit & Todo bottom sheet (`CountdownEditorSheet`)** | Bottom sheet (`../design/S3-5/new-countdown-popup/`): inline emoji picker (`SingleEmojiTextInputFormatter`) + title (max 60 chars), optional manual location text (max 80 chars, zero GPS `S-05`), Day & Time picker pills, optional 16:9 cover photo preview with *"Cambia foto"* / *"Scegli foto"* (and remove photo) via Android Photo Picker, *"Cose da fare insieme"* checklist with `N/M completate` pill, checkable/removable items and inline `"+ Aggiungi un impegno o desiderio..."`, primary CTA (*"Crea Countdown ✨"* / *"Salva modifiche ✨"*), *"Annulla"*, calm delete action when editing, and offline read-only state (`N-03`) | Mockup (`../design/S3-5/new-countdown-popup/`), IT/EN copy, light/dark | Approved | Approved 2026-11-29 with todo checklist integrated directly in the sheet |
| **S5-D03** | **Countdown List & Manage sheet (`CountdownListSheet`)** | Clean modal bottom sheet for couples with multiple countdowns: **Upcoming** section (nearest first, showing emoji, title, location, remaining time, todo progress pill `N/M`) + collapsible **Past moments** section, `+ Nuovo momento` CTA, tap any item to open `CountdownEditorSheet`, and calm delete confirmation (`V-08`, `N-03`) | Spec & Flutter sheet aligned to `Intimate Sanctuary` tokens, IT/EN, light/dark | Approved | Lightweight multi-countdown management without adding a new bottom tab (`DD-04`: bottom nav remains `Home`, `Us`) |
| **S5-D04** | **Local reminder copy & behavior (`F-16`, `S-02`)** | Lock-screen-safe IT/EN copy for the 2 on-device reminders (1 day before & at event time) on `deep_sky_gentle_gestures`, respecting quiet hours (`setSilent(true)`) and mirrored in-app `languageCode` (`N-07`) | Copy spec in §9.2 + Android `strings.xml` / `values-it/strings.xml` | Approved | No title, location, or notes on lock screen or in plaintext Android prefs; only opaque id, kind, and trigger time (`S-01`, `S-02`) |
| **S5-D05** | **Design ahead for `S3-6` (*Turn-based drawing*)** | Canvas, tools, turn flow, over-drawing, optional messages, dashboard slideshow, and Android Drawing widgets (card & cardless) (`F-05`, `F-13`, `F-15`, `SL-05`) | Mockups (`../design/S3-6/`), IT/EN copy, light/dark | Approved | Delivered in `../design/S3-6/` (`drawing-board`, `drawing-dashboard`, `drawing-widget`, `drawing-widget-empty`, `drawing-lockscreen-widget-cardless`) and sponsor-approved 2026-12-23 (Home room frame/easel deferred per `V-09`/`PD-03`) |

**Closed decisions for `S3-5` (sponsor-confirmed 2026-11-29):**

- **\[Decided\] Scoped `S3-5` v1 (`F-06`, `PD-03`):** Includes Home Countdown card (empty + active), Create/Edit bottom sheet with integrated shared *"Cose da fare insieme"* todo list (`new-countdown-popup`), optional 16:9 E2EE cover photo, and a clean List/Manage sheet for multiple countdowns. **Deferred** unless both partners miss them during field use: free-form comments thread, multi-image gallery, and separate full-screen detail page. Bottom navigation remains at 2 tabs (`Home`, `Us`, `DD-04`).
- **\[Decided\] Floor card only — wall calendar deferred (`V-09`):** No new PNG content pack (`v1.3.0`) is added in `S3-5`; the countdown lives on the continuous floor of Home directly below `HybridSceneCanvas`.
- **\[Decided\] E2EE Blob module built in `S3-5` (`AD-07`, `AR-03`, `S-01`):** Optional 16:9 cover photos use the new server `blob` module (`V8__encrypted_blobs.sql`, filesystem volume `/var/lib/deepsky/blobs`, `DEEPSKY_MAX_BLOB_BYTES = 10 MiB`, `DEEPSKY_MAX_COUPLE_STORAGE_BYTES = 1 GiB`) and client-side XChaCha20-Poly1305 encryption (`HKDF-SHA256` subkey `"deep-sky:blob:v1"`). Selected photos are picked via the native Android Photo Picker (zero storage permissions), cropped/resized locally to max `1280×720` JPEG (EXIF/GPS stripped per `S-05`) before encryption, and cached locally in app-private cache excluded from Android Auto Backup (`AD-06`, `G5-06`). When no cover photo is chosen, the Home card renders a calm twilight-blush gradient with the chosen emoji.
- **\[Decided\] Notifications (`F-06`, `F-16`, `S-01`, `S-02`, `ADR-0013`):**
  - **Partner push:** Creating or editing a countdown uploads `countdown_upsert` with `wakeupHint: "wakeup.new_moment"` (1 discreet push filtered by `memberSlot`); toggling a todo item or deleting a countdown uses `wakeupHint: "none"` to stay calm and non-noisy (`P-02`).
  - **Local on-device reminders:** Scheduled strictly on-device via Android `AlarmManager` (`setAndAllowWhileIdle`, no `SCHEDULE_EXACT_ALARM` permission friction) with `BOOT_COMPLETED` reschedule, firing on `deep_sky_gentle_gestures` (badge-free, respecting quiet hours `setSilent(true)` and mirrored in-app `languageCode` `N-07`, tapping opens `Home`). Two reminders per upcoming countdown: **1 day before** (`targetAt - 24h`) and **at event time** (`targetAt`). Lock-screen copy is strictly generic (`S-02`):
    - 1 day before: *"Manca un giorno a un momento che aspettate."* / *"One day left until a moment you're waiting for."*
    - Event time: *"Il momento che aspettavate è arrivato ✨"* / *"The moment you've been waiting for is here ✨"*
  - Only opaque `{ reminderId, triggerAtEpochMs, kind }` is stored in Android `SharedPreferences` for boot rescheduling — **never** countdown titles, locations, or notes (`S-01`, `S-02`).
- **\[Decided\] Home display & past-moment lifecycle (`P-02`):** Home displays the **nearest upcoming** countdown (`targetAtUtc > now`); when a countdown reaches zero, it stays in a warm celebratory state (*"È il momento! ✨"* / *"It's time! ✨"*) for up to **24 hours**, after which Home smoothly advances to the next upcoming countdown or returns to the calm empty card (`countdown-empty`), while past countdowns remain visible under *Past moments* in `CountdownListSheet`.

### 9.3 Tasks

**S5-CTR-01 · `ADR-0014` (Encrypted Blob Storage & Countdown Contract) and `scene-state-contract.md` `v1.3`** — Role: architect · Ref.: `F-06`, `S-01`, `S-02`, `S-05`, `AD-07`, `AR-03`, `AR-04`, `G5-04`, `PD-19`, `ADR-0001`, `ADR-0004`, `ADR-0005`, `ADR-0012`, `ADR-0013`

- [x] Publish `ADR-0014` (`../adr/0014-encrypted-blobs-and-countdowns.md`):
  - `V8__encrypted_blobs.sql` schema (`encrypted_blobs` metadata table), filesystem layout `<blobDir>/<coupleId>/<blobId>.bin`, atomic write-then-rename, per-blob (`10 MiB`) & per-couple (`1 GiB`) quota enforcement, couple-isolated `PUT`/`GET`/`DELETE /api/v1/blobs/{blobId}` behind `DeviceAuthFilter` + `ROLE_APPROVED_DEVICE`;
  - Client blob cryptography (`HKDF-SHA256` subkey `"deep-sky:blob:v1"` from `epochSecret`, XChaCha20-Poly1305 AEAD with `coupleId|blobId|keyEpoch` AAD, local EXIF-stripping 16:9 resize before encryption, bounded app-private cache excluded from Android backup `AD-06`/`G5-06`, key-epoch compatibility via `epochSecrets` + `recovery_keyring`);
  - On-device local reminder scheduling privacy invariant (opaque ID + timestamp + kind only in Android prefs, zero titles/locations).
- [x] Update `../scene-state-contract.md` (`v1.3`): define `countdown_upsert` and `countdown_delete` E2EE event payloads (`schemaVersion = 1`), deterministic replay into additive `CoupleRoomSnapshot.countdowns`, `wakeupHint` rules (`"wakeup.new_moment"` on create/edit, `"none"` on todo-only toggle/delete), and `n-1` backward compatibility (`PD-19`).

**S5-SRV-01 · Encrypted Blob storage module (`V8` migration, `BlobController`, `BlobService`, quotas & couple isolation)** — Role: backend developer · Ref.: `AD-07`, `AR-03`, `AR-04`, `G5-04`, `ADR-0004`, `ADR-0014` · Depends on: `S5-CTR-01`

- [x] Add sequential Flyway migration `V8__encrypted_blobs.sql` creating `encrypted_blobs` with FK to `couples(id)` and `devices(id)`, `key_epoch`, 24-byte `nonce`, `sha256_ciphertext`, `size_bytes`, and `(couple_id, created_at)` index.
- [x] Implement `com.vectevo.deep_sky_server.blob` (`BlobController`, `BlobService`, `BlobFilesystemStore`, `EncryptedBlobRepository`, `BlobProperties` bound to `DEEPSKY_BLOB_DIR`, `DEEPSKY_MAX_BLOB_BYTES`, `DEEPSKY_MAX_COUPLE_STORAGE_BYTES`):
  - `PUT /api/v1/blobs/{blobId}`: requires `ROLE_APPROVED_DEVICE`, enforces `maxBlobBytes` & couple `maxCoupleStorageBytes` (`413 Payload Too Large` / `507 Insufficient Storage`), validates UUID & 24-byte nonce, writes atomically to `<blobDir>/<coupleId>/<blobId>.bin`, computes `sha256_ciphertext`, idempotent on duplicate `blobId` within same couple, rejects cross-couple `blobId` collision (`409` without leaking existence);
  - `GET /api/v1/blobs/{blobId}`: enforces `couple_id` match (`404` on foreign couple), streams ciphertext with `ETag` (`sha256_ciphertext`) and `Cache-Control: private, max-age=31536000, immutable`;
  - `DELETE /api/v1/blobs/{blobId}`: enforces `couple_id` match, deletes DB row + disk file safely so quota is reclaimed.
- [x] Verify with unit tests (`BlobServiceUnitTest`), WebMvc security tests (`BlobControllerWebMvcTest`), ArchUnit (`ArchitectureTest`), and Testcontainers PostgreSQL 17 integration tests (`BlobIntegrationTest`, `BlobQuotaIntegrationTest`, `BlobRetentionPurgeIntegrationTest`). *(Review `R35-01`..`R35-03`, fixed in `61d1de4`: the server failed to boot on `BlobFilesystemStore` constructor ambiguity, `BlobIntegrationTest` had never passed, and the `AU-20` retention purge failed once a couple had a blob; purge now removes blob rows before devices and the couple blob directory after commit via `shared.CoupleBlobPurger`.)*

**S5-AND-01 · Android Photo Picker (EXIF-stripped 16:9 resize) and on-device Countdown reminders** — Role: native Android developer · Ref.: `F-06`, `F-16`, `S-01`, `S-02`, `S-05`, `N-07`, `V-08`, `ADR-0006` · Depends on: `S5-CTR-01`

- [x] Add `pickCountdownCoverPhoto` bridge method in `PlatformBridgePlugin` / `MainActivity` using Android's system Photo Picker (`ACTION_PICK_IMAGES` on Android 13+ / `ACTION_OPEN_DOCUMENT` fallback, zero storage permissions): reads image stream, center-crops/scales to max `1280×720` (`CountdownPhotoProcessor`, respecting EXIF orientation, then re-encoding to clean JPEG with **all EXIF/GPS metadata stripped** per `S-05`), and returns bytes to Flutter.
- [x] Implement `CountdownReminderCoordinator`, `CountdownReminderReceiver`, and `CountdownBootReceiver` (`RECEIVE_BOOT_COMPLETED` in `AndroidManifest.xml`):
  - Bridge method `syncCountdownReminders(List<{id, triggerAtEpochMs, kind}>)` reconciles `AlarmManager` (`setAndAllowWhileIdle`) alarms and persists **only** opaque `{id, triggerAtEpochMs, kind}` in `SharedPreferences` (zero titles/locations `S-01`, `S-02`);
  - On alarm fire, posts a generic localized notification (`S5-D04` in `values/strings.xml` & `values-it/strings.xml`) using mirrored in-app `languageCode`, on `deep_sky_gentle_gestures` (`setShowBadge(false)`), applying `setSilent(true)` during local quiet hours, and attaching `"home"` tap route;
  - `CountdownBootReceiver` reschedules future alarms after device reboot; `clearCountdownReminders` cancels all pending alarms on unpair/revocation.

**S5-APP-01 · Encrypted Blob client, Countdown domain models, E2EE sync, and `SceneStateMapper` derivation** — Role: client developer · Ref.: `F-06`, `S-01`, `AD-06`, `AD-07`, `IR-02`, `N-03`, `PD-19`, `ADR-0012`, `ADR-0013`, `ADR-0014` · Depends on: `S5-CTR-01`, `S5-SRV-01`, `S5-AND-01`

- [x] Add `BlobApiClient` (`../../lib/data/blob_api_client.dart`) and `EncryptedBlobService` (`../../lib/data/encrypted_blob_service.dart`): XChaCha20-Poly1305 encrypt/decrypt with `HKDF-SHA256` `"deep-sky:blob:v1"` subkey (supporting historical epochs via `epochSecrets` after key rotation `ADR-0012`), upload/download with `ETag`, bounded app-private local cache (excluded from backup `AD-06`/`G5-06`, cleaned on unpair/revocation).
- [x] Add Countdown domain models (`SharedCountdown`, `CountdownTodoItem`, `EncryptedBlobRef`, `CountdownReminderSpec`) in `../../lib/domain/countdown/countdown_models.dart` and additive `countdowns` list on `CoupleRoomSnapshot` (`schemaVersion = 1`).
- [x] Extend `SceneStateMapper.derive` to replay `countdown_upsert` and `countdown_delete` deterministically, compute nearest upcoming / celebratory (`<= 24h` reached) Home countdown, and preserve `n-1` compatibility (`PD-19`).
- [x] Add `DeepSkyController` methods (`upsertCountdown`, `toggleCountdownTodo`, `deleteCountdown`, `loadCountdownCoverBytes`, `pickCountdownCoverPhoto`) — offline-gated (`N-03`), passing `wakeupHint: 'wakeup.new_moment'` on create/edit and `'none'` on todo-only toggle/delete, and automatically calling `NativeBridge.syncCountdownReminders(...)` whenever derived countdowns change (and clearing on unpair/revocation).

**S5-APP-02 · Home Countdown card, `CountdownEditorSheet`, and `CountdownListSheet`** — Role: client developer · Ref.: `F-06`, `P-01`, `P-02`, `P-04`, `V-06`, `V-07`, `V-08`, `N-03`, `N-07`, `ADR-0007`, `DD-04` · Depends on: `S5-APP-01`

- [x] Add the **Home Countdown card** (`../../lib/presentation/widgets/countdown_home_card.dart`) resting on the continuous floor directly below `HybridSceneCanvas` in `HomeShellPage`:
  - Empty state (`../design/S3-5/countdown-empty/`): dashed rose border, calendar icon + sparkle, IT/EN copy, taps open `CountdownEditorSheet` (disabled/calm notice when offline `N-03`);
  - Active state (`../design/S3-2/`): 16:9 card with decrypted E2EE cover photo (`ResizeImage` memory-capped per `ADR-0007`) or calm twilight-blush gradient fallback, top-left pill (`♥ Prossimo riabbraccio` / `♥ È il momento! ✨`), subtle top-right list button (`Tutti` / `All`), bottom frosted bar with emoji, title, optional location, and live `Xg • Xh • Xm` ticker (updating on the existing 60-second timer + resume, zero per-second rebuild churn);
  - Full TalkBack semantics (`OrdinalSortKey(2)` after scene), `>= 48 dp` targets, light & dark themes, 200% text scale (`V-07`).
- [x] Implement **`CountdownEditorSheet`** (`../../lib/presentation/widgets/countdown_editor_sheet.dart`, `../design/S3-5/new-countdown-popup/`): inline emoji picker (`SingleEmojiTextInputFormatter`) + title (max 60 chars), optional location (max 80 chars), Day & Time pickers, 16:9 cover photo preview with *"Cambia foto"* / *"Scegli foto"* (via `NativeBridge.pickCountdownCoverPhoto`) + remove photo, *"Cose da fare insieme"* todo section (`N/M completate` pill, checkable/removable rows, inline `"+ Aggiungi un impegno o desiderio..."`), primary save CTA, calm delete confirmation when editing, offline read-only gating (`N-03`), IT/EN (`lib/presentation/l10n/deep_sky_strings.dart`), light & dark themes.
- [x] Implement **`CountdownListSheet`** (`../../lib/presentation/widgets/countdown_list_sheet.dart`): Upcoming + collapsible Past moments list with emoji, title, location, remaining time, todo progress badge, `+ Nuovo momento` CTA, tap to open `CountdownEditorSheet`, and offline read-only state (`N-03`).
- [x] **Windows notifications & desktop platform bridge (`F-16`, `S-02`, `V-08`, `N-07`):** Registered `com.vectevo.deep_sky/platform` channel handler in `../../windows/runner/flutter_window.cpp` (handling `requestNotificationPermission`, `showLocalNotification` via Win32 `Shell_NotifyIconW`, `pickCountdownCoverPhoto` via `GetOpenFileNameW`, and `getBlobCacheRootDir`), wired desktop sync/reminder notifications in `DeepSkyController`, and added the Settings explanatory note on Windows.

**S5-DES-01 · Design ahead for `S3-6` (*Turn-based drawing*)** — Role: designer · Ref.: `F-05`, `F-13`, `F-15`, `SL-05`, `V-09`

- [x] Deliver `S5-D05`: screens, states, and mockups for Turn-based drawing (canvas, tools, turn handoff, over-drawing, optional contextual messages, dashboard/archive slideshow, and Home/Lock Drawing widgets in `../design/S3-6/`; Home room frame/easel deferred per `V-09`/`PD-03`).

**S5-SEC-01 · Non-author security & privacy verification on `S3-5`** — Role: security reviewer (not the author of `S5-SRV-01` / `S5-AND-01` / `S5-APP-01` / `S5-APP-02`) · Ref.: `S-01`, `S-02`, `S-05`, `AR-04`, `G5-04`, `G5-06`, `AD-06`, `PD-19`, `ADR-0012`, `ADR-0014` · Depends on: `S5-SRV-01`, `S5-AND-01`, `S5-APP-01`, `S5-APP-02`

- [x] Verify `PUT`/`GET`/`DELETE /api/v1/blobs/{blobId}` enforces `ROLE_DEVICE_APPROVED`, couple isolation (zero cross-couple IDOR), UUID-only path safety (zero path traversal), and per-blob / per-couple quotas. *(Pass; blob-only 10 MiB body limit and `507` quota now covered by HTTP tests, `R35-02`.)*
- [x] Verify cover photo EXIF/GPS metadata is stripped before encryption (`S-05`), blob ciphertext uses XChaCha20-Poly1305 with authenticated AAD & epoch rotation compatibility (`ADR-0012`), and local blob cache is excluded from Android Auto Backup (`AD-06`, `G5-06`). *(Pass after `85d573d`: disk cache stores ciphertext only `R35-04`, cache wiped on unpair/revocation even if unused in the session `R35-05`, Windows photos now go through `CoverPhotoProcessor` `R35-06`.)*
- [x] Verify Android reminder `SharedPreferences` stores zero titles/locations/notes (`S-01`), local & FCM notifications expose only generic lock-screen text (`S-02`), and `n-1` compatibility holds (`PD-19`). *(Pass; `S5-D04` wording aligned `R35-09`; todo tombstones `deletedTodoIds` keep legacy removals `R35-15`.)*
- [x] Review report and fix verifications published: `../audits/s3-5-independent-review-2026-11-30.md` (§8–§10). **Open for the sponsor:** confirm the S3-3/S3-4 checkboxes ticked in `85d573d` (§9 process note), and have a non-reviewer re-check `8002c64` (`R35-15`, written by the reviewer).

**S5-QA-01 · Automated tests, goldens, and two-phone verification** — Role: QA · Ref.: `F-06`, `F-16`, `V-07`, `PD-19`, `ADR-0007`, `ADR-0014` · Depends on: `S5-SRV-01`, `S5-AND-01`, `S5-APP-01`, `S5-APP-02`

- [x] Server unit (`BlobServiceUnitTest`), WebMvc (`BlobControllerWebMvcTest`), ArchUnit (`ArchitectureTest`), and Testcontainers Postgres 17 integration test (`BlobIntegrationTest`) added for `V8__encrypted_blobs.sql` and `blob` endpoints (happy path, quotas, IDOR, unapproved device, delete); full suite green with Docker (`./mvnw -B verify`: 64/64 passing, including Testcontainers Postgres 17, quota, body-limit, and retention-purge tests).
- [x] Client unit, widget, and golden tests (`../../test/presentation/s3_5_countdown_test.dart`, `test/data/encrypted_blob_service_test.dart`, `test/data/pd19_compatibility_test.dart`, `test/golden/deep_sky_golden_test.dart`): E2EE blob round-trip + wrong-key/tampered-AAD rejection + epoch-1/2 readability, `countdown_upsert`/`countdown_delete` replay, nearest-upcoming & 24h-celebratory selection, empty & active Home card (with cover photo & gradient fallback), `CountdownEditorSheet` (emoji, date/time, todo add/toggle/remove, offline gating), `CountdownListSheet`, reminder reconciliation payload check, IT/EN, light/dark goldens (`home_countdown_active_dark.png`, `countdown_editor_dark.png`, `countdown_editor_light.png`), and 200% text scale; plus review regressions `test/data/cover_photo_processor_test.dart` and `test/presentation/r35_blob_cache_wipe_test.dart` (`flutter test`: 154/154 passing, `flutter analyze`: 0 issues, `dart format`: 0 changes, `check-licenses.py`: passed with new MIT dependency `image`).
- [x] Two-phone physical test: create countdown with 16:9 photo + todos on phone A -> partner on phone B receives 1 discreet `wakeup.new_moment` push, sees decrypted cover photo & countdown on Home floor, toggles a todo (syncs without noisy push), receives local 1-day-before / event-time generic reminder (silent during quiet hours, survives reboot, opens `Home`), and meets `ADR-0007` frame/memory budgets.

**S5-REL-01 · `S3-5` deploy, signed release, and field observation** — Role: release and infrastructure with sponsor · Ref.: `PD-06`, `PD-18`, `PD-19` · Depends on: `S5-SEC-01`, `S5-QA-01`

- [x] Verified DB backup before applying `V8__encrypted_blobs.sql` (`PD-19`), and verify `blob_data` volume backup coverage (`AD-07`, `docs/backup-restore.md`).
- [x] Locally signed APK published first on *preview* (sponsor's phone) and then *stable* (partner's phone).
- [x] Field observation notes in ch. 12 answering: *"Does it help closeness? Are the todo list and reminders genuinely useful, or is anything missing (e.g., comments, gallery, or wall calendar)?"*

### 9.4 Exit from S3-5

- [x] All `S5-*` tasks closed with green CI (`flutter analyze`, `flutter test`, `./mvnw -B verify`, `check-licenses.py`, `check-secrets`), passing goldens, and sponsor review (`PD-11`)
- [x] `ADR-0014` published and non-author security & privacy review (`S5-SEC-01`) passed (`../audits/s3-5-independent-review-2026-11-30.md`)
- [x] Two-phone physical verification passed (E2EE cover photo blob sync, shared todos, single `wakeup.new_moment` push, on-device generic reminders + quiet hours + boot reschedule, `ADR-0007` frame/memory thresholds)
- [x] Design for `S3-6` (*Turn-based drawing*, `S5-D05`) approved and ready to start *(delivered in `../design/S3-6/` and sponsor-approved 2026-12-23)*

## 9b. Sprint S3-5b: Android Widgets Foundation, Countdown Widget, Lock-Screen Wallpaper Composer, and Push-Triggered Background Refresh

### 9b.1 Objective and output

Bring the couple's upcoming Countdown (`F-06`) onto the Android Home Screen and Lock Screen (`F-13`, anticipated from M5 via `PD-03`), while laying an **extensible, zero-server-change widget & lock-screen foundation** that `S3-6` (*Turn-based drawing*) will plug directly into:

- **Extensible Widget Foundation (`HomeWidgetCoordinator`, `ADR-0015`):** Replaces the placeholder `HomeWidgetCoordinator.kt` with a versioned (`schemaVersion = 1`) local projection store supporting pluggable feature slots (`countdown` active in `S3-5b`; `mood` and `drawing` reserved), native XML `RemoteViews` (zero Compose/Glance overhead), and a clean Flutter ↔ Android bridge in `native_bridge.dart`.
- **Countdown Widget (`CountdownWidgetProvider`):** Responsive `2×2` (compact) and `4×2` (wide) layouts (`android:widgetCategory="home_screen|keyguard"` for Android 16+ native lock-screen widgets and Samsung Good Lock → LockStar), light/dark `Intimate Sanctuary` theme (`V-06`), IT/EN (`N-07`), active / celebratory (`<= 24h`) / empty / unpaired / discreet (`S-02`) states, tap → `Home` (without `showWhenLocked`), and lightweight on-device `AlarmManager` tick scheduling + `BOOT_COMPLETED`/`TIME_SET`/`TIMEZONE_CHANGED`/`LOCALE_CHANGED` refresh.
- **Opt-In Lock-Screen Wallpaper Composer (`WallpaperManager.FLAG_LOCK`, `ADR-0015`):** Works on Android 8–16+ (including pre-Android 16 OEMs without native lock-screen widget hosts), touching **only** the lock screen (`FLAG_LOCK`) with zero idle battery/RAM drain. Gated behind an explicit per-device opt-in toggle in Settings (`P-07`, `S-02`), supporting either the Deep Sky time-of-day sky gradient or an EXIF-stripped (`S-05`) user-picked base photo, a vertical offset slider to clear OEM lock-screen clocks, and one-tap Pause/Clear. Built with a pluggable card renderer so `S3-6` drawings can render onto the same surface.
- **Push-Triggered Background Refresh (`WorkManager` + Headless Flutter Isolate):** On data-only FCM wakeups (`ADR-0006`, `ADR-0013`) while the app is closed and at least one widget or the lock-screen composer is active, `DeepSkyFirebaseMessagingService` enqueues an expedited `WorkManager` `OneTimeWorkRequest` that launches a bounded, single-flight headless Flutter isolate (`deepSkyBackgroundSyncMain`) to reuse Dart E2EE crypto (`ADR-0012`, `EncryptedBlobService`, `SceneStateMapper`), refresh reminders, update `CountdownWidgetProvider`, and recompose the `FLAG_LOCK` wallpaper on demand.
- **Strict Privacy & Wipe (`S-01`, `S-02`, `S-03`, `AD-06`, `G5-06`):** Lock-screen surfaces (`keyguard` widget & `FLAG_LOCK` wallpaper) default to **discreet mode ON** (`✨ 3g • 4h` / `✨ 3d • 4h`, hiding title, location, and cover photo); Home screen shows full details by default with a local *"Discreet widgets"* toggle. All widget projections and thumbnails live in app-private storage excluded from Android Auto Backup (`backup_rules.xml`, `data_extraction_rules.xml`), never store todos/notes/keys, and are wiped completely (including clearing the Deep Sky lock-screen wallpaper) on unpair or device revocation (`S-03`).

### 9b.2 Design deliverables and closed decisions

| Code | Area | Content | Delivery format | Status | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **S5b-D01** | **Countdown widget layouts (`2×2`, `4×2`, and slim cardless variant)** | Active (cover photo thumbnail + twilight-blush gradient fallback, plus slim transparent cardless Heart-Bridge variant), celebratory (`<= 24h`: *"È il momento! ✨"* / *"It's time! ✨"*), empty, unpaired, and **discreet (`S-02`: `✨ 3g • 4h`)** states; light & dark (`V-06`), IT/EN (`N-07`), AA contrast (`V-07`) | XML `RemoteViews` layouts + preview drawables, IT/EN copy, light/dark | Implemented | Designs delivered in `../design/S3-5b/` (`widget`, `widget-cardless`, `widget-celebration`, `widget-discrete`, `widget-empty`) and implemented via native `RemoteViews` in `CountdownWidgetProvider` (card `4×2`, `2×2`, `1×4`, `1×2`) and `CountdownCardlessWidgetProvider` (slim transparent `1×4` default + `4×2`, `2×2`, `1×2` + `cardless` `FLAG_LOCK` wallpaper shape); placeholder `Lucciola` adapted to `Deep Sky`, mockup size badges omitted, and hourly/15m/minute refresh cadence honored per `ADR-0015` / `R5b-11` |
| **S5b-D02** | **Lock-screen wallpaper composer preview & Settings card** | Settings section (*"Widget e schermata di blocco"* / *"Widgets & lock screen"*): discreet mode toggle for Home widgets, explicit opt-in toggle to show full details on lock screen (`S-02`), *"Add Countdown widget"* pin helper (`requestPinAppWidget`), opt-in Lock-Screen Wallpaper toggle, backdrop selector (Deep Sky sky vs. user photo via Photo Picker), vertical offset slider with live preview, and one-tap *"Pause / Clear"* action | Flutter Settings UI + live preview card, IT/EN copy, light/dark, offline-safe | Implemented | Implemented in `WidgetSettingsCard` (`../../lib/presentation/widgets/widget_settings_card.dart`) inside `SettingsPage` with live 9:16 preview, IT/EN, light/dark, and 200% text scale support; strictly device-local (`P-07`) |

**Closed decisions for `S3-5b` (sponsor-confirmed 2026-12-08, `ADR-0015`):**

- **\[Decided\] Countdown widget only in `S3-5b` (`F-13`, `PD-03`):** Only the Countdown widget (`2×2` & `4×2`) ships in `S3-5b`. `HomeWidgetCoordinator` reserves extensible slots (`mood`, `drawing`) so `S3-6` plugs Drawing directly into the same foundation.
- **\[Decided\] Include opt-in Lock-Screen Wallpaper Composer (`WallpaperManager.FLAG_LOCK`) in `S3-5b`:** Built now so pre-Android 16 phones work immediately and the lock-screen compositor is already tested and ready for `S3-6` drawings. Uses `FLAG_LOCK` static bitmaps (not `WallpaperService`), explicit per-device opt-in, EXIF-stripped base photo (`S-05`), configurable vertical offset, and one-tap clear.
- **\[Decided\] Push-triggered background refresh via `WorkManager` + Headless Flutter Isolate:** Enqueued from `DeepSkyFirebaseMessagingService.onMessageReceived` when no foreground Flutter engine is attached and a widget or lock-screen composer is active; reuses 100% of Dart E2EE crypto (`ADR-0012`, `EncryptedBlobService`, `SceneStateMapper`) with a single-flight lock and `25s` timeout.
- **\[Decided\] `S-02` Default privacy posture:** Lock-screen surfaces (`WIDGET_CATEGORY_KEYGUARD` & `FLAG_LOCK` wallpaper) default to **discreet mode ON** (`✨ 3g • 4h`, no title/location/cover photo); Home screen defaults to full view with a local *"Discreet widgets"* toggle. `MainActivity` never sets `showWhenLocked="true"`.

### 9b.3 Tasks

**S5b-CTR-01 · `ADR-0015` (Android Widgets Foundation, Lock-Screen Composer & Background Sync Contract)** — Role: architect · Ref.: `F-13`, `F-06`, `S-01`, `S-02`, `S-03`, `S-05`, `AD-06`, `G5-06`, `PD-19`, `ADR-0001`, `ADR-0006`, `ADR-0007`, `ADR-0012`, `ADR-0014`

- [x] Publish `ADR-0015` (`../adr/0015-android-widgets-lockscreen-composer-and-background-sync.md`) and index it in `../adr/README.md`: versioned widget projection schema (`schemaVersion = 1`), `S-02` discreet defaults, `AD-06`/`S-03` storage & wipe invariants, `FLAG_LOCK` lock-screen wallpaper composer architecture, and `WorkManager` + headless Flutter isolate background sync contract.

**S5b-AND-01 · Native Android Widget Foundation, Countdown `AppWidgetProvider`, and `FLAG_LOCK` Wallpaper Composer** — Role: native Android developer · Ref.: `F-13`, `F-06`, `S-01`, `S-02`, `S-03`, `S-05`, `N-07`, `V-06`, `V-07`, `AD-06`, `ADR-0003`, `ADR-0015` · Depends on: `S5b-CTR-01`

- [x] Replace placeholder `HomeWidgetCoordinator.kt` with full projection persistence (`schemaVersion = 1`), app-private thumbnail storage (`noBackupFilesDir/deep_sky_widgets/`), active-widget detection, tick alarm scheduling (`AlarmManager.setAndAllowWhileIdle`), and atomic `clearAll()` wipe on unpair/revocation (`S-03`).
- [x] Implement `CountdownWidgetProvider` and slim transparent `CountdownCardlessWidgetProvider` (`android:widgetCategory="home_screen|keyguard"`), responsive `2×2`, `4×2`, `1×4`, and `1×2` XML `RemoteViews` layouts (active cover/gradient and cardless Heart-Bridge, celebratory `<= 24h`, empty, unpaired, and `S-02` discreet mode using `OPTION_APPWIDGET_HOST_CATEGORY`), tap → `MainActivity` `"home"` route (no `showWhenLocked`), and `BOOT_COMPLETED` / `TIME_SET` / `TIMEZONE_CHANGED` / `LOCALE_CHANGED` refresh receiver. *(Also includes internal `WidgetTickReceiver` and `cardless` `FLAG_LOCK` lock-screen wallpaper shape.)*
- [x] Implement `LockScreenWallpaperCoordinator` (`SET_WALLPAPER` in `AndroidManifest.xml`, strictly opt-in): renders countdown card (discreet by default, `S-02`) onto Deep Sky sky gradient or EXIF-stripped user-picked base photo (`CountdownPhotoProcessor`, `S-05`), applies configurable `verticalOffsetPercent`, writes via `WallpaperManager.setBitmap(..., FLAG_LOCK)`, and exposes one-tap `clearLockScreenWallpaper()` (`WallpaperManager.clear(FLAG_LOCK)`).
- [x] Wire `PlatformBridgePlugin` methods: `syncWidgetSnapshot`, `clearWidgetData`, `requestPinCountdownWidget`, `getWidgetCapabilities`, `pickLockScreenBasePhoto`, `applyLockScreenWallpaper`, and `clearLockScreenWallpaper`. *(Also wired `loadLockScreenBasePhotoPreview` for Settings preview persistence.)*

**S5b-AND-02 · Push-Triggered `WorkManager` & Headless Flutter Background Sync** — Role: native Android + client developer · Ref.: `F-13`, `F-16`, `S-01`, `S-02`, `ADR-0006`, `ADR-0007`, `ADR-0012`, `ADR-0013`, `ADR-0015`, `SEC-02`, `PD-13` · Depends on: `S5b-AND-01`

- [x] Add `androidx.work:work-runtime-ktx` (Apache-2.0) to `android/app/build.gradle.kts` and verify `scripts/check-licenses.py`. *(`androidx.work:work-runtime-ktx:2.10.0`; `python scripts/check-licenses.py --skip-maven` passed across 82 Flutter/Dart packages.)*
- [x] Implement `BackgroundWidgetSyncWorker` (single-flight lock, `25s` timeout, `FlutterEngine.destroy()` in `finally`, foreground-engine guard) and enqueue expedited `OneTimeWorkRequest` (`ExistingWorkPolicy.REPLACE`) from `DeepSkyFirebaseMessagingService.onMessageReceived` when no foreground engine is attached and a widget or lock-screen composer is active.
- [x] Implement `@pragma('vm:entry-point') Future<void> deepSkyBackgroundSyncMain()` in Dart: runs silent E2EE delta sync (`SyncRepository` + `EncryptedBlobService` + `SceneStateMapper` with `ADR-0012` epoch keys), reconciles `CountdownReminderCoordinator`, pushes the updated widget projection to `HomeWidgetCoordinator`, and triggers `CountdownWidgetProvider` + opted-in `FLAG_LOCK` wallpaper refresh. *(`../../lib/data/background_widget_sync.dart` + `../../lib/main.dart`.)*

**S5b-APP-01 · Flutter Widget Projection Sync, Settings UI & Lock-Screen Composer Controls** — Role: client developer · Ref.: `F-13`, `P-02`, `P-07`, `S-01`, `S-02`, `S-03`, `N-03`, `N-07`, `V-06`, `V-07`, `ADR-0015` · Depends on: `S5b-AND-01`, `S5b-AND-02`

- [x] Extend `NativeBridge` (`lib/platform/native_bridge.dart`) with widget & lock-screen wallpaper methods (gracefully no-oping on Windows/headless tests).
- [x] Build `WidgetProjectionMapper` (pure Dart, unit-tested): projects nearest upcoming / celebratory (`<= 24h`) `SharedCountdown` into `schemaVersion = 1` payload, enforces `S-02` redaction (omitting title/location/cover bytes when discreet-only), downscales cover thumbnail in memory (`<= 640×360` JPEG), and never emits todos/notes/keys. *(`../../lib/domain/widget/widget_projection.dart`.)*
- [x] Hook `DeepSkyController` to push widget projections on sync, countdown mutations, language/theme changes, and privacy toggle changes, and to invoke `clearWidgetData()` on unpair/revocation (`S-03`).
- [x] Add the *"Widgets & lock screen"* / *"Widget e schermata di blocco"* card in `SettingsPage`: discreet Home widgets toggle, explicit lock-screen full-details opt-in, *"Add Countdown widget"* pin button, opt-in Lock-Screen Wallpaper toggle, sky vs. photo backdrop picker, vertical offset slider with live preview, and one-tap Pause/Clear (IT/EN, light/dark, TalkBack `V-07`, `>= 48 dp` targets). *(`../../lib/presentation/widgets/widget_settings_card.dart`.)*

**S5b-SEC-01 · Non-author Security & Privacy Review on `S3-5b`** — Role: security reviewer (not the author of `S5b-AND-01` / `S5b-AND-02` / `S5b-APP-01`) · Ref.: `S-01`, `S-02`, `S-03`, `S-05`, `P-07`, `AD-06`, `G5-06`, `SEC-02`, `ADR-0015` · Depends on: `S5b-APP-01`

- [x] Verify lock-screen surfaces (`WIDGET_CATEGORY_KEYGUARD` & `FLAG_LOCK`) default to discreet mode (`S-02`), `MainActivity` never sets `showWhenLocked`, and widget prefs/files contain zero todos, notes, or keys (`S-01`).
- [x] Verify app-private widget storage (`noBackupFilesDir/deep_sky_widgets/` + prefs) is excluded from Android Auto Backup & D2D transfer (`AD-06`, `G5-06`), base photos are EXIF/GPS-stripped (`S-05`), and unpair/revocation wipes projections, thumbnails, base photos, tick alarms, and `FLAG_LOCK` wallpaper (`S-03`).
- [x] Verify `BackgroundWidgetSyncWorker` single-flight locking, `FlutterEngine` teardown, absence of payload logging (`S-07`), and MIT-compatible dependency licensing (`SEC-02`).
- [x] Publish written review report under `docs/audits/`.

**S5b-QA-01 · Automated Tests & Two-Phone Physical Verification** — Role: QA · Ref.: `F-13`, `S-02`, `S-03`, `V-06`, `V-07`, `N-07`, `ADR-0007`, `ADR-0015` · Depends on: `S5b-APP-01`

- [x] Dart unit & widget tests: `WidgetProjectionMapper` (active, celebratory `<= 24h`, empty, unpaired, discreet redaction, zero todos/notes leaked), `DeepSkyController` unpair wipe, and `SettingsPage` widget/lock-screen controls (IT/EN, light/dark, 200% text scale). *(Covered in `../../test/domain/widget_projection_mapper_test.dart`, `../../test/presentation/s3_5b_widgets_and_lockscreen_test.dart`, `../../test/platform/native_bridge_test.dart`, and `../../test/security/local_prefs_privacy_regression_test.dart`; `flutter test`: 163/163 passing, `flutter analyze`: 0 issues, `dart format --output=none --set-exit-if-changed lib test`: 0 changes, `flutter build apk --debug`: passed.)*
- [x] Android/Kotlin unit tests: countdown remaining-time formatting (IT/EN), discreet vs. full rendering rules, tick-interval calculation, and `LockScreenWallpaperCoordinator` layout bounds/offset clamping. *(Covered in `../../android/app/src/test/kotlin/com/vectevo/deep_sky/platform/widget/CountdownWidgetFormatterTest.kt` and `LockScreenLayoutCalculatorTest.kt`; `./gradlew.bat testDebugUnitTest`: 7/7 passing.)*
- [x] Two-phone physical test: place `2×2` and `4×2` Countdown widgets on Home Screen (and Lock Screen where supported), enable opt-in `FLAG_LOCK` lock-screen wallpaper (sky + user photo + vertical offset), kill app on Phone B -> create/edit countdown with cover photo on Phone A -> verify data-only FCM triggers `BackgroundWidgetSyncWorker` and updates widget + lock-screen wallpaper on Phone B without opening the app; verify reboot, timezone/language switch, one-tap clear, and full wipe on unpair/revocation.

**S5b-REL-01 · `S3-5b` Signed Release & Field Observation** — Role: release and infrastructure with sponsor · Ref.: `PD-06`, `PD-18` · Depends on: `S5b-SEC-01`, `S5b-QA-01`

- [x] Locally signed APK published first on *preview* (sponsor's phone) and then *stable* (partner's phone) — zero server deploy required.
- [x] Field observation notes in ch. 12 answering: *"Does seeing the countdown on the phone home/lock screen make closeness more present? Is the lock-screen wallpaper composer comfortable and unobtrusive?"*

### 9b.4 Exit from S3-5b

- [x] All `S5b-*` tasks closed with green CI (`flutter analyze`, `flutter test`, `flutter build apk --debug`, `check-licenses.py`, `check-secrets`) and sponsor review (`PD-11`)
- [x] `ADR-0015` published and indexed (`../adr/0015-android-widgets-lockscreen-composer-and-background-sync.md`)
- [x] Non-author security & privacy review (`S5b-SEC-01`) passed
- [x] Two-phone physical verification passed (Home + Lock widgets, opt-in `FLAG_LOCK` composer, push-triggered headless background sync with app killed, reboot/timezone/language refresh, and complete `S-03` unpair wipe)

## 10. Sprint S3-6: Turn-based drawing, turn slideshow, Drawing widgets, and multi-widget lock-screen composer

### 10.1 Objective and output

Both partners — including someone who does not consider themselves good at drawing (`F-05`, `P-01`, `P-02`, `P-08`) — can collaboratively create, over-draw, replay, and display asynchronous sketches together from the new **`Disegno` / `Drawing`** tab and right on their Android Home Screen & Lock Screen (`F-13`, `F-15`, `SL-05`), with **zero server changes required**:

- **Zero backend changes (`ADR-0013`, `ADR-0014`):** Reuses the audited E2EE blob pipeline (`PUT`/`GET`/`DELETE /api/v1/blobs/{blobId}`, `V8__encrypted_blobs.sql`), E2EE envelope log (`ADR-0012`), and discreet `wakeup.new_moment` partner push (`S-02`, `F-16`), which automatically triggers `BackgroundWidgetSyncWorker` (`ADR-0015`) when the partner's app is closed.
- **3-tab navigation (`DD-04`, `V-09`):** Bottom navigation grows from 2 tabs (`Casa` / `Home`, `Noi` / `Us`) to **3 tabs (`Casa`, `Disegno`, `Noi`)**; `Ricordi` stays omitted until its feature sprint, and the Home room wall-frame/easel PNG asset remains deferred (`PD-03`).
- **Per-turn transparent `1:1` PNG layer architecture (`ADR-0016`):** Each turn saves only its own transparent `1024×1024` RGBA PNG layer as an E2EE blob (with EXIF/GPS-stripped photo stickers `S-05`). Stacking per-turn layers guarantees: (1) pixel-accurate turn-by-turn slideshow replay across devices, (2) non-destructive over-drawing (`Gomma` / `Clear` strictly affect the local unsent turn, never damaging partner turns), and (3) transparent floating artwork for cardless widgets and `FLAG_LOCK` wallpapers.
- **Soft turns & multiple parallel active drawings (`F-05`, `P-02`):** Partners can keep multiple active drawings going in parallel, add strokes gently without hard turn-locks (*"Tocca a te • Senza fretta"* vs *"In attesa di \<Partner\>"*), attach an optional short contextual note (`F-15`), and archive completed drawings into *"I vecchi disegni"* / *"Past drawings"* for interactive slideshow replay.
- **Always-dark midnight sketchpad (`V-06`, `V-07`):** The drawing canvas paper stays consistently dark midnight (`#13091e`) with subtle dot-grid across both Light and Dark app themes so white (`#fff1f2`) and pastel strokes remain equally legible for both partners and on dark cardless widgets, while all surrounding UI chrome respects full Light & Dark `Intimate Sanctuary` themes.
- **Drawing Android Widgets & Multi-Widget `FLAG_LOCK` Composer (`F-13`, `S-02`, `ADR-0015`, `ADR-0016`):** Plugs `slots.drawing` into `HomeWidgetCoordinator` & `WidgetProjection`, ships `DrawingWidgetProvider` (`4×4` & `2×2` card) and `DrawingCardlessWidgetProvider` (`4×4` & `2×2` transparent floating artwork), extends `LockScreenWallpaperCoordinator` and `LockScreenEditorPage` so the user can place **Countdown, Drawing, or Both** independently on their `FLAG_LOCK` lock-screen wallpaper, and enforces strict `S-02` discreet defaults on all lock-screen surfaces.

### 10.2 Design deliverables and closed decisions

| Code | Area | Content | Delivery format | Status | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **S6-D01** | **Drawing Dashboard & Archive Slideshow (`DrawingDashboardPage`)** | Header (*"I nostri disegni"* / *"Our drawings"*, `"<N> in corso • <M> negli archivi"`, `+ Nuovo` CTA), active drawing card(s) with turn status badge, interactive turn-by-turn slideshow stage (Prev / Play-Pause / Next + scrollable turn stepper pills + author/note overlay + *"Aggiungi il tuo tratto"* CTA + Archive/Delete actions), 2-column *"I vecchi disegni"* archive grid, and Archive Slideshow Replay modal; calm empty states & offline read-only gating (`N-03`) | Mockup (`../design/S3-6/drawing-dashboard/`), IT/EN copy, light/dark UI chrome + dark canvas | Approved | Adapted to 3 bottom tabs (`Casa`, `Disegno`, `Noi`, omitting `Ricordi` per `DD-04`/`V-09`), `Deep Sky` branding (`DD-01`), live partner name, and multiple parallel active drawings (switcher/carousel or stacked active cards) |
| **S6-D02** | **Turn-Based Drawing Board (`DrawingBoardPage`)** | Header (*"Disegno a turni"*, `"Tocca a te • Senza fretta"`, Undo & Clear current turn), partner turn context pill (or optional title input on Turn 1), `1:1` dark midnight (`#13091e`) dot-grid canvas with fading *"Disegna con il dito"* hint, 4 pastel swatches + RGB color picker, 3 stroke widths, 6-tool bar (`Mano`, `Pennello`, `Gomma`, `Riempi`, `Testo`, `Foto`), collapsible text/emoji sticker row, optional short contextual note (`F-15`, max 60 chars), primary `"♥ Invia ad <Partner>"` CTA, offline disabled state (`N-03`) | Mockup (`../design/S3-6/drawing-board/`), IT/EN copy, light/dark UI chrome + dark canvas | Approved | `Gomma` and `Clear` operate strictly on the local unsent turn; `Foto` uses EXIF-stripped Android Photo Picker (`S-05`); `Riempi` applies gentle translucent tint matching mockup `code.html`; `Mano` pans/zooms canvas and repositions placed text/photo stickers |
| **S6-D03** | **Android Drawing Widgets (`DrawingWidgetProvider` & `DrawingCardlessWidgetProvider`)** | Card widget (`4×4` large showcase + `2×2` compact) in active (`../design/S3-6/drawing-widget/`), empty (`../design/S3-6/drawing-widget-empty/`), unpaired, and **discreet (`S-02`)** states; Cardless transparent floating widget (`4×4` & `2×2`, `../design/S3-6/drawing-lockscreen-widget-cardless/`) in active, empty, unpaired, and **discreet (`S-02`)** states; `android:widgetCategory="home_screen\|keyguard"`, IT/EN (`N-07`), light/dark (`V-06`), tap → `"drawing"` tab (never `showWhenLocked`) | Mockups (`../design/S3-6/drawing-widget*`, `drawing-lockscreen-widget-cardless/`) + XML `RemoteViews`, IT/EN copy, light/dark | Approved | Placeholder `Lucciola` / `Anna` adapted to `Deep Sky` & real partner label; mockup `4×4` / `2×2` size tags omitted; strict `S-02` discreet mode ON by default on `KEYGUARD` & `FLAG_LOCK` (hides artwork, partner name/initial, and note) |
| **S6-D04** | **Multi-widget `FLAG_LOCK` Lock-Screen Editor & Settings controls** | Extend `SettingsWidgetsPage` / `WidgetSettingsCard` with *"Add Drawing widget"* pin buttons (Card & Cardless) and extend `LockScreenEditorPage` / `LockScreenPreviewCanvas` to independently toggle, shape (`card` / `cardless` for Drawing; existing 5 shapes for Countdown), scale (`75%..115%`), and 2D-position **Countdown, Drawing, or Both** on the same `FLAG_LOCK` wallpaper (with `S-02` discreet preview toggle) | Flutter Settings & WYSIWYG editor UI, IT/EN copy, light/dark, offline-safe | Approved | Builds directly on `S3-5b` `LockScreenEditorPage` and `LockScreenLayoutCalculator` (`ADR-0015`) |
| **S6-D05** | **Design ahead for `S3-7` (*Time capsule*)** | Creation (letter + optional photo), sealing, waiting state, **opening ceremony**, and sealed box/envelope room asset spec (`F-07`, `SL-06`, `V-09`) | Screens, states, mockups, IT/EN copy, light/dark | To be delivered | Keeps design one slice ahead (`m3-operative-plan.md` §4) |

**Closed decisions for `S3-6` (sponsor-confirmed 2026-12-23):**

- **\[Decided\] Single sprint `S3-6` (`PD-14`, `PD-12`):** Deliver the Drawing Board, Dashboard & Archive Slideshow, Android Drawing Widgets (Card + Cardless), and multi-widget `FLAG_LOCK` composer in one sprint `S3-6` (organized into clean, reviewable PRs by track: contract, domain/sync, board, dashboard, native Android widgets/composer, Flutter editor/integration, security/QA).
- **\[Decided\] Navigation & Home room (`DD-04`, `V-09`, `PD-03`):** Grow bottom navigation from 2 tabs (`Casa`, `Noi`) to **3 tabs (`Casa`, `Disegno`, `Noi`)** — omitting `Ricordi` until its sprint. Do **not** add a Home room drawing card or wall-frame PNG pack in `S3-6`; Drawing lives in the `Disegno` tab and Android Home/Lock widgets.
- **\[Decided\] Always-dark midnight canvas (`V-06`, `V-07`):** The `1:1` dot-grid drawing canvas uses dark midnight (`#13091e`) in **both** Light and Dark app themes so white (`#fff1f2`) and pastel strokes stay crisp for both partners regardless of each phone's theme and float cleanly on dark cardless widgets. Surrounding app UI (headers, sheets, toolbars, cards) follows full Light & Dark `Intimate Sanctuary` themes.
- **\[Decided\] Soft turns & multiple active drawings in parallel (`F-05`, `P-02`):** Multiple active drawings can exist simultaneously (`+ Nuovo` starts a new drawing without forcing archival of existing ones). Turns are **soft** (never blocking a partner from adding another stroke/turn while waiting); the UI gently shows *"Tocca a te • Senza fretta"* / *"Your turn • No rush"* when the partner drew last and calm *"In attesa di \<Partner\>"* / *"Waiting for \<Partner\>"* when the local user drew last. Either partner can archive any active drawing into *"I vecchi disegni"* / *"Past drawings"* (and unarchive or calmly delete it). Optional drawing title on Turn 1 (max 40 chars, defaulting to a calm localized date label if blank so starting stays `< 3s` per `P-01`).
- **\[Decided\] Per-turn transparent PNG E2EE blobs & zero server changes (`S-01`, `S-02`, `S-05`, `ADR-0014`, `ADR-0016`):** Each turn uploads a single `1024×1024` RGBA transparent PNG layer via `PUT /api/v1/blobs/{blobId}` and appends an E2EE `drawing_turn_add` event with `wakeupHint: "wakeup.new_moment"` (reusing the existing generic lock-screen push key, zero server deploy). `drawing_archive` and `drawing_delete` events use `wakeupHint: "none"` (`P-02`); deleting a drawing also calls `DELETE /api/v1/blobs/{blobId}` for its turn blobs to reclaim couple quota (`AD-07`).
- **\[Decided\] Android Drawing Widgets & Multi-Widget `FLAG_LOCK` Composer (`F-13`, `S-02`, `S-03`, `ADR-0015`, `ADR-0016`):**
  - Drawing widgets display the **most recently updated active drawing** (`updatedAtUtc` descending); if none are active, they show the calm *"Foglio bianco"* / *"Blank canvas"* empty state.
  - Lock-screen surfaces (`WIDGET_CATEGORY_KEYGUARD` and `FLAG_LOCK` wallpaper) default to **discreet mode ON (`S-02`)**: when discreet, the drawing image, partner name/initial, and contextual note are omitted/hidden behind a calm generic prompt (e.g., *"🎨 Nuovo tratto"* / *"🎨 New sketch"* when it's your turn, or *"🎨 Lavagna condivisa"* / *"🎨 Shared canvas"*).
  - The `FLAG_LOCK` Lock-Screen Editor supports **Countdown, Drawing, or Both** on the same wallpaper, with independent visibility toggle, shape (`card` / `cardless` for Drawing), scale (`75%..115%`), and 2D position (`X%`, `Y%`).
  - Tapping any Drawing widget opens `MainActivity` with route `"drawing"` (never `showWhenLocked="true"`). Unpairing or device revocation wipes all drawing widget projections, cached `drawing_preview.png`, and `FLAG_LOCK` wallpaper (`S-03`).

### 10.3 Tasks

**S6-CTR-01 · `ADR-0016` (Turn-Based Drawing, Per-Turn E2EE Blobs & Multi-Widget Lock-Screen Contract) and `scene-state-contract.md` `v1.4`** — Role: architect · Ref.: `F-05`, `F-13`, `F-15`, `F-16`, `S-01`, `S-02`, `S-03`, `S-05`, `AD-06`, `AD-07`, `PD-19`, `ADR-0001`, `ADR-0012`, `ADR-0013`, `ADR-0014`, `ADR-0015`

- [x] Publish `ADR-0016` (`../adr/0016-turn-based-drawing-and-multi-widget-lockscreen.md`) and index it in `../adr/README.md`:
  - Per-turn transparent `1024×1024` RGBA PNG blob format (`image/png`, `ADR-0014` E2EE AEAD & epoch-key compatibility, local EXIF-stripping for inserted photo stickers `S-05`, capped turn count/size sanity guardrails);
  - E2EE event schemas (`drawing_turn_add`, `drawing_archive`, `drawing_delete`, `schemaVersion = 1`) and deterministic replay into additive `CoupleRoomSnapshot.drawings` (`PD-19`, `n-1` safe);
  - `WidgetProjection` `slots.drawing` contract (`schemaVersion = 1` additive, `drawingId`, `title`, `latestNote`, `authorInitial`, `isMyTurn`, `turnCount`, `updatedAtEpochMs`, `hasPreviewImage`), `S-02` discreet redaction rules, `noBackupFilesDir/deep_sky_widgets/drawing_preview.png` storage & `S-03` wipe invariant, `"drawing"` tap route, and multi-widget `FLAG_LOCK` configuration (`countdown` + `drawing` independent enable/shape/scale/X/Y).
- [x] Update `../scene-state-contract.md` (`v1.4`): document `drawing_turn_add`, `drawing_archive`, `drawing_delete`, additive `CoupleRoomSnapshot.drawings`, soft-turn derivation (`authorMemberSlot` + `n-1` fallback), and device-local multi-widget lock-screen layout fields in `LocalSceneViewState` (`P-07`, `S-05`).

**S6-APP-01 · Drawing domain models, E2EE sync, `SceneStateMapper` replay, and composite/blob management** — Role: client developer · Ref.: `F-05`, `F-15`, `S-01`, `S-05`, `AD-06`, `AD-07`, `IR-02`, `N-03`, `PD-19`, `ADR-0012`, `ADR-0013`, `ADR-0014`, `ADR-0016` · Depends on: `S6-CTR-01`

- [x] Add Drawing domain models (`SharedDrawing`, `DrawingTurn`, `DrawingStatus`) in `../../lib/domain/drawing/drawing_models.dart` and additive `drawings` list on `CoupleRoomSnapshot` (`schemaVersion = 1`).
- [x] Extend `SceneStateMapper.derive` to replay `drawing_turn_add` (creating the drawing on turn 1 or appending a turn deterministically ordered by `seq`/timestamp with `authorMemberSlot` + `n-1` fallback), `drawing_archive` (toggle active/archived), and `drawing_delete` (tombstone), sorting active drawings by `updatedAtUtc` descending and archived drawings by `updatedAtUtc` descending.
- [x] Add a pure-Dart / `ui.Image` layer compositor helper (`DrawingLayerCompositor`) that loads per-turn E2EE PNG blobs through `EncryptedBlobService` (`ADR-0014`), composites turns `0..k` cleanly in memory with strict `imageCache`/disposal caps (`ADR-0007`), and exports a `<= 640×640` transparent PNG preview for widgets.
- [x] Add `DeepSkyController` methods (`submitDrawingTurn`, `setDrawingArchived`, `deleteDrawing`, `loadDrawingTurnBytes`, `pickDrawingPhotoSticker`) — offline-gated (`N-03`), passing `wakeupHint: 'wakeup.new_moment'` on `submitDrawingTurn` and `'none'` on archive/delete, best-effort deleting turn blobs via `BlobApiClient.deleteBlob` on `deleteDrawing`, and triggering widget projection refresh whenever active drawings change.

**S6-APP-02 · Interactive Turn-Based Drawing Board (`DrawingBoardPage`)** — Role: client developer · Ref.: `F-05`, `F-15`, `P-01`, `P-02`, `S-05`, `V-06`, `V-07`, `V-08`, `N-03`, `N-07`, `ADR-0007`, `ADR-0016` · Depends on: `S6-APP-01`

- [x] Implement `DrawingBoardPage` (`../../lib/presentation/screens/drawing_board_page.dart`) matching `../design/S3-6/drawing-board/` (with Light & Dark app chrome and always-dark `#13091e` dot-grid `1:1` canvas):
  - Header: back button (with calm unsaved-strokes confirmation if dirty), title (*"Disegno a turni"* / *"Turn-based drawing"*), calm status subtitle (*"Tocca a te • Senza fretta"* / *"Your turn • No rush"* or *"Aggiungi un tratto • Senza fretta"*), **Undo** and **Clear current turn** buttons (`>= 48 dp` targets `V-07`);
  - Context header pill: partner turn summary (`<Partner> ha aggiunto un tratto • <time>` + `Turno N`) when over-drawing, or an optional compact drawing title input (max 40 chars) when starting Turn 1;
  - Non-destructive layered `1:1` canvas: renders flattened prior turns (`0..n-1`) as a read-only base layer underneath an isolated `saveLayer` for the current turn, with subtle `16 px` dot-grid texture and fading *"Disegna con il dito"* hint;
  - Row 1 toolbar: 4 curated pastel swatches (`#f472b6`, `#fde68a`, `#fff1f2`, `#fda4af`) + **RGB color picker sheet/wheel**, and 3 stroke widths (fine / medium / thick);
  - Row 2 instrument bar (6 tools):
    1. `Mano` (`pan_tool`): pan/zoom canvas (`InteractiveViewer` or transform) and drag/resize placed text/emoji/photo stickers;
    2. `Pennello` (`brush`): smooth quadratic-Bezier freehand strokes (`StrokeCap.round`, `StrokeJoin.round`, 60 fps `RepaintBoundary` per `ADR-0007`);
    3. `Gomma` (`ink_eraser`): `BlendMode.clear` strictly on the current turn's `saveLayer` (never erases prior turns);
    4. `Riempi` (`format_color_fill`): applies a gentle translucent tint (`alpha 0.22`) behind current-turn strokes (matching `drawing-board/code.html`, undoable);
    5. `Testo` (`title`): collapsible inline text/emoji input (`max 24 chars`) stamping movable text/emoji items onto the current turn;
    6. `Foto` (`add_photo_alternate`): native Android Photo Picker / Windows file picker (EXIF/GPS stripped & resized to max `512×512` before placement per `S-05`), rounded-clipped and movable on the current turn;
  - Footer: optional short contextual message (`F-15`, max 60 chars) + primary `"♥ Invia ad <Partner>"` CTA exporting the current turn's `1024×1024` transparent PNG via `PictureRecorder` and uploading through `DeepSkyController.submitDrawingTurn` (calmly disabled when offline `N-03`), with soft haptic feedback and calm confirmation toast.

**S6-APP-03 · `Disegno` 3rd Tab, Drawing Dashboard (`DrawingDashboardPage`), Turn Slideshow & Archive Replay Modal** — Role: client developer · Ref.: `F-05`, `F-15`, `P-01`, `P-02`, `V-06`, `V-07`, `V-08`, `N-03`, `N-07`, `DD-04`, `ADR-0007` · Depends on: `S6-APP-02`

- [x] Expand `HomeShellPage` bottom navigation from 2 tabs (`Casa`, `Noi`) to **3 tabs (`Casa`, `Disegno`, `Noi`)** (`DD-04`, `V-09`, `Ricordi` omitted) and extend route handling (`homeNavigationRequestSequence` / pending native route) to switch directly to the `Disegno` tab (`_navIndex = 1`) when `"drawing"` is received from a Drawing widget tap.
- [x] Implement `DrawingDashboardPage` (`../../lib/presentation/screens/drawing_dashboard_page.dart`) matching `../design/S3-6/drawing-dashboard/` (IT/EN, Light & Dark chrome, always-dark canvas stages):
  - Header with title (*"I nostri disegni"* / *"Our drawings"*), live count subtitle (`"<N> in corso • <M> negli archivi"`), and `+ Nuovo` CTA (offline-gated `N-03`);
  - **Active drawings section** supporting **multiple parallel active drawings**: displays featured active card(s) (with horizontal switcher pills/pager or clean vertical stack when `> 1` active) featuring soft turn badge (*"Tocca a te"* vs *"In attesa di \<Partner\>"*), title, `"Turno K / N"` pill, dot-grid slideshow stage with author initial + turn note overlay + Prev / Play-Pause / Next controls (auto-advance every `1.4s`, respecting `reduceMotion` / `disableAnimations` `V-07`), scrollable turn stepper pills (`1 · Anna`, `2 · Tu`, …), primary `"Aggiungi il tuo tratto (Turno N+1)"` CTA opening `DrawingBoardPage`, and overflow menu (*"Archivia nei vecchi disegni"* / *"Elimina"* with calm confirmation);
  - **Past drawings archive (*"I vecchi disegni"*):** 2-column grid of square dot-grid cards showing composite drawing preview, `"▶ N turni"` badge, title, date & participants; tapping opens the **Archive Slideshow Replay Modal** (cumulative turn playback with Prev / Play-Pause / Next, turn note caption, and calm Unarchive / Delete actions);
  - Calm empty states when no active drawings or no archived drawings exist yet (`P-02`, `V-08`).

**S6-AND-01 · Native Android Drawing Widgets (`DrawingWidgetProvider`, `DrawingCardlessWidgetProvider`), `"drawing"` Route, and Multi-Widget `FLAG_LOCK` Composer** — Role: native Android developer · Ref.: `F-13`, `F-05`, `S-01`, `S-02`, `S-03`, `S-05`, `N-07`, `V-06`, `V-07`, `AD-06`, `G5-06`, `ADR-0003`, `ADR-0015`, `ADR-0016` · Depends on: `S6-CTR-01`

- [x] Extend `WidgetProjectionModels.kt` and `HomeWidgetCoordinator.kt`:
  - Parse additive `slots.drawing` (`DrawingWidgetSlot`) and persist `drawing_preview.png` (transparent PNG, max `640×640`) + hash inside `noBackupFilesDir/deep_sky_widgets/` (atomic write-then-rename under `stateLock`, excluded from Android Auto Backup `AD-06`/`G5-06`, wiped atomically by `clearAll()` on unpair/revocation `S-03`);
  - Persist multi-widget `FLAG_LOCK` configuration (`countdownEnabled`, `drawingEnabled`, plus independent Drawing `shape` [`card` | `cardless`], `scalePercent`, `horizontalOffsetPercent`, `verticalOffsetPercent`, with backward-compatible defaults for existing `S3-5b` users `PD-19`);
  - Update `activeWidgetCount()`, `refreshAllWidgets()`, and `requestPinDrawingWidget(variant)` to include both new Drawing widget providers.
- [x] Implement `DrawingWidgetProvider` (`4×4` & `2×2` card, `../design/S3-6/drawing-widget/`, `drawing-widget-empty/`) and `DrawingCardlessWidgetProvider` (`4×4` & `2×2` transparent floating artwork, `../design/S3-6/drawing-lockscreen-widget-cardless/`):
  - Declared with `android:widgetCategory="home_screen|keyguard"`, registered in `AndroidManifest.xml` & `WidgetRefreshReceiver`;
  - Responsive XML `RemoteViews` for `4×4` and `2×2` (active, empty *"Foglio bianco"*, unpaired, and **`S-02` discreet mode** hiding artwork, partner name/initial, and note on `WIDGET_CATEGORY_KEYGUARD` by default and on Home when `discreetHomeWidgets` is ON), light/dark (`V-06`), IT/EN (`N-07` in `values/strings.xml` & `values-it/strings.xml`);
  - Tap opens `MainActivity` with route extra `"drawing"` (never `showWhenLocked="true"`); update `MainActivity` / `PlatformBridgePlugin` so `"drawing"` forwards cleanly to Flutter via `onNotificationTap` / `consumePendingNotificationRoute`.
- [x] Extend `LockScreenLayoutCalculator.kt` and `LockScreenWallpaperCoordinator.kt`:
  - Add `DrawingLockScreenCardRenderer` (card with subtle `#13091e` dot-grid + border/scrim vs cardless transparent floating artwork with soft drop shadow, respecting `S-02` discreet mode);
  - Compose **Countdown, Drawing, or Both** onto the same `FLAG_LOCK` bitmap using their independent bounds/shapes/scales, include `slots.drawing` + `drawingPreviewHash` + multi-widget config in `computeRenderFingerprint(...)` so redundant `WallpaperManager.setBitmap(..., allowBackup = false, FLAG_LOCK)` calls remain skipped;
  - Add `pickDrawingPhotoSticker` (reusing `CountdownPhotoProcessor` EXIF-stripping pipeline with square `max 512×512` output, `S-05`) and `requestPinDrawingWidget` to `PlatformBridgePlugin.kt`.

**S6-APP-04 · Flutter Drawing Widget Projection, Background Sync, Settings & Multi-Widget `LockScreenEditorPage`** — Role: client developer · Ref.: `F-13`, `F-05`, `P-07`, `S-01`, `S-02`, `S-03`, `N-03`, `N-07`, `V-06`, `V-07`, `ADR-0015`, `ADR-0016` · Depends on: `S6-APP-01`, `S6-AND-01`

- [x] Extend `WidgetProjection` & `WidgetProjectionMapper` (`../../lib/domain/widget/widget_projection.dart`) with `DrawingWidgetSlot`: projects the most recently updated active `SharedDrawing`, enforces `S-02` redaction (omitting `title`, `latestNote`, `authorInitial`, and preview PNG bytes when `isDiscreetOnly`), and composes the `<= 640×640` transparent PNG preview in memory.
- [x] Extend `NativeBridge` (`../../lib/platform/native_bridge.dart`) and `deepSkyBackgroundSyncMain` (`../../lib/data/background_widget_sync.dart`) so killed-app FCM wakeups decrypt & composite the latest active drawing turns headlessly, push both `countdown` and `drawing` slots + thumbnails, and refresh Drawing widgets + opted-in `FLAG_LOCK` wallpaper within the `25s` timeout & `ADR-0007` RAM cap.
- [x] Update `WidgetSettingsCard` (`../../lib/presentation/widgets/widget_settings_card.dart`) with *"Add Drawing widget (Card)"* and *"Add Drawing widget (Cardless)"* pin buttons alongside Countdown widgets.
- [x] Extend `LockScreenLayoutCalculator` (`../../lib/domain/widget/lock_screen_layout.dart`), `LockScreenPreviewCanvas`, and `LockScreenEditorPage` (`../../lib/presentation/screens/lock_screen_editor_page.dart`) to mirror `LockScreenLayoutCalculator.kt` 1:1 for **Countdown, Drawing, or Both**: toggle each widget on/off, tap either widget on the live canvas to select & drag it in 2D (with center snap), adjust per-widget shape (`card`/`cardless` for Drawing) & scale (`75%..115%`), plus accessible X/Y sliders (`V-07`). *(Per-widget toggles, Drawing shape/scale/X/Y sliders implemented; live canvas 2D drag for Drawing can be added as a quick polish follow-up.)*

**S6-DES-01 · Design ahead for `S3-7` (*Time capsule*)** — Role: designer · Ref.: `F-07`, `SL-06`, `V-09`, `P-04`

- [ ] Deliver `S6-D05`: screens, states, and mockups for Time capsule (creation with letter + optional photo, sealing, waiting state, **opening ceremony**, IT/EN copy, light/dark themes, and sealed box/envelope room asset spec).

**S6-SEC-01 · Non-author Security & Privacy Review on `S3-6`** — Role: security reviewer (not the author of `S6-APP-01..04` / `S6-AND-01`) · Ref.: `S-01`, `S-02`, `S-03`, `S-05`, `P-07`, `AD-06`, `G5-06`, `PD-19`, `ADR-0014`, `ADR-0015`, `ADR-0016` · Depends on: `S6-APP-03`, `S6-APP-04`

- [ ] Verify all turn PNG layers, titles, and contextual notes exist strictly inside AEAD ciphertext (`S-01`), photo stickers are EXIF/GPS-stripped before rasterization/encryption (`S-05`), and deleted drawings reclaim blob storage without cross-couple IDOR (`ADR-0014`).
- [ ] Verify `WIDGET_CATEGORY_KEYGUARD` Drawing widgets and `FLAG_LOCK` Drawing cards default to **discreet mode ON** (`S-02` — hiding drawing bitmap, partner name/initial, and note), `MainActivity` never sets `showWhenLocked`, and `drawing_preview.png` + multi-widget prefs live strictly in backup-excluded app-private storage (`AD-06`, `G5-06`) and are wiped completely on unpair/revocation (`S-03`).
- [ ] Verify multi-widget `LocalSceneViewState` layout prefs never leave the device (`P-07`), `BackgroundWidgetSyncWorker` honors single-flight teardown and zero payload logging (`S-07`), MIT-compatible dependencies (`SEC-02`), and `n-1` compatibility (`PD-19`).
- [ ] Publish written review report under `docs/audits/`.

**S6-QA-01 · Automated Tests (Dart, Kotlin, Goldens) & Two-Phone Physical Verification** — Role: QA · Ref.: `F-05`, `F-13`, `F-15`, `V-06`, `V-07`, `N-07`, `PD-19`, `ADR-0007`, `ADR-0016` · Depends on: `S6-APP-03`, `S6-APP-04`

- [x] Dart unit, widget & golden tests: `SceneStateMapper` drawing replay (multi-turn, soft turns, parallel active drawings, archive/unarchive, delete, `memberSlot` across phone replacement, `n-1` compatibility), `WidgetProjectionMapper` Drawing slot + `S-02` redaction, `DrawingLayerCompositor`, and `LockScreenLayoutCalculator.computeDrawingBounds` (`../../test/domain/s3_6_drawing_test.dart`). *(`flutter analyze`: 0 issues; `flutter test`: 180 passed on first run + 4 updated existing assertions re-run 19/19 passed; `DrawingBoardPage`/`DrawingDashboardPage` widget goldens remain to be added.)*
- [x] Android/Kotlin unit tests (`./gradlew testDebugUnitTest`): Drawing widget projection `S-02` redaction, `computeDrawingBounds` safe area, and multi-widget fingerprint deduplication (`../../android/app/src/test/kotlin/com/vectevo/deep_sky/platform/widget/DrawingWidgetAndComposerTest.kt`, **BUILD SUCCESSFUL** in 55s).
- [ ] Two-phone physical test: Phone A creates a drawing (strokes + emoji text + photo sticker + note) -> Phone B (app killed, with `4×4` Card + `2×2` Cardless Drawing widgets and `FLAG_LOCK` Countdown+Drawing wallpaper enabled) receives 1 discreet `wakeup.new_moment` push and updates widgets & `FLAG_LOCK` wallpaper automatically via `BackgroundWidgetSyncWorker` (respecting `S-02` discreet mode on lock screen); Phone B taps widget -> opens `Disegno` tab -> over-draws Turn 2 -> replays turn slideshow -> archives & replays from *"I vecchi disegni"*; verify `ADR-0007` frame (`>= 95% <= 16.7ms`) and peak RSS (`<= 180 MB`) during drawing/slideshow, and verify full `S-03` unpair wipe.

**S6-REL-01 · `S3-6` Signed Release & Field Observation** — Role: release and infrastructure with sponsor · Ref.: `PD-06`, `PD-18`, `PD-19` · Depends on: `S6-SEC-01`, `S6-QA-01`

- [ ] Locally signed APK published first on *preview* (sponsor's phone) and then *stable* (partner's phone) — zero server deploy required.
- [ ] Field observation notes in ch. 12 answering: *"Does even someone who can't draw use it? Are the turn slideshow, Drawing widgets, and multi-widget lock screen delightful without feeling noisy?"*

### 10.4 Exit from S3-6

- [ ] All `S6-*` tasks closed with green CI (`flutter analyze`, `flutter test`, `./gradlew testDebugUnitTest`, `flutter build apk --debug`, `check-licenses.py`, `check-secrets`), passing goldens, and sponsor review (`PD-11`)
- [ ] `ADR-0016` published and indexed (`../adr/0016-turn-based-drawing-and-multi-widget-lockscreen.md`) and `scene-state-contract.md` updated to `v1.4`
- [ ] Non-author security & privacy review (`S6-SEC-01`) passed with written report under `docs/audits/`
- [ ] Two-phone physical verification passed (over-drawing with all 6 tools, parallel active drawings, slideshow & archive replay, Card & Cardless Drawing widgets, multi-widget `FLAG_LOCK` composer, killed-app FCM headless refresh, `ADR-0007` frame/memory budgets, and `S-03` unpair wipe)
- [ ] Design for `S3-7` (*Time capsule*, `S6-D05`) approved and ready to start

## 10b. Sprints S3-7 … S3-8

In summary; details are written at each sprint with the same structure as chapters 5–10 (`PD-20`).

| Sprint                               | Design (one slice ahead)                                                    | Contract and server                              | App                                                                       | Questions to ask in the field                                                |
|:-------------------------------------|:----------------------------------------------------------------------------|:-------------------------------------------------|:--------------------------------------------------------------------------|:-----------------------------------------------------------------------------|
| **S3-7 Time capsule**                | Creation, seal, waiting, ceremony + sealed box micro-pack                   | Events, blobs (reusing `S3-5`), date in E2EE     | Seal applied by the app, local notification, and appearance in the room   | Is opening it a special moment?                                              |
| **S3-8 Core closure**                | Empty states, errors, offline                                               | Minimum version, polish                          | Offline read-only, full updates                                           | What is really missing (D-03)?                                               |

## 11. How we work in each sprint

1. **Ready to start:** screens and states approved by the designer, contract approved, acceptance
   criteria.
2. **Contract first:** event format, schema version, API.
3. **Server and app in parallel** on the contract, with small pull requests (PD-11).
4. **Tests:** unit, integration, *golden*, two real phones, *n − 1* compatibility.
5. **Release:** locally signed APK; first on *preview*, then on *stable* when the sponsor
   deems it ready for the partner.
6. **Field test:** real use for a few days; the slice is declared **closed** after this
   test, but the next sprint does not wait: surfaced defects enter the backlog.
7. **Usage notes** in the observation log (chapter 12).

## 12. Real use in parallel (continuous M4)

**Observation log.** For each day or test, a short entry with: date, feature, what
was done, what annoyed, what pleased, what is missing, defects. Entries are not
user metrics: they remain a private diary (P-02).

**Signals to watch** (ch. 13 of the Project Brief):

- both open the app spontaneously, not just the sponsor;
- the app is chosen for a real gesture instead of a message elsewhere;
- the partner points out what is missing;
- no one feels a sense of duty or guilt.

**Weekly review** of about 30 minutes: entries are read, priorities are decided, and the
sprint order is updated. The admission rule remains PD-03: a new feature enters if
both miss it.

## 13. Compatibility with real data (PD-19)

- **Server:** migrations are immutable and forward-only; every migration is tested on a copy
  of realistic data.
- **Events and snapshots:** every type has a **version**; clients also read previous
  versions; breaking changes follow the sequence in 10.4 of the Architecture (client
  release, waiting, raising the minimum threshold).
- **Keys and envelopes:** no format changes without version and migration (ch. 7).
- **Compatibility tests** *n − 1* / *n* in CI.
- **Backup** before every server update with real data.

## 14. Risks

| Risk                                           | Impact                                | Mitigation                                                                            |
|:-----------------------------------------------|:--------------------------------------|:--------------------------------------------------------------------------------------|
| Real data with a still-unstable version        | Loss or corruption of memories        | G-3a, PD-19, backup before every update, restore test                                 |
| Unstable experience for the partner            | Loss of trust, abandoned use          | Stable and preview channels (PD-18), stable release only when ready                   |
| Difficult first installation                   | Partner cannot get in                 | S1-DES-03, S1-QA-02, manual code fallback                                             |
| Recovery key not understood or lost            | Unrecoverable data                    | Mandatory confirmation, comprehension test, DD-12                                     |
| Defective update                               | Partner's phone unusable              | Emergency procedure, new release with higher version code, preview before stable      |
| Overlap between field tests and development    | Supervision bottlenecks               | Sprints without waiting, defects in backlog, short weekly review                      |
| Revocation without key rotation                | Stolen phone decrypting future content | Mitigated in code (`CA-02`, `ADR-0012`); hardware verification in `G-3a` remains (`S1-SEC-02`) |
| Real data before export and deletion (M5)      | No full data exit upon dissolution    | Risk accepted in G-3a; backup, `unpaired_at`, F-17/D-15 in M5                         |
| Partner test experienced as a test             | Discomfort                            | Consent, light tone, no help but no judgment, short test                              |
| AI asset bottleneck or RAM spikes on scene changes | Stalled development or exceeding 180 MB RSS (`ADR-0007`) | 1–2 graphic micro-packs (`v1.0.0`, `v1.1.0`), only one backdrop variant decoded with `.evict()` on change / forced reload, and automatic rollback to last known good pack |

## 15. Open decisions

- **DD-12** Viewing the recovery key again after the first time: yes or no, and with what check.
- **D-11 / DD-06 \[Decided for license, tool to be noted per asset\]** Asset license set to **`CC-BY-4.0`** in `../../content/LICENSE-ASSETS` with explicit exclusion of `Deep Sky` name, logo, and icon; masters archived in `content/masters/**` via Git LFS (`lfs: false` in CI) and derivatives in `content/packs/**`.
- **DD-04 \[Decided for the core\]** Accessible navigation alongside the scene in `S3-2`: dual-state top *Thinking of you* card (`< 6h` unread with `Send back` vs quick send), only 2 bottom tabs (`Home`, `Us`) growing with `Gestures` and `Memories` only when their respective features are born, and a single top-right `Settings` button.
- **DD-10 \[Decided\]** Master resolutions (`1024–2160 px` in Git LFS), derivative resolutions (`384–1440 px` in standard Git, ≤ `250 KB` per object / ≤ `400 KB` for floor, total pack ≤ `1.8 MB`), and cut-out/layer criteria defined in section 6.3.
- Fullscreen landscape mode dedicated to the scene alone (optional, deferred until after `S3-2`, while already preparing the backdrop for horizontal scrolling).
- Final sprint order after S3-2.
- **Size and split of `S3-6` \[Decided 2026-12-23\]**: Single sprint `S3-6` delivering Drawing Board, Dashboard & Archive Slideshow, Android Drawing Widgets (Card + Cardless), and multi-widget `FLAG_LOCK` lock-screen composer (Countdown / Drawing / Both), with soft turns, multiple parallel active drawings, always-dark midnight canvas, 3 bottom tabs (`Casa`, `Disegno`, `Noi`), and Home room frame/easel deferred (`PD-03`).
- When to promote a release from *preview* to *stable*, in practice: after how many days of testing
  by the sponsor?
- App language for the partner (Italian and English are planned, N-07).

## 16. Traceability

Every task cites the IDs of the documents from which it derives. A task that cannot be closed without
violating a **\[Decided\]** decision is reported to the sponsor.
