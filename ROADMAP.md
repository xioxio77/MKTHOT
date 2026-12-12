# Roadmap

MKTHOT is built as a long-term, local-first editorial research system rather than a one-off AI wrapper. Development follows a clear, evidence-driven progression:

## v2.1 — Open-Source Flagship Baseline (Current · 2026 Q4)

- [x] Pure native Swift 6 + SwiftUI macOS workbench (`01 Desk / 02 Case Reader / 03 Topics`, warm paper & darkroom themes, coordinate pin annotations, side-by-side artwork comparison, structured external Agent export & review).
- [x] 390px mobile-first static Web companion (`site/`) with strict `official-media` / `local-study` projection boundaries, GitHub Pages subpath deployment (`pages.yml`), and zero-backend `mkthot-mobile-handoff-1` export.
- [x] Single-repo taste-calibrated Agent research flywheel (`mkthot-issue-run` + `mkthot-case-research` + `app/config/editorial-taste.md`).
- [x] Initial public curated library: **12 deep-researched cases** (5 launch baseline + 7 Issue 01 cases covering `learnable-play`, `interesting-case`, and `recordable-error`).
- [x] Open-source first-run ergonomics: editorial cover & provenance cards with one-click local artwork import (`ReaderImagePane`), repository folder picker, one-command `.app` bundle builder (`desktop/scripts/build-app.sh`), structured community case nomination form, `SECURITY.md`, and `docs/DECISIONS.md`.

## v2.2 — Living Editorial Cadence & Visual Polish (2027 Q1)

- [ ] **Regular Issue Releases (Issue 02, 03, 04...)**: bi-weekly/monthly high-bar case drops accompanied by transparent `editorial-taste.md` calibration diffs and GitHub Release notes.
- [ ] **Interactive Native Demo Recording**: add a 15-second `.mp4` walkthrough of macOS SwiftUI pin annotations & dual-image comparison alongside the Warm Paper / Darkroom screenshots.
- [ ] **GitHub Discussions Debates**: open per-case debate threads seeded directly from each dossier's high-tension `openQuestions`.
- [ ] **Prebuilt Release Artifacts**: attach signed or cleanly documented macOS `.zip` archives on tagged GitHub Releases for zero-compile onboarding.

## v2.3 — Cross-Domain Adaptation & Scale Readiness (2027 Q2)

- [ ] **In-App Taste Calibration Viewer**: inspect Mac annotations alongside `editorial-taste.md` diffs before starting the next research issue.
- [ ] **Per-Case Workspace Sharding**: split `workspace.json` catalog/snapshot caches per case so libraries with 100+ cases stay instantaneous on `fsync`.
- [ ] **Domain Starter Presets**: ship an official non-marketing example preset (e.g., *Industrial & Brand Design* or *Game Systems Teardown*) proving the 15-minute domain fork workflow.
- [ ] **English + Chinese Case UI Toggle**: localized interface strings in `MKTHOTApp` and `site/` so non-Chinese users can adopt the workbench natively.

## v3.0 — Open Ecosystem & Optional Self-Hosted Sync (2027 Q3)

- [ ] **Free-Form Text Highlighting (`NSTextView` Bridge)**: upgrade paragraph-anchored notes to arbitrary range highlights while preserving Markdown table rendering.
- [ ] **Optional Private Sync (Zero Lock-In)**: user-owned sync adapters (iCloud Drive / WebDAV / self-hosted authenticated Web) for seamless phone ↔ Mac annotation sync without forcing a SaaS cloud.
- [ ] **Native Agent Continuation Protocol**: direct MCP / structured CLI bridge for sending selected topics and figure pins straight into Claude Code, Codex, or Antigravity sessions.
