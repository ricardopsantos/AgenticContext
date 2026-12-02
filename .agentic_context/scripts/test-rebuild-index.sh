#!/usr/bin/env bash
# summary: Tests every script requirement except the stats ones (R1-R10, R14-R32, R42: index, search, slugs, validate, versioning, bootstrap, mark-used) against throwaway context trees; run by hand.
# version: 3.8.0
# Tests REQUIREMENTS.md R1-R4,R7 for rebuild-index.sh and R5,R6 for validate.sh.
# Builds a throwaway context tree in $TMPDIR so the real KNOWLEDGE/MEMORY/SKILLS
# are never touched, runs the real script against it, and asserts on the output.
# A stock macOS has no GNU timeout: stand in with the same exit code (124 when the time runs out).
command -v timeout >/dev/null 2>&1 || timeout () { perl -e '$t = shift; $p = fork // die; if (!$p) { setpgrp; exec @ARGV; exit 127 } $SIG{ALRM} = sub { kill "TERM", -$p; waitpid $p, 0; exit 124 }; alarm $t; waitpid $p, 0; exit($? >> 8)' "$@"; }
set -uo pipefail
# R55: grep -q exits at its first match; under pipefail the writer feeding it then dies of SIGPIPE and a passing
# check fails at random (107 checks pipe into grep -q). In this file grep -q reads all input and discards it.
grep () {
  local a=() q=0 x
  for x in "$@"; do [ "$x" = -q ] && q=1 || a+=("$x"); done
  if [ "$q" -eq 1 ]; then command grep "${a[@]}" >/dev/null; else command grep "$@"; fi
}

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
AGENTIC_USAGE_LOG=$(mktemp); export AGENTIC_USAGE_LOG   # R58: no test search lands in the real usage log
XDG_CACHE_HOME=$(mktemp -d); export XDG_CACHE_HOME   # R52: bootstrap stamps never touch the real ~/.cache
pass=0; fail=0
export AGENTIC_SEMANTIC=0   # R75: the keyword tests give the same result on every machine; R62 and R75 turn it on
unset AC_LOCKED   # a lock held by the calling shell would let the R37 waits pass straight through

check () { # check <description> <condition-result>
  if [ "$2" = "0" ]; then pass=$((pass+1)); printf '  ok   %s\n' "$1"
  else fail=$((fail+1)); printf '  FAIL %s\n' "$1"; fi
}

# One parent for every tree this test makes: $work, and (through TMPDIR) every later mktemp. The trees made
# further down were removed only by the last line, so an interrupted run left a valid-looking context in /tmp
# (an MCP root-discovery test then found it). Beside $work, not in it: $work is a context root (R5).
base=$(mktemp -d); work="$base/work"; mkdir -p "$work"
export TMPDIR="$base/tmp"; mkdir -p "$TMPDIR"
trap '[ -n "${KEEP:-}" ] || rm -rf "$base"; [ -z "${KEEP:-}" ] || echo "$base"' EXIT

mkdir -p "$work"/{KNOWLEDGE,MEMORY/slug,SKILLS}
printf 'slug\ta test slug\n' > "$work/MEMORY/SLUGS.tsv"
cp "$SCRIPT_DIR/rebuild-index.sh" "$work/scripts_rebuild.sh" 2>/dev/null || {
  echo "cannot find rebuild-index.sh next to this test"; exit 2; }
mkdir -p "$work/scripts"; mv "$work/scripts_rebuild.sh" "$work/scripts/rebuild-index.sh"
cp "$SCRIPT_DIR/lib.sh" "$work/scripts/"       # sourced by rebuild-index.sh and validate.sh
chmod +x "$work/scripts/rebuild-index.sh"

# Three domains each, so the >=3 auto-tag threshold is met in every case and the
# prefix is the only variable under test.
finding () { # finding <file> <summary>
  printf '# T\n> summary: %s\n\n**Discovered:** 2026-01-01\n**Used in:** a, b, c\n' \
    "$2" > "$work/MEMORY/slug/$1"
}
finding stale.md    '[STALE — superseded by other.md] a superseded plan'
finding promote.md  '[PROMOTE? hand] a hand-flagged finding'
finding reviewed.md '[REVIEWED 2026-08-07 — not for promotion, settled] a rejected finding'
finding plain.md    'an ordinary finding with no prefix'

( cd "$work" && ./scripts/rebuild-index.sh ) >/dev/null 2>&1
idx="$work/MEMORY/INDEX.full.md"
[ -f "$idx" ] || { echo "no INDEX.full.md produced"; exit 2; }

# R1 — the stale entry sits below the superseded heading, not in the active list.
head_line=$(grep -n '^## superseded/' "$idx" | cut -d: -f1)
stale_line=$(grep -n 'slug/stale\.md' "$idx" | cut -d: -f1)
[ -n "$head_line" ] && [ -n "$stale_line" ] && [ "$stale_line" -gt "$head_line" ]
check "R1 [STALE — …] routed to the superseded tail section" $?

# R2 — none of the three prefixed entries may carry the auto tag.
for p in stale promote reviewed; do
  ! grep "slug/${p}\.md" "$idx" | grep -q 'PROMOTE? auto'
  check "R2 [${p}] not auto-tagged despite 3 used-in domains" $?
done

# R3 — guards the actual regression: a pattern anchored on "]" would drop both
# rules for every real finding, which all carry an explanation in the brackets.
grep -q '"\[STALE\]"\*' "$SCRIPT_DIR/rebuild-index.sh"
check "R3 no closing-bracket-anchored [STALE] pattern remains" $((1-$?))

# R4 — the unprefixed entry still gets tagged, so R2 did not over-suppress.
grep 'slug/plain\.md' "$idx" | grep -q 'PROMOTE? auto — used in 3 domains'
check "R4 unprefixed finding at 3 domains is auto-tagged" $?

# R5 — validate.sh flags an unexpected entry at the context root, and only that.
# (AGENTS.md/CLAUDE.md are no stray either, but are warned about: R44 below.)
cp "$SCRIPT_DIR/validate.sh" "$work/scripts/validate.sh"; chmod +x "$work/scripts/validate.sh"
touch "$work/README.md" "$work/.DS_Store"
out=$( cd "$work" && ./scripts/validate.sh --content 2>&1 )
! printf '%s' "$out" | grep -q 'context root'
check "R5 clean root (rule files + dotfile) not flagged" $?
touch "$work/tmp_sweep.log"
out=$( cd "$work" && ./scripts/validate.sh --content 2>&1 ); rc=$?
printf '%s' "$out" | grep -q 'STRAY (unexpected entry at context root): tmp_sweep.log' && [ "$rc" -ne 0 ]
check "R5 tmp_sweep.log at root flagged as STRAY, non-zero exit" $?

# R6/R7 — supersede links: validate.sh warns without failing; the index shows the arrow.
rm -f "$work/tmp_sweep.log"
mkdir -p "$work/MEMORY/sup"
sup () { printf '# T\n> summary: %s\n\n**Discovered:** 2026-01-01\n%s\n' "$2" "$3" > "$work/MEMORY/sup/$1"; }
sup new.md  'the replacement' '**Corrects:** old.md'
sup old.md  '[STALE — superseded by new.md] the old one' '**Superseded-by:** new.md'
sup nolink.md '[STALE — superseded by new.md] no field' ''
sup gone.md '[STALE — superseded by x.md] missing target' '**Superseded-by:** missing.md'
sup noback.md '[STALE — superseded by plain.md] no back-link' '**Superseded-by:** slug/plain.md'
sup fixed.md '[STALE — fixed] closed out, not superseded' ''
( cd "$work" && ./scripts/rebuild-index.sh ) >/dev/null 2>&1
out=$( cd "$work" && ./scripts/validate.sh --content 2>&1 ); rc=$?
printf '%s' "$out" | grep -q "NO 'Superseded-by:'.*nolink.md"
check "R6 superseded finding without Superseded-by: warned" $?
printf '%s' "$out" | grep -q "target missing (missing.md).*gone.md"
check "R6 missing Superseded-by target warned" $?
printf '%s' "$out" | grep -q "lacks back-link.*plain.md"
check "R6 target without Corrects: back-link warned" $?
! printf '%s' "$out" | grep -qE "sup/(old|new|fixed)\.md"
check "R6 complete pair and plain [STALE — fixed] not warned" $?
[ "$rc" -eq 0 ]
check "R6 warnings do not change the exit code" $?
grep 'sup/old\.md' "$work/MEMORY/INDEX.full.md" | grep -q -- '-> new.md'
check "R7 stale tail entry shows -> replacement" $?

# R8/R9/R10 — slim MEMORY/INDEX.md is a slug map, not a catalogue; memory-find searches the full one.
slim="$work/MEMORY/INDEX.md"
! grep -q 'the replacement' "$slim" && grep -q 'slug/` — [0-9]* findings — a test slug' "$slim"
check "R8 slim INDEX.md lists slugs with counts, not finding summaries" $?
grep -q 'a hand-flagged finding' "$slim"
check "R8 slim INDEX.md keeps promotion candidates" $?
grep -q "no row for 'sup'" <( cd "$work" && ./scripts/rebuild-index.sh 2>&1 )
check "R9 slug folder without SLUGS.tsv row is warned" $?
cp "$SCRIPT_DIR/memory-find.sh" "$work/scripts/"; chmod +x "$work/scripts/memory-find.sh"
out=$( cd "$work" && ./scripts/memory-find.sh ORDINARY finding )
printf '%s' "$out" | grep -q 'slug/plain\.md' && ! printf '%s' "$out" | grep -q 'stale\.md'
check "R10 memory-find is case-insensitive and ANDs keywords" $?

# R14 — each search (hit or miss) appends a tab-separated log line.
ulog="$work/usage.log"
( cd "$work" && AGENTIC_USAGE_LOG="$ulog" ./scripts/memory-find.sh ORDINARY finding >/dev/null; AGENTIC_USAGE_LOG="$ulog" ./scripts/memory-find.sh zzznomatch >/dev/null )
[ "$(wc -l < "$ulog")" -eq 2 ] && awk -F'\t' 'NR==1{ok=($2=="ORDINARY finding" && $3>0)} NR==2{ok=ok&&($2=="zzznomatch" && $3==0)} END{exit !ok}' "$ulog"
check "R14 memory-find logs hits and zero-hit searches" $?

# R15 — set-slug.sh upserts one tab row, keeps the file sorted, refuses a bad slug or description.
cp "$SCRIPT_DIR/set-slug.sh" "$work/scripts/"; chmod +x "$work/scripts/set-slug.sh"
mkdir -p "$work/MEMORY/aaa" "$work/MEMORY/zzz"
( cd "$work" && ./scripts/set-slug.sh zzz "first" >/dev/null && ./scripts/set-slug.sh aaa "alpha" >/dev/null && ./scripts/set-slug.sh zzz "second" >/dev/null )
[ "$(grep -c '^zzz	' "$work/MEMORY/SLUGS.tsv")" = 1 ] && grep -q '^zzz	second$' "$work/MEMORY/SLUGS.tsv" \
  && [ "$(grep -n '^aaa	' "$work/MEMORY/SLUGS.tsv" | cut -d: -f1)" -lt "$(grep -n '^zzz	' "$work/MEMORY/SLUGS.tsv" | cut -d: -f1)" ]
check "R15 set-slug upserts one row and keeps the file sorted" $?
( cd "$work" && ! ./scripts/set-slug.sh nofolder "x" 2>/dev/null && ! ./scripts/set-slug.sh aaa "" 2>/dev/null && ! ./scripts/set-slug.sh aaa "a	b" 2>/dev/null )
check "R15 set-slug refuses a missing folder, an empty or tab-bearing description" $?

# R16 — validate.sh warns (never fails) on a folder with no row and on a row with no folder.
cp "$SCRIPT_DIR/validate.sh" "$work/scripts/"; chmod +x "$work/scripts/validate.sh"
mkdir -p "$work/MEMORY/norow"; printf 'ghost\tno such folder\n' >> "$work/MEMORY/SLUGS.tsv"
vout=$( cd "$work" && ./scripts/validate.sh --content 2>&1 )
printf '%s' "$vout" | grep -q 'no SLUGS.tsv row for MEMORY/norow/' && printf '%s' "$vout" | grep -q "row 'ghost' has no MEMORY/ghost/ folder"
check "R16 validate warns on a missing and on an orphan SLUGS.tsv row" $?

# R17 — set-slug.sh refuses an empty slug and one that is a path, not a folder name.
( cd "$work" && ! ./scripts/set-slug.sh "" "x" 2>/dev/null && ! ./scripts/set-slug.sh ../KNOWLEDGE "x" 2>/dev/null && ! ./scripts/set-slug.sh aaa/b "x" 2>/dev/null )
check "R17 set-slug refuses an empty slug and a slug with '/'" $?

# R19 — editing SLUGS.tsv after a rebuild makes MEMORY/INDEX.md stale.
( cd "$work" && ./scripts/rebuild-index.sh >/dev/null 2>&1; sleep 2; touch MEMORY/SLUGS.tsv )
printf '%s' "$( cd "$work" && ./scripts/validate.sh 2>&1 )" | grep -A2 'STALE INDEX: MEMORY/INDEX.md' | grep -q 'MEMORY/SLUGS.tsv'
check "R19 a SLUGS.tsv newer than MEMORY/INDEX.md is reported stale" $?

# R18 — an empty MEMORY (no slug folders) gives a clean slim index and a clean search.
empty=$(mktemp -d); mkdir -p "$empty"/{KNOWLEDGE,MEMORY,SKILLS,scripts}
cp "$SCRIPT_DIR/rebuild-index.sh" "$SCRIPT_DIR/memory-find.sh" "$SCRIPT_DIR/lib.sh" "$empty/scripts/"; chmod +x "$empty/scripts/"*.sh
( cd "$empty" && ./scripts/rebuild-index.sh >/dev/null 2>&1 ) \
  && ! grep -q '`\*/`' "$empty/MEMORY/INDEX.md" && grep -q 'no slug folders yet' "$empty/MEMORY/INDEX.md"
check "R18 empty MEMORY: slim index has no junk glob row" $?
mout=$( cd "$empty" && AGENTIC_USAGE_LOG="$empty/u.log" ./scripts/memory-find.sh anything ); mrc=$?
[ "$mrc" = 0 ] && printf '%s' "$mout" | grep -q 'no findings match'
check "R18 empty MEMORY: memory-find exits 0 with 'no findings match'" $?
rm -rf "$empty"

# ---------------------------------------------------------------------------
# R20-R32 run in a second, clean tree with every script installed.
w2=$(mktemp -d); mkdir -p "$w2"/{KNOWLEDGE/fam,MEMORY/slug,MEMORY/old,SKILLS/cat/sk,scripts}
cp "$SCRIPT_DIR"/*.sh "$w2/scripts/"; chmod +x "$w2/scripts/"*.sh
touch "$w2"/{AGENTS.md,CLAUDE.md,README.md}; printf '# Session bootstrap\n\nbody\n' > "$w2/MAIN_PROMPT.md"
printf '# R\n\n**R1.** x\n' > "$w2/REQUIREMENTS.md"
for d in KNOWLEDGE MEMORY SKILLS; do printf -- '---\nname: x\ndescription: skeleton\n---\n' > "$w2/$d/SKILL.md"; done
printf -- '---\nname: sk\ndescription: a skill\n---\nbody\n' > "$w2/SKILLS/cat/sk/SKILL.md"
printf 'slug\tlive findings\nold\t[ARCHIVE] closed history\n' > "$w2/MEMORY/SLUGS.tsv"
doc () { printf '# T\n> summary: %s\n\n%s\n' "$2" "${3:-body}" > "$w2/$1"; }
doc KNOWLEDGE/fam/Doc.md 'a short routing line'
doc MEMORY/slug/20990101_000000_plain.md 'the kettle trips the breaker' 'Seen when the descaler runs.'
doc MEMORY/slug/20990101_000001_kw.md 'gateway returns 502 after restart' '**Keywords:** bad gateway, upstream'
doc MEMORY/old/20200101_000000_arch.md 'kettle card closed long ago'
run2 () { ( cd "$w2" && "$@" ); }
val2 () { run2 ./scripts/validate.sh 2>&1; }

# R44 — no rules, or a rules file left inside the root, is warned about; the exit code is unchanged.
r44=$(mktemp -d "$work/r44.XXXXXX"); cp -R "$(dirname "$0")" "$r44/scripts"; mkdir -p "$r44"/{KNOWLEDGE,MEMORY,SKILLS}
( cd "$r44" && ./scripts/rebuild-index.sh ) >/dev/null 2>&1; printf 'old rules\n' > "$r44/AGENTS.md"
out=$("$r44/scripts/validate.sh" 2>&1); rc=$?
printf '%s' "$out" | grep -q 'no rules: POLICIES/ has no .md file' && printf '%s' "$out" | grep -q 'AGENTS.md inside the context root is not read' && [ "$rc" -eq 0 ]
check "R44 empty POLICIES/ and a leftover AGENTS.md warn, exit 0" $?
rm "$r44/AGENTS.md"; mkdir -p "$r44/POLICIES"; printf '# r\n' > "$r44/POLICIES/r.md"; ( cd "$r44" && ./scripts/rebuild-index.sh ) >/dev/null 2>&1
out=$("$r44/scripts/validate.sh" 2>&1); ! printf '%s' "$out" | grep -qE 'no rules|is not read'
check "R44 a root with a policy and no rules file is quiet" $?

# R20/R21 — bump-version writes VERSION, a newest-first CHANGELOG entry, the prompt title and the manifest.
run2 ./scripts/bump-version.sh 1.0.0 "first version" >/dev/null 2>&1
[ "$(cat "$w2/VERSION")" = "1.0.0" ] && grep -q '^## 1.0.0 — ' "$w2/CHANGELOG.md" && grep -q '^- first version$' "$w2/CHANGELOG.md" \
  && grep -q '  scripts/validate.sh$' "$w2/scripts/.system-manifest" && grep -q '  MAIN_PROMPT.md$' "$w2/scripts/.system-manifest"
check "R21 bump writes VERSION, CHANGELOG entry and the manifest" $?
[ "$(head -n1 "$w2/MAIN_PROMPT.md")" = "# Session bootstrap (system v1.0.0)" ]
check "R21 bump stamps the bootstrap prompt title" $?
run2 ./scripts/bump-version.sh patch "second" >/dev/null 2>&1
[ "$(cat "$w2/VERSION")" = "1.0.1" ] && [ "$(grep -m1 '^## ' "$w2/CHANGELOG.md" | cut -d' ' -f2)" = "1.0.1" ] \
  && [ "$(grep -c '^## ' "$w2/CHANGELOG.md")" = 2 ] && [ "$(head -n1 "$w2/MAIN_PROMPT.md")" = "# Session bootstrap (system v1.0.1)" ]
check "R21 patch bump: 1.0.1 on top, title restamped not appended" $?
( run2 ./scripts/bump-version.sh patch "" 2>/dev/null; [ $? -ne 0 ] ) && ( run2 ./scripts/bump-version.sh banana "x" 2>/dev/null; [ $? -ne 0 ] ) && [ "$(cat "$w2/VERSION")" = "1.0.1" ]
check "R21 bump refuses an empty changelog line and a bad version" $?

# R21 — --restamp refreshes title and manifest only.
cp "$w2/VERSION" "$work/v.keep"; cp "$w2/CHANGELOG.md" "$work/c.keep"; sed -i.bak 's/^# Session bootstrap.*/# Session bootstrap/' "$w2/MAIN_PROMPT.md"; rm -f "$w2/MAIN_PROMPT.md.bak"; echo '# edit' >> "$w2/scripts/set-slug.sh"
run2 ./scripts/bump-version.sh --restamp >/dev/null 2>&1
cmp -s "$w2/VERSION" "$work/v.keep" && cmp -s "$w2/CHANGELOG.md" "$work/c.keep" && [ "$(head -n1 "$w2/MAIN_PROMPT.md")" = "# Session bootstrap (system v1.0.1)" ] \
  && grep "  scripts/set-slug.sh$" "$w2/scripts/.system-manifest" | grep -q "^$(shasum -a 256 < "$w2/scripts/set-slug.sh" | cut -d' ' -f1)"
check "R21 --restamp keeps VERSION/CHANGELOG, refreshes title and manifest" $?
mv "$w2/VERSION" "$work/v.tmp"; ( run2 ./scripts/bump-version.sh --restamp 2>/dev/null; [ $? -ne 0 ] ); check "R21 --restamp refuses without a VERSION" $?; mv "$work/v.tmp" "$w2/VERSION"

# R23 — the version is stamped into every derived index header and printed by stats.sh.
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
n=0; for i in KNOWLEDGE/INDEX.md MEMORY/INDEX.md MEMORY/INDEX.full.md SKILLS/INDEX.md; do grep -q 'System v1\.0\.1\.' "$w2/$i" && n=$((n+1)); done
[ "$n" = 4 ]
check "R23 all four index headers carry 'System v1.0.1.'" $?
out=$(run2 ./scripts/stats.sh 2>/dev/null); printf '%s' "$out" | grep -q 'version: 1\.0\.1'
check "R23 stats.sh prints the system version" $?

# R22 — the manifest names the prompt "MAIN_PROMPT.md" wherever it sits, so an install that keeps it inside the root validates clean too.
grep -q '  MAIN_PROMPT.md$' "$w2/scripts/.system-manifest" && ! grep -q '\.\./' "$w2/scripts/.system-manifest"
check "R22 manifest names the prompt MAIN_PROMPT.md, never a ../ path" $?
mkdir -p "$w2/../inst-$$" && w3="$w2/../inst-$$"
cp -R "$w2/." "$w3/" && mkdir -p "$w3/ctx" && mv "$w3"/{KNOWLEDGE,MEMORY,SKILLS,scripts,AGENTS.md,CLAUDE.md,README.md,REQUIREMENTS.md,VERSION,CHANGELOG.md} "$w3/ctx/" 2>/dev/null
out=$( cd "$w3/ctx" && ./scripts/validate.sh 2>&1 ); rm -rf "$w3"
! printf '%s' "$out" | grep -qE 'manifest is gone|changed since v|prompt title'
check "R22 prompt kept beside the root (../MAIN_PROMPT.md) validates clean" $?

# R20/R22 — validate: clean after a bump; warns (exit unchanged) on drift, a new script, a VERSION/CHANGELOG mismatch.
out=$(val2); rc=$?
[ "$rc" -eq 0 ] && ! printf '%s' "$out" | grep -qE 'changed since v|not in the manifest|no VERSION|newest entry|prompt title'
check "R22 freshly bumped tree: no version warnings" $?
echo '# drift' >> "$w2/scripts/set-slug.sh"; printf '#!/usr/bin/env bash\n# summary: x\n' > "$w2/scripts/extra.sh"
out=$(val2); rc=$?
printf '%s' "$out" | grep -q 'system file changed since v1.0.1 was stamped: scripts/set-slug.sh' \
  && printf '%s' "$out" | grep -q 'script not in the manifest (added since v1.0.1): scripts/extra.sh' && [ "$rc" -eq 0 ]
check "R22 edited and added system files warned, exit code unchanged" $?
run2 ./scripts/bump-version.sh minor "third" >/dev/null 2>&1; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
out=$(val2); ! printf '%s' "$out" | grep -qE 'changed since v|not in the manifest'
check "R22 a bump clears the drift warnings" $?
echo "9.9.9" > "$w2/VERSION"
out=$(val2); printf '%s' "$out" | grep -q "CHANGELOG.md newest entry is '1.1.0', VERSION is '9.9.9'"
check "R20 VERSION that disagrees with CHANGELOG.md is warned" $?
echo "1.1.0" > "$w2/VERSION"

# R24 — bootstrap.sh: one call, lists what to read and the open handoffs, stats last.
mkdir -p "$w2/MEMORY/handoff"; run2 ./scripts/set-slug.sh handoff "unfinished work" >/dev/null
doc MEMORY/handoff/20990101_000000_open.md 'migration half done'
doc MEMORY/handoff/20990101_000001_done.md '[STALE — done] finished one'
out=$(run2 ./scripts/bootstrap.sh --no-pull 2>&1); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "^$w2/KNOWLEDGE/INDEX.md$" && printf '%s' "$out" | grep -q '^== STATS' \
  && [ "$(printf '%s\n' "$out" | grep -n '^== STATS' | cut -d: -f1)" -gt "$(printf '%s\n' "$out" | grep -n '^== READ NEXT' | cut -d: -f1)" ]
check "R24 bootstrap rebuilds, validates, lists files to read, stats last" $?
printf '%s' "$out" | grep -q 'open.md — migration half done' && ! printf '%s' "$out" | grep -q 'done.md'
check "R24 bootstrap lists open handoffs, not [STALE ones" $?
rm "$w2/MEMORY/slug/20990101_000001_kw.md"; printf '# T\nno summary here\n' > "$w2/MEMORY/slug/20990101_000009_bad.md"
run2 ./scripts/bootstrap.sh --no-pull >/dev/null 2>&1; [ $? -ne 0 ]
check "R24 bootstrap exits non-zero when validate fails" $?
rm "$w2/MEMORY/slug/20990101_000009_bad.md"
doc MEMORY/slug/20990101_000001_kw.md 'gateway returns 502 after restart' '**Keywords:** bad gateway, upstream'

# R25 — summary caps warn, never fail; MEMORY findings dated before the rule are only counted.
long=$(printf 'x%.0s' $(seq 1 320))
doc KNOWLEDGE/fam/Long.md "$long"; doc MEMORY/slug/20990102_000000_long.md "$long"; doc MEMORY/old/20200102_000000_long.md "$long"
printf -- '---\nname: sk\ndescription: %s\n---\n' "$long" > "$w2/SKILLS/cat/sk/SKILL.md"
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1; out=$(val2); rc=$?
printf '%s' "$out" | grep -q 'LONG summary (320 chars, max 200.*KNOWLEDGE/fam/Long.md' && printf '%s' "$out" | grep -q 'LONG description (320 chars, max 300): SKILLS/cat/sk/SKILL.md' \
  && printf '%s' "$out" | grep -q 'LONG summary (320 chars, max 300): MEMORY/slug/20990102_000000_long.md' && [ "$rc" -eq 0 ]
check "R25 over-long KNOWLEDGE, skill and new MEMORY summaries warned, exit 0" $?
! printf '%s' "$out" | grep -q 'MEMORY/old/20200102' && printf '%s' "$out" | grep -q '(1 MEMORY findings dated before'
check "R25 MEMORY finding dated before the rule is counted, not listed" $?
rm "$w2/KNOWLEDGE/fam/Long.md" "$w2"/MEMORY/*/*_long.md; printf -- '---\nname: sk\ndescription: a skill\n---\nbody\n' > "$w2/SKILLS/cat/sk/SKILL.md"
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1

# R34/R45 — POLICIES/: every .md is listed first, in byte order; only .md files may sit in it.
mkdir -p "$w2/POLICIES"; printf '# B\nrule b\n' > "$w2/POLICIES/b.md"; printf '# A\nrule a\n' > "$w2/POLICIES/a.md"
out=$(run2 ./scripts/bootstrap.sh --no-pull 2>&1)
[ "$(printf '%s\n' "$out" | grep -n 'POLICIES/' | cut -d: -f1 | tr '\n' ' ')" != "" ] && printf '%s' "$out" | grep -A3 'READ NEXT' | grep -q 'POLICIES/a.md' \
  && printf '%s' "$out" | awk '/POLICIES\/a.md/{a=NR}/POLICIES\/b.md/{b=NR}/KNOWLEDGE\/SKILL.md/{k=NR}END{exit !(a&&b&&a<b&&b<k)}'
check "R34 bootstrap lists every POLICIES/*.md in name order before KNOWLEDGE" $?
out=$(val2); rc=$?; printf '%s' "$out" | grep -q 'STRAY.*POLICIES' && rc2=1 || rc2=0
[ "$rc" -eq 0 ] && [ "$rc2" -eq 0 ]
check "R34 validate accepts POLICIES/ at the root and its .md files" $?
printf 'x' > "$w2/POLICIES/notes.txt"; out=$(val2); rc=$?
[ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'STRAY (POLICIES/ holds only .md files.*POLICIES/notes.txt'
check "R34 validate flags a non-.md file inside POLICIES/ and exits non-zero" $?
# R45 — byte order whatever the locale: digits, then capitals, then lower case.
rm -f "$w2/POLICIES"/*; for p in a.md B.md 90_z.md 10_y.md 2_x.md; do printf '# p\n' > "$w2/POLICIES/$p"; done
want='10_y.md 2_x.md 90_z.md B.md a.md '
loc=$(locale -a 2>/dev/null | grep -iE '^en_(US|GB)\.utf-?8$' | head -n1)
order () { grep -o 'POLICIES/[A-Za-z0-9_]*\.md' | sed 's|POLICIES/||' | tr '\n' ' '; }
got=$(LC_ALL=${loc:-C} run2 ./scripts/bootstrap.sh --no-pull 2>&1 | sed -n '/READ NEXT/,/KNOWLEDGE\/SKILL.md/p' | order)
[ "$got" = "$want" ]; check "R45 bootstrap lists policies in byte order, independent of the locale" $?
got=$(LC_ALL=${loc:-C} run2 ./scripts/stats.sh 2>/dev/null | sed -n '/BOOTSTRAP LOAD/,/TOTAL/p' | order)
[ "$got" = "$want" ]; check "R45 stats counts policies in the same order" $?
rm -rf "$w2/POLICIES"
out=$(run2 ./scripts/bootstrap.sh --no-pull 2>&1); printf '%s' "$out" | grep -q 'READ NEXT' && ! printf '%s' "$out" | grep -q 'POLICIES/\*'
check "R34 a root without POLICIES/ bootstraps cleanly" $?

# R26/R27/R28 — search: body fallback, archive slugs hidden by default, Keywords in the index.
ulog2=$(mktemp)                                # outside the tree: a log at the root is a STRAY (R5)
mf () { ( cd "$w2" && AGENTIC_USAGE_LOG="$ulog2" ./scripts/memory-find.sh "$@" ); }
out=$(mf DESCALER)
printf '%s' "$out" | grep -q 'slug/20990101_000000_plain.md` — \[body\] the kettle trips' && [ "$(tail -n1 "$ulog2" | cut -f3,4)" = "1	body" ]
check "R26 word only in the body is found by the fallback and logged as body" $?
out=$(mf kettle)
printf '%s' "$out" | grep -q 'plain.md' && ! printf '%s' "$out" | grep -q 'arch.md' && printf '%s' "$out" | grep -q '(+1 in archive slugs'
check "R27 [ARCHIVE] slug hidden by default, with a count note" $?
out=$(mf --all kettle); printf '%s' "$out" | grep -q 'old/20200101_000000_arch.md'
check "R27 --all includes the archive slug" $?
out=$(mf closed long)
printf '%s' "$out" | grep -q 'no findings match' && printf '%s' "$out" | grep -q '(+1 in archive slugs'
check "R27 a hit only in the archive says so instead of a bare miss" $?
out=$(mf UPSTREAM)
printf '%s' "$out" | grep -q 'kw.md` — gateway returns 502 after restart \[kw: bad gateway, upstream\]' && [ "$(tail -n1 "$ulog2" | cut -f4)" = "index" ]
check "R28 a Keywords: term matches on the index line" $?

# R42 — ranked search: keywords split between index line and body, stray words, ranking, dedup, --strict.
doc MEMORY/slug/20990104_000000_pool.md 'database pool exhaustion under load' 'the connection limit was hit'
doc MEMORY/slug/20990104_000001_db.md 'database migration order' 'nothing about the other word'
doc MEMORY/slug/20990104_000002_dup.md 'database tuning notes' 'database database'
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
out=$(mf database connection); printf '%s\n' "$out" | head -n1 | grep -q '_pool.md` — \[body\]'
check "R42 a doc holding one keyword in its index line and one in its body is found (not hidden by index-only hits)" $?
out=$(mf database pool); printf '%s\n' "$out" | head -n1 | grep -q '_pool.md` — database pool' && [ "$(printf '%s\n' "$out" | grep -c '_pool.md')" -eq 1 ]
check "R42 an all-keywords index-line match ranks first and each path is listed once" $?
out=$(mf database pool zzzstray); printf '%s\n' "$out" | head -n1 | grep -q '_pool.md` — \[partial: -zzzstray\]'
check "R42 three keywords with one absent: partial match listed, marked with the missing word" $?
out=$(mf database zzzstray); printf '%s' "$out" | grep -q 'no findings match'
check "R42 two keywords with one absent: no partial flood" $?
out=$(mf --strict database pool zzzstray); printf '%s' "$out" | grep -q 'no findings match'
check "R42 --strict keeps the pre-2.0 index-only AND search" $?
a=$(mf database); b=$(mf database); [ "$a" = "$b" ]
check "R42 results are deterministic" $?

# R29 — Verify-by: past date warned, future silent, malformed warned, [STALE skipped; never fails.
doc KNOWLEDGE/fam/Past.md 'port table' '**Verify-by:** 2000-01-01'
doc KNOWLEDGE/fam/Future.md 'host table' '**Verify-by:** 2999-01-01'
doc MEMORY/slug/20990103_000000_bad.md 'url note' '**Verify-by:** soon'
doc MEMORY/slug/20990103_000001_st.md '[STALE — fixed] gone' '**Verify-by:** 2000-01-01'
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1; out=$(val2); rc=$?
printf '%s' "$out" | grep -q "EXPIRED 'Verify-by: 2000-01-01'.*KNOWLEDGE/fam/Past.md" && printf '%s' "$out" | grep -q "BAD 'Verify-by:' date.*_bad.md" \
  && ! printf '%s' "$out" | grep -qE 'Verify-by.*(Future|_st)\.md' && [ "$rc" -eq 0 ]
check "R29 Verify-by: expired and malformed warned, future and [STALE silent, exit 0" $?
rm "$w2/KNOWLEDGE/fam/Past.md" "$w2/KNOWLEDGE/fam/Future.md" "$w2"/MEMORY/slug/20990103_*.md

# R30 — usage-report --today lists today's misses and body-only hits.
mf zzznothing >/dev/null
out=$( cd "$w2" && AGENTIC_USAGE_LOG="$ulog2" ./scripts/usage-report.sh --today )
printf '%s' "$out" | grep -q '^  zzznothing$' && printf '%s' "$out" | grep -q '^  DESCALER$'
check "R30 usage-report --today lists zero-hit and body-only searches" $?

# R31 — the one-pass scan still catches every summary defect and body-only drift.
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
echo 'a new paragraph' >> "$w2/KNOWLEDGE/fam/Doc.md"; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
out=$(val2); printf '%s' "$out" | grep -q 'UNCONFIRMED summary (body changed since it was last confirmed): KNOWLEDGE/fam/Doc.md'
check "R31 body-only edit is flagged UNCONFIRMED" $?
run2 ./scripts/confirm-summary.sh KNOWLEDGE/fam/Doc.md >/dev/null 2>&1; out=$(val2); ! printf '%s' "$out" | grep -q 'UNCONFIRMED'
check "R31 confirm-summary.sh clears it (same hash definitions)" $?
printf '# T\nnothing\n' > "$w2/MEMORY/slug/20990104_a.md"; printf '# T\n> summary:   \n\nb\n' > "$w2/MEMORY/slug/20990104_b.md"
printf '# T\n> summary: one\nspills over\n' > "$w2/MEMORY/slug/20990104_c.md"; : > "$w2/MEMORY/slug/20990104_d.md"
out=$(run2 ./scripts/validate.sh --content 2>&1); rc=$?
printf '%s' "$out" | grep -q 'MISSING summary : MEMORY/slug/20990104_a.md' && printf '%s' "$out" | grep -q 'EMPTY   summary : MEMORY/slug/20990104_b.md' \
  && printf '%s' "$out" | grep -q 'MULTILINE summary.*20990104_c.md' && printf '%s' "$out" | grep -q 'MISSING summary : MEMORY/slug/20990104_d.md' && [ "$rc" -ne 0 ]
check "R31 missing, empty, multi-line summary and an empty file all fail" $?
rm "$w2"/MEMORY/slug/20990104_*.md

# R33 — a missing lib.sh is named, not a bare "No such file".
mv "$w2/scripts/lib.sh" "$work/lib.keep"
out=$(run2 ./scripts/rebuild-index.sh 2>&1); rc1=$?; out2=$(run2 ./scripts/validate.sh 2>&1); rc2=$?
mv "$work/lib.keep" "$w2/scripts/lib.sh"
[ "$rc1" = 2 ] && [ "$rc2" = 2 ] && printf '%s' "$out" | grep -q 'scripts/lib.sh is missing' && printf '%s' "$out2" | grep -q 'scripts/lib.sh is missing'
check "R33 missing lib.sh: exit 2 and a message naming it, in rebuild and validate" $?

# R32 — mark-used.sh creates the line, appends without duplicating, refuses a non-finding.
run2 ./scripts/mark-used.sh slug/20990101_000000_plain.md homelab >/dev/null
run2 ./scripts/mark-used.sh MEMORY/slug/20990101_000000_plain.md swift >/dev/null
run2 ./scripts/mark-used.sh slug/20990101_000000_plain.md HomeLab >/dev/null
[ "$(grep -c '^\*\*Used in:\*\*' "$w2/MEMORY/slug/20990101_000000_plain.md")" = 1 ] && grep -q '^\*\*Used in:\*\* homelab, swift$' "$w2/MEMORY/slug/20990101_000000_plain.md" \
  && ! run2 ./scripts/validate.sh --content 2>&1 | grep -q 'MULTILINE'
check "R32 mark-used creates the line, appends, ignores a duplicate" $?
( run2 ./scripts/mark-used.sh KNOWLEDGE/fam/Doc.md x 2>/dev/null; [ $? -ne 0 ] ) && ( run2 ./scripts/mark-used.sh slug/20990101_000000_plain.md "a,b" 2>/dev/null; [ $? -ne 0 ] )
check "R32 mark-used refuses a non-MEMORY file and a domain with a comma" $?
run2 ./scripts/mark-used.sh slug/20990101_000000_plain.md kmp >/dev/null; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
grep 'plain.md' "$w2/MEMORY/INDEX.full.md" | grep -q 'PROMOTE? auto — used in 3 domains'
check "R32 three marked domains reach the auto-promotion tag (R4)" $?
# R35/R49 — a "> keywords:" line under the summary: searchable; KNOWLEDGE keywords also in the loaded index (R49), MEMORY's not.
mkdir -p "$w2/KNOWLEDGE/fam"
printf '# K\n> summary: how the widget deploy works\n> keywords: zebracode, moved tag\n\nbody\n' > "$w2/KNOWLEDGE/fam/Kw.md"
printf '# F\n> summary: a plain finding\n> keywords: quokkaword\n\nbody text flamingo\n' > "$w2/MEMORY/slug/20990101_000001_kw.md"
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
grep -q 'Kw.md.*\[kw: zebracode' "$w2/KNOWLEDGE/INDEX.md" && grep -q 'Kw.md.*\[kw: zebracode' "$w2/KNOWLEDGE/INDEX.full.md" \
  && ! grep -q quokkaword "$w2/MEMORY/INDEX.md"
check "R49 KNOWLEDGE keywords are in the loaded INDEX.md and INDEX.full.md; MEMORY keywords stay out of the loaded index" $?
run2 ./scripts/memory-find.sh --knowledge zebracode | grep -q 'fam/Kw.md' && run2 ./scripts/memory-find.sh quokkaword | grep -q '20990101_000001_kw.md' \
  && ! run2 ./scripts/memory-find.sh quokkaword | grep -q '\[body\]'
check "R35 keywords are found from the index (MEMORY and --knowledge), no body fallback" $?
out=$(run2 ./scripts/memory-find.sh flamingo); printf '%s\n' "$out" | grep -q '^> keywords: flamingo$'
check "R35 a body-only hit prints a ready-to-paste keywords line" $?
out=$(run2 ./scripts/validate.sh --content 2>&1); ! printf '%s' "$out" | grep -q 'MULTILINE.*Kw.md'
check "R35 a keywords line right under the summary is not a multi-line summary" $?
printf '# S\n> summary: six terms\n> keywords: a1, a2, a3, a4, a5, a6\n\nb\n' > "$w2/KNOWLEDGE/fam/Six.md"
printf '# N\n> summary: no keywords\n\nb\n' > "$w2/KNOWLEDGE/fam/Nokw.md"
printf '# T\n> summary: ten terms\n> keywords: b1, b2, b3, b4, b5, b6, b7, b8, b9, b10\n\nb\n' > "$w2/MEMORY/slug/20990101_000002_ten.md"
printf '# O\n> summary: an old finding\n\nb\n' > "$w2/MEMORY/slug/20200101_000000_old.md"
printf '# W\n> summary: a new finding\n\nb\n' > "$w2/MEMORY/slug/20990101_000003_new.md"
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1; out=$(run2 ./scripts/validate.sh --content 2>&1)
printf '%s\n' "$out" | grep -q 'LONG keywords (6 terms.*Six.md' && printf '%s\n' "$out" | grep -q 'NO keywords.*Nokw.md' \
  && ! printf '%s\n' "$out" | grep -q '000002_ten.md' && printf '%s\n' "$out" | grep -q 'NO keywords.*000003_new.md' \
  && ! printf '%s\n' "$out" | grep -q 'NO keywords.*20200101_000000_old.md'
check "R49 validate: KNOWLEDGE max 5 terms, MEMORY 10, keywords required except on findings dated before the rule" $?
rm -f "$w2/KNOWLEDGE/fam/Six.md" "$w2/KNOWLEDGE/fam/Nokw.md" "$w2/MEMORY/slug/20990101_000002_ten.md" "$w2/MEMORY/slug/20200101_000000_old.md" "$w2/MEMORY/slug/20990101_000003_new.md"
run2 ./scripts/confirm-summary.sh KNOWLEDGE/fam/Kw.md >/dev/null 2>&1; printf 'more body\n' >> "$w2/KNOWLEDGE/fam/Kw.md"
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1; out=$(run2 ./scripts/validate.sh 2>&1); printf '%s\n' "$out" | grep -q 'UNCONFIRMED.*fam/Kw.md' && printf '%s\n' "$out" | grep -q 'the summary and the keywords'
check "R49 a body change asks to re-check the summary and the keywords" $?
run2 ./scripts/confirm-summary.sh KNOWLEDGE/fam/Kw.md >/dev/null 2>&1
printf '# L\n> summary: long kw\n> keywords: %s\n\nb\n' "$(printf 'w%.0s' $(seq 1 160))" > "$w2/KNOWLEDGE/fam/Long.md"
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1; out=$(run2 ./scripts/validate.sh --content 2>&1); printf '%s\n' "$out" | grep -q 'LONG keywords.*Long.md'
check "R35 keywords over 150 chars warn" $?
mkdir -p "$w2/KNOWLEDGE/solo"; printf '# I\n> summary: lone index-named doc\n\nb\n' > "$w2/KNOWLEDGE/solo/INDEX-notes.md"
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1; grep -q 'solo/INDEX-notes.md' "$w2/KNOWLEDGE/INDEX.md" && grep -q 'KNOWLEDGE/solo/INDEX-notes.md' "$w2/scripts/.summary-hashes"
check "R1 a doc named INDEX-*.md is indexed and hashed (only INDEX.md/INDEX.full.md are generated)" $?
echo more >> "$w2/KNOWLEDGE/solo/INDEX-notes.md"; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
out=$(run2 ./scripts/validate.sh 2>&1); printf "%s\n" "$out" | grep -q "UNCONFIRMED.*INDEX-notes.md"
check "R31 a body edit to an INDEX-*.md doc is flagged UNCONFIRMED" $?
mkdir "$w2/scripts/.lock"; touch "$w2/scripts/.lock"; ( cd "$w2" && timeout 2 ./scripts/confirm-summary.sh KNOWLEDGE/solo/INDEX-notes.md >/dev/null 2>&1 ); [ $? -eq 124 ]
check "R37 confirm-summary.sh waits on the shared lock" $?
rmdir "$w2/scripts/.lock"
# --- 1.4.2 bug fixes: one regression check each ----------------------------------------------
export AGENTIC_USAGE_LOG="$w2/u-142.log"
# memory-find: flags in any order; no "+1 in archive" when nothing matches and no archive slug exists.
out=$(run2 ./scripts/memory-find.sh --knowledge --all routing 2>&1); printf '%s\n' "$out" | grep -q 'fam/Doc.md'
check "R38 memory-find takes --knowledge and --all in any order" $?
w5=$(mktemp -d); mkdir -p "$w5"/{KNOWLEDGE,MEMORY/s,SKILLS,scripts}; cp "$SCRIPT_DIR"/*.sh "$w5/scripts/"; printf 's\tlive\n' > "$w5/MEMORY/SLUGS.tsv"
printf '# f\n> summary: one\n\nb\n' > "$w5/MEMORY/s/20990101-a.md"; ( cd "$w5" && ./scripts/rebuild-index.sh >/dev/null 2>&1 )
out=$( cd "$w5" && ./scripts/memory-find.sh nomatchqq 2>&1 ); ! printf '%s\n' "$out" | grep -q 'in archive slugs'
check "R38 no archive note when there are no archive slugs" $?
# An archive slug with regex characters is escaped: the finding is hidden, not an error.
mkdir -p "$w5/MEMORY/c(x"; printf '# f\n> summary: regexslug\n\nb\n' > "$w5/MEMORY/c(x/20990101-b.md"; printf 'c(x\t[ARCHIVE] old\n' >> "$w5/MEMORY/SLUGS.tsv"
( cd "$w5" && ./scripts/rebuild-index.sh >/dev/null 2>&1 ); out=$( cd "$w5" && ./scripts/memory-find.sh regexslug 2>&1 )
! printf '%s\n' "$out" | grep -q 'Unmatched' && printf '%s\n' "$out" | grep -q '+1 in archive' && ( cd "$w5" && ./scripts/memory-find.sh --all regexslug ) | grep -c 'c(x/' >/dev/null
check "R38 an archive slug with regex characters is matched literally" $?
# Many hits: the "(+N more)" line survives (head's early exit used to SIGPIPE the script under pipefail).
for i in $(seq 1 400); do printf '# f\n> summary: bulkhit %s %0200d\n\nb\n' "$i" 0 > "$w5/MEMORY/s/20990102-$i.md"; done
( cd "$w5" && ./scripts/rebuild-index.sh >/dev/null 2>&1 ); out=$( cd "$w5" && ./scripts/memory-find.sh bulkhit 2>&1 ); rc=$?
[ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '(+385 more'
check "R38 a search with hundreds of hits still prints the (+N more) line" $?
# The usage log stays one row per search, whatever the query holds.
( cd "$w5" && ./scripts/memory-find.sh "$(printf 'tab\there')" >/dev/null 2>&1 ); [ "$(awk -F'\t' 'NF!=4' "$AGENTIC_USAGE_LOG" | wc -l)" -eq 0 ]
check "R38 a query with a tab keeps the usage log at 4 columns" $?
# usage-report: a big log does not end the report with SIGPIPE (exit 141).
for i in $(seq 1 4000); do printf '2099-01-01 00:00:00\tq%s %040d\t0\tnone\n' "$i" 0; done >> "$AGENTIC_USAGE_LOG"
( cd "$w5" && ./scripts/usage-report.sh >/dev/null 2>&1 ); check "R38 usage-report.sh exits 0 on a large log" $?
rm -rf "$w5"
# mark-used: a domain is trimmed and kept verbatim (no backslash escapes); case-variants are one domain.
doc MEMORY/slug/20990101_000002_mu.md 'mark me'
run2 ./scripts/mark-used.sh slug/20990101_000002_mu.md 'Docker' >/dev/null 2>&1
run2 ./scripts/mark-used.sh slug/20990101_000002_mu.md '  docker ' >/dev/null 2>&1
run2 ./scripts/mark-used.sh slug/20990101_000002_mu.md 'a\tb' >/dev/null 2>&1
grep -qxF '**Used in:** Docker, a\tb' "$w2/MEMORY/slug/20990101_000002_mu.md"
check "R39 mark-used trims the domain, dedupes case-blind and keeps backslashes" $?
printf '# T\n> summary: case dupes\n\n**Used in:** Docker, docker, DOCKER\n' > "$w2/MEMORY/slug/20990101_000003_cd.md"
run2 ./scripts/rebuild-index.sh >/dev/null 2>&1; ! grep '20990101_000003_cd' "$w2/MEMORY/INDEX.full.md" | grep -q 'PROMOTE'
check "R39 case-variant domains count once toward promotion" $?
out=$(val2); printf '%s\n' "$out" | grep -q 'DUPLICATE.*20990101_000003_cd'; check "R39 validate flags case-variant duplicate domains" $?
rm -f "$w2/MEMORY/slug/20990101_000003_cd.md"
# confirm-summary: a path through a symlinked root, or with ../, gives the root-relative key; outside/dirs are refused.
ln -s "$w2" "$w2.link"; ( cd "$w2.link" && ./scripts/confirm-summary.sh "$(cd "$w2" && pwd -P)/KNOWLEDGE/fam/../fam/Doc.md" >/dev/null 2>&1 )
! cut -f3 "$w2/scripts/.summary-hashes" | grep -q '^/' && grep -q '	KNOWLEDGE/fam/Doc.md$' "$w2/scripts/.summary-hashes"
check "R40 confirm-summary stores a root-relative key for a symlinked or ../ path" $?
rm -f "$w2.link"; echo '# x' > "$w2/../outside-$$.md"
run2 ./scripts/confirm-summary.sh KNOWLEDGE >/dev/null 2>&1; a=$?; run2 ./scripts/confirm-summary.sh "$w2/../outside-$$.md" >/dev/null 2>&1; b=$?
rm -f "$w2/../outside-$$.md"; [ "$a" -eq 1 ] && [ "$b" -eq 1 ] && ! grep -q 'outside-' "$w2/scripts/.summary-hashes"
check "R40 confirm-summary refuses a folder and a file outside the context" $?
# rebuild-index: an INDEX.full.md inside a subfolder is neither listed nor hashed, like INDEX.md.
printf '# x\n> summary: sub full\n\nb\n' > "$w2/KNOWLEDGE/fam/INDEX.full.md"; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
! grep -q 'fam/INDEX.full.md' "$w2/KNOWLEDGE/INDEX.md"; check "R1 a subfolder INDEX.full.md is not indexed" $?
rm -f "$w2/KNOWLEDGE/fam/INDEX.full.md"
# Symlinked SKILLS category: stats sizes it, and an edit behind the link makes SKILLS/INDEX.md stale.
sh2=$(mktemp -d); mkdir -p "$sh2/shared/lk"; printf -- '---\nname: lk\ndescription: linked\n---\n%04000d\n' 0 > "$sh2/shared/lk/SKILL.md"
ln -s "$sh2/shared" "$w2/SKILLS/linked"; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
out=$(run2 ./scripts/stats.sh); printf '%s\n' "$out" | grep -A3 '== SKILLS' | grep 'biggest folder' | grep -vq ' 0.0B'
check "R12 stats sizes a symlinked SKILLS category" $?
touch -t 209901010000 "$sh2/shared/lk/SKILL.md"; out=$(val2); printf '%s\n' "$out" | grep -q 'STALE INDEX: SKILLS'
check "R6 an edit behind a symlinked SKILLS category makes its index stale" $?
rm -f "$w2/SKILLS/linked"; rm -rf "$sh2"; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
# stats drift check sees root names with digits and hyphens; a fresh install prints no grep noise.
cp "$w2/MAIN_PROMPT.md" "$w2/MAIN_PROMPT.bak"; printf 'Read `HANDOFF-2.md`.\n' >> "$w2/MAIN_PROMPT.md"; touch "$w2/HANDOFF-2.md"
out=$(run2 ./scripts/stats.sh); printf '%s\n' "$out" | grep -q 'WARNING.*HANDOFF-2.md'; check "R13 drift check names root files with digits and hyphens" $?
mv "$w2/MAIN_PROMPT.bak" "$w2/MAIN_PROMPT.md"; rm -f "$w2/HANDOFF-2.md"
w6=$(mktemp -d); mkdir -p "$w6"/{KNOWLEDGE,MEMORY,SKILLS,scripts}; cp "$SCRIPT_DIR/stats.sh" "$SCRIPT_DIR/lib.sh" "$w6/scripts/"
[ -z "$( cd "$w6" && ./scripts/stats.sh 2>&1 >/dev/null )" ]; check "R13 stats on a bare install writes nothing to stderr" $?; rm -rf "$w6"
# Lock (R37): keyed by context, so one held elsewhere does not let this one through; a crashed lock is taken over;
# a waiter outlasts the 120 s stale age; set-slug takes it.
mkdir "$w2/scripts/.lock"
( cd "$w2" && AC_LOCKED=/some/other/scripts/.lock timeout 2 ./scripts/rebuild-index.sh >/dev/null 2>&1 ); [ $? -eq 124 ]
check "R37 an AC_LOCKED from another context does not skip this lock" $?
( cd "$w2" && timeout 2 ./scripts/set-slug.sh slug 'live findings' >/dev/null 2>&1 ); [ $? -eq 124 ]
check "R37 set-slug.sh waits on the shared lock" $?
touch -t 200001010000 "$w2/scripts/.lock"; ( cd "$w2" && timeout 5 ./scripts/rebuild-index.sh >/dev/null 2>&1 ); r=$?
[ "$r" -eq 0 ] && [ ! -e "$w2/scripts/.lock" ] && [ ! -e "$w2/scripts/.lock.takeover" ]
check "R37 a lock older than 120 s is taken over and released" $?
grep -q 'n" -gt 750' "$w2/scripts/lib.sh"; check "R37 a waiter waits past the 120 s stale age (150 s)" $?
# hash_table: a "%" in a file name keeps its real hash (it decoded to a wrong path and got the empty-file hash).
printf '# p\n> summary: percent name\n\nb\n' > "$w2/KNOWLEDGE/fam/50%off.md"; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
! grep -F 'KNOWLEDGE/fam/50%off.md' "$w2/scripts/.summary-hashes" | grep -q '^e3b0c442'
check "R31 a doc with % in its name is hashed under its real path" $?
rm -f "$w2/KNOWLEDGE/fam/50%off.md"; run2 ./scripts/rebuild-index.sh >/dev/null 2>&1
# stats: a prompt kept beside the root (../MAIN_PROMPT.md, R22) is counted at bootstrap.
w7=$(mktemp -d); mkdir -p "$w7/ctx"/{KNOWLEDGE,MEMORY,SKILLS,scripts}; cp "$SCRIPT_DIR/stats.sh" "$SCRIPT_DIR/lib.sh" "$w7/ctx/scripts/"; echo '# P' > "$w7/MAIN_PROMPT.md"
out=$( cd "$w7/ctx" && ./scripts/stats.sh 2>&1 ); printf '%s\n' "$out" | grep -q ' MAIN_PROMPT.md$'
check "R11 stats counts a MAIN_PROMPT.md kept beside the root" $?; rm -rf "$w7"
# R22 — the manifest check hashes every file in one call; a file gone from the middle must not shift which file is blamed.
run2 ./scripts/bump-version.sh --restamp >/dev/null 2>&1
cp "$w2/scripts/set-slug.sh" "$work/ss.tmp"; rm "$w2/scripts/confirm-summary.sh"; echo '# drift' >> "$w2/scripts/set-slug.sh"
out=$(val2); printf '%s\n' "$out" | grep -q 'manifest is gone: scripts/confirm-summary.sh' \
  && [ "$(printf '%s\n' "$out" | grep -c 'changed since v')" -eq 1 ] && printf '%s\n' "$out" | grep -q 'changed since v.*: scripts/set-slug.sh '
check "R22 one batched hash: a missing file and a drifted one are each named, nothing else" $?
cp "$work/ss.tmp" "$w2/scripts/set-slug.sh"; cp "$SCRIPT_DIR/confirm-summary.sh" "$w2/scripts/"; run2 ./scripts/bump-version.sh --restamp >/dev/null 2>&1
# --- 1.4.3 stats (R41) ---------------------------------------------------------------------
w8=$(mktemp -d); mkdir -p "$w8"/{KNOWLEDGE/k,MEMORY/live,MEMORY/old,SKILLS/c/s,scripts}; cp "$SCRIPT_DIR"/*.sh "$w8/scripts/"
printf 'live\tnow\nold\t[ARCHIVE] history\n' > "$w8/MEMORY/SLUGS.tsv"
printf '# k\n> summary: kd\n> keywords: a, b\n\nb\n' > "$w8/KNOWLEDGE/k/A.md"; printf '# k\n> summary: kd2\n\nb\n' > "$w8/KNOWLEDGE/k/B.md"
printf '# f\n> summary: f1\n\n**Verify-by:** 2000-01-01\n' > "$w8/MEMORY/live/$(date +%Y%m%d)_000000_a.md"
printf '# f\n> summary: [STALE — superseded] f2\n\nb\n' > "$w8/MEMORY/live/20000101_000000_b.md"
printf '# f\n> summary: f3\n\nb\n' > "$w8/MEMORY/old/20000101_000000_c.md"
printf -- '---\nname: s\ndescription: d\n---\n' > "$w8/SKILLS/c/s/SKILL.md"; printf '0123456789' > "$w8/SKILLS/c/s/ref.txt"
printf '%s\t%s\t%s\t%s\n' "$(date +%F) 10:00:00" q1 2 index "$(date +%F) 10:00:01" q2 1 body "$(date +%F) 10:00:02" q3 0 none "2000-01-01 00:00:00" q4 1 index > "$w8/u.log"
( cd "$w8" && ./scripts/rebuild-index.sh >/dev/null 2>&1 )
out=$( cd "$w8" && AGENTIC_USAGE_LOG="$w8/u.log" AGENTIC_BOOTSTRAP_BUDGET=1 ./scripts/stats.sh 2>&1 )
printf '%s\n' "$out" | grep -q 'all: .* 4 searches   index hit  50%   body only  25%   no hit  25%' \
  && printf '%s\n' "$out" | grep -q '30 days: .* 3 searches'
check "R41 stats reports search hit rates, overall and for 30 days" $?
printf '%s\n' "$out" | grep -q 'MEMORY findings: 2 live, 1 in archive slugs   superseded: 1' && printf '%s\n' "$out" | grep -q 'growth: *+1 findings in 7 days'
check "R41 stats counts live, archive and superseded findings and growth" $?
printf '%s\n' "$out" | grep -q 'KNOWLEDGE  keywords lines: 1 of 2 docs (50%)' && printf '%s\n' "$out" | grep -q 'Verify-by: 1 passed'
check "R41 stats reports keyword coverage and passed Verify-by dates" $?
sk=$(wc -c < "$w8/SKILLS/c/s/SKILL.md"); printf '%s\n' "$out" | grep -q "biggest folder:  $((sk + 10)).0B  (SKILLS/c)"
check "R41 a folder's size is the real bytes of its files (not du blocks)" $?
printf '%s\n' "$out" | grep -q 'docs: .*, ~[0-9.k]* tokens if all were loaded' && printf '%s\n' "$out" | grep -q '^OVER BUDGET by'
check "R41 stats shows tokens per folder and warns over the bootstrap budget" $?
out=$( cd "$w8" && AGENTIC_USAGE_LOG="$w8/none.log" ./scripts/stats.sh 2>&1 ); printf '%s\n' "$out" | grep -q 'no searches logged yet' && ! printf '%s\n' "$out" | grep -q 'OVER BUDGET'
check "R41 stats copes with no usage log and stays quiet under budget" $?
rm -rf "$w8" "$w8.xc"
rm -f "$ulog2"; [ -n "${KEEP:-}" ] && echo "$w2" || rm -rf "$w2"

# R50 — memory-find.sh edge cases found in the 2026-11-28 deep dive.
w9=$(mktemp -d); mkdir -p "$w9/MEMORY/s" "$w9/KNOWLEDGE" "$w9/SKILLS"; mkdir -p "$w9/scripts"; cp "$SCRIPT_DIR"/*.sh "$w9/scripts/"; printf 's\tslug\n' > "$w9/MEMORY/SLUGS.tsv"
printf '# A\n> summary: path C:\\new folder fails on windows\n\nb\n' > "$w9/MEMORY/s/20990101_000001_a.md"
printf '# B\n> summary: api gateway timeout\n\nb\n' > "$w9/MEMORY/s/20990101_000002_b.md"
printf '# C\n> summary: [STALE — superseded by s/20990101_000004_d.md] zebrafish tunnel config\n\nb\n' > "$w9/MEMORY/s/20990101_000003_c.md"
printf '# D\n> summary: zebrafish tunnel config, current\n\nb\n' > "$w9/MEMORY/s/20990101_000004_d.md"
( cd "$w9" && ./scripts/rebuild-index.sh >/dev/null 2>&1 ); mf9 () { ( cd "$w9" && AGENTIC_USAGE_LOG="$w9/u.log" ./scripts/memory-find.sh "$@" ); }
mf9 "" >/dev/null 2>&1; [ $? -eq 2 ] && mf9 "" timeout | grep -q '000002_b.md'
check "R50 an empty keyword is dropped; only empty ones is a usage error" $?
! mf9 pi | grep -q '000002_b.md' && mf9 api | grep -q '000002_b.md'
check "R50 a keyword of 3 characters or fewer matches whole words only" $?
mf9 tok | grep -q 'no findings match'
check "R50 the (~N tok) cost suffix is not searched" $?
out=$(mf9 'C:\new' windows); printf '%s\n' "$out" | grep -q '000001_a.md' && ! printf '%s\n' "$out" | grep -q '\[body\]'
check "R50 a backslash in a keyword matches literally in the index line" $?
mf9 zebrafish tunnel | head -n1 | grep -q '000004_d.md'
check "R50 a STALE finding ranks below the live one" $?
out=$(mf9 gatewya); printf '%s\n' "$out" | grep -q 'searched "gateway" instead' && printf '%s\n' "$out" | grep -q '000002_b.md'
check "R51 a swapped-letter typo is corrected, and the swap is printed" $?
mf9 timout | grep -q '000002_b.md' && mf9 windowss | grep -q '000001_a.md' && mf9 zebrafosh | grep -q '000004_d.md'
check "R51 a missing, extra or wrong character is corrected" $?
out=$(mf9 qwertyz); printf '%s\n' "$out" | grep -q 'no findings match' && ! printf '%s\n' "$out" | grep -q 'searched'
check "R51 a word two or more edits from every index word is left alone" $?
! mf9 gateway | grep -q 'searched'
check "R51 a keyword that matches is never changed" $?
rm -rf "$w9" "$w9.xc"

# R52 — bootstrap reuses the last clean rebuild + validate when nothing changed the same day.
wb=$(mktemp -d); mkdir -p "$wb/MEMORY/s" "$wb/KNOWLEDGE/fam" "$wb/SKILLS" "$wb/POLICIES" "$wb/scripts"; cp "$SCRIPT_DIR"/*.sh "$wb/scripts/"
printf 's\tslug\n' > "$wb/MEMORY/SLUGS.tsv"; printf '# P\nrule\n' > "$wb/POLICIES/P.md"
printf '# K\n> summary: k doc\n> keywords: kk\n\nb\n' > "$wb/KNOWLEDGE/fam/K.md"
printf '# F\n> summary: a finding\n> keywords: ff\n\nb\n' > "$wb/MEMORY/s/20990101_000001_f.md"
bs () { ( cd "$wb" && AGENTIC_USAGE_LOG="$wb/u.log" ./scripts/bootstrap.sh --no-pull "$@" 2>&1 ); }
bs >/dev/null; out=$(bs); printf '%s\n' "$out" | grep -q 'unchanged since the last bootstrap today' && ! printf '%s\n' "$out" | grep -q '^rebuilt$'
check "R52 a second bootstrap with nothing changed reuses the last run" $?
sleep 1; printf 'more\n' >> "$wb/MEMORY/s/20990101_000001_f.md"; out=$(bs); printf '%s\n' "$out" | grep -q '^rebuilt$'
check "R52 an edited file makes bootstrap rebuild" $?
bs >/dev/null; sleep 1; rm "$wb/MEMORY/s/20990101_000001_f.md"; out=$(bs); printf '%s\n' "$out" | grep -q '^rebuilt$'
check "R52 a deleted file makes bootstrap rebuild" $?
bs >/dev/null; out=$(bs --rebuild); printf '%s\n' "$out" | grep -q '^rebuilt$'   # grep -q in a pipe: SIGPIPE + pipefail
check "R52 --rebuild forces the full run" $?
rm -rf "$wb"

# R53 — deep-dive fixes and helper unit tests.
. "$SCRIPT_DIR/lib.sh"
ac_nchar "café — ok"; [ "$AC_NC" -eq 9 ] && ( LC_ALL=C.UTF-8 ac_nchar "café — ok"; [ "$AC_NC" -eq 9 ] ) && ( export LC_ALL=C; ac_nchar "café — ok"; [ "$AC_NC" -eq 9 ] )
check "R53 ac_nchar counts characters, the same under every locale" $?
ac_domains "Docker, docker ,  pi,,Pi , m7"; [ "$AC_N" -eq 3 ] && [ "$AC_DUPS" = "docker pi" ]
check "R53 ac_domains: case-blind, trimmed, empty parts skipped, duplicates listed once" $?
[ "$(printf 'abc' | ac_sha256 | cut -d' ' -f1)" = "$(printf 'abc' | shasum -a 256 | cut -d' ' -f1)" ]
check "R53 ac_sha256 gives the same hash as shasum -a 256" $?
wd=$(mktemp -d); printf '# A\n> summary: café x\n> keywords: a, b, c\n**Used in:** x, y\n**Verify-by:** 2030-01-01 \n\nbody\n' > "$wd/a.md"
row=$(echo "$wd/a.md" | scan_docs); IFS=$US read -r f bytes nsum sum after hasu used sup kw hasv ver slen klen kterms <<<"$row"
[ "$nsum" = 1 ] && [ "$sum" = "café x" ] && [ "$after" = "> keywords: a, b, c" ] && [ "$used" = "x, y" ] && [ "$kw" = "a, b, c" ] \
  && [ "$ver" = "2030-01-01" ] && [ "$slen" = 6 ] && [ "$klen" = 7 ] && [ "$kterms" = 3 ] && [ "$bytes" = "$(wc -c < "$wd/a.md" | tr -d ' ')" ]
check "R53 scan_docs fields: summary, line after, Used in, keywords, Verify-by (trimmed), char lengths, term count, bytes" $?
rm -rf "$wd"

w5=$(mktemp -d); mkdir -p "$w5/MEMORY/s" "$w5/KNOWLEDGE/fam" "$w5/SKILLS/c/ok" "$w5/SKILLS/c/nodesc" "$w5/POLICIES" "$w5/scripts"; cp "$SCRIPT_DIR"/*.sh "$w5/scripts/"
printf 's\tslug\n' > "$w5/MEMORY/SLUGS.tsv"; printf '# p\n' > "$w5/POLICIES/P.md"
printf -- '---\nname: ok\ndescription: fine\n---\n' > "$w5/SKILLS/c/ok/SKILL.md"; printf -- '---\nname: nodesc\n---\n' > "$w5/SKILLS/c/nodesc/SKILL.md"
printf '# A\n> summary: alpha\n> keywords: a\n**Used in:** Docker, docker, pi, m7\n\nb\n' > "$w5/MEMORY/s/20990101_000001_a.md"
printf '# B\n> summary: [STALE — superseded by s/20990101_000001_a.md] beta\n> keywords: b\n**Superseded-by:** `s/20990101_000001_a.md`\n**Verify-by:** 2000-01-01\n\nb\n' > "$w5/MEMORY/s/20990101_000002_b.md"
printf '# C\n> summary: gamma\n> keywords: c\n**Verify-by:** 2000-01-01\n\nb\n' > "$w5/MEMORY/s/20990101_000003_c.md"
printf '# D\n> summary: delta\n> keywords: d\n**Verify-by:** 2026-02-30x\n\nb\n' > "$w5/MEMORY/s/20990101_000004_d.md"
printf '# K\n> summary: %s\n> keywords: k\n\nb\n' "$(printf '—%.0s' $(seq 1 250))" > "$w5/KNOWLEDGE/fam/K.md"
r5 () { ( cd "$w5" && AGENTIC_USAGE_LOG="$w5/u.log" "$@" 2>&1 ); }
r5 ./scripts/rebuild-index.sh >/dev/null
grep -q '000001_a.md` — \[PROMOTE? auto — used in 3 domains\] alpha' "$w5/MEMORY/INDEX.full.md"
check "R53 rebuild: auto [PROMOTE?] counts domains case-blind (Docker = docker)" $?
sed -n '/^## superseded/,$p' "$w5/MEMORY/INDEX.full.md" | grep -q '000002_b.md` — \[STALE.* -> `s/20990101_000001_a.md`' \
  && ! sed -n '/^## s\//,/^## superseded/p' "$w5/MEMORY/INDEX.full.md" | grep -q '000002_b.md'
check "R53 rebuild: a STALE finding moves to the superseded section with its replacement" $?
out=$(r5 ./scripts/validate.sh)
printf '%s\n' "$out" | grep -q 'MISSING description: SKILLS/c/nodesc/SKILL.md' && ! printf '%s\n' "$out" | grep -q 'MISSING description: SKILLS/c/ok'
check "R53 validate: one grep lists only the skills with no description" $?
printf '%s\n' "$out" | grep -q 'BAD .Verify-by:. date.*000004_d.md' && printf '%s\n' "$out" | grep -q 'EXPIRED.*000003_c.md' \
  && ! printf '%s\n' "$out" | grep -q 'EXPIRED.*000002_b.md'
check "R53 validate: malformed Verify-by is BAD, a passed one EXPIRED, a STALE one skipped" $?
[ "$(LC_ALL=C r5 ./scripts/validate.sh | grep -c 'LONG summary (250 chars.*K.md')" = 1 ] && [ "$(LC_ALL=C.UTF-8 r5 ./scripts/validate.sh | grep -c 'LONG summary (250 chars.*K.md')" = 1 ]
check "R53 validate: summary length is the same in characters under C and UTF-8 locales" $?
sleep 1; rm "$w5/MEMORY/s/20990101_000003_c.md"; out=$(r5 ./scripts/validate.sh); rc=$?
[ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'lists docs that are gone' && printf '%s\n' "$out" | grep -q 'MEMORY/s/20990101_000003_c.md'
check "R53 validate: a deleted doc still in the index fails the check and is named" $?
r5 ./scripts/rebuild-index.sh >/dev/null; ! r5 ./scripts/validate.sh | grep -q 'lists docs that are gone'
check "R53 validate: after a rebuild the deleted doc is no longer reported" $?
out=$(r5 ./scripts/stats.sh); printf '%s\n' "$out" | grep -q 'Verify-by: 0 passed'
check "R53 stats: Verify-by counts skip STALE docs, as validate does" $?
out=$(cd "$w5" && AC_UNCONFIRMED=7 ./scripts/stats.sh 2>&1); printf '%s\n' "$out" | grep -q 'waiting on review: 7 summaries'
check "R53 stats: uses the unconfirmed count bootstrap passes instead of re-hashing" $?
rm -rf "$w5"
( . "$SCRIPT_DIR/stats.sh" >/dev/null 2>&1 ) ; ( eval "$(sed -n '/^tok () {/,/^}/p;/^human () {/,/^}/p' "$SCRIPT_DIR/stats.sh")"
  for b in 0 3 1023 1024 1536 10240 1048576 5000000 3999 4000 53000 53200 138000 999999 3355443 52428 1073741824 5368709120; do
    want_t=$(awk -v b=$b 'BEGIN { t = int(b / 4); if (t >= 1000) printf "%.1fk", t / 1000; else printf "%d", t }')
    want_h=$(awk -v b=$b 'BEGIN{ split("B KB MB GB", u, " "); i=1; while (b >= 1024 && i < 4) { b/=1024; i++ }; printf "%.1f%s", b, u[i] }')
    [ "$(tok $b)" = "$want_t" ] && [ "$(human $b)" = "$want_h" ] || { echo "    tok/human $b: $(tok $b) $(human $b) want $want_t $want_h"; exit 1; }
  done )
check "R53 stats: shell tok and human print what the old awk versions printed" $?

# R54 — stats: never-used findings and the bootstrap load trend.
w6=$(mktemp -d); mkdir -p "$w6/MEMORY/s" "$w6/MEMORY/old" "$w6/KNOWLEDGE" "$w6/SKILLS" "$w6/POLICIES" "$w6/scripts"; cp "$SCRIPT_DIR"/*.sh "$w6/scripts/"
printf 's\tslug\nold\t[ARCHIVE] history\n' > "$w6/MEMORY/SLUGS.tsv"; printf '# p\n' > "$w6/POLICIES/P.md"
printf '# A\n> summary: unused old\n\nb\n' > "$w6/MEMORY/s/20200101_000001_a.md"
printf '# B\n> summary: used old\n**Used in:** docker\n\nb\n' > "$w6/MEMORY/s/20200101_000002_b.md"
printf '# C\n> summary: [STALE — gone] old\n\nb\n' > "$w6/MEMORY/s/20200101_000003_c.md"
printf '# D\n> summary: new unused\n\nb\n' > "$w6/MEMORY/s/20990101_000004_d.md"
printf '# E\n> summary: archived unused\n\nb\n' > "$w6/MEMORY/old/20200101_000005_e.md"
xc=$(mktemp -d); st6 () { ( cd "$w6" && XDG_CACHE_HOME="$xc" AGENTIC_USAGE_LOG="$w6/u.log" ./scripts/stats.sh 2>&1 ); }
( cd "$w6" && ./scripts/rebuild-index.sh >/dev/null 2>&1 )
out=$(st6); printf '%s\n' "$out" | grep -q 'never used: *1 of 2 live findings older than 60 days'
check "R54 never used: old live findings with no Used in; STALE, archive and recent ones left out" $?
out=$(st6); h=$(ls "$xc"/agentic-context/*.load); printf '%s\n' "$out" | grep -q 'no entry 7+ days old yet' && [ "$(wc -l < "$h")" -eq 1 ]
check "R54 load trend: first run records today and says there is no history yet" $?
st6 >/dev/null; [ "$(wc -l < "$h")" -eq 1 ]
check "R54 load trend: one line per day, a second run replaces it" $?
tot=$(awk '{print $2}' "$h"); printf '2000-01-01 %d\n2000-01-02 %d\n' $((tot - 50)) $((tot - 100)) >> "$h"
out=$(st6); printf '%s\n' "$out" | grep -q "A WEEK AGO (2000-01-02): +100 tokens since"
check "R54 load trend: compared with the newest entry at least 7 days old" $?
rm -rf "$w6" "$xc"

# R56 — every script carries "# version: X.Y.Z" under its summary; bump-version.sh writes it, validate.sh checks it.
wv=$(mktemp -d); mkdir -p "$wv/MEMORY" "$wv/KNOWLEDGE" "$wv/SKILLS/meta/x/scripts" "$wv/POLICIES" "$wv/scripts"; cp "$SCRIPT_DIR"/*.sh "$wv/scripts/"
printf '#!/usr/bin/env bash\n# summary: helper\necho hi\n' > "$wv/SKILLS/meta/x/scripts/h.sh"; printf '# p\n' > "$wv/POLICIES/P.md"
sed -i.bak '/^# version: /d' "$wv/scripts/stats.sh"; rm -f "$wv/scripts/"*.bak
( cd "$wv" && ./scripts/bump-version.sh 4.5.6 "test" >/dev/null 2>&1 )
ok=1; for f in "$wv"/scripts/*.sh "$wv/SKILLS/meta/x/scripts/h.sh"; do [ "$(sed -n 3p "$f")" = "# version: 4.5.6" ] || { ok=0; echo "    $f: $(sed -n 3p "$f")"; }; [ "$(grep -c '^# version: ' "$f")" -eq 1 ] || ok=0; done
[ "$ok" -eq 1 ] && [ -x "$wv/scripts/stats.sh" ]
check "R56 bump-version writes one '# version:' line under every script's summary (added where missing, mode kept)" $?
( cd "$wv" && ./scripts/bump-version.sh patch "again" >/dev/null 2>&1 ); [ "$(sed -n 3p "$wv/scripts/lib.sh")" = "# version: 4.5.7" ] && [ "$(grep -c '^# version: ' "$wv/scripts/lib.sh")" -eq 1 ]
check "R56 a second bump replaces the version line instead of adding one" $?
out=$(cd "$wv" && ./scripts/validate.sh 2>&1); ! printf '%s\n' "$out" | grep -q 'script version line' && ! printf '%s\n' "$out" | grep -q 'changed since v'
check "R56 after a bump, script versions and the manifest agree (validate quiet)" $?
sed -i.bak 's/^# version: .*/# version: 1.0.0/' "$wv/scripts/stats.sh"; out=$(cd "$wv" && ./scripts/validate.sh 2>&1)
printf '%s\n' "$out" | grep -q "script version line is '1.0.0', VERSION is '4.5.7': scripts/stats.sh"
check "R56 validate warns when a script's version line is behind VERSION" $?
rm -rf "$wv"

# R57 — five bugs: CRLF docs, a doubly confirmed path, an edited prompt beside the root, the unconfirmed count.
w7=$(mktemp -d); mkdir -p "$w7/ctx/MEMORY/s" "$w7/ctx/KNOWLEDGE/f" "$w7/ctx/SKILLS" "$w7/ctx/POLICIES" "$w7/ctx/scripts"; cp "$SCRIPT_DIR"/*.sh "$w7/ctx/scripts/"
printf 's\tx\n' > "$w7/ctx/MEMORY/SLUGS.tsv"; printf '# p\n' > "$w7/ctx/POLICIES/P.md"; printf '# Boot\n' > "$w7/MAIN_PROMPT.md"
printf '# W\r\n> summary: windows file\r\n> keywords: w\r\n\r\nbody\r\n' > "$w7/ctx/MEMORY/s/20990101_000001_w.md"
printf '# K\n> summary: kdoc\n> keywords: k\n\nbody\n' > "$w7/ctx/KNOWLEDGE/f/K.md"
r7 () { ( cd "$w7/ctx" && XDG_CACHE_HOME="$w7/xc" AGENTIC_USAGE_LOG="$w7/u.log" "$@" 2>&1 ); }
r7 ./scripts/rebuild-index.sh >/dev/null; ! LC_ALL=C grep -q $'\r' "$w7/ctx/MEMORY/INDEX.full.md" && grep -q '000001_w.md` — windows file \[kw: w\] (~' "$w7/ctx/MEMORY/INDEX.full.md"
check "R57 a CRLF finding indexes without a stray carriage return" $?
r7 ./scripts/confirm-summary.sh KNOWLEDGE/f/K.md KNOWLEDGE/f/K.md >/dev/null; [ "$(grep -c '	KNOWLEDGE/f/K.md$' "$w7/ctx/scripts/.summary-hashes")" -eq 1 ]
check "R57 confirming the same path twice in one call keeps one cache row" $?
r7 ./scripts/bootstrap.sh --no-pull >/dev/null; out=$(r7 ./scripts/bootstrap.sh --no-pull); printf '%s\n' "$out" | grep -q 'unchanged since'
sleep 1; echo x >> "$w7/MAIN_PROMPT.md"; out2=$(r7 ./scripts/bootstrap.sh --no-pull); ! printf '%s\n' "$out2" | grep -q 'unchanged since'
check "R57 an edited MAIN_PROMPT.md beside the root makes bootstrap rebuild" $?
r7 ./scripts/rebuild-index.sh >/dev/null; sleep 1; printf 'more body\n' >> "$w7/ctx/KNOWLEDGE/f/K.md"; rm -f "$w7"/xc/agentic-context/*.validate
out=$(r7 ./scripts/bootstrap.sh --no-pull); u=$(printf '%s\n' "$out" | grep -c '^  UNCONFIRMED summary'); printf '%s\n' "$out" | grep -q "waiting on review: $u summar" && [ "$u" -ge 1 ]
check "R57 stats' unconfirmed count comes from this run's validate, not a missing or old saved copy" $?
rm -rf "$w7"

# R58 — stats: most used findings, and the session-start time.
w8=$(mktemp -d); mkdir -p "$w8/MEMORY/s" "$w8/KNOWLEDGE" "$w8/SKILLS" "$w8/POLICIES" "$w8/scripts"; cp "$SCRIPT_DIR"/*.sh "$w8/scripts/"
printf 's\tx\n' > "$w8/MEMORY/SLUGS.tsv"; printf '# p\n' > "$w8/POLICIES/P.md"
printf '# A\n> summary: a\n> keywords: a\n\n**Used in:** Docker, docker, pi\n\nb\n' > "$w8/MEMORY/s/20990101_000001_a.md"
printf '# B\n> summary: b\n> keywords: b\n\n**Used in:** x, y, z\n\nb\n' > "$w8/MEMORY/s/20990101_000002_b.md"
printf '# C\n> summary: c\n> keywords: c\n\nb\n' > "$w8/MEMORY/s/20990101_000003_c.md"
st8 () { ( cd "$w8" && XDG_CACHE_HOME="$w8.xc" "$@" 2>&1 ); }
st8 ./scripts/rebuild-index.sh >/dev/null; out=$(st8 ./scripts/stats.sh)
printf '%s\n' "$out" | sed -n '/most used:/,+2p' | tr -s ' ' > "$w8/o"
[ "$(sed -n 2p "$w8/o")" = " 3 domains s/20990101_000002_b.md" ] && [ "$(sed -n 3p "$w8/o")" = " 2 domains s/20990101_000001_a.md" ] && ! grep -q 000003_c "$w8/o"
check "R58 most used: ranked by distinct domains (case-blind), unused findings left out" $?
! printf '%s\n' "$out" | grep -q 'session start took'
check "R58 stats run alone prints no session-start time" $?
rm -f "$w8/o"; printf '# A\n> summary: a\n> keywords: a\n\n**Used in:** docker, pi\n\nb\n' > "$w8/MEMORY/s/20990101_000001_a.md"   # valid now: a failed validate saves no stamp
st8 ./scripts/bootstrap.sh --no-pull >/dev/null; out=$(st8 ./scripts/bootstrap.sh --no-pull)
printf '%s\n' "$out" | grep -qE 'session start took [0-9]+ ms before stats, fast' && [ "$(wc -l < "$(ls "$w8.xc"/agentic-context/*.boot)")" -eq 2 ]
check "R58 bootstrap times itself; stats shows it with the median of earlier runs" $?
rm -rf "$w8" "$w8.xc"

# R59 — review fixes for R54-R58.
w9=$(mktemp -d); mkdir -p "$w9/MEMORY/s" "$w9/KNOWLEDGE" "$w9/SKILLS" "$w9/POLICIES" "$w9/scripts"; cp "$SCRIPT_DIR"/*.sh "$w9/scripts/"; printf '# p\n' > "$w9/POLICIES/P.md"
printf 's\tx\n' > "$w9/MEMORY/SLUGS.tsv"; printf '#!/usr/bin/env bash\nset -e\necho hi\n' > "$w9/scripts/nosum.sh"; chmod +x "$w9/scripts/nosum.sh"
( cd "$w9" && ./scripts/bump-version.sh 2.0.0 "t" >/dev/null 2>&1 ); [ "$(sed -n 2p "$w9/scripts/nosum.sh")" = "# version: 2.0.0" ] && [ "$(sed -n 3p "$w9/scripts/nosum.sh")" = "set -e" ]
check "R59 a script with no summary line gets its version line under the shebang" $?
r9 () { ( cd "$w9" && XDG_CACHE_HOME="$w9.xc" "$@" 2>&1 ); }
r9 ./scripts/bootstrap.sh --no-pull >/dev/null; r9 ./scripts/bootstrap.sh --no-pull >/dev/null; bh=$(ls "$w9.xc"/agentic-context/*.boot)
[ "$(awk '{print $3}' "$bh" | tr '\n' ' ')" = "full fast " ] || { echo "    modes: $(awk '{print $3}' "$bh" | tr '\n' ' ')"; r9 ./scripts/validate.sh | grep -v '^ *ok' | head -5 | sed 's/^/    /'; false; }
check "R59 each session-start time is saved with its mode (full, fast)" $?
printf '2000-01-01T00:00:00 5 fast\n2000-01-01T00:00:00 5000 full\n' > "$bh"; out=$(r9 ./scripts/bootstrap.sh --no-pull --rebuild)
printf '%s\n' "$out" | grep -q 'full (median of the last 10 full starts: 5000 ms)'
check "R59 the median only counts starts of the same mode" $?
grep -q 'EPOCHREALTIME:-' "$SCRIPT_DIR/bootstrap.sh" && ! grep -qE '^[^#]*\$\{EPOCHREALTIME/' <(grep -v 'EPOCHREALTIME:-' "$SCRIPT_DIR/bootstrap.sh")
check "R59 bootstrap reads EPOCHREALTIME only when set (bash 3.2 has none; set -u killed it)" $?
rm -rf "$w9" "$w9.xc"

# R60 — final deep-dive fixes.
w0=$(mktemp -d); mkdir -p "$w0/MEMORY/s" "$w0/KNOWLEDGE/k" "$w0/SKILLS" "$w0/POLICIES" "$w0/scripts"; cp "$SCRIPT_DIR"/*.sh "$w0/scripts/"; printf '# p\n' > "$w0/POLICIES/P.md"
printf 's\tx\n' > "$w0/MEMORY/SLUGS.tsv"
r0 () { ( cd "$w0" && XDG_CACHE_HOME="$w0.xc" "$@" 2>&1 ); }
r0 ./scripts/rebuild-index.sh >/dev/null; ! r0 ./scripts/validate.sh | grep -q 'NO keywords.*: *$'
check "R60 validate on a context with no docs prints no pathless NO keywords line" $?
printf '# S\n> summary: a doc named SKILL.md\n> keywords: x\n\nb\n' > "$w0/KNOWLEDGE/k/SKILL.md"
r0 ./scripts/rebuild-index.sh >/dev/null; out=$(r0 ./scripts/validate.sh); ! printf '%s\n' "$out" | grep -q 'gone'
check "R60 a family's SKILL.md is indexed and validated, never reported gone" $?
printf '# C\n> summary: How the [CORE] tag is chosen\n> keywords: x\n\nb\n' > "$w0/KNOWLEDGE/k/Tagging.md"
printf '# D\n> summary: [CORE] always loaded\n> keywords: x\n\nb\n' > "$w0/KNOWLEDGE/k/Core.md"
r0 ./scripts/rebuild-index.sh >/dev/null; out=$(r0 ./scripts/bootstrap.sh --no-pull)
printf '%s\n' "$out" | grep -q 'k/Core.md  \[CORE\]' && ! printf '%s\n' "$out" | grep -q 'Tagging.md.*CORE'
check "R60 only a summary starting with [CORE] is loaded as CORE" $?
printf '> summary: only a summary\n' > "$w0/MEMORY/s/20990101_000001_a.md"; r0 ./scripts/rebuild-index.sh >/dev/null
r0 ./scripts/confirm-summary.sh MEMORY/s/20990101_000001_a.md | grep -q '^confirmed:'
check "R60 confirm-summary confirms a file that holds only its summary line" $?
printf '# N\n> summary: new\n\n**Corrects:** 20990101_000003_o.md\n' > "$w0/MEMORY/s/20990101_000004_n.md"
printf '# O\n> summary: [STALE — superseded by n]\n\n**Superseded-by:** `20990101_000004_n.md`\n' > "$w0/MEMORY/s/20990101_000003_o.md"
r0 ./scripts/rebuild-index.sh >/dev/null; ! r0 ./scripts/validate.sh | grep -q 'lacks back-link'
check "R60 a replacement with its Corrects back-link is accepted" $?
rm -rf "$w0" "$w0.xc"

# R62 — optional semantic search: falls back without a model; merges with keyword search when one is there.
w2=$(mktemp -d); mkdir -p "$w2/MEMORY/s" "$w2/KNOWLEDGE" "$w2/SKILLS" "$w2/POLICIES" "$w2/scripts"; cp "$SCRIPT_DIR"/*.sh "$w2/scripts/"; printf '# p\n' > "$w2/POLICIES/P.md"
printf 's\tx\n' > "$w2/MEMORY/SLUGS.tsv"
printf '# A\n> summary: the zebra finding\n> keywords: animal\n\nb\n' > "$w2/MEMORY/s/20990101_000001_a.md"
printf '# B\n> summary: striped wallpaper for the hall\n> keywords: decor\n\nb\n' > "$w2/MEMORY/s/20990101_000002_b.md"
( cd "$w2" && ./scripts/rebuild-index.sh >/dev/null )
out=$( cd "$w2" && XDG_CACHE_HOME="$w2.xc" AGENTIC_EMBED_MODEL="$w2/none.gguf" ./scripts/memory-find.sh --semantic striped 2>&1 )
printf '%s\n' "$out" | grep -q 'semantic search unavailable' && printf '%s\n' "$out" | grep -q '000002_b.md'
check "R62 --semantic without a model says so and still prints the keyword hits" $?
if [ ! -f "$SCRIPT_DIR/semantic.sh" ]; then echo "  skip R62 merge tests (installed without semantic search)"
elif python3 -c 'import numpy' 2>/dev/null; then
  # A fake llama-embedding: dimension 0 lights up for texts about zebras or stripes, so "striped horse" is near A.
  cat > "$w2/fake-embed" <<'FE'
#!/usr/bin/env python3
import json, sys
a = sys.argv; f = a[a.index("-f") + 1]; sep = a[a.index("--embd-separator") + 1]
out = []
for t in open(f).read().split(sep):
    t = t.lower(); v = [0.0] * 384; v[1] = 1.0
    if "zebra" in t or "horse" in t: v[0] = 3.0
    out.append(v)
print(json.dumps(out))
FE
  chmod +x "$w2/fake-embed"; : > "$w2/m.gguf"
  out=$( cd "$w2" && XDG_CACHE_HOME="$w2.xc" AGENTIC_EMBED_MODEL="$w2/m.gguf" AGENTIC_EMBED_BIN="$w2/fake-embed" ./scripts/memory-find.sh --semantic striped horse 2>&1 )
  printf '%s\n' "$out" | grep -q '000001_a.md` — \[semantic\]'
  check "R62 a doc found only by meaning is listed, tagged [semantic]" $?
  out=$( cd "$w2" && XDG_CACHE_HOME="$w2.xc" AGENTIC_EMBED_MODEL="$w2/m.gguf" AGENTIC_EMBED_BIN="$w2/fake-embed" ./scripts/memory-find.sh --semantic striped wallpaper 2>&1 )
  [ "$(printf '%s\n' "$out" | grep -m1 '^- `' | cut -d'`' -f2)" = s/20990101_000002_b.md ]
  check "R62 a doc holding every keyword stays above semantic-only hits" $?
  mkdir -p "$w2/models"; echo "$w2/fake-embed" > "$w2/models/.embed-bin"
  out=$( cd "$w2" && XDG_CACHE_HOME="$w2.xc" AGENTIC_EMBED_MODEL="$w2/m.gguf" ./scripts/memory-find.sh --semantic striped horse 2>&1 )
  printf '%s\n' "$out" | grep -q '000001_a.md` — \[semantic\]'
  check "R64 semantic.sh finds llama-embedding at the path recorded in models/.embed-bin" $?
  ls "$w2.xc"/agentic-context/*.MEMORY.vec.npz >/dev/null 2>&1 && [ -z "$(cd "$w2" && git status --porcelain 2>/dev/null)" ] && ! ls "$w2"/MEMORY/*.npz >/dev/null 2>&1
  check "R62 vectors are kept in the cache folder, never inside the context" $?
else echo "  skip R62 merge tests (no numpy)"; fi
rm -rf "$w2" "$w2.xc"

# R63 — an install without semantic search is complete, not broken.
w3=$(mktemp -d); mkdir -p "$w3/MEMORY/s" "$w3/KNOWLEDGE" "$w3/SKILLS" "$w3/POLICIES" "$w3/scripts"; cp "$SCRIPT_DIR"/*.sh "$SCRIPT_DIR/.system-manifest" "$w3/scripts/"; printf '# p\n' > "$w3/POLICIES/P.md"
printf 's\tx\n' > "$w3/MEMORY/SLUGS.tsv"; rm -f "$w3/scripts/semantic.sh"; grep -q 'scripts/semantic.sh' "$w3/scripts/.system-manifest" || echo "0  scripts/semantic.sh" >> "$w3/scripts/.system-manifest"
( cd "$w3" && ./scripts/rebuild-index.sh >/dev/null ); out=$( cd "$w3" && ./scripts/validate.sh 2>&1 )
! printf '%s\n' "$out" | grep -q 'gone: scripts/semantic.sh'
check "R63 validate does not flag a left-out semantic.sh" $?
out=$( cd "$w3" && ./scripts/memory-find.sh --semantic anything 2>&1 ); printf '%s\n' "$out" | grep -q 'semantic search unavailable'
check "R63 --semantic on an install without it says so" $?
rm -rf "$w3"

# R67 — the usage log default: an existing log wins, else ~/logs/ when it exists, never a switch on upgrade.
w4=$(mktemp -d); mkdir -p "$w4/MEMORY/s" "$w4/KNOWLEDGE" "$w4/SKILLS" "$w4/POLICIES" "$w4/scripts"; cp "$SCRIPT_DIR"/*.sh "$SCRIPT_DIR/.system-manifest" "$w4/scripts/"
printf 's\tx\n' > "$w4/MEMORY/SLUGS.tsv"; printf '# F\n> summary: zebra finding\n' > "$w4/MEMORY/s/f.md"; ( cd "$w4" && ./scripts/rebuild-index.sh >/dev/null 2>&1 )
mf67 () { ( cd "$w4" && env -u AGENTIC_USAGE_LOG HOME="$w4/h" ./scripts/memory-find.sh zebra >/dev/null 2>&1 ); }
mkdir -p "$w4/h"; mf67; [ -s "$w4/h/.agentic-context-usage.log" ]; check "R67 no ~/logs: logs to ~/.agentic-context-usage.log" $?
mkdir -p "$w4/h/logs"; mf67; [ ! -e "$w4/h/logs/agentic-context-usage.log" ] && [ "$(wc -l < "$w4/h/.agentic-context-usage.log")" -eq 2 ]
check "R67 an existing ~/.agentic-context-usage.log is kept when ~/logs/ appears" $?
rm -rf "$w4/h"; mkdir -p "$w4/h/logs"; mf67; [ -s "$w4/h/logs/agentic-context-usage.log" ] && [ ! -e "$w4/h/.agentic-context-usage.log" ]
check "R67 fresh machine with ~/logs/: logs there" $?
rm -rf "$w4"

# R68 — bootstrap ages out cache files untouched for 60 days and keeps recent ones.
grep -q 'find "$sdir" -maxdepth 1 -type f -mtime +60 -delete' "$SCRIPT_DIR/bootstrap.sh"; check "R68 bootstrap prunes cache files older than 60 days" $?

# R71 — the optional 'Basis:' line: documented in the MEMORY template; validate accepts a finding with or without it.
w5=$(mktemp -d); mkdir -p "$w5/MEMORY/s" "$w5/KNOWLEDGE" "$w5/SKILLS" "$w5/POLICIES" "$w5/scripts"; cp "$SCRIPT_DIR"/*.sh "$SCRIPT_DIR/.system-manifest" "$w5/scripts/"
printf 's\tx\n' > "$w5/MEMORY/SLUGS.tsv"
printf '# A\n> summary: with a basis\n> keywords: a\n\n**Basis:** inferred\n' > "$w5/MEMORY/s/20990101_000000_a.md"
printf '# B\n> summary: without one\n> keywords: b\n' > "$w5/MEMORY/s/20990101_000001_b.md"
( cd "$w5" && ./scripts/rebuild-index.sh >/dev/null 2>&1 ); out=$( cd "$w5" && ./scripts/validate.sh 2>&1 )
! printf '%s\n' "$out" | grep -q 'Basis' && ! printf '%s\n' "$out" | grep -qE '2099010[0-9_]+[ab]\.md'
check "R71 validate neither requires nor flags 'Basis:'" $?
grep -qF '**Basis:** verified | observed | inferred' "$SCRIPT_DIR/../MEMORY/SKILL.md"; check "R71 the MEMORY template documents 'Basis:'" $?
rm -rf "$w5"

# R73 — the protocol page: one page, all operations and markers, and its example document works as written.
proto="$SCRIPT_DIR/../PROTOCOL.md"
[ -f "$proto" ] && [ "$(wc -l < "$proto")" -le 90 ]; check "R73 PROTOCOL.md exists and is one page (90 lines at most)" $?
miss=""; for t in Discover Read Search Capture Revise Retire Reconcile; do grep -qF "| **$t** |" "$proto" || miss="$miss $t"; done
[ -z "$miss" ]; check "R73 PROTOCOL.md defines all seven operations$miss" $?
miss=""; for t in '> summary:' '> keywords:' '**Used in:**' '**Basis:**' '**Verify-by:**' '**Superseded-by:**' '**Corrects:**' '[CORE]' '[STALE' '[PROMOTE?' '[REVIEWED' '[ARCHIVE]' 'SLUGS.tsv'; do grep -qF -- "$t" "$proto" || miss="$miss $t"; done
[ -z "$miss" ]; check "R73 PROTOCOL.md names every field and marker the scripts read$miss" $?
w8=$(mktemp -d); mkdir -p "$w8/MEMORY/s" "$w8/KNOWLEDGE" "$w8/SKILLS" "$w8/POLICIES" "$w8/scripts"; cp "$SCRIPT_DIR"/*.sh "$SCRIPT_DIR/.system-manifest" "$w8/scripts/"; printf '# p\n' > "$w8/POLICIES/P.md"
printf 's\tx\n' > "$w8/MEMORY/SLUGS.tsv"; sed -n '/^```md$/,/^```$/p' "$proto" | sed '1d;$d' > "$w8/MEMORY/s/20990101_000000_example.md"
( cd "$w8" && ./scripts/rebuild-index.sh >/dev/null 2>&1 ); out=$( cd "$w8" && ./scripts/validate.sh 2>&1 ); r=$?
[ "$r" -eq 0 ] && ! printf '%s\n' "$out" | grep -q '20990101_000000_example'; check "R73 the example document validates with no warning" $?
( cd "$w8" && ./scripts/memory-find.sh "max connections reached" ) | grep -q '20990101_000000_example.md'; check "R73 the example document is found by its keywords" $?
rm -rf "$w8"
grep -q 'REQUIREMENTS.md PROTOCOL.md' "$SCRIPT_DIR/bump-version.sh"; check "R73 PROTOCOL.md is hashed as a system file" $?

# R74 — --bm25: a second ranking beside the default one, which it leaves as it was.
w9=$(mktemp -d); mkdir -p "$w9/MEMORY/s" "$w9/MEMORY/old" "$w9/KNOWLEDGE/f" "$w9/SKILLS" "$w9/POLICIES" "$w9/scripts"; cp "$SCRIPT_DIR"/*.sh "$SCRIPT_DIR/.system-manifest" "$w9/scripts/"
printf 's\tx\nold\t[ARCHIVE] bulk\n' > "$w9/MEMORY/SLUGS.tsv"
doc9 () { printf '# %s\n> summary: %s\n\n%s\n' "$2" "$3" "$4" > "$w9/$1"; }
doc9 MEMORY/s/20990101_000000_sum.md  A 'the zeppelin leaks' 'text'
doc9 MEMORY/s/20990101_000001_body.md B 'another thing' 'one zeppelin here'
doc9 MEMORY/s/20990101_000002_both.md C 'nothing' 'common walrus'
doc9 MEMORY/s/20990101_000003_c.md    D 'nothing else' 'common'
doc9 MEMORY/s/20990101_000004_d.md    E 'nothing more' 'common'
doc9 MEMORY/s/20990101_000005_old.md  F '[STALE — superseded] the zeppelin leaks' 'text'
doc9 MEMORY/old/20990101_000006_a.md  G 'archived zeppelin' 'text'
doc9 KNOWLEDGE/f/K.md                 K 'giraffe reference' 'text'
( cd "$w9" && ./scripts/rebuild-index.sh >/dev/null 2>&1 )
f9 () { ( cd "$w9" && ./scripts/memory-find.sh "$@" 2>&1 ); }
paths () { sed -n 's/^- `\([^`]*\)`.*/\1/p'; }
r=$(f9 --bm25 zeppelin | paths)
[ "$(sed -n 1p <<<"$r")" = s/20990101_000000_sum.md ] && grep -q 000001_body <<<"$r"; check "R74 a summary hit ranks above a body-only hit" $?
[ "$(tail -n 1 <<<"$r")" != s/20990101_000000_sum.md ] && [ "$(grep -n 000005_old <<<"$r" | cut -d: -f1)" -gt "$(grep -n 000000_sum <<<"$r" | cut -d: -f1)" ]; check "R74 a STALE finding ranks under the live one" $?
[ "$(f9 --bm25 common walrus | paths | sed -n 1p)" = s/20990101_000002_both.md ]; check "R74 the doc with the rare word ranks first" $?
f9 --bm25 common walrus | grep -q '000003_c.md` — \[partial: -walrus\]'; check "R74 a doc with one of two words is listed, tagged partial" $?
! f9 common walrus | grep -q 000003_c; check "R74 the default search is unchanged (no one-of-two partial)" $?
out=$(f9 --bm25 zeppelin); ! grep -q 'old/' <<<"$(paths <<<"$out")" && grep -q '+1 in archive slugs' <<<"$out"; check "R74 archive slugs stay hidden and are counted" $?
f9 --bm25 --all zeppelin | grep -q 'old/20990101_000006_a.md'; check "R74 --all includes them" $?
f9 --bm25 --knowledge giraffe | grep -q 'f/K.md'; check "R74 --bm25 searches KNOWLEDGE too" $?
out=$(f9 --bm25 zepelin); grep -q 'searched "zeppelin" instead' <<<"$out" && grep -q '000000_sum.md' <<<"$out"; check "R74 a one-character typo is corrected under --bm25 too" $?
f9 --bm25 qqqzzzy | grep -q 'no findings match'; check "R74 no match is said so" $?
f9 --bm25 --strict zeppelin >/dev/null; a=$?; f9 --bm25 --semantic zeppelin >/dev/null; [ $? -eq 2 ] && [ "$a" -eq 2 ]; check "R74 --bm25 refuses --strict and --semantic" $?
rm -rf "$w9"

# R75 — search by meaning is part of the default search where installed. R76 — matching fixes.
w10=$(mktemp -d); mkdir -p "$w10/MEMORY/s" "$w10/KNOWLEDGE" "$w10/SKILLS" "$w10/POLICIES" "$w10/scripts" "$w10/models"; cp "$SCRIPT_DIR"/*.sh "$SCRIPT_DIR/.system-manifest" "$w10/scripts/"; printf '# p\n' > "$w10/POLICIES/P.md"
printf 's\tx\n' > "$w10/MEMORY/SLUGS.tsv"
doc10 () { printf '# T\n> summary: %s\n\n%s\n' "$2" "$3" > "$w10/MEMORY/s/$1.md"; }
doc10 20990101_000000_a 'a zebra crossing' 'text'
doc10 20990101_000001_b 'wallpaper glue' 'text'
doc10 20990101_000002_c 'AÇÃO imediata' 'text'
doc10 20990101_000003_d 'only apipi and pipipi here' 'aaa'
doc10 20990101_000004_e 'a real pi board' 'aa'
( cd "$w10" && ./scripts/rebuild-index.sh >/dev/null 2>&1 )
lg="$w10.log"
f10 () { ( cd "$w10" && env -u AGENTIC_SEMANTIC XDG_CACHE_HOME="$w10.xc" AGENTIC_USAGE_LOG="$lg" ./scripts/memory-find.sh "$@" 2>&1 ); }
out=$(f10 zebra); grep -q '000000_a' <<<"$out" && ! grep -q 'semantic' <<<"$out"; check "R75 without a model the default search is keyword only and says nothing" $?
if [ -f "$SCRIPT_DIR/semantic.sh" ] && python3 -c 'import numpy' 2>/dev/null; then
  cat > "$w10/fake-embed" <<'FE'
#!/usr/bin/env python3
import json, sys
a = sys.argv; f = a[a.index("-f") + 1]; sep = a[a.index("--embd-separator") + 1]
out = []
for t in open(f).read().split(sep):
    t = t.lower(); v = [0.0] * 384; v[1] = 1.0
    if "zebra" in t or "horse" in t: v[0] = 3.0
    out.append(v)
print(json.dumps(out))
FE
  chmod +x "$w10/fake-embed"; echo "$w10/fake-embed" > "$w10/models/.embed-bin"; : > "$w10/models/bge-small-en-v1.5-f16.gguf"
  out=$(f10 horse); grep -q '000000_a.md` — \[semantic\]' <<<"$out"; check "R75 the default search finds a doc by meaning" $?
  grep -q 'no keyword match' <<<"$out"; check "R75 hits by meaning alone are announced as such" $?
  [ "$(tail -n 1 "$lg" | cut -f3,4)" = "$(printf '0\tnone')" ]; check "R75 the log keeps the keyword outcome (no hit), not the semantic one" $?
  ! f10 --no-semantic horse | grep -q 000000_a; check "R75 --no-semantic is the keyword search" $?
  ! ( cd "$w10" && AGENTIC_SEMANTIC=0 XDG_CACHE_HOME="$w10.xc" ./scripts/memory-find.sh horse 2>&1 ) | grep -q 000000_a; check "R75 AGENTIC_SEMANTIC=0 turns it off" $?
  ! f10 --bm25 horse | grep -q 'semantic' && ! f10 --strict horse | grep -q 'semantic'; check "R75 --bm25 and --strict stay keyword only" $?
  # R77: a first answer cut short is asked again; one that is always cut short is reported.
  printf '#!/usr/bin/env bash\nif [ ! -e "%s.once" ]; then : > "%s.once"; printf "[[0.1,"; else exec "%s" "$@"; fi\n' "$w10/cut" "$w10/cut" "$w10/fake-embed" > "$w10/cut"; chmod +x "$w10/cut"; echo "$w10/cut" > "$w10/models/.embed-bin"; rm -rf "$w10.xc"
  out=$(f10 horse); grep -q '000000_a.md` — \[semantic\]' <<<"$out"; check "R77 a cut-off embedding answer is asked again" $?
  printf '#!/usr/bin/env bash\nprintf "[[0.1,"\n' > "$w10/cut"; out=$(f10 zebra); grep -q 'incomplete output 3 times' <<<"$out" && grep -q '000000_a' <<<"$out"; check "R77 an answer that stays cut off is reported, keyword hits kept" $?
  echo /nonexistent > "$w10/models/.embed-bin"; out=$(f10 zebra); grep -q 'semantic search unavailable' <<<"$out" && grep -q '000000_a' <<<"$out"; check "R75 an installed but broken semantic search is reported, keyword hits kept" $?
  rm -f "$w10/models/.embed-bin" "$w10/models/bge-small-en-v1.5-f16.gguf"
else echo "  skip R75 merge tests (no semantic.sh or numpy)"; fi
for m in --no-semantic --bm25; do
  out=$(f10 $m pi); grep -q '000004_e' <<<"$out" && ! grep -q '000003_d' <<<"$out"; check "R76 $m: a short word does not match inside longer, overlapping text" $?
  ! f10 $m aa | grep -q '000003_d'; check "R76 $m: 'aa' does not match 'aaa'" $?
  out=$(f10 $m ação); grep -q '000002_c.md` — AÇÃO' <<<"$out"; check "R76 $m: accented capitals match, as an index-line hit" $?
done
mkdir -p "$w10/eval"; printf 'k\tzebra\ts/20990101_000000_a.md\n' > "$w10/eval/memory-queries.tsv"
( cd "$w10" && ./scripts/evaluate-memory.sh --bm25 --semantic >/dev/null 2>&1 ); [ $? -eq 2 ]; check "R76 evaluate-memory fails on a refused option instead of scoring 0%" $?
rm -rf "$w10" "$w10.xc" "$lg"

# R78 — the boot prompt tells the agent the protocol exists, without loading it at start.
p78=$(cd "$SCRIPT_DIR/.." && . ./scripts/lib.sh && ac_boot_prompt)
[ -n "$p78" ] && ( cd "$SCRIPT_DIR/.." && grep -q '<root>/PROTOCOL.md' "$p78" && ! { . ./scripts/lib.sh; ac_core_files; ac_policy_files; ac_folder_files; } | grep -q 'PROTOCOL' )
check "R78 the boot prompt points to PROTOCOL.md and it is not loaded at start" $?

# R79 — the scripts pass shellcheck at error level, as the public CI requires.
if command -v shellcheck >/dev/null 2>&1; then
  ( cd "$SCRIPT_DIR" && shellcheck -S error ./*.sh ); check "R79 the scripts pass shellcheck -S error" $?
else echo "  skip R79 (no shellcheck here)"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
