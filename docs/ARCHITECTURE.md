# MKTHOT V2 Architecture

MKTHOT is built around one opinionated thesis: **high-standard personal research should have a single canonical content source, two purpose-built reading surfaces, zero cloud lock-in, and a human-in-the-loop taste loop for AI agents.**

## 1. System Overview

```mermaid
flowchart LR
    A[Multi-Channel Discovery<br/>v2:discover + Radar] --> B[Editorial Self-Filter<br/>editorial-taste.md + 370 Hashes]
    B --> C[Deep Research & Verification<br/>mkthot-case-research]
    C --> D[(Canonical Case Library<br/>app/content/research-cases/)]
    D -->|Swift MKTHOTV2Validator| E[Native macOS Workbench<br/>Swift 6 + SwiftUI]
    D -->|One-Way Copyright-Safe Projection| F[390px Static Web Reader<br/>Vite + React 19]
    F -->|mkthot-mobile-handoff-1 JSON| E
    E -->|Annotations & Rebuttals| G[Taste Calibration<br/>editorial-taste.md]
    G -.->|Sharpens Next Issue| B
```

## 2. Core Engineering Principles

### Single Source of Truth + Swift Canonical Hash
- Every case lives as one 15-field JSON file in `app/content/research-cases/<slug>.json`, ordered by `index.json`.
- `contentHash` is computed by a single authoritative implementation: Swift's `CaseRepository.calculatedContentHash()` (`JSONEncoder` with `.sortedKeys` and `.withoutEscapingSlashes`, omitting `contentHash` and `nil` optionals).
- `npm run v2:validate` invokes the `MKTHOTV2Validator` Swift CLI binary directly so Node.js and Swift never drift on serialization or hash calculation.

### Strict Copyright-Tiered Projection (`official-media` vs `local-study`)
- Visual references declare an explicit enum: `"official-media"` or `"local-study"`.
- On the author's local machine, both tiers can be inspected in full resolution inside the Mac workbench.
- When projecting to the public Web (`site/tools/project-content.mjs`) or exporting to GitHub:
  - Only `official-media` images are copied into `site/public/images/`.
  - `local-study` binaries are never packaged into `site/public/`, `site/dist/`, or public Git; all local filenames, SHA-256 digests, and internal `sources[].note` are stripped from `site-projection.json`.
  - Both the Web reader and the open-source Mac workbench degrade gracefully to **Editorial Provenance Cards** linking cleanly to `sourcePageUrl`.
  - `validate-projection.mjs --scan-public-artifacts` scans every built file (including `.gz` bundles) by filename and SHA-256 hash to guarantee zero accidental leakage.

### Local-First Private Data Sovereignty
- All personal annotations (`figureNotes`, `textHighlights`), `brainstorms`, `topics`, `agentRounds`, and `obsidianCandidates` are stored in `app/var/workbench-private/workspace.json`.
- Writes use file locking, `0600` temp-file creation, `fsync`, and atomic rename (`AtomicJSONStore.swift`).
- External Agent continuation exports a clean, human-readable Markdown packet with explicit anti-hallucination constraints, and tracks pasted-back findings individually (`adopted` / `pending` / `rejected`).

### Editorial Curation Design System
- Shared visual tokens across SwiftUI and CSS:
  - **Chelsea Royal Blue** (`#034694` light / `#1E64E8` & `#85B8FF` dark) strictly reserved for masthead, active states, pin markers, and anchor rules.
  - **Warm Paper** (`#F5F3EE` + subtle 12-column print grid) & **Darkroom** (`#101114`), keeping the ad artwork itself as the undisputed visual protagonist (`aspectRatio(.fit)`, never cropped).
  - Typography scale: `Songti SC` / serif headings + `PingFang SC` / system sans body + `SF Mono` technical metadata.
