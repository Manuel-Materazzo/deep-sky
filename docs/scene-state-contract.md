# Local State and Shared Snapshot Separation Contract (`S2-CTR-02`, `S3-CTR-01`, `S4-CTR-01`, `S5-CTR-01`, `S6-CTR-01`)

**Version:** 1.4 · **Date:** December 23, 2026 · **References:** `AR-03`, `AR-07`, `TC-05`, `P-01`, `P-02`, `P-03`, `P-04`, `P-07`, `S-01`, `S-02`, `S-05`, `N-07`, `F-02`, `F-03`, `F-04`, `F-05`, `F-06`, `F-13`, `F-15`, `F-16`, `IR-02`, `PD-19`, `ADR-0013`, `ADR-0014`, `ADR-0015`, `ADR-0016`

This document formalizes the boundary between what belongs to the couple's shared state (synchronized over E2EE) and what must remain **exclusively local to the individual device**.

---

## 1. `CoupleRoomSnapshot` (shared couple state, `schemaVersion = 1`)

Contains exclusively shared objective artifacts and states of the couple, deterministically derivable from the log of encrypted envelopes (`EncryptedEnvelope`).

**Current implementation (`S3-2` / `S3-3`):** the snapshot is **derived locally** on each device by `SceneStateMapper` from the decrypted envelopes and is **never uploaded** to the server or stored there. Any future decision to synchronize it (for example derived pet state under `S-01`) must go through an E2EE envelope with its own version (`PD-19`) and must keep the forbidden-field list below (`IR-08`, `audits/s3-2-independent-review-2026-11-22.md`).

```json
{
  "schemaVersion": 1,
  "coupleId": "<uuid>",
  "lastEventSeq": 42,
  "latestThought": {
    "envelopeId": "<uuid>",
    "seq": 42,
    "authorDeviceId": "<uuid>",
    "authorMemberSlot": "A",
    "createdAtUtc": "2026-11-21T17:30:00Z",
    "note": "Un caffè insieme?"
  },
  "todayMoods": {
    "A": {
      "envelopeId": "<uuid>",
      "seq": 43,
      "authorDeviceId": "<uuid>",
      "authorMemberSlot": "A",
      "createdAtUtc": "2026-11-28T18:10:00Z",
      "presetKey": "peaceful",
      "emoji": "🌸"
    }
  },
  "countdowns": [
    {
      "countdownId": "<uuid>",
      "title": "Riabbraccio in stazione",
      "emoji": "🚂",
      "location": "Stazione Centrale di Bologna",
      "targetAtUtc": "2026-12-21T17:30:00Z",
      "coverBlob": {
        "blobId": "<uuid>",
        "keyEpoch": 1,
        "nonceBase64": "<base64url-24-bytes>",
        "sha256Ciphertext": "<64-hex>",
        "mimeType": "image/jpeg",
        "sizeBytes": 148320
      },
      "todos": [
        {
          "id": "<uuid>",
          "text": "Prendere i biglietti del treno",
          "done": true,
          "updatedAtUtc": "2026-11-29T18:00:00Z"
        }
      ],
      "updatedAtUtc": "2026-11-29T18:05:00Z",
      "authorDeviceId": "<uuid>",
      "authorMemberSlot": "A",
      "seq": 44
    }
  ]
}
```

Per `ADR-0013` (`IR-02`), decrypted event payloads and derived artifacts (`latestThought`, `todayMoods`, `countdowns`) carry the optional `authorMemberSlot` (`"A"` or `"B"`) alongside `authorDeviceId` so authorship survives phone replacement (`F-20`).

### `mood_of_the_day` E2EE Event Payload (`S4-CTR-01`, `F-04`)

Encrypted inside `DecryptedEnvelopePayload` (`schemaVersion = 1`, `eventType = "mood_of_the_day"`), uploaded with `wakeupHint: "wakeup.new_moment"` (`ADR-0013`, `S-02`, `F-16`):

```json
{
  "presetKey": "peaceful | cuddly | low_energy | reflective | radiant | fragile | custom",
  "emoji": "🌸",
  "customLabel": "Sognante"
}
```

- `customLabel` is present **only** when `presetKey == "custom"` and is trimmed to **at most 12 characters** (no note / free-form message field per `P-01`).
- **Local calendar day rule (`P-02`, `S-05`):** `todayMoods` contains at most the latest `mood_of_the_day` event per partner (`memberSlot`, with `n-1` `deviceId` fallback) whose `createdAtClient.toLocal()` falls on the device's current local calendar date (`YYYY-MM-DD`). Older mood events stay preserved in the encrypted event log for potential future views (e.g., a mood calendar), while Home quietly resets at local midnight via the existing 60-second / `AppLifecycleState.resumed` refresh.
- **Backward compatibility (`PD-19`):** `todayMoods` is additive within `schemaVersion = 1`, and `n-1` clients safely ignore unknown `eventType` values.

### `countdown_upsert` and `countdown_delete` E2EE Event Payloads (`S5-CTR-01`, `F-06`, `ADR-0014`)

Encrypted inside `DecryptedEnvelopePayload` (`schemaVersion = 1`):

- **`eventType = "countdown_upsert"`:**
  ```json
  {
    "countdownId": "<uuid>",
    "title": "Riabbraccio in stazione",
    "emoji": "🚂",
    "location": "Stazione Centrale di Bologna",
    "targetAtUtc": "2026-12-21T17:30:00Z",
    "coverBlob": {
      "blobId": "<uuid>",
      "keyEpoch": 1,
      "nonceBase64": "<base64url-24-bytes>",
      "sha256Ciphertext": "<64-hex>",
      "mimeType": "image/jpeg",
      "sizeBytes": 148320
    },
    "todos": [
      {
        "id": "<uuid>",
        "text": "Prendere i biglietti del treno",
        "done": true,
        "updatedAtUtc": "2026-11-29T18:00:00Z"
      }
    ],
    "updatedAtUtc": "2026-11-29T18:05:00Z"
  }
  ```
  - `title` is required and trimmed to **at most 60 characters**; `location` is optional manual text trimmed to **at most 80 characters** (zero GPS `S-05`); `coverBlob` is optional (`null` renders the twilight-blush gradient fallback); `todos` is an ordered list of shared checklist items (each item text trimmed to at most 120 characters).
  - **Todo removals (`R35-08`, `R35-15`, `PD-19`):** `deletedTodoIds` (array of todo `id`s, **always present**, possibly empty) lists the items this save removed. Receivers keep these tombstones per `countdownId` across the whole log. When the newer event carries `deletedTodoIds`, todos are merged as the union of both versions (per item by `updatedAtUtc`) minus all tombstones, so a partner's concurrent addition survives. When the newer event has no `deletedTodoIds` key (S3-5 builds before `4e985db`), its `todos` list defines membership, so removals by omission are not resurrected.
  - **Wakeup hint (`F-16`, `P-02`, `ADR-0013`):** Creating or editing countdown metadata sends `wakeupHint: "wakeup.new_moment"` (1 discreet partner push). Toggling a todo item without metadata changes sends `wakeupHint: "none"` to avoid noisy notifications.
- **`eventType = "countdown_delete"`:**
  ```json
  {
    "countdownId": "<uuid>",
    "deletedAtUtc": "2026-11-30T10:00:00Z"
  }
  ```
  - Uploaded with `wakeupHint: "none"`.
- **Deterministic replay & Home selection:** Replaying events in log order applies each `countdown_upsert` (replacing by `countdownId`) and removes `countdownId` on `countdown_delete`. The resulting `CoupleRoomSnapshot.countdowns` list is sorted ascending by `targetAtUtc` (tie-break by `countdownId`). Home displays:
  1. Any countdown currently in its **celebratory window** (`targetAtUtc <= now` and `now - targetAtUtc <= 24h`, preferring the most recently reached), or if none,
  2. The **nearest upcoming** countdown (`targetAtUtc > now`).
  3. Otherwise, Home shows the calm empty card (`countdown-empty`), while past countdowns (`now - targetAtUtc > 24h`) remain accessible under *Past moments* in `CountdownListSheet`.
- **On-device reminders (`S-01`, `S-02`):** Scheduled strictly locally on the device (`targetAtUtc - 24h` and `targetAtUtc`); never stored in `CoupleRoomSnapshot` or transmitted to the server.
- **Backward compatibility (`PD-19`):** `countdowns` is additive within `schemaVersion = 1` (defaults to `[]`), and `n-1` clients safely ignore `countdown_upsert` and `countdown_delete` envelopes.

### `drawing_turn_add`, `drawing_archive`, and `drawing_delete` E2EE Event Payloads (`S6-CTR-01`, `F-05`, `F-15`, `ADR-0016`)

Encrypted inside `DecryptedEnvelopePayload` (`schemaVersion = 1`):

- **`eventType = "drawing_turn_add"`** (`wakeupHint: "wakeup.new_moment"`):
  ```json
  {
    "drawingId": "<uuid>",
    "turnId": "<uuid>",
    "turnIndex": 1,
    "title": "La nostra casetta",
    "note": "Ti ho lasciato una lucciola",
    "layerBlob": {
      "blobId": "<uuid>",
      "keyEpoch": 1,
      "nonceBase64": "<base64url-24-bytes>",
      "sha256Ciphertext": "<64-hex>",
      "mimeType": "image/png",
      "sizeBytes": 42180
    },
    "updatedAtUtc": "2026-12-23T21:30:00Z"
  }
  ```
  - `title` is optional (trimmed to **at most 40 characters**); `note` is optional (`F-15`, trimmed to **at most 60 characters**).
  - `layerBlob` references a single transparent `1024×1024` RGBA PNG containing only that turn's strokes/stickers (`S-05`: photo stickers are EXIF/GPS-stripped and downscaled before rasterization).
- **`eventType = "drawing_archive"`** (`wakeupHint: "none"`):
  ```json
  {
    "drawingId": "<uuid>",
    "archived": true,
    "updatedAtUtc": "2026-12-23T22:00:00Z"
  }
  ```
- **`eventType = "drawing_delete"`** (`wakeupHint: "none"`):
  ```json
  {
    "drawingId": "<uuid>",
    "deletedAtUtc": "2026-12-23T22:05:00Z"
  }
  ```
- **Deterministic replay & soft turns (`P-02`, `ADR-0013`):** Replaying events collects `drawing_turn_add` turns by `drawingId` (ordered by `createdAtUtc`, then `seq`, then `turnId`), applies the latest `drawing_archive` state, and tombstones `drawingId` on `drawing_delete`. Active and archived drawings are each sorted descending by `updatedAtUtc`. Soft-turn status (`isMyTurn`) is `true` when the latest turn was authored by the partner (`authorMemberSlot` comparison with `n-1` `deviceId` fallback); it never blocks either partner from adding another turn.
- **Backward compatibility (`PD-19`):** `CoupleRoomSnapshot.drawings` is additive within `schemaVersion = 1` (defaults to `[]`), and `n-1` clients safely ignore drawing event types.

**Explicitly forbidden fields (`P-02`, `P-07`, `S-05`):**
- No `lastSeenEventSeq`, `readAt`, `seenByDeviceId`, or read receipt.
- No `lastOpenedAt`, `lastActiveAt`, or online presence indicator.
- No absence, inactivity, streak, or sending-frequency counters.
- No GPS coordinates, city, or weather data.
- No `quietHoursEnabled`, `quietHoursStartMinutes`, `quietHoursEndMinutes`, `languageCode`, or `dismissedUpdateVersionCode` (each partner's quiet hours, UI/notification language, and dismissed update prompt are strictly device-local preferences).

---

## 2. `LocalSceneViewState` (strictly local, never synchronized)

Persisted exclusively in the device's local secure storage (`SecureKeyStore`, excluded from Android backup `AD-06`) and **never** included in envelopes, snapshots, or HTTP calls to the server:

| Field | Type | Purpose |
| :-- | :-- | :-- |
| `lastSeenEventSeq` | `int` (default `0`) | Last event `seq` seen/reciprocated locally on the phone. Used together with the timestamp to decide whether the *Thinking of you* card shows the `"<Partner> thought of you"` + `♥ Send back` banner and whether `floor_lamp` is in the `lit` state. |
| `lastSeenThoughtEnvelopeId` | `String?` | Fallback for local events or events without an assigned `seq` (e.g., test compatibility / `n-1`). |
| `skyPreference` | `enum { auto, day, night }` | Local preference for the home's atmosphere/sky (`Auto` follows the local clock; `Day` and `Night` force the corresponding period and matching theme). |
| `quietHoursEnabled` | `bool` (default `false`) | Device-local toggle for quiet notification hours (`S2-D10` §3.2). Mirrored only to Android `SharedPreferences` (`RuntimeFirebaseCoordinator`) so background FCM wakeups post silently via `setSilent(true)` even when the app process is killed. |
| `quietHoursStartMinutes` | `int` (default `1350`, i.e. `22:30`) | Local start time in minutes since midnight (`0..1439`). Never synced to the server. |
| `quietHoursEndMinutes` | `int` (default `450`, i.e. `07:30`) | Local end time in minutes since midnight (`0..1439`, supports overnight wraparound when `start > end`). Never synced to the server. |
| `languageCode` | `String?` (`"it"` \| `"en"`, defaults to OS locale) | Active in-app language (`N-07`), persisted locally once chosen and mirrored to Android `SharedPreferences` so background notifications use the app's active language. |
| `dismissedUpdateVersionCode` | `int?` | Strictly local `versionCode` for which the user dismissed the calm Home update banner (`F-19`); remains hidden on Home until a higher `versionCode` is available (Settings update check remains available anytime). |
| `lockScreenWidgetsConfig` | device-local `SharedPreferences` | Strictly local `FLAG_LOCK` multi-widget composer state (`countdownEnabled`, `drawingEnabled`, independent shape/scale/X/Y offsets per `ADR-0015`, `ADR-0016`). Never synchronized to the server (`P-07`). |

### 6-hour window rule for the *Thinking of you* banner and the lamp (`F-03`, `S2-APP-03`, `ADR-0013`)

A thought is attributed to the partner (rather than the local user's current or previous device) according to `ADR-0013` (`IR-02`):
1. If both the event's `authorMemberSlot` and `localIdentity.memberSlot` are known, the thought is from the partner iff `authorMemberSlot != localMemberSlot`.
2. Otherwise, for legacy `n-1` events lacking `authorMemberSlot`, resolve `senderDeviceId` / `authorDeviceId` against the couple's `devices` list (`deviceId -> memberSlot`) when available; fall back to `authorDeviceId != localDeviceId` only when the slot cannot be resolved.

A thought attributed to the partner is considered **active and not yet seen** if and only if:
1. `nowUtc.difference(latestThought.createdAtClient) < Duration(hours: 6)` (and not anomalously in the future), **AND**
2. it has not already been marked as seen locally:
   - if `latestThought.seq != null`: `latestThought.seq! > localState.lastSeenEventSeq`;
   - otherwise: `latestThought.envelopeId != localState.lastSeenThoughtEnvelopeId`.

When this condition is true:
- The top *Thinking of you* card shows the **Received** state (`"<Partner> thought of you"`, relative time, optional note, and `♥ Send back` button).
- The `floor_lamp` slot (from micro-pack `v1.1.0`) enters the `lit` state with a warm amber glow on the background wall.

When the partner taps **`♥ Send back`** (or sends a reply from the lamp sheet), the device updates only its own `LocalSceneViewState.lastSeenEventSeq` locally without sending any read receipt to the server (`P-07`, `S-05`).

---

## 3. Fixed Local Time Bands for Sky and Background Wall (`S-05`)

To never require GPS location or third-party weather APIs (`S-05`, `N-06`), the window sky (`window`) and background wall tint are computed from the device's local clock (`DateTime.now()`):

| Band (`SkyPeriod`) | Local time (`hour`) | `window` slot state | Sky asset |
| :-- | :-- | :-- | :-- |
| `day` (`Day`) | `06:00 – 17:59` (`6 <= h < 18`) | `day` | `assets/window_sky_day.png` |
| `twilight` (`Twilight`) | `18:00 – 20:59` (`18 <= h < 21`) | `twilight` | `assets/window_sky_twilight.png` |
| `night` (`Night`) | `21:00 – 05:59` (`h >= 21 || h < 6`) | `night` | `assets/window_sky_night.png` |

### Midnight crossing and time zone change while the app is open
- The controller runs a lightweight timer every **60 seconds** (active only while the controller is mounted and cancelled in `dispose()`) and also immediately recalculates the band on `AppLifecycleState.resumed`.
- Since `DateTime.now()` reads the OS's current local time, both crossing `06:00` / `18:00` / `21:00` / `00:00` and a phone time zone change automatically update `SkyPeriod`.
- On `SkyPeriod` change, the app performs an explicit `.evict()` from `imageCache` for the outgoing sky asset so that **only one time-of-day variant at a time** is kept in memory (`ADR-0007`).
