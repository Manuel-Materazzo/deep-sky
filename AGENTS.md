# AGENTS.md — Deep Sky

This file provides guidance for AI coding, design, QA, and review agents working in the **Deep Sky** repository (`com.vectevo.deep_sky`).

Deep Sky is a private digital home for two people — a mobile-first (Android-first), end-to-end encrypted, self-hosted app for couples to leave small traces of presence in each other's day without ads, streaks, coins, or pressure.

---

## 1. Essential Documentation

Read these before making product, design, or architectural changes:

- [README.md](README.md) — Repository overview and quick start
- [docs/README.md](docs/README.md) — Full documentation index
- [docs/project-brief.md](docs/project-brief.md) — Vision, product principles (`P-01`..`P-10`), features (`F-01`..`F-20`), security (`S-01`..`S-07`), NFRs (`N-01`..`N-10`), and open decisions (`D-01`..`D-15`)
- [docs/design-brief.md](docs/design-brief.md) — Emotional intent, visual rules (`V-01`..`V-09`), asset rules (`A-xx`), and design decisions (`DD-xx`)
- [docs/architecture.md](docs/architecture.md) — Post-M1 architecture (`AR-01`..`AR-11`, `AD-01`..`AD-10`, `G5-01`..`G5-09`)
- [docs/development-plan.md](docs/plans/development-plan.md) — Milestones (`M0`..`M8`), roles, engagement rules (`PD-01`..`PD-13`), and definition of done
- Operative & Audit Docs: [docs/audits/audit-exclusions.md](docs/audits/audit-exclusions.md), [docs/adr/README.md](docs/adr/README.md), milestone specific plan documents such as [m3-operative-plan.md](docs/plans/m3-operative-plan.md)

Keep docs up to date when editing the code.

---

## 2. Non-Negotiable Rules for Agents

### Product & Design Principles
- **Cite document IDs:** Every feature, requirement, PR, or architectural change must cite the relevant IDs (`P-xx`, `F-xx`, `S-xx`, `N-xx`, `D-xx`, `V-xx`, `PD-xx`, `ADR-xxxx`).
- **Principles win on conflict (`Project Brief`):** If a specification or implementation conflicts with a `P-xx` principle, the principle wins and the conflict must be flagged to the sponsor.
- **No engagement farming (`P-02`, `P-03`, `V-08`):** Never introduce streaks, coins, virtual currencies, levels, quests, rewards, compatibility scores, ads, urgent red badges, or punitive inactivity mechanics. Not opening the app for days must feel normal; the home never "turns off."
- **No implicit surveillance (`P-07`, `S-05`):** Do not add online presence, read receipts, or location tracking.
- **Zero telemetry (`S-07`, `AD-10`):** Never add third-party analytics, ad tracking, or crash-reporting SDKs to the client. Server logs and Actuator metrics must stay free of payloads, secrets, tokens, or personal identifiers.
- **Read-only when offline (`N-03`, `AD-03`):** Do not build an offline write/sync conflict queue. When offline, cached scene and memories are readable and write actions are gently disabled.
- **Localization & Accessibility (`N-07`, `V-07`):** User-facing copy must support **Italian and English**, respect `reduceMotion` / `disableAnimations`, maintain AA contrast, and support TalkBack semantics.

### Decision & Governance Rules
- **Do not resolve `[Open]` decisions (`D-xx`, `DD-xx`):** Flag them and propose alternatives with pros/cons instead of deciding unilaterally.
- **Respect `[Decided]` decisions:** Do not override confirmed decisions (`PD-07`..`PD-11`, `D-01`..`D-08`, etc.); flag conflicts to the sponsor.
- **Sponsor approval (`PD-11`):** All merges to `master` require green CI and sponsor approval. Keep PRs small and focused (target review time: 20–40 minutes per `PD-12`).
- **ADRs required (`ADR-0001`):** Significant technical decisions or API/event/manifest contract changes require an ADR in `docs/adr/` using [docs/adr/0000-template.md](docs/adr/0000-template.md).
- **Separation of verification (`Development Plan` 2.1):** Security review and QA should not be performed solely by whoever wrote the code they verify.

### Public Repository & Zero Secrets (`PD-09`)
- This repository is **public**. Never commit secrets, credentials, or real personal data (names, screenshots, messages, couple data) anywhere, including tests, fixtures, or docs.
- **Forbidden files:**
  - Android signing keys (`*.jks`, `*.keystore`, `*.p12`, key passwords)
  - Ed25519 manifest/content signing private keys (`*.key`, `*.pem`)
  - Firebase credentials (`firebase-service-account*.json`, `google-services.json`)
  - Server/DB/TLS secrets and `.env` files (only `.env.example` templates with placeholders are allowed)
- **Dependency licenses (`SEC-02`, `PD-13`):** Code is MIT-licensed. Do not introduce dependencies with copyleft licenses incompatible with MIT.

---

## 3. Repository Structure

- `lib/` — Flutter client (`data/`, `domain/`, `platform/`, `presentation/`, `scene/`)
- `test/` — Flutter unit, widget, and golden tests
- `android/` — Native Kotlin integrations (`DeepSkyApplication`, `MainActivity`, `PlatformBridgePlugin`, `RuntimeFirebaseCoordinator`, `DeepSkyFirebaseMessagingService`, `ApkInstallerCoordinator`, `InstallResultReceiver`) and backup-exclusion rules (`allowBackup="false"`)
- `server/` — Java 25 + Spring Boot 4 + PostgreSQL 17 + Flyway modular monolith, with module boundaries enforced by ArchUnit (`ArchitectureTest`)
- `content/` — Declarative scene and asset packs (`content/packs/*`); no executable code
- `deploy/` — Production/self-hosting Docker Compose (`deploy/docker-compose.yml`), Caddy reverse proxy (`deepsky.vectevo.com`), web join/assetlinks, and `deploy/.env.example`
- `scripts/` — Local verification, content validation, license audit, secret checks, and offline release-signing scripts
- `docs/` — Project documentation, operative plans, audits, wiki, and `docs/adr/`

---

## 4. Architecture & Security Guardrails

- **End-to-End Encryption (`S-01`, `ADR-0005`, `ADR-0011`, `ADR-0012`):**
  - The server stores only ciphertext (`EncryptedEnvelope`, encrypted snapshots with optimistic `version`/`schemaVersion`, encrypted blob refs) and minimal metadata.
  - Primitives: X25519 (with out-of-band SAS secret), Ed25519 (per-device HTTP auth & signing), HKDF-SHA256, XChaCha20-Poly1305 AEAD, 24-word BIP-39 Recovery Key, and epoch key rotation on device revocation.
  - Every protected endpoint must sit behind `DeviceAuthFilter` and enforce couple isolation (`couple_id`) to prevent IDOR/cross-couple access (`AR-04`, `G5-04`).
- **Push Notifications (`S-02`, `ADR-0006`):**
  - Firebase options are fetched at runtime from `/api/v1/push/config` (no `google-services.json` in the repo/APK).
  - Push payloads are data-only (`{ "l10nKey", "event", "ts" }`) with generic lock-screen text and no intimate content.
- **Updates & Content Packs (`N-10`, `ADR-0007`, `ADR-0008`):**
  - Verify Ed25519 signatures on raw bytes **before** JSON parsing.
  - Enforce monotonic `versionCode` and `com.vectevo.deep_sky` package ID on APK updates.
  - Keep `content/packs/*` strictly declarative and validated by `scripts/validate_content.py`.
- **Database Migrations:** Keep Flyway migrations in `server/src/main/resources/db/migration/` strictly sequential (`V1__`, `V2__`, ...). Do not expose benchmark/test-only controllers in the `prod` profile.

---

## 5. Verification & Commands

Run all relevant checks locally before requesting review, and include exact commands + outputs in `.github/pull_request_template.md`.

### Client (Flutter)
```bash
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
flutter build apk --debug
```

### Server (Spring Boot)
```bash
cd server
./mvnw -B verify
```
*(Use `./mvnw test` for fast unit/ArchUnit checks; `./mvnw -B verify` runs full integration tests including Testcontainers PostgreSQL 17.)*

### Content, Secrets, Licenses & Compose
```bash
# Content pack manifest validation
python3 scripts/validate_content.py

# Dependency license audit (MIT compatibility)
python3 scripts/check-licenses.py

# Forbidden files / secret check
./scripts/check-secrets.ps1   # Windows PowerShell
sh scripts/check-secrets.sh   # Linux / macOS

# Docker Compose validation
docker compose -f server/docker-compose.yaml config --quiet
```

---

## 6. Git, Branching & PR Conventions

Development happens and can be commited on branch development. when pushing the following rules apply:

- **Pre-commit hooks:** Install after cloning via `./scripts/setup-hooks.ps1` (Windows) or `./scripts/setup-hooks.sh` (Linux/macOS).
- **Branches:** `feat/<id-or-topic>`, `fix/<topic>`, `docs/<topic>`, `ci/<topic>`, `chore/<topic>`, `proto/sp-xx` (disposable prototypes, never merged directly to `master`).
- **Commits:** Conventional Commits (`Feat`, `Fix`, `Docs`, `Chore`, `CI`, `Test`, `Refactor`, `Build`), e.g.:
  ```text
  Feat(sync): add encrypted envelope endpoint

  Refs: F-03, S-01, ADR-0005
  ```
- **PRs:** Fill in every section of [.github/pull_request_template.md](.github/pull_request_template.md) including `Reference IDs`, `Review Focus`, `Contract, Security, or ADR Impact`, and `Test Evidence`.
