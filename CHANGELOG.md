# Changelog

All notable changes to MKTHOT are documented here. Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [2.1.0] - 2026-12-13 (Open-Source Flagship Release)

### Added
- **Issue 01 Curated Expansion (7 new dossiers, 12 total)**:
  - `Nike 2026 Shanghai Marathon` (`recordable-error`) — paired directly against `Nike × Zheng Qinwen` (`learnable-play`)
  - `KFC × Dune 3: The 12th Spice` (`learnable-play`)
  - `McDonald's Australia McRib Bib` (`interesting-case`)
  - `CHAGEE Kunming Zhuanxin Market Store` (`interesting-case`)
  - `Singapore MRT 17-Station Design Exhibition` (`interesting-case`)
  - `HEYTEA Xiaonaimo OOH` (`learnable-play`)
  - `999 Cold Remedy Subway Pre-Heating` (`learnable-play`)
- **Taste-Calibrated Issue Sprint Flywheel**: added `mkthot-issue-run` orchestration skill and living calibration document `app/config/editorial-taste.md` (`v0` + Issue 01 log).
- **Open-Source macOS Workbench Ergonomics**:
  - Added foreground app activation (`NSApp.setActivationPolicy(.regular)`) so `swift run MKTHOTApp` opens cleanly with Dock icon and native menu bar.
  - Added editorial typography cover cards (`DeskView`) and provenance cards (`ReaderImagePane`, `TopicComparisonArtwork`) with expected filename display and **one-click local artwork import** (`NSOpenPanel` → `materials/<asset>`).
  - Added repository directory picker on load failure and one-command native bundle builder (`desktop/scripts/build-app.sh`).
  - Fixed main-thread `imageURLs` cache miss for missing `local-study` images and disabled inactive zoom/darkroom controls when local artwork is absent.
- **Public Checkout & GitHub Pages Subpath Compatibility**: `v2:validate`, `v2:sync` (`projection-inputs.mjs`), `project-content.mjs`, and `validate-projection.mjs` verify SHA-256 copyright boundaries cleanly without bundled `local-study` binaries; `site/` supports dynamic `MKTHOT_BASE_PATH` with automated GitHub Pages deployment (`.github/workflows/pages.yml`).
- **Open-Source Governance & Engineering Hygiene**: pure MIT `LICENSE` + `CONTENT_LICENSE.md`, `SECURITY.md`, `docs/DECISIONS.md` (ADRs), `docs/ADAPT_TO_YOUR_DOMAIN.md`, Dependabot, dual-end CI (`macos-15` Swift 6 + Node 22 + subpath build), and structured Issue/PR templates.

## [2.0.2] - 2026-12-06

### Added
- Pure native SwiftUI macOS workbench (`MKTHOTCore` + `MKTHOTApp` + `MKTHOTV2Validator`) replacing the legacy web-preview prototype.
- 390px mobile-first static React Web reader with one-way `mkthot-mobile-handoff-1` export and multi-tab draft recovery.
- Dual-end contract verification (`v2:validate`, `v2:sync`, `v2:discover`, `v2:leads`) with 370-hash anti-regression tombstone registry.
- Launch baseline of 5 deeply researched cases (`Nike × Zheng Qinwen`, `Conba Changyanning`, `HYLO Subway Whitespace`, `DiDi Premier 12th Anniversary`, `WorkBuddy × McDonald's 1024`).
