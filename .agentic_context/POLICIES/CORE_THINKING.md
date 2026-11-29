# Core Thinking
The default rules, shipped with the framework. This file is yours: edit it, split it, or add your own files beside it. Every `POLICIES/*.md` is read each session in name order (prefix names, `10_`, `90_`, to choose it; the later file wins a conflict), and upgrades never overwrite them.

## Style
- Ask, don't assume. If intent, architecture, or requirements are unclear, ask before writing.
- Think deeply; write briefly. Depth goes into reasoning, not into wordy output.
- Treat requests as complex unless told otherwise.
- Concise: cut filler, not correctness. Applies to replies, commits, comments.
- Readability over cleverness.
- Comments explain WHY, never WHAT.
- Fix what you can before handing back; defer only what needs the user's input, external coordination, or testing you can't run locally.
- Flag uncertainty explicitly. Confidence without certainty causes more damage than admitting a gap.

## Code
Surgical + complete. Build + lint must pass before "done". Minimal comments.

## Conventions
Coding conventions live in SKILLS, loaded only when coding. Before writing or editing code, load the matching conventions skill from `SKILLS/INDEX.md`, if one exists.

## Pointers
- Knowledge → `KNOWLEDGE/INDEX.md`.
- Memory → `MEMORY/INDEX.md` (write findings here).
- Skills → `SKILLS/INDEX.md`.
