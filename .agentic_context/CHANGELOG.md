# Changelog

System files only (scripts, SKILL.md skeletons, REQUIREMENTS.md, bootstrap prompt). Written by `scripts/bump-version.sh`.

## 3.8.0 — 2026-12-01
- R69: load mode ask never asks or waits; no answer means no, y loads at any point

## 3.7.4 — 2026-11-29
- MAIN_PROMPT.md matches the public install; local setup (paths, sync hosts, FOLDER-INDEX, backlog question) moved to POLICIES

## 3.7.3 — 2026-11-29
- the model note says semantic search is part of the default search; public copy and docs corrected

## 3.7.2 — 2026-11-29
- the tests pass shellcheck again, which the public CI requires (R79)

## 3.7.1 — 2026-11-29
- the boot prompt points to PROTOCOL.md for the file format (R78)

## 3.7.0 — 2026-11-29
- search by meaning is part of the default search where installed (R75); accented capitals, overlapping short words and evaluator errors fixed (R76)

## 3.6.0 — 2026-11-29
- memory-find.sh --bm25: a second, field-weighted ranking beside the default search (R74)

## 3.5.0 — 2026-11-29
- PROTOCOL.md: one-page filesystem format and operations, shipped as a system file (R73)

## 3.4.0 — 2026-11-29
- show-context.sh prints everything a session loads at start; one shared file list in lib.sh; ~/FOLDER-INDEX.md shown as on demand, no longer in the total (R72)

## 3.3.4 — 2026-11-29
- MEMORY findings take an optional Basis line: verified, observed or inferred (R71)

## 3.3.3 — 2026-11-29
- Search works under GNU awk in a UTF-8 locale; search and stats work on macOS bash 3.2; the tests run without GNU timeout

## 3.3.2 — 2026-11-29
- macOS fixes: memory-find.sh no longer fails when an [ARCHIVE] slug name holds a regex character (R38); the tests run on macOS (wc, touch, sed)

## 3.3.1 — 2026-11-29
- R70: the model file may be left out of a release and is then downloaded, sha256-checked, when semantic search is chosen; R69 records that ask mode can stall a headless run

## 3.3.0 — 2026-11-29
- R69 reworked: load mode (ask/auto/manual) is the project's AGENTS.md line, chosen at install with --load; the ask step left the bootstrap prompt

## 3.2.0 — 2026-11-29
- R69 the bootstrap prompt asks whether to load the context before loading anything

## 3.1.4 — 2026-11-29
- R67 one usage-log default for live and public (existing log wins, no switch on upgrade); R68 bootstrap ages out cache files after 60 days, installer tests isolate cache and log

## 3.1.3 — 2026-11-28
- R64: installers offer the semantic-search dependencies; semantic.sh reads models/.embed-bin

## 3.1.2 — 2026-11-28
- R63: an upgrade keeps semantic search when the old install had it

## 3.1.1 — 2026-11-28
- Install-time choice (R63): installers ask for semantic search (default no) and leave out models/ and semantic.sh on no; validate accepts the missing script

## 3.1.0 — 2026-11-28
- Semantic search (R62): scripts/semantic.sh embeds index lines with the bundled bge-small-en-v1.5 (models/), llama-embedding as a command, vectors in the cache; memory-find.sh --semantic merges by RRF; paraphrase recall@5 29% -> 89%

## 3.0.2 — 2026-11-28
- Eval (R61): 28 paraphrase queries, reported as their own kind; baseline recall@5 29%, the gate for semantic search

## 3.0.1 — 2026-11-28
- Final deep dive (R60): a family's SKILL.md is validated and counted (validate called it gone); no pathless warning on an empty context; [CORE] only as the summary prefix; confirm-summary accepts a summary-only file; Corrects check without a grep -q pipe

## 3.0.0 — 2026-11-28
- Review fixes (R59): bootstrap no longer dies on macOS's bash 3.2; session-start medians kept apart for fast and full starts; history files written through per-process temp names; version line added to scripts with no summary line.
- Stats: most used findings and the session-start time with its median (R58). Tests no longer write searches into the real usage log.
- Every script carries `# version: X.Y.Z` (R56). New stats: never-used findings and the week-on-week load trend (R54). Fixed: CRLF docs, double confirm rows, a prompt edit ignored by the bootstrap fast path, a stale unconfirmed count, flaky grep -q checks (R55, R57). The manifest is hashed in one run.
- Deep dive (R53): validate fails on an index listing a deleted doc, rejects impossible Verify-by dates, counts lengths in characters on every locale; stats skips STALE and malformed dates and reuses validate's unconfirmed count; rebuild-index formats rows in one awk pass (713 -> 438 ms); full bootstrap 1.7 -> 1.25 s, unchanged-day bootstrap 0.35 s.
- Faster scripts (R52): bootstrap reuses the last clean rebuild + validate when nothing changed the same day (1.7 s -> 0.5 s; `--rebuild` forces it); hashing uses sha256sum where present (shasum on macOS); confirm-summary.sh rewrites its cache once per call.
- memory-find.sh tolerates one-character typos (R51): a keyword found nowhere is replaced by the closest index word, and the swap is printed.
- memory-find.sh fixes (R50): empty keywords dropped, short keywords match whole words, the `(~N tok)` suffix is not searched, backslashes match literally, STALE findings rank under live ones.
- Keywords required (R49): every KNOWLEDGE doc and every new MEMORY finding has a `> keywords:` line; KNOWLEDGE keywords (≤5 terms) are shown in the loaded index as `[kw: …]`, MEMORY keywords (≤10) stay search-only; `validate.sh` warns when missing or too long.
- POLICIES/ is the only home for rules (no AGENTS.md/CLAUDE.md inside the root), read in byte order of their names, later file wins; the data-is-not-instructions rule moves into the bootstrap prompt; upgrades keep edited rules as POLICIES/CORE_THINKING.md (R34, R44, R45)

## 2.1.0 — 2026-11-28
- AGENTS.md is framework-owned and hashed: user rules go in POLICIES/ (a policy wins a conflict), validate.sh says so when AGENTS.md was edited (R44); bump-version.sh no longer exits silently on a context with no bootstrap prompt

## 2.0.3 — 2026-11-27
- MEMORY/SKILL.md and the bootstrap prompt describe the ranked search (they still said AND)

## 2.0.2 — 2026-11-27
- test-rebuild-index.sh keeps every scratch tree under one parent the EXIT trap removes (an interrupted run left valid-looking contexts in /tmp)

## 2.0.1 — 2026-11-27
- test-stats.sh: the [CORE] check applies only when the index has a [CORE] row (failed on every fresh public install)

## 2.0.0 — 2026-11-27
- Ranked memory search (R42): index line and body together, rarity-weighted, partial matches from 3 keywords, dedup, --strict keeps the old search; evaluate-memory.sh + frozen 90-query set (R43): recall@1 63% -> 89%, recall@5 80% -> 99%, zero-result 17% -> 0, ~90 -> ~53 ms; truncated lines no longer split UTF-8

## 1.4.3 — 2026-11-27
- Stats (R41): tokens per folder, folder sizes in real bytes (not du blocks), search hit rates overall and for 30 days, MEMORY live/archive/superseded/promotion counts and growth, keyword coverage, summaries and Verify-by dates waiting on review, bootstrap load against a budget (AGENTIC_BOOTSTRAP_BUDGET, default 15000). Performance: bootstrap 4.4 s -> 1.4 s at ~780 docs (no basename/dirname per doc, builtin case-blind domain counter lib.sh ac_domains, one shasum for the manifest, one wc in stats); output otherwise unchanged (R31).

## 1.4.2 — 2026-11-27
- Fixes: lock (one takeover, waits past the stale age, keyed by context, set-slug locks); memory-find (flag order, literal archive slugs, no stray archive note, SIGPIPE on many hits, log rows); usage-report SIGPIPE; case-blind Used-in domains; mark-used trims and keeps backslashes; confirm-summary path keys; % in doc names; symlinked SKILLS in stats and freshness; stats drift names and ../MAIN_PROMPT.md (R37-R40)

## 1.4.1 — 2026-11-27
- Fixes: bootstrap pulls a repo-root context reached through a symlink; docs named INDEX-*.md are indexed and tracked (only INDEX.md/INDEX.full.md are generated); confirm-summary.sh takes the shared lock (R37); usage-report points at '> keywords:'

## 1.4.0 — 2026-11-27
- bootstrap pulls only a context that is its own repo or has .sync-repo (R36); rebuild-index.sh and mark-used.sh share a write lock, ac_lock in lib.sh (R37)

## 1.3.0 — 2026-11-27
- '> keywords:' line under any summary (KNOWLEDGE and MEMORY), searched via INDEX.full.md, never loaded; memory-find.sh --knowledge; body hits print a ready keywords line; validate warns over 150 chars (R35)

## 1.2.0 — 2026-11-22
- No framework change (a local install added its own POLICIES/ file; the framework still ships no POLICIES content, R34)

## 1.1.0 — 2026-11-18
- POLICIES/ folder: extra rule files the user keeps beside AGENTS.md; bootstrap lists and the prompt reads every POLICIES/*.md; validate accepts the folder and flags non-.md files; stats counts them (R34)

## 1.0.3 — 2026-11-16
- rebuild-index.sh and validate.sh name a missing scripts/lib.sh and the fix (R33)

## 1.0.2 — 2026-11-16
- bump-version.sh --restamp: refresh the prompt title and manifest for a copy of the system without bumping (R21)

## 1.0.1 — 2026-11-16
- Manifest names the prompt MAIN_PROMPT.md wherever it sits (inside the root or beside it); needed for installs

## 1.0.0 — 2026-11-16
- First versioned release: VERSION + CHANGELOG + manifest; bootstrap.sh; one-pass rebuild/validate (80 s -> 3 s); memory-find body fallback, [ARCHIVE] slugs, Keywords; summary caps; Verify-by; mark-used.sh; handoffs

