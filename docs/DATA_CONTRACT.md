# MKTHOT V2 Data Contracts

All schemas are UTF-8 JSON, case-sensitive, array-order-preserving, and validated across both Swift (`MKTHOTCore`) and Node.js (`v2:validate` / `validate-projection.mjs`).

## 1. Canonical Research Case (`app/content/research-cases/<slug>.json`)

Every formal V2 dossier must declare all **15 top-level fields** (unknown top-level keys are rejected):

| Field | Type | Contract |
|---|---|---|
| `id` | `string` | URL-safe stable slug (e.g., `gl-2026-kfc-dune-12th-spice`) |
| `revision` | `string` | Editorial revision tag (e.g., `v2-r1`, `v2-r2`) |
| `contentHash` | `string` | 64-char lowercase SHA-256 computed by Swift `MKTHOTV2Validator` |
| `title` | `string` | 14–26 char sharp editorial headline (no channel prefix) |
| `dek` | `string` | One-sentence lead framing the core observation |
| `question` | `string` | Central analytical question driving the dossier |
| `valueType` | `enum` | `learnable-play` \| `interesting-case` \| `recordable-error` \| `noteworthy-trend` |
| `themes` | `string[]` | Non-empty thematic tags |
| `sections` | `Section[]` | Deep-dive body for the Mac workbench (`title`, `paragraphs[]`, `sourceIds[]`); supports `[ 图 01 ]` figure anchors |
| `sources` | `Source[]` | Primary & comparison references (`id`, `title`, `publisher`, `url`, `note`); at least one public HTTP(S) source required |
| `channels` | `Channel[]` | Channel-by-channel observation notes (`channel`, `finding`, `sourceIds[]`) |
| `openQuestions` | `string[]` | 2–3 high-tension open questions for Mac annotations & debate |
| `visualReferences` | `VisualRef[]` | Ordered artworks (`label`, `observation`, `url`, `sourcePageUrl`, `asset`, `sha256`, `displayRights`, `observedAt`) |
| `webEdition` | `object` | `{ representativeAsset, body }` — 250–380 char plain-text mobile summary (no `**` bold markers) |
| `evidenceBoundary` | `string` | 10–450 char transparent disclosure of scope limits & unknowns |

Figure order stability is enforced by `app/config/research-visual-order.v1.json`: existing figures keep fixed 1-based indices (`figureNumber`) so mobile annotations and Mac pins never drift; new figures may only append at the tail.

## 2. Private Mac Workspace (`app/var/workbench-private/workspace.json`)

- Schema: `mkthot-private-workspace-1` (gitignored, file mode `0600`, atomic `fsync` write).
- Stores `originals`, `lastSession`, `figureNotes` (normalized 0–1 `pin` coordinates + `editHistory`), `textHighlights`, `brainstorms`, `topics` (with directed comparison `pairs`), `agentRounds`, `obsidianCandidates`, `collectedItems`, `readIds`, and `snapshots` (preserving old dossier versions when a case revises).

## 3. Web → Mac One-Way Handoff (`mkthot-mobile-handoff-1`)

Exported from the static 390px mobile reader with zero backend account required:

```json
{
  "schemaVersion": "mkthot-mobile-handoff-1",
  "exportedAt": "2026-12-12T08:00:00+08:00",
  "deviceLabel": "mobile-web",
  "items": [
    {
      "itemId": "m-001",
      "caseId": "gl-2026-kfc-dune-12th-spice",
      "asset": null,
      "figureNumber": 1,
      "kind": "both",
      "note": "Compare the packaging reveal pacing with local limited-edition food collabs.",
      "updatedAt": "2026-12-12T07:55:00Z",
      "withdrawn": false
    }
  ]
}
```

Imports are deterministic and idempotent: conflicts are rejected cleanly without mutating the workspace, and withdrawn items stay withdrawn across replays.

## 4. Historical Retirement Tombstone (`app/config/purged-selection-hashes.v1.json`)

Stores 370 opaque SHA-256 normalized URL hashes of permanently retired low-bar candidates so automated discovery and future agent runs can never re-introduce rejected noise.
