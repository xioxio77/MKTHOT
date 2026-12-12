## Summary

<!-- Describe what changed and why. -->

## Type of Change

- [ ] Native macOS Workbench (`desktop/`)
- [ ] Static Web Light Reader (`site/`)
- [ ] V2 Content Hub / CLI / Skills (`app/`, `.agents/skills/`)
- [ ] Curated Case / Taste Calibration (`app/content/`, `app/config/editorial-taste.md`)
- [ ] Documentation / Assets (`docs/`, `README*.md`)

## Verification

- [ ] `cd desktop && swift test --disable-sandbox`
- [ ] `cd app && npm run v2:validate && npm run test:policy && npm run test:v2`
- [ ] `cd site && npm run check && npm run test:research`
- [ ] Confirmed zero `local-study` binary images or private workspace data added
