#!/usr/bin/env bash
# summary: Checks stats.sh requirements R11-R13 and show-context.sh (R72) against the live context root; run by hand after editing stats.sh.
# version: 3.8.0
set -uo pipefail
cd "$(dirname "$0")"
out=$(./stats.sh); rc=0
chk () { if eval "$2" <<<"$out" >/dev/null; then echo "ok   $1"; else echo "FAIL $1"; rc=1; fi; }
chk "R11 lists KNOWLEDGE/SKILL.md"   "grep -q 'KNOWLEDGE/SKILL.md'"
# A [CORE] row is expected only when the index has a [CORE] doc: a fresh public install ships none.
if grep -q '^- `.*\[CORE\]' ../KNOWLEDGE/INDEX.md 2>/dev/null; then chk "R11 lists a [CORE] doc" "grep -q '\[CORE\]'"
else chk "R11 lists no [CORE] doc when the index has none" "! grep -q '\[CORE\]'"; fi
chk "R11 total states file count"    "grep -Eq 'TOTAL \([0-9]+ files'"
chk "R12 SKILLS counts > 0 files"    "awk '/== SKILLS/{f=1} f&&/files:/{exit !(\$4>0)}'"
chk "R13 no drift warning on clean tree" "! grep -q '^WARNING'"
# R72: show-context.sh. A temp HOME keeps the on-demand file under the test's control.
h=$(mktemp -d); printf 'folder-index-canary\n' > "$h/FOLDER-INDEX.md"
export XDG_CACHE_HOME="$h/cache"
st=$(HOME="$h" ./stats.sh); ls_=$(HOME="$h" ./show-context.sh --list); full=$(HOME="$h" ./show-context.sh)
loaded () { sed -n "/$1/,/TOTAL (/p" | sed -n 's/^ *[0-9-][0-9]*  \(.*\)$/\1/p' | grep -v '^TOTAL'; }
out=$ls_
chk "R72 lists the same files as stats" '[ "$(loaded "LOADED AT START" <<<"$ls_")" = "$(loaded "== BOOTSTRAP LOAD" <<<"$st")" ]'
chk "R72 same total as stats"           '[ "$(grep -o "[0-9]*  TOTAL" <<<"$ls_")" = "$(grep -o "[0-9]*  TOTAL" <<<"$st")" ]'
first=$(LC_ALL=C; export LC_ALL; for f in ../POLICIES/*.md; do echo "$f"; break; done)
chk "R72 prints a file's full text"     '[ -s "$first" ] && [[ "$full" == *"$(cat "$first")"* ]]'
chk "R72 on-demand text is printed after the total" '[[ "${full#*TOTAL (}" == *folder-index-canary* && "${full%%TOTAL (*}" != *folder-index-canary* ]]'
chk "R72 --list prints no file text"    '! grep -q folder-index-canary'
chk "R72 rejects an unknown argument"   './show-context.sh --nope 2>/dev/null; [ $? -eq 2 ]'
rm -rf "$h"
exit $rc
