# Advance Design Specification — S3-3: Thinking of You and Notifications (`S2-D10`, `S2-DES-03`)

**Version:** 1.0 (approved by sponsor) · **Date:** November 28, 2026
**References:** `F-03`, `F-16`, `P-01`, `P-02`, `P-03`, `P-07`, `S-02`, `N-03`, `N-07`, `V-06`, `V-07`, `V-08`, `V-10..V-12`, `CA-15`, `IR-02`, `ADR-0007`, `ADR-0013`

---

## 1. Emotional Goal

Sending a *"Thinking of you"* must take **less than 3 seconds** (`P-01`) and arrive like a gentle light left on in the room, never as an urgent notification or a message demanding a reply (`P-02`, `P-03`, `V-08`).

---

## 2. Flows and States (`F-03`)

### 2.1 Quick send from Home or from the floor lamp
- **Trigger:** **`♥ Thinking of you`** button in the top card or direct tap on the `floor_lamp` slot in the scene (`DD-04`).
- **Optional lightweight sheet (*bottom sheet*, `ThoughtComposerSheet`):**
  - **Single tap on `♥ Thinking of you` (or `♥ Send back`):** immediately sends the thought (with an optional short note entered in the quick field, max 140 characters).
  - **Tap on the lamp (`floor_lamp`):** **always** opens a soft bottom sheet — pre-contexted as *"Lascia una piccola luce accesa"* / *"Leave a gentle light on"* when calm, or *"Rimanda la luce a \<Partner\>"* / *"Send a light back to \<Partner\>"* when an unseen `< 6h` partner thought is active (avoiding accidental 1-tap replies) — with:
    - 3 optional one-tap prompts (*"Thinking of you right now"*, *"Hope your day is going well"*, *"Wish I could hug you"* — never mandatory);
    - optional free-text field (max 140 characters);
    - primary button **`♥ Send thought`** (or **`♥ Send back`**, `minHeight: 48dp`).
- **Offline state (`N-03`):** button disabled with calm copy (*"You're offline · Try again as soon as connection returns"*).
- **Sending / confirmation state:** the top card temporarily transitions to a *"Pensiero inviato"* / *"Thought sent"* confirmation banner (replacing the *"Leave a thought"* composer for ~8 seconds, with a preview of the sent note and a discreet button to dismiss immediately), accompanied by:
  - the 3-phase **"sending the light"** animation on the scene (disabled cleanly when *Reduce motion* / `MediaQuery.disableAnimationsOf(context)` is active, `V-07`, `ADR-0007`):
    1. **Expand:** the `floor_lamp` amber/rose radial glow expands smoothly;
    2. **Condense:** the glow shrinks/condenses into a small glowing ball of light at the lampshade as the local lamp settles to `calm`;
    3. **Flight:** the ball of light flies in a gentle curved arc from `floor_lamp` toward the arched `window` and fades/disappears through the window (visualizing sending the light as the partner's lamp turns on);
  - a light **"heartbeat" haptic** (`HapticFeedback.lightImpact()` + `120 ms` pause + `HapticFeedback.selectionClick()`, respecting system haptic preferences).

### 2.2 Receiving and `< 6h` state
- When a *Thinking of you* arrives from the partner (attributed by `memberSlot` per `ADR-0013` / `IR-02`, and not yet seen locally: `seq > lastSeenEventSeq` and `< 6h`):
  - The floor lamp transitions to the **`lit`** state (`floor_lamp_lit.png` + amber/pink `RadialGradient` on the background wall).
  - The top card displays **`"<Partner> thought of you"`** (with the partner's optional note), an optional field to reply with a short message, and the **`♥ Send back`** button. Sending the reply marks the received thought as seen locally, and the card briefly displays the *"Thought sent"* banner.
- **No-obligation rule (`P-02`, `P-07`):** no read receipt is sent to the server when the recipient opens Home or ignores the card. After 6 hours, the lamp silently returns to the `calm` state (soft light, never turned off).

### 2.3 Chronological history (`ThoughtHistorySheet`)
- Chronological date-grouped list (`Today`, `Yesterday`, formatted date) with member-based authorship (`ADR-0013` / `IR-02`) and combined total summary (`IR-09` approved).
- **Consecutive silent-thought collapsing (`P-02`):**
  - When **2 or more consecutive silent thoughts** (note-less `thinking_of_you` events, regardless of author) appear in sequence within the same local date group, they collapse into a **single compact card** displaying the combined count (e.g., `"12 pensieri silenziosi"` / `"12 silent thoughts"`) and the local time range (`HH:mm – HH:mm`).
  - **Isolated single silent thoughts (`count == 1`)** remain individual cards (author + time + silent badge).
  - Grouping happens **within each local date group** so day headers remain intact, and the merged card shows only a combined count with **no per-partner split or comparison** (`P-02`).

---

## 3. Discreet Notifications and Quiet Settings (`F-16`, `S-02`, `CA-15`)

### 3.1 Payload and generic default texts (lock-screen safe `S-02`, `N-07`)
The server sends only a data-only wakeup (`{ "l10nKey": "wakeup.thinking_of_you", "event": "wakeup", "ts": ... }`, never names or plaintext notes). The app composes the notification locally on the device using the **active in-app language** (`it` / `en`, which defaults to the phone OS language and is mirrored into Android `SharedPreferences` so background notifications match the app language even when the process is killed):

| `l10nKey` | Title IT | Body IT | Title EN | Body EN |
| :-- | :-- | :-- | :-- | :-- |
| `wakeup.thinking_of_you` | `Deep Sky` | `C'è una luce accesa nella vostra casa.` | `Deep Sky` | `A gentle light is on in your home.` |
| `wakeup.pairing_request` | `Deep Sky` | `Una richiesta di collegamento attende la tua conferma.` | `Deep Sky` | `A pairing request is waiting for your confirmation.` |

### 3.2 Android Channel & Quiet Hours
- **Android channel:** `deep_sky_gentle_gestures` (*"Gesti gentili"* / *"Gentle gestures"*), importance `IMPORTANCE_DEFAULT`, numeric badge disabled (`setShowBadge(false)` per `V-08`), short soft vibration (`[0, 70, 90, 50]`), silent/gentle default system sound customizable by the user in Android settings.
- **Quiet hours (device-local, optional in `Settings`):**
  - *"Ore di quiete"* / *"Quiet hours"* toggle (disabled by default, suggested schedule `22:30 – 07:30`, supporting overnight wraparound and persisted locally + mirrored to Android `SharedPreferences`, never synced `P-07` / `S-05`).
  - During quiet hours, notifications are posted **silently** via `NotificationCompat.Builder.setSilent(true)` (no sound, no vibration, no heads-up pop-up; remains quietly in the notification shade while the E2EE event remains normally visible when opening Home, `P-08`).
- **Notification tap:** opens directly to the `Home` tab (clearing secondary routes if needed and refreshing sync) with the *"\<Partner\> thought of you"* card and the lit lamp.
