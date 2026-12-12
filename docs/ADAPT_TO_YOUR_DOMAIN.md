# Adapt MKTHOT to Your Own Domain (in 15 Minutes)

While the bundled curated library focuses on **brand marketing and creative craft**, MKTHOT's engine, native macOS workbench, mobile companion, and taste-calibration loop are completely domain-agnostic.

You can fork this repository and turn it into a personal research OS for:
- **Architecture & Spatial Design** (building details, floor plans, material comparisons)
- **Game Design & UX Teardowns** (onboarding flows, HUD layouts, monetization mechanics)
- **Industrial & Packaging Design** (physical ergonomics, structural craft, unboxing)
- **Product Strategy & Equity Research** (earnings decks, pricing page evolution, competitive positioning)

## Step 1: Fork & Reset the Curated Library

```bash
git clone https://github.com/xioxio77/MKTHOT.git my-research-os
cd my-research-os
```

- Replace the case JSON files in `app/content/research-cases/` with your first 1–3 seed dossiers (keep `nike.json` temporarily as a schema reference while testing).
- Reset `app/content/research-cases/index.json` and `app/config/research-visual-order.v1.json` to match your seed cases.
- Keep `app/config/purged-selection-hashes.v1.json` structure (or adapt the validator threshold in `app/scripts/v2-validate.mjs` if starting from 0 retired hashes).

## Step 2: Rewrite Your Taste Calibration Document

Open `app/config/editorial-taste.md` — this is the soul of the flywheel. Define:
1. **Your high-bar admission criteria** (what genuinely sharpens your judgment vs. industry noise).
2. **Your 3 explicit rejection categories** (the specific "pseudo-good" slop common in your field).
3. **3–5 positive benchmark anchors** (examples you personally love, plus one real trade-off for each).

## Step 3: Swap Discovery Sources

Edit `app/scripts/lib/v2-sources.mjs` to point at your field's highest-signal RSS feeds and public list pages, and update the 4 blind-spot radar tracks in `.agents/skills/mkthot-issue-run/SKILL.md`.

## Step 4: Run Your First Calibrated Sprint

1. Point Claude Code, Codex, or Antigravity at `.agents/skills/mkthot-issue-run/SKILL.md` and trigger your first 7-day or 30-day sprint.
2. Validate both ends:
   ```bash
   cd app && npm run v2:validate
   cd ../site && npm run check
   ```
3. Launch the native macOS workbench to inspect visuals, drop coordinate pins, and write candid rebuttals:
   ```bash
   cd ../desktop && swift run --disable-sandbox MKTHOTApp
   ```
4. Feed your Mac annotations back into `app/config/editorial-taste.md` before running Issue 02. Every cycle gets sharper because the taste bar belongs to you, not a generic prompt.
