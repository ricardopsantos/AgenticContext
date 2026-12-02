# .agentic_context — Requirements

Numbered, testable behavioural rules for the scripts in `scripts/`. Add a
requirement here in the same session as any change to them
(see `POLICIES/`). These R-numbers are the ones the scripts' comments and
`scripts/test-*.sh` checks cite; the viewer and MCP server keep their own
numbering in `documents/REQUIREMENTS.md`. Run `scripts/test-rebuild-index.sh` to verify.

## Index generation (`rebuild-index.sh`)

**R1.** A MEMORY finding whose summary begins `[STALE` MUST be routed to the
`## superseded/` tail section of `MEMORY/INDEX.md`, out of the active list.

**R2.** A MEMORY finding whose summary begins `[STALE`, `[PROMOTE?`, or
`[REVIEWED` MUST NOT receive the automatic
`[PROMOTE? auto — used in N domains]` tag, regardless of how many `**Used in:**`
domains it lists. A superseded, already-flagged, or explicitly-rejected finding
is not an open promotion candidate.

**R3.** The prefix keywords in R1/R2 MUST be matched on the opening bracket
alone. Each keyword may be followed by an explanation inside the same brackets
(`[STALE — superseded by <file>]`), so matching a closing `]` immediately after
the keyword silently disables both rules.

**R4.** A MEMORY finding with no recognised prefix and ≥3 distinct `**Used in:**`
domains MUST receive the automatic promotion tag.

## Integrity check (`validate.sh`)

**R5.** `validate.sh` MUST report a STRAY and exit non-zero for any
non-hidden entry at the context root other than `AGENTS.md`, `CLAUDE.md` (see
R44), `MAIN_PROMPT.md`, `README.md`, `REFERENCE.md`, `REQUIREMENTS.md`, `CHANGELOG.md`, `VERSION`, `LICENSE`,
`KNOWLEDGE/`, `MEMORY/`, `SKILLS/`, `POLICIES/` and `scripts/`. (Found on a live deployment:
~1.6 MB of `tmp_*` sweep logs sat committed at the root for a month, unflagged.)

**R6.** `validate.sh` MUST warn (never fail, exit code unchanged) for a MEMORY
finding whose summary starts `[STALE — superseded` and has no `**Superseded-by:**`
line, whose named `.md` target does not exist, or whose target (when under
`MEMORY/`) has no `**Corrects:**` line naming the stale file. Other `[STALE`
wording is not flagged.

**R7.** In the superseded tail section, `rebuild-index.sh` MUST print
`-> <replacement>` after a stale entry that carries `**Superseded-by:**`.

## Two-tier MEMORY index (`rebuild-index.sh`, `memory-find.sh`)

**R8.** `MEMORY/INDEX.md` (loaded at bootstrap) MUST be a slug map — slug,
finding count, one-line scope from `MEMORY/SLUGS.tsv` — plus the
`[PROMOTE?]` entries, and MUST NOT list ordinary finding summaries. The full
per-finding catalogue goes to `MEMORY/INDEX.full.md`, written before
`INDEX.md` so the freshness check holds. R1-R4 and R7 apply to the full file.

**R9.** A `MEMORY/<slug>/` folder with no `MEMORY/SLUGS.tsv` row MUST be warned
about on stderr by `rebuild-index.sh` (never fail).

**R10.** `scripts/memory-find.sh <kw…>` MUST search `INDEX.full.md`
case-insensitively, require every keyword to match, and cap output at 15 hits.
(Extended by R26-R28.)

## Bootstrap stats (`stats.sh`)

**R11.** The `BOOTSTRAP LOAD` table MUST list every file read at bootstrap
(including each folder's `SKILL.md` and every `[CORE]` KNOWLEDGE doc) by its
path relative to `<root>` (`~/` outside it), with an est. token count, and the
total line MUST state the file count. A listed file that does not exist MUST
print as `(MISSING)`, never be silently skipped.

**R12.** The SKILLS section MUST follow category symlinks (an install may link
its skill categories in from a shared skills repo) and count each `SKILL.md` as
one skill. (Found on a live deployment: it reported `files: 0` because plain
`find` does not follow symlinks.)

**R13.** The bootstrap prompt is `MAIN_PROMPT.md` inside the root, else a
`context.md` beside it. If that prompt names a root-level `.md` file that exists but is not
in the bootstrap list, `stats.sh` MUST print a `WARNING` line above the total
(never fail). `CHANGELOG.md` is exempt: the prompt names it as history, it is
never loaded.

## Usage log (`memory-find.sh`, `usage-report.sh`)

**R14.** Every `memory-find.sh` search MUST append one tab-separated line
`date<TAB>keywords<TAB>hit-count<TAB>mode` (mode = `index`, `body` or `none`)
to `$AGENTIC_USAGE_LOG` (default: see R67), including
zero-hit searches; a logging
failure MUST NOT fail the search. `scripts/usage-report.sh` summarises that log
(search count, top queries, zero-hit queries).

**R15.** `scripts/set-slug.sh <slug> "<description>"` MUST add or replace exactly
one `slug<TAB>description` row in `MEMORY/SLUGS.tsv`, keep the file sorted by
slug, and refuse a slug with no `MEMORY/<slug>/` folder or a description that is
empty or contains a tab or newline. `rebuild-index.sh` MUST NOT write
`SLUGS.tsv`: it is hand-written source, and two machines appending the same row
would conflict on the next `pull --rebase`.

**R16.** `validate.sh` MUST warn, never fail, when a `MEMORY/<slug>/` folder has
no `SLUGS.tsv` row (naming `set-slug.sh` as the fix) and when a row names a
folder that does not exist. A missing description is cosmetic and must not block
the bootstrap's self-heal step.

**R17.** `set-slug.sh` MUST refuse a slug that is empty, contains `/`, or starts
with `.`: a slug is a plain folder name directly under `MEMORY/`, and
`[ -d MEMORY/$slug ]` alone accepts `""` and `../KNOWLEDGE`.

**R18.** With no `MEMORY/<slug>/` folders, `rebuild-index.sh` MUST write a slim
index that says so (no literal `*/` glob row), and `memory-find.sh` MUST exit 0
with `no findings match` (and log the search), not abort silently.

**R19.** `validate.sh` MUST report `MEMORY/INDEX.md` as stale when
`MEMORY/SLUGS.tsv` is newer than it, since the slug descriptions are part of
that index.

## System version (`bump-version.sh`, `validate.sh`, `rebuild-index.sh`, `stats.sh`)

The system files are the ones that travel unchanged between installs:
`scripts/*.sh`, the three folder `SKILL.md` skeletons, this file and the
bootstrap prompt. Docs, findings and skills are content; git versions those.

**R20.** The context root MUST hold a `VERSION` file with one `X.Y.Z` line and a
`CHANGELOG.md` whose newest `## ` entry starts with that version. `validate.sh`
MUST warn (never fail) when `VERSION` is missing or malformed, or the two
disagree. No file carries a hand-written version line.

**R21.** `scripts/bump-version.sh <major|minor|patch|X.Y.Z> "<line>"` MUST write
the new version to `VERSION`, add a dated entry with that line at the top of
`CHANGELOG.md`, rewrite the bootstrap prompt's title to end
` (system vX.Y.Z)` (replacing an earlier stamp, not appending), and rewrite
`scripts/.system-manifest` (sha256 + path of every system file). It MUST refuse
an empty changelog line or a malformed version and leave `VERSION` unchanged.
`bump-version.sh --restamp` MUST do only the last two (prompt title and
manifest) for the current version, leaving `VERSION` and `CHANGELOG.md`
untouched, and MUST refuse when `VERSION` is missing or malformed. (A copy of the
system made for another install is restamped, not bumped.)

**R22.** `validate.sh` MUST warn, never fail, when a file in the manifest is
gone or its hash differs, when a `scripts/*.sh` file is not in the manifest, or
when the bootstrap prompt's title does not carry the current version. The fix
it names is `bump-version.sh`. The manifest names the bootstrap prompt
`MAIN_PROMPT.md` whether it sits inside the root or beside it, and `validate.sh`
MUST look in both places. (A changed script with no version bump is how
two installs end up running different systems under one name.)

**R23.** With a `VERSION` file present, `rebuild-index.sh` MUST stamp
`System vX.Y.Z.` into the header of all four derived indexes, and `stats.sh`
MUST print the version in a `== SYSTEM ==` section.

## One-call bootstrap (`bootstrap.sh`)

**R24.** `scripts/bootstrap.sh` MUST, in one run: pull the repo with
`--rebase --autostash` (skipped with `--no-pull` or outside a git clone with a
remote), rebuild the indexes, run `validate.sh` and print its findings and
verdict, list the absolute paths of the files to read (rule files, each
folder's `SKILL.md` and `INDEX.md`, every `[CORE]` doc), list each
`MEMORY/handoff/` finding whose summary does not start with `[STALE`, and print
`stats.sh` last under a `== STATS` heading. It MUST exit non-zero when the pull
or the validation fails.

## Summary size (`validate.sh`)

**R25.** `validate.sh` MUST warn, never fail, for a KNOWLEDGE summary longer
than 200 characters, a skill `description:` longer than 300, and a MEMORY
summary longer than 300. A MEMORY finding whose filename date is before
`MEMORY_CAP_SINCE` (default 20261116) MUST only be counted in one total line,
not listed. Limits are overridable (`AGENTIC_SUMMARY_MAX`,
`AGENTIC_SKILL_DESC_MAX`, `AGENTIC_MEMORY_SUMMARY_MAX`,
`AGENTIC_MEMORY_CAP_SINCE`). (KNOWLEDGE/INDEX.md cost 3.6k tokens in every
session because 22 of 24 summaries were paragraphs.)

## Search recall (`memory-find.sh`, `rebuild-index.sh`, `usage-report.sh`)

**R26.** When no index line matches, `memory-find.sh` MUST search the finding
files themselves (same AND, case-insensitive rule), print each hit as
`[body]` with its summary, and log the search with mode `body`. (39 of the
first 103 logged searches returned nothing.) Superseded as the default by
R42; kept as `memory-find.sh --strict`.

**R27.** A slug whose `MEMORY/SLUGS.tsv` description starts with `[ARCHIVE]`
MUST be left out of `memory-find.sh` results unless `--all` is given, and the
output MUST say how many hits were left out, including when there is no other
hit.

**R28.** A finding's optional `**Keywords:**` line MUST be appended to its
index line as ` [kw: …]`, so `memory-find.sh` matches those terms without a
body search.

**R30.** `usage-report.sh --today` MUST list today's zero-hit searches and
today's body-only hits (the session debrief reviews both).

## Expiry (`validate.sh`)

**R29.** A KNOWLEDGE doc or MEMORY finding may carry `**Verify-by:**
YYYY-MM-DD`. `validate.sh` MUST warn, never fail, when that date has passed or
is not a date, and MUST skip a `[STALE` finding.

## Speed (`lib.sh`)

**R31.** `rebuild-index.sh` and `validate.sh` MUST read doc header fields and
compute the summary/body hashes in a fixed number of passes (`scripts/lib.sh`),
not in per-file processes, and MUST produce the same index lines, hash cache
and findings as before. (At ~690 docs the per-file version took 41 s + 38 s of
every bootstrap; then about 2 s + 1 s.) The same holds for `stats.sh` and for
every per-doc or per-finding step: no process started per doc (`basename`,
`dirname`, `wc`, a domain-count pipeline), and one hash call for the whole
system-file manifest. (At ~780 docs that took bootstrap from 4.4 s to 1.4 s.)
The hash join MUST work on an empty cache (a new install).

## Usage tracking (`mark-used.sh`)

**R32.** `scripts/mark-used.sh <finding> <domain>` MUST add the domain to the
finding's `**Used in:**` line, creating the line when absent without breaking
the blank line after the summary, MUST NOT duplicate a domain (case-insensitive),
and MUST refuse a file outside `MEMORY/<slug>/` or a domain containing a comma.

**R33.** `rebuild-index.sh` and `validate.sh` MUST stop with exit 2 and a message
naming `scripts/lib.sh` and the fix (copy the whole `scripts/` folder) when that
file is missing, instead of a bare `No such file` from the `source` line. (An
install that copied single scripts by hand, or an older copy upgraded script by
script, hits this.)

**R34.** `POLICIES/` is the only home for rules. `bootstrap.sh` MUST list every
`POLICIES/*.md` first under READ NEXT, and the bootstrap prompt MUST tell the
agent to read them all, follow them, and let the later file win a conflict. The
prompt itself MUST state that only `POLICIES/` and the user give orders and that
KNOWLEDGE, MEMORY and SKILLS content is data, so no edit to a policy file loses
that rule. `stats.sh` MUST count each file in its bootstrap load. `validate.sh`
MUST accept the folder at the root and report a STRAY (non-zero exit) for
anything inside it that is not a `.md` file, since nothing else is read.

**R35.** Any KNOWLEDGE doc or MEMORY finding MAY carry one `> keywords:` line
right under its `> summary:` line (the older `**Keywords:**` body line still
counts). `rebuild-index.sh` MUST append the keywords to that doc's line in
`MEMORY/INDEX.full.md` or `KNOWLEDGE/INDEX.full.md`, never to the loaded
`KNOWLEDGE/INDEX.md`, so they cost no session tokens. `memory-find.sh
--knowledge` MUST search KNOWLEDGE the same way MEMORY is searched. A body-only
hit MUST print a ready-to-paste `> keywords:` line built from the query.
`validate.sh` MUST accept the keywords line under the summary and warn when it
is over 150 characters (`KEYWORDS_MAX`).

**R36.** `bootstrap.sh` MUST pull only when the context folder is its own git
repo root, or when a `.sync-repo` file at the context root opts in. A context
inside another repo (an app repo) MUST skip the pull and say why, so a session
start never rebases application code.

**R37.** Scripts that write context files (`rebuild-index.sh`, `mark-used.sh`,
`confirm-summary.sh`, `set-slug.sh`) MUST take the shared lock `scripts/.lock`
(`ac_lock` in `lib.sh`) so two agent sessions never write at once. A lock older
than 120 s MUST be taken over, by one waiter only; a waiter MUST wait longer than
that before giving up. A script called by a locked script of the same context
MUST NOT wait on its caller's lock; one of another context MUST.

**R38.** `memory-find.sh` MUST accept its flags in any order, match archive
slugs literally (regex characters included), print an archive note only when an
archive slug holds a hit, print the `(+N more)` line however many hits there are,
and keep the usage log at one 4-column row per search. `usage-report.sh` MUST
finish (exit 0) on a log of any size.

**R39.** A `Used in:` domain MUST be compared case-blind and without surrounding
space: `mark-used.sh` MUST NOT add a case variant, promotion MUST count variants
once, and `validate.sh` MUST flag them as duplicates. `mark-used.sh` MUST write
the domain verbatim (no backslash escapes).

**R40.** `confirm-summary.sh` MUST store the same root-relative path the cache
uses whatever form the path is given in (relative, `../`, absolute, through a
symlinked root), and MUST refuse a folder, a file outside the context, and a
file that is not an indexed doc.

**R41.** `stats.sh` MUST report, besides counts and sizes: the estimated
tokens of each folder's docs; folder sizes as the real bytes of their files;
memory-find.sh hit rates (index, body only, none) overall and for 30 days from
the usage log; MEMORY live, archive and superseded counts, promotion
candidates and growth over 7 and 30 days; keyword coverage per folder; how many
summaries are UNCONFIRMED and Verify-by dates passed or due within 14 days; and
the bootstrap total against a budget (`AGENTIC_BOOTSTRAP_BUDGET`, default
15000), printing `OVER BUDGET` when it is exceeded. It stays read-only, and
under R31 starts no process per doc.

## Ranked search and its measure (2.0)

**R42.** `memory-find.sh` MUST by default rank instead of filter: a doc
matches when its index line and its body together hold every keyword, and is
scored +100 if all are on the index line, +60 if all are in the body, +10 / +5
per keyword on the line / in the body, plus each matched keyword's rarity
(round(10·ln(docs / docs holding it))). With three or more keywords a doc
missing exactly one is listed after every full match, tagged
`[partial: -word]`; with two keywords it is not listed. Each path appears once;
ties sort by path, so results are deterministic. A top hit that is not an
index-line match is tagged `[body]`, logged with mode `body` and followed by the
ready-to-paste `> keywords:` line (R35). `[ARCHIVE]` hiding (R27) and logging
(R14) are unchanged; `--strict` runs the R10/R26 search. Truncated lines MUST
NOT end in a split UTF-8 character. (On the 90-query set of R43 it raised
recall@1 from 63% to 89% and recall@5 from 80% to 99%, and cut zero-result
queries from 17% to 0.)

**R43.** `evaluate-memory.sh` MUST score a finder on the frozen query set
`eval/memory-queries.tsv` (kind, query, expected path) and print recall@1,
recall@5, MRR, zero-result rate and mean latency per kind and overall, without
writing to the usage log. `--finder` scores another copy; `--misses` lists the
queries whose expected doc is not in the top 5. The set is regenerated only on
purpose, never edited to make a change look better.

**R44.** A context root holds no `AGENTS.md` or `CLAUDE.md` of its own.
`validate.sh` MUST warn (never fail) when `POLICIES/` has no `.md` file, and when
either name is left inside the root, since it is not read. The framework ships a
default `POLICIES/CORE_THINKING.md`. Installers MUST never overwrite an existing
policy file, and seed the default only on a fresh install or an upgrade from
before 3.0.0. Upgrading a root that has `AGENTS.md`: one that matches no
`AGENTS.md` the framework ever shipped (the user edited it) MUST become
`POLICIES/CORE_THINKING.md`, the user told to check it; an unedited one gives way
to the new default; with a `POLICIES/CORE_THINKING.md` already there, it is kept
and the installer MUST say where the old `AGENTS.md` is. Installers MUST create
`AGENTS.md` in the project folder, with the line for the load mode (R69), and `CLAUDE.md` importing it
(`@AGENTS.md`), only when absent; never change an existing one, and print the
line to add to it.

**R45.** `bootstrap.sh`, `stats.sh` and any other reader of `POLICIES/` MUST order
the files by the bytes of their names (`LC_ALL=C`), independent of the locale, so
the order is the same on every machine and a user chooses it with name prefixes.

**R46.** The installers MUST upgrade an install of every released system version
(1.4.2, 2.0.0, 2.1.0 and on) to the current one, keeping its KNOWLEDGE, MEMORY and
SKILLS, and leave it validating clean with the 3.0+ layout. `install.sh` MUST
accept a local tarball (`AGENTIC_CONTEXT_TARBALL=<file>`) so it is tested without
the network, and the blocks the two installers share (migration, rules, about the
user, dummy content, project pointers) MUST stay the same apart from comments and
messages. A successful `sync-from-live.sh` MUST carry a live script change into
the repo. Test: `Auxiliar/tests/run-tests.sh` in the AgenticContext repo.

**R47.** On a fresh install or an upgrade that has none, the installers MUST ask
for the user's name (or take `--user-name <name>`) and write
`POLICIES/ABOUT_USER.md` holding "The user name is <name>.". A blank answer,
`--yes` without `--user-name`, or no terminal skips it; an existing file is never
changed.

**R48.** The published repository MUST hold `AGENTS.md` at its top (read
`MAIN_PROMPT.md` before the first reply) and `CLAUDE.md` importing it
(`@AGENTS.md`), so an agent opened in a clone loads the system by itself.

**R49.** Every KNOWLEDGE doc and every MEMORY finding dated from 2026-11-28
MUST carry a `> keywords:` line under its summary; `validate.sh` MUST warn when
one is missing (older findings are only counted). KNOWLEDGE keywords MUST be
printed in the loaded `KNOWLEDGE/INDEX.md` as `[kw: …]` and capped at 5 terms
and 60 characters, since every session pays for them; MEMORY keywords stay
search-only (R35) and are capped at 10 terms and 150 characters. This
supersedes R35's "never in the loaded KNOWLEDGE/INDEX.md". A body change (the
summary-hash staleness check) MUST ask to re-check the summary and the
keywords, since the keywords line is part of the hashed body.

**R50.** `memory-find.sh` MUST: drop empty or blank keywords (none left is a
usage error, exit 2); match a keyword of 3 characters or fewer as a whole word
only ("pi" never matches "api"), in index lines and bodies; never match the
` (~N tok)` cost suffix of an index line; pass keywords to awk unescaped, so a
backslash in a query matches literally; count a keyword's rarity over index-line
hits as well as body hits; and rank a `[STALE …]` finding below the live
findings that match as fully.

**R51.** When a keyword of 4 or more characters matches nowhere (no index line,
no body), `memory-find.sh` MUST search instead for the most common index word
exactly one edit away (one character wrong, missing or extra, or two adjacent
characters swapped), and MUST print `(no match for "<typed>"; searched
"<used>" instead)`. A keyword that matches anywhere is never changed.

**R52.** `bootstrap.sh` MUST reuse the output of its last clean rebuild and
validate (a stamp per context root under `$XDG_CACHE_HOME/agentic-context`,
never inside the repo) when it is the same day, the same `VERSION`, and no file
or folder under the context is newer than the stamp; `--rebuild` MUST force the
full run, and a failed run MUST NOT be stamped. Scripts MUST hash with
`sha256sum` where present and `shasum -a 256` otherwise (same output), and
`confirm-summary.sh` MUST rewrite `.summary-hashes` once per call.

**R53.** Deep-dive fixes, 2026-11-28. `validate.sh` MUST fail when
`KNOWLEDGE/INDEX.full.md` or `MEMORY/INDEX.full.md` lists a doc that no longer
exists; MUST call a `Verify-by:` date BAD unless it is a real YYYY-MM-DD (month
01-12, day 01-31); and MUST measure summary, keyword and description lengths in
characters, the same under every locale (`ac_nchar`, and `scan_docs` reporting
the lengths and keyword count). `stats.sh` MUST skip `[STALE]` docs and
malformed dates in its Verify-by counts, as `validate.sh` does, and MUST use
`AC_UNCONFIRMED` when `bootstrap.sh` passes it instead of hashing every doc
again. `rebuild-index.sh` MUST format index rows in one awk pass with output
identical to the per-doc shell loop it replaced.

**R54.** `stats.sh` MUST report live findings older than 60 days with no
`**Used in:**` line (STALE and `[ARCHIVE]`-slug findings excluded), and the
bootstrap load next to the newest entry at least 7 days old, from one
`date tokens` line per day kept outside the repo under
`${XDG_CACHE_HOME:-~/.cache}/agentic-context/`.

**R55.** `test-rebuild-index.sh` MUST NOT fail a passing check because
`grep -q` exits early under `pipefail`: inside the test file `grep -q` reads its
whole input.

**R56.** Every script under `scripts/` and `SKILLS/meta/*/scripts/` MUST carry
`# version: X.Y.Z` directly under its `# summary:` line. `bump-version.sh`
writes it (replacing, never duplicating) before hashing the manifest, and
`validate.sh` warns when a script's line differs from `VERSION`.

**R57.** Bug fixes, 2026-11-28: a CRLF doc MUST NOT leak `\r` into indexes or
checks; `confirm-summary.sh` given the same path twice MUST keep one cache row;
`bootstrap.sh` MUST NOT reuse its saved run when `MAIN_PROMPT.md` beside the
root changed; the unconfirmed count passed to `stats.sh` MUST come from this
run's validate output.

**R58.** `stats.sh` MUST list the three findings used in the most distinct
domains (from `**Used in:**`, case-blind; opens are not logged), and, when
`bootstrap.sh` passes `AC_BOOT_MS`, the session-start time before stats with
the median of the last 10, kept under `${XDG_CACHE_HOME:-~/.cache}/agentic-context/`.
`test-rebuild-index.sh` MUST point `AGENTIC_USAGE_LOG` at a temp file so no test
search reaches the real usage log.

**R59.** Review fixes for R54-R58: `bootstrap.sh` MUST run under bash 3.2
(read `EPOCHREALTIME` only when set, else time with perl, else skip timing);
each session-start time MUST be saved with its mode (`fast` reuse or `full`)
and the median MUST count only starts of the same mode; history files MUST be
written through a per-process temp name; `bump-version.sh` MUST add the version
line under the shebang when line 2 is not a `# summary:` line.

**R60.** Final deep-dive fixes, 2026-11-28: `validate.sh` and `stats.sh` MUST
treat a `SKILL.md` inside a KNOWLEDGE/MEMORY family as a doc, as
`rebuild-index.sh` indexes it (validate called it "gone" and never checked it);
`validate.sh` on a context with no docs MUST NOT print a pathless warning;
`bootstrap.sh` and `stats.sh` MUST load as `[CORE]` only a doc whose summary
starts with the tag; `confirm-summary.sh` MUST confirm a file holding only its
summary line (it exited 1 with no message); the `Corrects:` back-link check MUST
NOT pipe into `grep -q` (SIGPIPE race under pipefail).

**R61.** `eval/memory-queries.tsv` MUST hold a `paraphrase` kind: real questions
worded without the finding's own terms, the measure for semantic search.
`evaluate-memory.sh` MUST report that kind on its own row. (No unit test: an
eval report label; the eval run itself is the check.)

**R62.** Semantic search is optional. `scripts/semantic.sh` MUST embed each
doc's index line with a local model (default `models/bge-small-en-v1.5-f16.gguf`,
bundled or downloaded at install (R70), source in
`models/README.md`) through `llama-embedding`,
run as a command, not a service, and keep the vectors per machine in the cache
folder, never in the repo, embedding only lines that changed and rebuilding all
when the model changes. `memory-find.sh --semantic` MUST merge both rankings
(reciprocal rank fusion, semantic list at half weight, docs holding every
keyword kept first in keyword order), tag docs found only by meaning
`[semantic]`, and, without the model, tool or numpy, say so and print the
keyword results. Measured 2026-11-28: paraphrase recall@5 29% -> 89%, other kinds
unchanged at recall@5.

**R63.** Semantic search is chosen at install time. The installers MUST ask
(default no; `--semantic` / `--no-semantic` answer it, `--yes` takes no;
an upgrade of an install that has it keeps it unless `--no-semantic`) and,
on no, MUST leave out `models/` and `scripts/semantic.sh`. `validate.sh` MUST
NOT flag a left-out `scripts/semantic.sh`; `memory-find.sh --semantic` there
says semantic search is unavailable and prints the keyword results.

**R64.** After a yes to semantic search the installers MUST check python3,
numpy and `llama-embedding`, and, on a terminal, offer to install what is
missing (macOS: Homebrew; Linux: apt for python3/numpy, llama.cpp built from
source into a folder the user picks, default `~/llama.cpp`). They MUST record
the binary's path in `models/.embed-bin`, which `semantic.sh` reads before PATH.
Under `--yes` they install nothing and print the missing pieces.

**R65.** An existing install MUST be upgraded in place (its KNOWLEDGE, MEMORY,
SKILLS and POLICIES kept), with `--force` and `--yes` too; only `--fresh`
deletes it. `--dry-run` MUST say what an install would do and change nothing.
An upgrade keeps the old install's skill categories and its search usage log.

**R66.** On a terminal, an installer that finds an install asks: keep the files
and upgrade (default) or delete everything and install fresh (confirmed by
typing DELETE). An upgrade always installs the new `scripts/*.sh`,
`MAIN_PROMPT.md` and `KNOWLEDGE/`, `MEMORY/`, `SKILLS/` `SKILL.md` files, and
keeps every other user file. A context holding `.live-source` (the one the
system is developed in) is never installed over.

**R67.** The usage log default MUST be the same in the live and public
scripts and MUST NOT switch on upgrade: the first that exists of
`~/logs/agentic-context-usage.log` and `~/.agentic-context-usage.log`; with
neither, `~/logs/agentic-context-usage.log` when `~/logs/` exists, else
`~/.agentic-context-usage.log`. `$AGENTIC_USAGE_LOG` overrides it.

**R68.** Per-machine files under `${XDG_CACHE_HOME:-~/.cache}/agentic-context/`
(bootstrap stamps, load and boot history, semantic vectors) stay outside the
context folder. `bootstrap.sh` MUST delete those not modified for 60 days, and
the installer test suite MUST run with its own cache folder and usage log so a
test run leaves nothing in the real ones.

**R69.** The load mode lives in the project's `AGENTS.md` line, never in the
bootstrap prompt. Installers take `--load ask|auto|manual` (default `ask`;
asked on a terminal only when `AGENTS.md` is new; any other value is refused).
`ask`: MUST NOT ask, stop or wait: no answer means no and the first message is
done at once; "y" or "load context" loads at any point. `auto`: load before the first reply. `manual`: load only when the
user writes "load context". A headless run cannot tell that it is one and
does its task without the context, so the docs MUST send scripted runs to `--load auto`. An existing `AGENTS.md` is never changed (an upgrade
keeps its mode); with `--load` naming another mode the line to paste is printed.

**R70.** A distribution may leave the model file out (the public release does:
67 MB). After a yes to semantic search, and only then, the installers MUST take
the old install's copy on an upgrade, else download it from the pinned revision
named in `models/README.md`, and accept either only when its sha256 matches. A
failed or wrong download leaves no file, does not fail the install, and is
reported with how to try again.

**R71.** A MEMORY finding MAY carry `**Basis:** verified | observed | inferred` (tested it, saw it
happen, concluded it without checking). The line is documented in the template in `MEMORY/SKILL.md`;
`validate.sh` MUST NOT require it or warn about a finding for having or lacking it.

**R72.** `show-context.sh` MUST print the full text of every file a session reads
at start, in load order (the bootstrap prompt, `POLICIES/*.md`, each folder's
`SKILL.md` and `INDEX.md`, the `[CORE]` KNOWLEDGE docs), each under a header with
its path and estimated tokens, then their total; `--list` prints paths and tokens
only. `bootstrap.sh`, `stats.sh` and it MUST take that list from one place
(`lib.sh`). Text not read at start MUST stay out of the total and under its own
heading: the project's `AGENTS.md` and `CLAUDE.md`, and `~/FOLDER-INDEX.md`, which
`stats.sh` MUST also show as on demand and not count. It is read-only: no pull, no
rebuild, nothing written.

**R73.** `PROTOCOL.md` in the context root MUST describe, on one page (90 lines at
most) and without needing any script, the layout, the document format with every
field and marker the scripts read, the operations discover, read, search,
capture, revise, retire and reconcile (input, output, invariants), and the rules
that always hold. Its example document MUST validate and be found by search as
written. It is a system file: hashed by `bump-version.sh`, shipped by the
installers and the publish and sync scripts, and allowed at the context root.

**R74.** `memory-find.sh --bm25` MUST rank by BM25 over four fields (title and
file path, summary and keywords weigh 3, body 1; k1 1.2, b 0.75), list a doc
holding any keyword (tagged `[partial: -word]` when one is missing), halve the
score of a `[STALE` doc, and otherwise keep the default search's output, typo
correction, archive hiding, `--knowledge`, `--all` and log. The default search
stays R42 and unchanged. It refuses `--strict`, and `--semantic`: merged with the
semantic list it found less (recall@5 87% against 97%). Measured 2026-11-29 on
the 118 queries of R43, without semantic search: recall@1 72% to 77%, recall@5
82% to 92%, zero results 10% to 0%, paraphrase recall@5 29% to 71%; recall@1 fell
on `summary+body` (87% to 80%) and `stray-word` (100% to 93%); about 40 ms
slower. `evaluate-memory.sh --bm25` scores it.

**R75.** Where semantic search is installed (R62), the default `memory-find.sh`
search MUST include it, merged as R62 says, with no flag. `--no-semantic` or
`AGENTIC_SEMANTIC=0` MUST give the keyword search (R42) alone; `--strict` and
`--bm25` stay keyword only. With nothing installed it MUST say nothing about it;
installed but not working, or asked for with `--semantic`, it MUST say so and
print the keyword results. When no keyword matches, hits found by meaning MUST be
announced as possibly unrelated. The usage log (R14) MUST record the keyword
search's hit count and mode, so a gap in the memory stays visible. Measured
2026-11-29 on 118 queries: top-5 recall 82% to 97%, no results 10% to 0%, about
420 ms a search against 85 ms; a machine's first search builds the vectors
(47 s for 757 findings). Supersedes R62 on when the merge happens.

**R76.** Keyword matching MUST lower-case accented Latin capitals (U+00C0 to
U+00DE) as it does ASCII, and MUST NOT count a keyword of 3 characters or fewer
inside longer text where occurrences overlap. `evaluate-memory.sh` MUST stop with
an error when the finder exits non-zero, and take `--no-semantic`.

**R77.** `semantic.sh` MUST ask `llama-embedding` again, up to 3 times, when it
exits 0 with output that is not complete (invalid JSON, or fewer vectors than
texts), and report it when all 3 are.

**R78.** `MAIN_PROMPT.md` MUST name `<root>/PROTOCOL.md` as the definition of
the document layout and operations, to be read before creating or editing a
document without the scripts. It MUST NOT be loaded at session start, and
`stats.sh` MUST NOT report it as a missing load.

**R79.** Every script in `scripts/` MUST pass `shellcheck -S error`: the public
repository's CI runs it. The test skips where `shellcheck` is not installed.
