#!/usr/bin/env bash
# summary: Marks a doc's summary as still accurate after a body-only edit by updating its hash in .summary-hashes; run by hand after editing.
# version: 3.3.3
# Confirm that a doc's summary still fits its body after a body-only edit.
# Updates that file's entry in scripts/.summary-hashes so validate.sh stops
# flagging it as UNCONFIRMED. Run only AFTER actually re-reading the doc —
# this records a judgment, it doesn't make one.
set -euo pipefail
ORIG_PWD="$PWD"                                      # caller's cwd, before we cd below
cd "$(dirname "$0")/.."
ROOT="$PWD"
PROOT="$(pwd -P)"                                    # the same root without symlinks
CACHE="scripts/.summary-hashes"

[ $# -ge 1 ] || { echo "usage: confirm-summary.sh <file> [<file>...]"; exit 1; }
[ -e "$CACHE" ] || { echo "no cache — run ./scripts/rebuild-index.sh first"; exit 1; }
[ -f scripts/lib.sh ] || { echo "ERROR: scripts/lib.sh is missing: copy the whole scripts/ folder" >&2; exit 2; }
. scripts/lib.sh
ac_lock                                              # R37: rebuild-index.sh rewrites the same cache

fail=0; new=""
for f in "$@"; do
  case "$f" in
    /*) : ;;                                         # already absolute
    *)  f="$ORIG_PWD/$f" ;;                          # relative → resolve against caller's cwd first
  esac
  # Normalised through its folder (pwd -P), so "../", a symlinked root and a physical path all give the one
  # root-relative key the cache uses; a path outside the root never becomes a cache row.
  if [ ! -f "$f" ]; then echo "NOT FOUND (or not a file): $f"; fail=1; continue; fi
  d=$(cd "$(dirname "$f")" && pwd -P) && f="$d/$(basename "$f")"
  case "$f" in
    "$PROOT"/*) f="${f#"$PROOT"/}" ;;
    *) echo "NOT IN THIS CONTEXT ($ROOT): $f"; fail=1; continue ;;
  esac
  case "$f" in KNOWLEDGE/*/*|MEMORY/*/*|SKILLS/*/*/SKILL.md) ;; *) echo "NOT AN INDEXED DOC (KNOWLEDGE/MEMORY doc or SKILL.md): $f"; fail=1; continue ;; esac
  case "$f" in
    SKILLS/*) sl=$(grep -m1 '^description:' "$f" 2>/dev/null || true)
              b=$({ grep -v '^description:' "$f" || true; } | ac_sha256 | cut -d' ' -f1) ;;   # R60: a summary-only file has no body lines
    *)        sl=$(grep -m1 '^> summary:' "$f" 2>/dev/null || true)
              b=$({ grep -v '^> summary:' "$f" || true; } | ac_sha256 | cut -d' ' -f1) ;;   # R60: a summary-only file has no body lines
  esac
  if [ -z "$sl" ]; then echo "NO SUMMARY LINE (nothing to confirm): $f"; fail=1; continue; fi
  s=$(printf '%s' "$sl" | ac_sha256 | cut -d' ' -f1)
  new+="$s"$'\t'"$b"$'\t'"$f"$'\n'
  echo "confirmed: $f"
done
# One cache rewrite for all files (it was one per file: 677 files rewrote the cache 677 times).
if [ -n "$new" ]; then
  tmp="${CACHE}.tmp"
  printf '%s' "$new" | awk -F'\t' 'NR == FNR { p[$3] = 1; next } !($3 in p)' - "$CACHE" > "$tmp"
  # R57: the same path named twice keeps one row (its last), not two.
  printf '%s' "$new" | awk -F'\t' '!($3 in l) { k[++n] = $3 } { l[$3] = $0 } END { for (i = 1; i <= n; i++) print l[k[i]] }' >> "$tmp"
  mv "$tmp" "$CACHE"
fi
exit $fail
