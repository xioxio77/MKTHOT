# Contributing to MKTHOT

Thank you for your interest in MKTHOT. Whether you are a marketer nominating a sharp campaign, a designer improving editorial typography, or a Swift/TypeScript engineer tightening the workbench, your contributions are welcome.

## Ways to Contribute

1. **Nominate a Case or Counter-Argument** — Use the [Case Nomination](.github/ISSUE_TEMPLATE/case-nomination.yml) issue template. Good nominations include primary visual links, exact launch timing, and at least one real trade-off or blind spot (no PR fluff).
2. **Improve the Native macOS App or Web Reader** — Fix layout edge cases, accessibility, keyboard shortcuts, or performance in `desktop/` or `site/`.
3. **Share a Domain Adaptation** — Adapted MKTHOT for architecture, industrial design, game systems, or investment memos? Open an issue or PR sharing your `editorial-taste.md` & source config pattern.

## Non-Negotiable Boundaries

- **Copyright & Image Rights Hygiene**:
  - Never commit `displayRights: "local-study"` third-party campaign photos, press screenshots, or private files into Git.
  - Only verified `official-media` press assets may reside in `app/content/research-cases/materials/`.
  - `site/public/images/` and `site/dist/` are checked automatically by `--scan-public-artifacts`; any leak fails CI.
- **No Private Workspace Leakage**:
  - Personal notes live strictly in `app/var/workbench-private/` (gitignored, `0600` permissions).
- **Evidence-First Editorial Bar**:
  - Every case JSON must supply all 15 top-level V2 fields, explicit `evidenceBoundary`, 2–3 open questions with genuine tension, and zero fabricated URLs or `[ 图 N ]` out-of-range markers.

## Verification Checklist Before Opening a PR

Run all relevant checks locally before submitting:

```bash
# 1. Native macOS Swift tests
cd desktop && swift test --disable-sandbox

# 2. Content hub contract & repository policy checks
cd ../app && npm install && npm run v2:validate && npm run test:policy && npm run test:v2

# 3. Mobile-first Web projection, typecheck, build & artifact leak scan
cd ../site && npm install && npm run check && npm run test:research
```

## Pull Request Style

- Keep PRs focused on one coherent change.
- Explain **why** the change improves reading clarity, evidence rigor, or local-first reliability.
- Include light + dark screenshots for visual or layout changes.
