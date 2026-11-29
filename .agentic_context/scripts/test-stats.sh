#!/usr/bin/env bash
# summary: Checks stats.sh requirements R11-R13 against the live context root; run by hand after editing stats.sh.
# version: 3.3.2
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
exit $rc
