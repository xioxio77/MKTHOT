<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/hero-banner-light.svg">
    <img alt="MKTHOT — Local-First Editorial Research Workbench & Taste-Calibrated AI Case Pipeline" src="docs/assets/hero-banner-light.svg" width="100%">
  </picture>
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> ·
  <a href="https://xioxio77.github.io/MKTHOT/">Live Reader Demo</a> ·
  <a href="docs/ARCHITECTURE.md">Architecture</a> ·
  <a href="docs/DECISIONS.md">ADRs</a> ·
  <a href="docs/ADAPT_TO_YOUR_DOMAIN.md">Adapt to Any Domain</a> ·
  <a href="ROADMAP.md">Roadmap</a>
</p>

<p align="center">
  <a href="https://github.com/xioxio77/MKTHOT/actions/workflows/ci.yml"><img src="https://github.com/xioxio77/MKTHOT/actions/workflows/ci.yml/badge.svg" alt="MKTHOT CI"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20Native%20SwiftUI-034694?style=flat-square" alt="macOS 13+ Native SwiftUI">
  <img src="https://img.shields.io/badge/Swift-6.0%20Zero%20Deps-16181F?style=flat-square" alt="Swift 6 Zero Dependencies">
  <img src="https://img.shields.io/badge/Storage-Local--First%20JSON-16181F?style=flat-square" alt="Local-First JSON">
  <img src="https://img.shields.io/badge/Curated%20Cases-12%20Dossiers-034694?style=flat-square" alt="12 Curated Dossiers">
  <img src="https://img.shields.io/badge/License-MIT%20(Code)-5B6170?style=flat-square" alt="MIT License">
</p>

---

**MKTHOT** is a local-first personal research OS built for studying real creative and marketing craft — pairing a **pure native SwiftUI macOS workbench** (zero Electron, zero WebKit), a **390px mobile-first static companion reader**, and a **human-calibrated AI Agent research flywheel**.

Instead of auto-scraping news feeds into bloated AI summaries, MKTHOT enforces a single high editorial bar: inspect original artwork uncropped, verify competitor and historical context, surface at least one genuine trade-off or counter-argument, and feed your own Mac annotations back into `editorial-taste.md` so every future research sprint gets sharper.

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/preview-warm-paper.png" alt="MKTHOT Warm Paper editorial theme" width="100%">
      <p align="center"><sub><strong>Warm Paper</strong> (<code>#F5F3EE</code> + 12-column grid · Chelsea Royal Blue <code>#034694</code>)</sub></p>
    </td>
    <td width="50%">
      <img src="docs/assets/preview-darkroom.png" alt="MKTHOT Darkroom editorial theme" width="100%">
      <p align="center"><sub><strong>Darkroom</strong> (<code>#101114</code> · artwork-first contrast for night study)</sub></p>
    </td>
  </tr>
</table>

---

## Why MKTHOT Exists

Most AI research tools optimize for **volume** — daily cron digests full of generic praise and hallucinated takeaways. Real practitioners suffer from the opposite problem: **attention is scarce, and taste degrades when you consume slop.**

MKTHOT flips the workflow:

| Typical AI Aggregator | MKTHOT V2 |
|---|---|
| Automated daily scraper dumping 50 headlines | Manual issue sprints (`mkthot-issue-run`) — zero quota padding, strict rejection of promo noise |
| Generic AI summaries with no primary verification | Mandatory primary artwork inspection, horizontal/vertical competitor context & explicit `evidenceBoundary` |
| Cloud SaaS trap locking notes in proprietary DBs | 100% local-first atomic `0600` JSON workspace + one-click Markdown export for Obsidian & external Agents |
| Static prompt that never learns your standards | Living **Taste Calibration Flywheel** (`app/config/editorial-taste.md`) updated from your real Mac rebuttals |

---

## The Taste-Calibrated Research Flywheel

```mermaid
flowchart LR
    A[Discovery & Blind-Spot Radar<br/>v2:discover + 4 tracks] --> B[Strict Editorial Filter<br/>editorial-taste.md + 370 tombstones]
    B --> C[Deep Case Research<br/>mkthot-case-research]
    C --> D[(Single Canonical Library<br/>15-Field JSON Dossiers)]
    D -->|Swift MKTHOTV2Validator| E[Native macOS Workbench<br/>01 Desk · 02 Reader · 03 Topics]
    D -->|Copyright-Safe Projection| F[390px Static Web Reader<br/>Commute Reading & Quick Notes]
    F -->|mkthot-mobile-handoff-1 JSON| E
    E -->|Annotations & Rebuttals| G[editorial-taste.md]
    G -.->|Calibrates Issue N+1| B
```

---

## What's Inside

### 1. Native macOS Editorial Workbench (`desktop/`)
Pure **Swift 6 + SwiftUI** with **zero third-party Swift dependencies** and zero embedded WebViews.
- **Three-station keyboard-first layout** (`⌘1` Desk · `⌘2` Case Reader · `⌘3` Topics · `⌘F` Global Search · Warm Paper / Darkroom themes).
- **Artwork-first inspection**: original aspect ratio (`aspectRatio(.fit)`), fit-to-window & 100% actual pixels, darkroom fullscreen, `[ 图 01 ]` inline anchor jumps, and **click-to-drop coordinate pin annotations** with full edit/withdraw revision history.
- **Side-by-side topic comparison**: pair two campaigns (or two figures) with independent zoom/pan, write comparative judgments, select exact materials & pins, export a structured Markdown **external Agent continuation pack**, and review returned insights line by line (`adopted` / `pending` / `rejected`).
- **Copyright-aware open-source ergonomics**: when a `local-study` image is intentionally omitted from public Git checkouts, the desk renders editorial typography cover cards and the reader renders a provenance card with one-click external source link **plus a one-click local artwork importer** (copies your downloaded study image cleanly to `materials/<asset>`).

### 2. 390px Mobile-First Static Companion (`site/`)
Lightweight **Vite + React 19 + TypeScript** static site projected one-way from the same canonical case library.
- Designed for 1–2 minute commute reading (`250–380` character plain-text `webEdition` paired with verified visuals or provenance cards).
- Zero-backend browser note taking: jot down a quick reaction on a case or figure number (`figureNumber`), then export a schema-validated `mkthot-mobile-handoff-1` JSON package back into the Mac workbench.
- **Hard copyright boundary**: `validate-projection.mjs --scan-public-artifacts` verifies by filename and SHA-256 hash that zero `local-study` assets ever enter `site/public/` or `site/dist/`.

### 3. Single-Repo Agent Research Skills (`.agents/skills/` + `app/`)
Works with **Claude Code**, **Codex**, **Antigravity**, or any agent supporting the `SKILL.md` convention:
- `mkthot-issue-run`: end-to-end issue sprint orchestrator (multi-source scan → blind-spot radar → ruthless self-filter → visual verification → parallel deep research → dual-end contract validation).
- `mkthot-case-research`: single-dossier writing standard enforcing restrained peer voice (anti-AI-slop rules, mandatory counter-arguments, evidence boundaries, and 2–3 debate-worthy `openQuestions`).
- `app/config/editorial-taste.md`: human-maintained living taste rubric with positive benchmarks, rejection rules, and issue-by-issue calibration logs.

---

## Current Curated Edition (`2026-12-12` · 12 Dossiers)

Every dossier in `app/content/research-cases/` is written in sharp, restrained Chinese with primary sources, horizontal/vertical comparisons, and explicit trade-offs:

| # | Case | Value Type | Core Angle & Analytical Tension |
|---:|---|---|---|
| 01 | **Nike × 郑钦文**：赛前预订纪念品，拿输赢赌下半句 | `learnable-play` | Multi-stage Olympic headline gamble backed by long-term athlete equity — vs. why non-committed brands fail copying the same format |
| 02 | **Nike 2026 上马**：同一套狠话，为何在跑道上被骂登味 | `recordable-error` | Direct pair comparison with #01: why identical aggressive copy thrills on an Olympic stage yet misfires on a community marathon track |
| 03 | **KFC ×《沙丘3》**：破七十年秘方戒，端出第12种香料 | `learnable-play` | Turning a 70-year brand taboo ("11 herbs & spices") into a structural movie tie-in rather than slap-on logo co-branding |
| 04 | **麦当劳澳洲 McRib Bib**：外带纸袋加道虚线变围兜 | `interesting-case` | Minimalist structural packaging craft solving messy sauce eating without adding new SKUs or plastic waste |
| 05 | **霸王茶姬篆新菜场店**：摘掉红招牌摆摊，32 元卖给谁 | `interesting-case` | Dropping flagship luxury signage inside a local Kunming wet market — spatial contrast vs. price-tier friction |
| 06 | **新加坡地铁 17 站设计展**：把美术馆拆进通勤钢印里 | `interesting-case` | Civic transit wayfinding & station architecture turned into a distributed public design exhibition |
| 07 | **WorkBuddy × 麦当劳**：一顿工作餐，换份开源说明书 | `learnable-play` | Offline fast-food co-branding engineered to convert developer curiosity into actual repo onboarding |
| 08 | **康恩贝肠炎宁**：先把广告牌借给厕所，再亮绿盒报家门 | `learnable-play` | Utility-first scenic-spot wayfinding split-screen — practical attention capture vs. unaided brand recall limits |
| 09 | **海露地铁留白**：给眼睛放了假，却差点忘了报名字 | `learnable-play` | Physical whitespace cutting through crowded subway tunnels — vs. brand-name attribution leakage |
| 10 | **滴滴专车十二周年**：藏起导航声，却把验收单贴上街头 | `learnable-play` | Turning quiet micro-service details into outdoor copy — raising expectations while narrowing fulfillment tolerance |
| 11 | **喜茶小奶茉户外**：藏起店名写童言，帮得了货架吗 | `learnable-play` | Playful childlike OOH copy that hides brand branding — taste win vs. retail conversion ambiguity |
| 12 | **999 感冒灵预供暖**：把暖气片贴进地铁，顺手领走药袋 | `learnable-play` | Seasonal tactile subway installation bridging emotional warmth with physical product takeaway |

---

## Quick Start

### Requirements
- **macOS 13+** with Swift 6 toolchain (for `desktop/` native workbench and `MKTHOTV2Validator`)
- **Node.js 22+** (for `app/` V2 scripts and `site/` static reader)

### 1. Launch the Native macOS Workbench

```bash
git clone https://github.com/xioxio77/MKTHOT.git
cd MKTHOT/desktop
swift test --disable-sandbox
swift run --disable-sandbox MKTHOTApp

# Or build a double-clickable MKTHOT.app bundle in desktop/dist/MKTHOT.app:
./scripts/build-app.sh
```

### 2. Validate the Canonical Case Library & Policy

```bash
cd ../app
npm install
npm run v2:validate
npm run test:policy
npm run test:v2
```

### 3. Build & Preview the 390px Static Web Reader

```bash
cd ../site
npm install
npm run check          # project content -> validate -> typecheck -> build -> leak scan
npm run test:research  # contract, search, projection & handoff tests
npm run dev            # open local mobile-first reader
```

---

## Fork It for Your Own Domain

MKTHOT's engine is completely domain-agnostic. Swap `app/config/editorial-taste.md` and `app/scripts/lib/v2-sources.mjs` to turn this repository into a personal research workbench for **industrial design, architecture, game UX teardowns, or product strategy**.

👉 Follow the step-by-step guide in [docs/ADAPT_TO_YOUR_DOMAIN.md](docs/ADAPT_TO_YOUR_DOMAIN.md).

---

## Repository Structure

```text
MKTHOT/
├── desktop/                # Pure Swift 6 + SwiftUI macOS workbench & MKTHOTV2Validator CLI
├── site/                   # 390px mobile-first Vite + React 19 static reader & projection tools
├── app/
│   ├── content/research-cases/  # Single source of truth: 12 JSON dossiers + verified official-media
│   ├── config/                  # editorial-taste.md, visual order lock, 370-hash tombstone registry
│   └── scripts/                 # v2:validate, v2:sync, v2:discover, v2:leads, repository-policy
├── .agents/skills/         # mkthot-issue-run, mkthot-case-research, swiftui-pro
└── docs/                   # Architecture, data contracts, domain adaptation guide & assets
```

## Copyright & Privacy Guarantees

- **Strict Visual Rights Isolation**: Only `displayRights: "official-media"` press images are committed to Git (`nike-qinwen-paris.webp`, `nike-qinwen-gold.webp`). All 36 `local-study` third-party artworks are excluded from Git and replaced with editorial cover/provenance cards linking to `sourcePageUrl`.
- **Private Data Stays Local**: Personal annotations, brainstorms, and mobile imports live exclusively in `app/var/workbench-private/workspace.json` (`0600` file permissions, gitignored). See [SECURITY.md](SECURITY.md) and [docs/DECISIONS.md](docs/DECISIONS.md) for the full design rationale.

## License

- **Code, architecture & agent skills**: [MIT License](LICENSE)
- **Curated case analyses & third-party visual rights**: see [CONTENT_LICENSE.md](CONTENT_LICENSE.md) (CC BY-NC-SA 4.0 for original commentary; third-party marks & artworks remain property of their respective holders).
