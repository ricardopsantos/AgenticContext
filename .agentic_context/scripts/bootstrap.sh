#!/usr/bin/env bash
# summary: One-call session bootstrap: pulls the repo, rebuilds and validates the indexes, lists the files to read and open handoffs, then prints the stats (rebuild and validate reused when nothing changed today, R52); run once at session start.
# version: 3.3.2
# Usage: bootstrap.sh [--no-pull] [--rebuild]
# Pull safety (R36): pulls only when the context is its own repo (the folder is
# the repo root) or when a .sync-repo file at the context root opts in. A
# context inside an app repo would otherwise pull the whole app at session start.
# Replaces four separate tool rounds (pull, rebuild, validate, stats). Output is
# kept short on purpose: validate prints only its findings, and the files to
# load are listed (read them in one parallel batch), never dumped here.
set -uo pipefail
# R58/R59: stats.sh reports how long this session start took. EPOCHREALTIME is bash 5+; macOS /bin/bash is 3.2,
# where the bare expansion killed the script under set -u. Fall back to perl (always on macOS), else no timing.
now_us () { if [ -n "${EPOCHREALTIME:-}" ]; then echo "${EPOCHREALTIME/[.,]/}"; else perl -MTime::HiRes=time -e 'printf "%d\n", time * 1e6' 2>/dev/null; fi; }
AC_T0=$(now_us)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
rc=0

echo "== SYNC =="
if [ "${1:-}" = "--no-pull" ] || [ "${2:-}" = "--no-pull" ]; then
  echo "skipped (--no-pull)"
elif ! top=$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null) || ! git -C "$top" remote | grep -q .; then
  echo "skipped (not a git clone with a remote)"
elif [ "$top" != "$(pwd -P)" ] && [ ! -e "$ROOT/.sync-repo" ]; then   # pwd -P: git reports the physical path, so a symlinked ROOT must compare physically
  echo "skipped (context is inside $top, not its own repo; create .sync-repo here to pull that repo at bootstrap)"
else
  # --autostash: the derived indexes are usually dirty from the last rebuild.
  if out=$(git -C "$top" pull --rebase --autostash 2>&1); then
    printf '%s\n' "$out" | tail -n 2
  else
    printf '%s\n' "$out" | tail -n 15
    echo "PULL FAILED. Conflict only on INDEX*.md / .summary-hashes: run scripts/rebuild-index.sh, git add those paths, git rebase --continue. Anything else: stop and surface it."
    rc=1
  fi
fi

echo; echo "== INDEXES =="
# R52: rebuild + validate cost ~1.3 s on 750 docs and give the same answer when nothing changed. A stamp outside
# the repo (one per context root) records the last clean run: same day, same VERSION, and no file under the
# context newer than the stamp (a new, edited, pulled or deleted file all touch a file or folder) reuse its output.
# --rebuild forces the full run.
sdir="${XDG_CACHE_HOME:-$HOME/.cache}/agentic-context"; skey=$(printf '%s' "$ROOT" | cksum | cut -d' ' -f1)
find "$sdir" -maxdepth 1 -type f -mtime +60 -delete 2>/dev/null   # R68: files of roots gone (tests, old copies) age out
stamp="$sdir/$skey.stamp"; sout="$sdir/$skey.validate"; today="$(date +%F) $(cat VERSION 2>/dev/null)"
fresh=0
if [ "${1:-}" != "--rebuild" ] && [ "${2:-}" != "--rebuild" ] && [ -f "$stamp" ] && [ -f "$sout" ] \
   && [ "$(cat "$stamp")" = "$today" ] \
   && ! [ ../MAIN_PROMPT.md -nt "$stamp" ] \
   && [ -z "$(find . \( -name .git -prune \) -o -newer "$stamp" -print 2>/dev/null | head -n 1)" ]; then
  fresh=1
fi
if [ "$fresh" -eq 1 ]; then
  echo "unchanged since the last bootstrap today: indexes and checks reused (--rebuild to force)"
  cat "$sout"
else
  if rb=$(./scripts/rebuild-index.sh 2>&1); then
    printf '%s\n' "$rb" | grep -v '^wrote ' || true
    echo "rebuilt"
  else
    printf '%s\n' "$rb"; echo "REBUILD FAILED"; rc=1
  fi
  # Findings (indented lines) and the verdict only; the "•" section titles are noise when all is well.
  v=$(./scripts/validate.sh 2>&1); vrc=$?
  vout=$(printf '%s\n' "$v" | grep -v '^• ' || true)
  printf '%s\n' "$vout"
  [ "$vrc" -eq 0 ] || rc=1
  # Stamp only a clean run, written last so every file the run wrote is older than it.
  if [ "$rc" -eq 0 ] && mkdir -p "$sdir" 2>/dev/null; then
    printf '%s\n' "$vout" > "$sout" && printf '%s\n' "$today" > "$stamp"
  else rm -f "$stamp" 2>/dev/null; fi
fi

echo; echo "== READ NEXT (one parallel batch) =="
# POLICIES/*.md: the rules (R34), read in byte order of their names (R45): the same on every machine, whatever its
# locale, so a user picks the order with prefixes (10_x.md, 90_y.md). The subshell keeps LC_ALL=C to the glob.
policies=$(LC_ALL=C; export LC_ALL; for f in POLICIES/*.md; do [ -f "$f" ] && echo "$f"; done; true)
[ -z "$policies" ] || printf '%s\n' "$policies" | while IFS= read -r f; do echo "$ROOT/$f"; done
for f in KNOWLEDGE/SKILL.md KNOWLEDGE/INDEX.md MEMORY/SKILL.md MEMORY/INDEX.md SKILLS/SKILL.md SKILLS/INDEX.md; do
  [ -f "$f" ] && echo "$ROOT/$f"
done
grep -F '` — [CORE]' KNOWLEDGE/INDEX.md 2>/dev/null |   # R60: the tag starts the summary; a mention elsewhere is not one
  sed -n 's/^- `\([^`]*\)`.*/\1/p' | while IFS= read -r f; do echo "$ROOT/KNOWLEDGE/$f  [CORE]"; done

# Open handoffs: unfinished work a previous session wrote down before going cold.
if [ -d MEMORY/handoff ]; then
  open=$(grep -L '^> summary: \[STALE' MEMORY/handoff/*.md 2>/dev/null || true)
  if [ -n "$open" ]; then
    echo; echo "== OPEN HANDOFFS (tell the user; read one only if they resume it) =="
    printf '%s\n' "$open" | while IFS= read -r f; do
      printf '%s — %s\n' "$f" "$(grep -m1 '^> summary:' "$f" | sed 's/^> summary: //' | cut -c1-200)"
    done
  fi
fi

echo; echo "== STATS (paste everything below verbatim to the user) =="
# validate.sh already counted the unconfirmed summaries (R53); stats.sh would hash every doc again.
# R57: count from this run's output; the saved one is only current on the fast path (a failed run saves none).
t1=$(now_us); [ -n "$AC_T0" ] && [ -n "$t1" ] && export AC_BOOT_MS=$(( (t1 - AC_T0) / 1000 ))
AC_BOOT_MODE=$([ "$fresh" -eq 1 ] && echo fast || echo full) AC_UNCONFIRMED=$(printf '%s\n' "${vout-$(cat "$sout" 2>/dev/null)}" | grep -c '^  UNCONFIRMED summary' || true) ./scripts/stats.sh
exit $rc
