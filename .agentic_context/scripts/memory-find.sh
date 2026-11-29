#!/usr/bin/env bash
# summary: Searches MEMORY findings (or KNOWLEDGE docs with --knowledge) by keyword, ranked: index lines and bodies together, docs with every keyword first, then partial matches; skips [ARCHIVE] slugs unless --all; corrects a one-character typo when a keyword matches nothing (R51); run before investigating a symptom.
# version: 3.3.3
# Usage: memory-find.sh [--all|--knowledge|--strict] <keyword> [keyword…]   (case-insensitive, max 15 hits)
#   Ranked (R42, default): a doc matches when its index line and body together hold the keywords. Score per doc:
#   +100 all keywords in the index line, +60 all in the body, +10 / +5 per keyword in line / body, plus each
#   matched keyword's rarity (rare words decide between docs that share common ones). Docs missing a keyword
#   come after every full match, marked [partial: -word]. Duplicate paths collapse to one line. Ties sort by path.
#   --strict    : the pre-2.0 search: every keyword in the index line, bodies only when no index line matches
#   --all       : also search slugs whose MEMORY/SLUGS.tsv description starts with [ARCHIVE]
#   --knowledge : search KNOWLEDGE docs instead (KNOWLEDGE/INDEX.full.md, which carries their keywords; R35)
#   --semantic  : also ask scripts/semantic.sh (local embeddings, R62) and merge both rankings by reciprocal rank
#                 fusion; docs found only that way are tagged [semantic]. Without the model it says so and goes on.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TREE=MEMORY
ALL=0
STRICT=0
SEMANTIC=0
# Flags in any order and any number (--knowledge --all was read as a search for "--all").
while [ $# -gt 0 ]; do
  case "$1" in --all) ALL=1; shift ;; --strict) STRICT=1; shift ;; --knowledge) TREE=KNOWLEDGE; ALL=1; shift ;; --semantic) SEMANTIC=1; shift ;; --) shift; break ;; *) break ;; esac
done
# An empty or blank keyword matched every line (R50): drop it; nothing left is a usage error.
kws=(); for a in "$@"; do [ -n "${a//[[:space:]]/}" ] && kws+=("$a"); done; set -- "${kws[@]+"${kws[@]}"}"
FULL="$ROOT/$TREE/INDEX.full.md"
[ $# -ge 1 ] || { echo "usage: memory-find.sh [--all|--knowledge|--strict|--semantic] <keyword> [keyword…]" >&2; exit 2; }
QUERY="$*"   # the words as typed: the embedding gets these, not the typo-corrected ones
[ -f "$FULL" ] || { echo "missing $FULL — run scripts/rebuild-index.sh" >&2; exit 2; }
MAX=15

# Typos (R51): a keyword of 4+ characters found nowhere (index or bodies) is replaced by the most common word of
# the index that is one edit away (a wrong, missing or extra character, or two swapped), and the swap is printed.
fix_typo () { # $1 keyword -> prints the correction, or nothing
  awk -v k="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" '
    function d1(a, b,   la, lb, i, j) {   # 1 when a and b are exactly one edit apart
      la = length(a); lb = length(b)
      if (la == lb) { for (i = 1; i <= la && substr(a, i, 1) == substr(b, i, 1); i++);
        if (substr(a, i + 1) == substr(b, i + 1)) return 1
        return (substr(a, i, 1) == substr(b, i + 1, 1) && substr(a, i + 1, 1) == substr(b, i, 1) && substr(a, i + 2) == substr(b, i + 2)) }
      if (la - lb == 1) { t = a; a = b; b = t; la = lb; lb = la + 1 } else if (lb - la != 1) return 0
      for (i = 1; i <= la && substr(a, i, 1) == substr(b, i, 1); i++);
      return substr(a, i) == substr(b, i + 1) }
    /^- `/ { l = tolower($0); sub(/ \(~[0-9.k]+ tok\)$/, "", l)
             while (match(l, /[a-z0-9][a-z0-9_.-]*[a-z0-9]/)) { w = substr(l, RSTART, RLENGTH); n[w]++; l = substr(l, RSTART + RLENGTH) } }
    END { for (w in n) if (length(w) >= 3 && d1(k, w) && (n[w] > bn || (n[w] == bn && w < best))) { best = w; bn = n[w] }
          if (best != "") print best }' "$FULL"
}
fixed=(); notes=""
for kw in "$@"; do
  if [ "${#kw}" -ge 4 ] && ! grep -qiF -- "$kw" "$FULL" && ! grep -rqiF --include='*.md' -- "$kw" "$ROOT/$TREE" 2>/dev/null; then
    c=$(fix_typo "$kw"); [ -n "$c" ] && { notes+="(no match for \"$kw\"; searched \"$c\" instead)"$'\n'; kw=$c; }
  fi
  fixed+=("$kw")
done
set -- "${fixed[@]}"
[ -z "$notes" ] || printf '%s' "$notes"
# Usage log (R14): one line per search so unused/never-matching queries show up in usage-report.sh.
LOG="${AGENTIC_USAGE_LOG:-$(ul=agentic-context-usage.log; for f in "$HOME/logs/$ul" "$HOME/.$ul"; do [ -f "$f" ] && { echo "$f"; exit; }; done; [ -d "$HOME/logs" ] && echo "$HOME/logs/$ul" || echo "$HOME/.$ul")}"
HITS=0; MODE=none
# Tabs and line breaks in a query would split its log row into bogus columns and rows.
log_use () { local q; q=$(printf '%s' "$*" | tr '\t\r\n' '   '); mkdir -p "$(dirname "$LOG")" && printf '%s\t%s\t%s\t%s\n' "$(date +%F\ %T)" "$q" "$HITS" "$MODE" >> "$LOG" || true; }

# Archive slugs (R27): bulk history that would crowd the 15-hit cap. One regex of their path prefixes.
# Each slug is escaped: a slug with a regex character ("c++", "a(b)", "node.js") broke or widened the match.
ARCH=$(awk -F'\t' '$2 ~ /^\[ARCHIVE\]/{e = $1; gsub(/[][\\.^$*+?(){}|]/, "\\\\&", e); printf "%s%s", s, e; s="|"}' "$ROOT/MEMORY/SLUGS.tsv" 2>/dev/null || true)
is_arch='^$'                                   # matches nothing useful when there are no archive slugs
[ -n "$ARCH" ] && is_arch="^- \`(${ARCH})/"

archive_note () { [ "${hidden:-0}" -gt 0 ] && echo "(+${hidden} in archive slugs — add --all to include them)"; return 0; }

if [ "$STRICT" -eq 0 ]; then
  # Ranked search (R42). One grep -rliF per keyword gives the body sets (and each word's document frequency);
  # one awk pass joins them with the index lines. Paths are TREE-relative throughout.
  cd "$ROOT"
  bodies=""; i=0   # awk prefixes the keyword number: BSD sed has no \t in a replacement
  for kw in "$@"; do
    i=$((i+1))
    w=(); [ "${#kw}" -le 3 ] && w=(-w)   # R50: "pi" must not match api, pipeline, pick
    bodies+=$(grep -rliF ${w[@]+"${w[@]}"} --include='*.md' -- "$kw" "$TREE" 2>/dev/null | grep -v "^$TREE/[^/]*\$" | awk -v i="$i" -v t="$TREE/" 'index($0, t) == 1 { print i "\t" substr($0, length(t) + 1) }' || true)$'\n'
  done
  # Keywords go through ENVIRON: awk -v turns a backslash in a query (C:\new) into an escape (R50).
  ranked=$(printf '%s' "$bodies" | MF_ARCH="$ARCH" MF_KWS="$(printf '%s\037' "$@")" awk -v nk="$#" -v all="$ALL" -v full="$FULL" '
    function has(s, k,   i, b, a) {          # substring, or a whole word for keywords of 3 characters or fewer
      if (length(k) > 3) return index(s, k) > 0
      while ((i = index(s, k)) > 0) {
        b = (i == 1) ? "" : substr(s, i - 1, 1); a = substr(s, i + length(k), 1)
        if (b !~ /[a-z0-9_]/ && a !~ /[a-z0-9_]/) return 1
        s = substr(s, i + 1) }
      return 0 }
    BEGIN { arch = ENVIRON["MF_ARCH"]; FS = "\t"; split(ENVIRON["MF_KWS"], kw, "\037")
            for (j = 1; j <= nk; j++) lk[j] = tolower(kw[j])
            while ((getline l < full) > 0) if (l ~ /^- `/) {
              p = substr(l, 4); p = substr(p, 1, index(p, "`") - 1)
              if (!(p in line)) { line[p] = l; ndocs++ } } }
    NF == 2 && $2 != "" { inb[$1, $2] = 1; df[$1]++; cand[$2] = 1 }
    END {
      if (ndocs == 0) ndocs = 1
      # The " (~N tok)" cost suffix is not content: "tok" matched every line (R50).
      for (p in line) { ll = tolower(line[p]); sub(/ \(~[0-9.k]+ tok\)$/, "", ll)
        for (j = 1; j <= nk; j++) if (has(ll, lk[j])) { inl[j, p] = 1; cand[p] = 1; if (!((j, p) in inb)) df[j]++ } }
      for (p in cand) {
        if (!(p in line)) continue                      # a body hit with no index line is not a finding (INDEX, README)
        nl = nb = na = 0; sc = 0; miss = ""
        for (j = 1; j <= nk; j++) {
          a = (j, p) in inl; b = (j, p) in inb; nl += a; nb += b
          if (a || b) { na++; d = df[j] ? df[j] : 1; sc += int(10 * log(ndocs / d) + 0.5) } else miss = miss " -" kw[j]
        }
        # Partial only from 3 keywords up and missing one: with two, one stray word would list every doc holding the other.
        if (na < nk && (nk < 3 || na < nk - 1)) continue
        if (!all && arch != "" && p ~ ("^(" arch ")/")) { if (na == nk) hid++; continue }
        sc += 10 * nl + 5 * nb + (nl == nk ? 100 : 0) + (nb == nk ? 60 : 0) + (na == nk ? 1000 : 0)
        if (index(line[p], "` — [STALE")) sc -= 500   # R50: a superseded finding ranks under the live ones it led to
        tag = (na < nk) ? "[partial:" miss "] " : ((nl < nk) ? "[body] " : "")
        printf "%d\t%s\t%s\t%s\n", sc, p, tag, line[p]
      }
      printf "#hidden\t%d\n", hid
    }' | LC_ALL=C sort -t$'\t' -k1,1nr -k2,2)
  hidden=$(printf '%s\n' "$ranked" | awk -F'\t' '$1=="#hidden"{print $2}'); hidden=${hidden:-0}
  ranked=$(printf '%s\n' "$ranked" | grep -v '^#hidden' || true)
  if [ "$SEMANTIC" -eq 1 ]; then
    sf=(); [ "$TREE" = KNOWLEDGE ] && sf+=(--knowledge); [ "$ALL" -eq 1 ] && sf+=(--all)
    if sem=$("$ROOT/scripts/semantic.sh" "${sf[@]+"${sf[@]}"}" --top 30 -- "$QUERY"); then
      # RRF (k = 60): each list adds 1/(60 + rank), so neither list's own score scale matters. Docs holding every
      # keyword keep the keyword order on top, and the semantic list counts half: with equal weight it took
      # recall@1 on the keyword query kinds from 100% to 67% (eval, 2026-11-28); this way they stay as they were.
      ranked=$({ [ -z "$ranked" ] || printf '%s\n' "$ranked" | sed 's/^/K\t/'; [ -z "$sem" ] || printf '%s\n' "$sem" | sed 's/^/S\t/'; } \
        | awk -F'\t' -v full="$FULL" -v w="${AGENTIC_SEMANTIC_WEIGHT:-0.5}" '
          BEGIN { while ((getline l < full) > 0) if (l ~ /^- `/) { p = substr(l, 4); p = substr(p, 1, index(p, "`") - 1); if (!(p in L)) L[p] = l } }
          $1 == "K" { k++; r[$3] += 1 / (60 + k); tag[$3] = $4; line[$3] = $5; kw[$3] = 1; if ($2 >= 1000) T[$3] = 1e8 - k; next }
          $1 == "S" && ($3 in L) { s++; r[$3] += w / (60 + s); if (!($3 in kw)) { tag[$3] = "[semantic] "; line[$3] = L[$3] } }
          END { for (p in r) printf "%d\t%s\t%s\t%s\n", ((p in T) ? 1e9 + T[p] : int(1e7 * r[p])), p, tag[p], line[p] }' | LC_ALL=C sort -t$'\t' -k1,1nr -k2,2)
    else echo "(semantic search unavailable; keyword results only)"; fi
  fi
  if [ -z "$ranked" ]; then
    log_use "$@"; [ "$TREE" = MEMORY ] && echo "no findings match: $*" || echo "no KNOWLEDGE docs match: $*"; archive_note; exit 0
  fi
  total=$(printf '%s\n' "$ranked" | wc -l | tr -d ' ')
  top=${ranked%%$'\n'*}; top_tag=$(printf '%s' "$top" | cut -f3)   # head -n 1 SIGPIPEd printf: pipefail + set -e exited silently
  HITS=$total; MODE=index; case "$top_tag" in "") ;; "[semantic] ") MODE=semantic ;; *) MODE=body ;; esac; log_use "$@"
  # Trim each hit to path + first 220 chars of summary + token cost, so a search stays cheap. The tag goes
  # after the dash so callers that read the path between backticks keep working.
  printf '%s\n' "$ranked" | LC_ALL=C awk -F'\t' -v max="$MAX" 'NR > max { next } {
    l = $4; tok = ""; if (match(l, / \(~[0-9.k]+ tok\)/)) tok = substr(l, RSTART, RLENGTH)
    if ($3 != "") sub(/` — /, "` — " $3, l)
    out = substr(l, 1, 260 + length($3))
    # awk cuts bytes: drop a split UTF-8 tail, or the line is invalid text (sed then misreads it)
    if (length(l) > 260 + length($3)) { sub(/[\200-\377]+$/, "", out); out = out "…" tok }; print out }'
  [ "$total" -le "$MAX" ] || echo "(+$((total-MAX)) more — add keywords to narrow)"
  if [ "$MODE" = body ]; then
    echo "(top hit is not an index-line match. If it is the right doc, add this as line 3, under its summary:)"
    echo "> keywords: $(printf '%s, ' "$@" | sed 's/, $//')"
  fi
  archive_note
  exit 0
fi

all_hits=$(grep '^- `' "$FULL" || true)        # an empty MEMORY has no finding lines
for kw in "$@"; do all_hits=$(printf '%s\n' "$all_hits" | grep -iF -- "$kw" || true); done
if [ "$ALL" -eq 1 ]; then out=$all_hits; hidden=0
else
  out=$(printf '%s\n' "$all_hits" | grep -Ev -- "$is_arch" || true)
  # With no archive slugs is_arch is '^$', which counted the one empty line of no hits as "+1 in archive slugs".
  hidden=0; [ -n "$ARCH" ] && [ -n "$all_hits" ] && hidden=$(printf '%s\n' "$all_hits" | grep -Ec -- "$is_arch" || true)
fi

if [ -n "$out" ]; then
  total=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
  HITS=$total; MODE=index; log_use "$@"
  # Trim each hit to path + first 220 chars of summary + token cost, so a search stays cheap.
  # awk stops printing at MAX but reads on: head exiting early sent SIGPIPE, which pipefail turned into an exit
  # before the "(+N more)" line.
  printf '%s\n' "$out" | LC_ALL=C awk -v max="$MAX" 'NR > max { next } {
    tok=""; if (match($0, / \(~[0-9.k]+ tok\)/)) tok=substr($0, RSTART, RLENGTH)
    line=substr($0, 1, 260); if (length($0) > 260) { sub(/[\200-\377]+$/, "", line); line=line "…" tok }; print line }'
  [ "$total" -le "$MAX" ] || echo "(+$((total-MAX)) more — add keywords to narrow)"
  archive_note
  exit 0
fi

# Body fallback (R26): a finding whose summary uses other words is otherwise invisible.
cd "$ROOT"
files=$(grep -rliF --include='*.md' -- "$1" "$TREE" 2>/dev/null | grep -v "^$TREE/[^/]*\$" || true)
shift_kw=("${@:2}")
for kw in "${shift_kw[@]+"${shift_kw[@]}"}"; do
  next=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    grep -qiF -- "$kw" "$f" && next+="$f"$'\n'
  done <<<"$files"
  files=$next
done
files=$(printf '%s\n' "$files" | sed '/^$/d' | LC_ALL=C sort)
if [ "$ALL" -eq 0 ] && [ -n "$ARCH" ]; then
  bhidden=$(printf '%s\n' "$files" | grep -Ec "^MEMORY/(${ARCH})/" || true)
  files=$(printf '%s\n' "$files" | grep -Ev "^MEMORY/(${ARCH})/" || true)
  [ "$bhidden" -gt "$hidden" ] && hidden=$bhidden   # the index hits are (nearly always) the same files
fi
if [ -z "$files" ]; then
  log_use "$@"; [ "$TREE" = MEMORY ] && echo "no findings match: $*" || echo "no KNOWLEDGE docs match: $*"; archive_note; exit 0
fi
total=$(printf '%s\n' "$files" | wc -l | tr -d ' ')
HITS=$total; MODE=body; log_use "$@"
echo "(no index line matches; found in the body. If a hit is the right doc, add this as line 3, under its summary:)"
echo "> keywords: $(printf '%s, ' "$@" | sed 's/, $//')"
printf '%s\n' "$files" | awk -v max="$MAX" 'NR <= max' | while IFS= read -r f; do
  sum=$(grep -m1 '^> summary:' "$f" | sed 's/^> summary: //' || true)
  printf -- '- `%s` — [body] %s\n' "${f#"$TREE"/}" "$(printf '%s' "$sum" | cut -c1-200)"
done
[ "$total" -le "$MAX" ] || echo "(+$((total-MAX)) more — add keywords to narrow)"
archive_note
