#!/usr/bin/env bash
# summary: Prints the full text of every file a session loads at start, in load order, with estimated tokens and a total; then the project pointers and on-demand files, which the total leaves out; run by hand.
# version: 3.8.0
# Usage: show-context.sh [--list]     --list: paths and token counts only
# Read-only: no pull, no rebuild, nothing written. It shows the files as they are on disk now; open
# handoffs, bootstrap.sh's own output and the agent harness's text are not part of it (R72).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
. scripts/lib.sh
list=0
case "$#:${1:-}" in
  0:) ;;
  1:--list) list=1 ;;
  *) echo "usage: show-context.sh [--list]" >&2; exit 2 ;;
esac

total=0 n=0
show () { # $1 = label, $2 = file
  if [ ! -f "$2" ]; then printf '%7s  %s  (MISSING)\n' "-" "$1"; return; fi
  local t=$(( $(wc -c < "$2") / 4 ))
  total=$((total + t)); n=$((n + 1))
  if [ "$list" -eq 1 ]; then printf '%7d  %s\n' "$t" "$1"; return; fi
  printf '\n===== %s (~%d tokens) =====\n' "$1" "$t"
  cat "$2"
  [ -z "$(tail -c 1 "$2")" ] || echo   # a file with no final newline must not swallow the next header
}
section () { total=0; n=0; printf '\n######## %s ########\n' "$1"; }

section "LOADED AT START"
boot=$(ac_boot_prompt)
[ -z "$boot" ] || show "$(basename "$boot")" "$boot"
while IFS= read -r f; do show "$f" "$f"; done < <(ac_policy_files; ac_folder_files)
while IFS= read -r f; do show "$f [CORE]" "$f"; done < <(ac_core_files)
printf '\n%7d  TOTAL (%d files loaded at start, est. tokens = bytes / 4)\n' "$total" "$n"

# The agent tool reads these from the project folder (the one holding the context) before the prompt.
if [ -f ../AGENTS.md ] || [ -f ../CLAUDE.md ]; then
  section "PROJECT POINTERS (read by the agent tool; not in the total)"
  for f in AGENTS.md CLAUDE.md; do [ ! -f "../$f" ] || show "../$f" "../$f"; done
fi
if [ -f "${HOME:-}/FOLDER-INDEX.md" ]; then
  section "ON DEMAND (read only when a task reaches outside the context; not in the total)"
  show "~/FOLDER-INDEX.md" "$HOME/FOLDER-INDEX.md"
fi
exit 0
