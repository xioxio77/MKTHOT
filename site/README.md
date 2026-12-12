# MKTHOT Web Light Reader (390px Mobile-First)

Static Vite + React 19 + TypeScript reading companion projected one-way from `../app/content/research-cases/`.

- **Copyright-safe projection**: only `official-media` images are copied into `public/images/`; `local-study` visuals project cleanly as provenance cards linking to `sourcePageUrl`.
- **Zero-backend mobile notes**: annotate any case or figure in the browser and export a `mkthot-mobile-handoff-1` JSON package to import into the native macOS workbench.

## Commands

```bash
npm install
npm run check          # project content + validate + typecheck + build + public artifact scan
npm run test:research  # contract, search, projection, and handoff regression suite
npm run dev            # local preview server
```
