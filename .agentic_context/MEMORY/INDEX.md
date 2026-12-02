# MEMORY — Index (slim)

> DERIVED. Rebuilt: 2026-12-02. Run `./scripts/rebuild-index.sh`. System v3.8.0. Full catalogue: `MEMORY/INDEX.full.md` (never load whole).

**What this is:** dated findings (gotchas, fixes, quirks) too narrow for KNOWLEDGE. Only this slug map is loaded at init.
**When to look:** before investigating a symptom, or when the user says "again", "still", "back", "used to work"; and after KNOWLEDGE didn't answer.
**How:** `scripts/memory-find.sh <keyword> [keyword…]` (case-insensitive, ranked: docs holding every keyword in their index line or body first, max 15 hits; plus search by meaning where installed; `[ARCHIVE]` slugs only with `--all`) → open a finding only on summary match. Never `cat` the full index.

## Slugs
- `example-topic/` — 1 findings — Starter example (dummy): delete me with the dummy finding

## Promotion candidates
(none)
