#!/usr/bin/env bash
# summary: Measures memory-find.sh retrieval quality on a frozen query set (eval/memory-queries.tsv): recall@1, recall@5, MRR, zero-result rate and latency per query kind; run before and after changing search.
# version: 3.8.0
# Usage: evaluate-memory.sh [--finder <path to a memory-find.sh>] [--misses] [--semantic|--no-semantic] [--bm25]
#   --no-semantic : score the keyword search only (R75: the default search also asks semantic search where installed)
#   --bm25     : pass --bm25 to the finder (R74)
#   --semantic : pass --semantic to the finder (R62: keyword + embedding search merged)
#   --finder : score another copy of the finder (e.g. the old one from git show) against the same set
#   --misses : also list the queries whose expected doc is not in the top 5
# Searches go to a throwaway usage log, so evaluation never shows up in usage-report.sh or stats.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FINDER="$ROOT/scripts/memory-find.sh"; MISSES=0; FFLAGS=()
while [ $# -gt 0 ]; do
  case "$1" in --finder) FINDER=$2; shift 2 ;; --misses) MISSES=1; shift ;; --semantic) FFLAGS+=(--semantic); shift ;; --bm25) FFLAGS+=(--bm25); shift ;; --no-semantic) FFLAGS+=(--no-semantic); shift ;; *) echo "usage: evaluate-memory.sh [--finder <path>] [--misses] [--semantic|--no-semantic] [--bm25]" >&2; exit 2 ;; esac
done
SET="$ROOT/eval/memory-queries.tsv"
[ -f "$SET" ] || { printf '%s\n' "no query set at $SET" "write one line per search whose right answer you know: <kind><TAB><keywords><TAB><MEMORY-relative path>" "(kind is a free label to group results; lines starting with # are skipped)" >&2; exit 2; }
export AGENTIC_USAGE_LOG=/dev/null
# Milliseconds: bash 5 has EPOCHREALTIME; macOS bash 3.2 and BSD date (no %N) fall back to perl.
now_ms () { if [ -n "${EPOCHREALTIME:-}" ]; then local t=${EPOCHREALTIME/[.,]/}; echo $((t / 1000)); else perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000'; fi; }
rows=""
while IFS=$'\t' read -r kind query expected; do
  case "$kind" in ''|'#'*) continue ;; esac
  # shellcheck disable=SC2086  # the query is a list of keywords on purpose
  t0=$(now_ms)
  rc=0; out=$(bash "$FINDER" "${FFLAGS[@]+"${FFLAGS[@]}"}" $query 2>/dev/null) || rc=$?
  # R76: a refused option or a broken finder must not read as "found nothing" on every query.
  [ "$rc" -eq 0 ] || { echo "evaluate-memory.sh: the finder failed (exit $rc) with: ${FFLAGS[*]-} $query" >&2; exit 2; }
  t1=$(now_ms)
  # Rank = position of the expected path among the result lines (each "- `path` — …").
  rank=$(printf '%s\n' "$out" | sed -n 's/^- `\([^`]*\)`.*/\1/p' | awk -v e="$expected" '$0==e{print NR; f=1; exit} END{if(!f) print 0}')
  n=$(printf '%s\n' "$out" | grep -c '^- `' || true)
  rows+="$kind"$'\t'"$rank"$'\t'"$n"$'\t'"$((t1 - t0))"$'\t'"$query"$'\t'"$expected"$'\n'
done < "$SET"
printf '%s' "$rows" | awk -F'\t' -v misses="$MISSES" '
  function line(k) { printf "%-14s %4d %8.0f%% %8.0f%% %7.2f %8.0f%% %7.0f\n", k, q[k], 100*r1[k]/q[k], 100*r5[k]/q[k], rr[k]/q[k], 100*z[k]/q[k], ms[k]/q[k] }
  { for (i = 0; i < 2; i++) { k = i ? "ALL" : $1; q[k]++; if ($2 == 1) r1[k]++; if ($2 >= 1 && $2 <= 5) r5[k]++; if ($2 >= 1) rr[k] += 1/$2; if ($3 == 0) z[k]++; ms[k] += $4 }
    if (misses && !($2 >= 1 && $2 <= 5)) miss = miss sprintf("  miss (rank %s, %s results): %s  ->  %s\n", $2, $3, $5, $6) }
  END { printf "%-14s %4s %9s %9s %7s %9s %7s\n", "kind", "n", "recall@1", "recall@5", "MRR", "zero-res", "ms"
        n = split("summary2 summary+body body2 common+rare stray-word common2 paraphrase", ks, " "); for (i = 1; i <= n; i++) if (q[ks[i]]) line(ks[i]); line("ALL"); printf "%s", miss }'
