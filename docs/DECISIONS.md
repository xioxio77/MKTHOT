# Architecture Decision Records (ADR)

High-trust tools make explicit trade-offs instead of trying to satisfy everyone. Below are the four foundational decisions behind MKTHOT V2 and the reasoning that keeps the system coherent.

---

## ADR-001: Pure Native SwiftUI macOS App (No Electron, No Embedded WebKit)

- **Decision**: Build `desktop/` exclusively in Swift 6 + SwiftUI with zero third-party Swift packages and zero `WKWebView` / local HTTP servers.
- **Why**: Studying visual craft requires instant launch, crisp Retina image decoding without main-thread stalls (`LocalArtwork.swift` via `CGImageSource`), native keyboard ergonomics (`⌘1/⌘2/⌘3`, `⌘F`), and zero 300 MB browser runtime tax.
- **Trade-off**: Windows and Linux desktop users do not get the native workbench; they can still use the static Web reader (`site/`) and full CLI/Agent pipeline (`app/` + `.agents/skills/`).

## ADR-002: Manual Taste-Calibrated Sprints Over Automated Daily Scrapers

- **Decision**: Retire scheduled daily cron jobs and quota-based news digests. Trigger research manually per time window via `mkthot-issue-run` guided by `app/config/editorial-taste.md`.
- **Why**: Automated daily pipelines inevitably lower their editorial bar on slow news days, flooding the library with promo noise and AI-generated platitudes. Human taste improves only when every dossier clears a high evidence bar and real desktop rebuttals feed back into the rubric.
- **Trade-off**: Zero-addition periods are normal and expected; volume stays intentionally small.

## ADR-003: Copyright-Tiered Visual Projection + 370-Hash Tombstone Registry

- **Decision**: Classify every visual reference strictly as `official-media` or `local-study`, exclude all `local-study` binaries from Git and public `site/dist/`, verify zero leakage by SHA-256 in CI, and block permanently retired low-bar URLs via 370 opaque SHA-256 hashes (`purged-selection-hashes.v1.json`).
- **Why**: Lets the author study uncropped field photos and trade press locally inside the Mac workbench while keeping the open-source repository and public web reader 100% legally clean — and prevents future agent sprints from wasting tokens re-proposing previously rejected noise.
- **Trade-off**: Fresh public clones see editorial typography/provenance cards with one-click external source links instead of bundled third-party campaign photos.

## ADR-004: Human-Readable `0600` Local JSON + One-Way Mobile Handoff Over Cloud Sync

- **Decision**: Persist all private notes in atomic `0600` JSON (`app/var/workbench-private/workspace.json`) and transfer commute notes from the static Web reader via explicit `mkthot-mobile-handoff-1` JSON files.
- **Why**: Zero accounts, zero backend maintenance bills, full auditability by both humans and external AI Agents (Claude Code / Codex / Antigravity / Obsidian), and permanent ownership of your thinking.
- **Trade-off**: No automatic background phone ↔ Mac sync out of the box (slated as an optional user-owned adapter in `v3.0`).
