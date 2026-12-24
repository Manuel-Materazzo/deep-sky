# ADR-0016: Turn-Based Drawing, Per-Turn E2EE Blobs, and Multi-Widget Lock-Screen Composer

- **Status:** Accepted (`PD-11`)
- **Date:** 2026-12-23
- **Related IDs:** `F-05`, `F-13`, `F-15`, `F-16`, `P-01`, `P-02`, `P-07`, `P-08`, `S-01`, `S-02`, `S-03`, `S-05`, `AD-06`, `AD-07`, `N-03`, `N-07`, `V-06`, `V-07`, `V-09`, `PD-19`, `S6-CTR-01`
- **Extends:** [ADR-0012](0012-ca02-epoch-key-rotation-on-revocation.md), [ADR-0013](0013-per-partner-authorship-and-push-wakeup-hints.md), [ADR-0014](0014-encrypted-blobs-and-countdowns.md), [ADR-0015](0015-android-widgets-lockscreen-composer-and-background-sync.md)

## Context

Sprint `S3-6` brings collaborative turn-based drawing (`F-05`), optional contextual turn notes (`F-15`), turn-by-turn slideshow replay, Android Drawing widgets (`F-13`), and a multi-widget `FLAG_LOCK` lock-screen wallpaper composer (Countdown, Drawing, or Both) without requiring any backend changes or database migrations.

Both partners — including someone who does not consider themselves good at drawing (`P-01`, `P-02`, `P-08`) — should be able to leave asynchronous sketches in parallel, replay how a drawing evolved turn by turn, and optionally display the latest active drawing on their Android Home Screen or Lock Screen while keeping strict `S-01` / `S-02` / `S-03` / `S-05` privacy invariants.

## Decision

### 1. Per-turn transparent `1:1` PNG E2EE blob layers (zero server changes)

- Each turn stores **only its own** transparent `1024×1024` RGBA PNG layer (`mimeType: "image/png"`) encrypted via the existing `ADR-0014` E2EE blob pipeline (`PUT`/`GET`/`DELETE /api/v1/blobs/{blobId}`, `HKDF-SHA256` `"deep-sky:blob:v1"`, XChaCha20-Poly1305 AEAD, epoch-key compatible with `ADR-0012`).
- Photo stickers inserted via the `Foto` tool are EXIF/GPS-stripped and downscaled to at most `512×512` (`S-05`) before rasterization into the turn layer PNG.
- **Why per-turn transparent layers:**
  1. Pixel-accurate turn-by-turn slideshow replay on any device;
  2. Non-destructive over-drawing (`Gomma` and `Clear` operate strictly on the local unsent turn layer, never mutating prior partner turns);
  3. Clean transparent floating artwork for cardless Home/Lock Drawing widgets and `FLAG_LOCK` wallpapers.
- **Always-dark midnight sketchpad (`V-06`, `V-07`):** The `1:1` dot-grid canvas paper stays dark midnight (`#13091e`) in both Light and Dark app themes so white (`#fff1f2`) and pastel strokes stay crisp across devices and on dark cardless widgets, while all surrounding app chrome respects full Light and Dark `Intimate Sanctuary` themes.
- **Soft turns & parallel drawings (`F-05`, `P-02`):** Multiple active drawings may exist in parallel. Turns are soft (never hard-locked). Either partner may add a turn, archive/unarchive a drawing, or delete a drawing. On deletion, the client issues best-effort `DELETE /api/v1/blobs/{blobId}` calls for all turn blobs to reclaim couple quota (`AD-07`).

### 2. E2EE Event Schemas (`schemaVersion = 1`, `PD-19`)

Encrypted inside `DecryptedEnvelopePayload` (`schemaVersion = 1`):

- **`drawing_turn_add`** (`wakeupHint: "wakeup.new_moment"`):
  - `drawingId` (UUID string)
  - `turnId` (UUID string)
  - `turnIndex` (1-based integer hint; deterministic ordering uses `createdAtClient`, then `seq`, then `turnId`)
  - `title` (optional string, max 40 chars; set on turn 1 or updated if omitted/blank fallback is localized date label)
  - `note` (optional string, max 60 chars, `F-15`)
  - `layerBlob` (`EncryptedBlobRef` with `mimeType: "image/png"`)
  - `updatedAtUtc` (ISO-8601 UTC string)
- **`drawing_archive`** (`wakeupHint: "none"`):
  - `drawingId` (UUID string)
  - `archived` (boolean)
  - `updatedAtUtc` (ISO-8601 UTC string)
- **`drawing_delete`** (`wakeupHint: "none"`):
  - `drawingId` (UUID string)
  - `deletedAtUtc` (ISO-8601 UTC string)

`CoupleRoomSnapshot.drawings` is additive within `schemaVersion = 1` (defaults to `[]`). Older `n-1` clients safely ignore unknown `eventType` values (`PD-19`). Authorship uses `authorMemberSlot` (`ADR-0013`) with `deviceId` fallback.

### 3. `WidgetProjection` `slots.drawing` & `S-02` Privacy Defaults

`WidgetProjection` (`schemaVersion = 1`) gains an additive `slots.drawing` object representing the most recently updated **active** (non-archived, non-deleted) drawing:

```json
{
  "drawingId": "<uuid>",
  "isMyTurn": true,
  "turnCount": 3,
  "updatedAtEpochMs": 1766524800000,
  "hasPreviewImage": true,
  "title": "La nostra casetta",
  "latestNote": "Ti ho lasciato una lucciola",
  "authorInitial": "A"
}
```

- **Discreet mode (`S-02`):** On `WIDGET_CATEGORY_KEYGUARD` and `FLAG_LOCK` wallpapers, discreet mode defaults to **ON**. When `isDiscreetOnly` (`discreetHomeWidgets && !showFullDetailsOnLockScreen`), `title`, `latestNote`, `authorInitial`, and the preview PNG bytes are omitted before crossing the platform channel, and lock-screen surfaces render only a calm generic prompt (e.g., *"🎨 Nuovo tratto"* / *"🎨 New sketch"* or *"🎨 Lavagna condivisa"* / *"🎨 Shared canvas"*).
- **Storage & Wipe (`AD-06`, `G5-06`, `S-03`):** The composited transparent preview (`<= 640×640` RGBA PNG) is stored at `noBackupFilesDir/deep_sky_widgets/drawing_preview.png` via atomic write-then-rename under `stateLock`, excluded from Android Auto Backup & D2D transfer, and atomically wiped by `HomeWidgetCoordinator.clearAll()` on unpair or device revocation.
- **Tap routing:** Both `DrawingWidgetProvider` (card `4×4`/`2×2`) and `DrawingCardlessWidgetProvider` (cardless `4×4`/`2×2`) open `MainActivity` with route extra `"drawing"` (never `showWhenLocked="true"`), switching the 3-tab bottom bar directly to `Disegno` (`index = 1`).

### 4. Multi-Widget `FLAG_LOCK` Lock-Screen Composer

`LockScreenWallpaperCoordinator` and Flutter's `LockScreenEditorPage` / `LockScreenLayoutCalculator` extend the `S3-5b` `FLAG_LOCK` surface to support **Countdown, Drawing, or Both** independently:

- `countdownEnabled` (default `true` for backward compatibility with `S3-5b`, `PD-19`)
- `drawingEnabled` (default `false`)
- Independent Drawing layout fields: `drawingShape` (`card` | `cardless`), `drawingScalePercent` (`50..115`), `drawingHorizontalOffsetPercent` (`0..100`), `drawingVerticalOffsetPercent` (`0..100`).
- All layout configuration stays strictly device-local (`P-07`) and is included alongside `slots.drawing` + `drawingPreviewHash` in `computeRenderFingerprint(...)` so redundant `WallpaperManager.setBitmap(..., allowBackup = false, FLAG_LOCK)` calls remain skipped.

## Consequences

- **Positive:** Zero server deploy or DB migration; full turn-by-turn slideshow replay; non-destructive over-drawing; clean transparent cardless widgets and multi-widget lock screens; full `S-01`/`S-02`/`S-03`/`S-05` parity with `S3-5b`.
- **Negative / Trade-offs:** Each turn consumes one PNG blob (capped via `1024×1024` rasterization and best-effort blob deletion when deleting a drawing). Clients compositing multi-turn drawings must cap decoded bitmaps and dispose `ui.Image` handles to stay within `ADR-0007` memory thresholds.
