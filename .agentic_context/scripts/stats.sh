#!/usr/bin/env bash
# summary: Read-only stats: size, count and token cost of KNOWLEDGE, MEMORY and SKILLS; search hit rates; MEMORY health and what waits on review; the bootstrap load against its budget; run at session start.
# version: 3.3.3
# Size/count stats for KNOWLEDGE, MEMORY, SKILLS: folder counts, file counts,
# average/biggest/smallest folder and file. Read-only, modifies nothing.
set -uo pipefail
cd "$(dirname "$0")/.."

# R53: tok and human are shell arithmetic: they ran once per number, one awk process each (~1.5 ms a call).
tok () { # $1 = bytes -> estimated tokens (÷ 4), as 13.2k; printf %.1f rounds exactly as the awk version did
  local t=$(( $1 / 4 ))
  if [ "$t" -ge 1000 ]; then LC_ALL=C printf '%.1fk' "$((t / 1000)).$(printf '%03d' $((t % 1000)))"; else printf '%d' "$t"; fi
}

human () { # $1 = bytes -> human readable, one decimal; the value is kept to 6 decimals, then printf %.1f
  local b=$1 i=0 u=(B KB MB GB) d=1
  while [ "$b" -ge $(( d * 1024 )) ] && [ "$i" -lt 3 ]; do d=$((d * 1024)); i=$((i + 1)); done
  local m=$(( b * 1000000 / d ))
  LC_ALL=C printf '%.1f%s' "$((m / 1000000)).$(printf '%06d' $((m % 1000000)))" "${u[$i]}"
}

# One "bytes path" row per file, from a single wc (R31: no process per file). wc's "N total" rows
# are dropped by requiring a "/", which every real path has.
sizes_of () { tr '\n' '\0' | xargs -0 wc -c 2>/dev/null | sed -n 's|^ *\([0-9][0-9]*\) \(.*/.*\)$|\1 \2|p'; }

# Biggest and smallest row of "value label" rows, and the line that prints them.
extremes () { # $1 = rows, $2 = "folder"/"file"
  local big small
  local sorted; sorted=$(printf '%s\n' "$1" | sort -n)   # one sort for both ends
  small=${sorted%%$'\n'*}; big=${sorted##*$'\n'}
  printf '  %-17s%s  (%s)\n' "biggest $2:" "$(human "${big%% *}")" "${big#* }" "smallest $2:" "$(human "${small%% *}")" "${small#* }"
}

section () {
  local root="$1" folders nfolders files nfiles sizes all fsizes total
  [ -d "$root" ] || return
  echo "== $root =="
  # topic folders = depth-1 subdirs. -L: SKILLS categories may be symlinks into a shared skills repo.
  folders=$(find -L "$root" -mindepth 1 -maxdepth 1 -type d)
  nfolders=$(printf '%s\n' "$folders" | grep -c . || true)
  # docs = *.md files minus the INDEX/SKILL.md housekeeping; under SKILLS the docs are the SKILL.md files.
  if [ "$root" = SKILLS ]; then
    files=$(find -L "$root" -mindepth 3 -type f -name 'SKILL.md')
  else
    files=$(find "$root" -mindepth 2 -type f -name '*.md' ! -name 'INDEX.md' ! -name 'INDEX.full.md')   # R60: as rebuild-index.sh
  fi
  nfiles=$(printf '%s\n' "$files" | grep -c . || true)
  sizes=""; [ "$nfiles" -gt 0 ] && sizes=$(printf '%s\n' "$files" | sizes_of)
  total=$(printf '%s\n' "$sizes" | awk '{s+=$1} END{print s+0}')
  # Tokens (R41): what loading every doc here would cost (bytes ÷ 4, as rebuild-index.sh); the folders are
  # searched or opened one doc at a time, so this is the cost avoided, not a cost paid.
  echo "  folders: $nfolders   files: $nfiles   docs: $(human "$total"), ~$(tok "$total") tokens if all were loaded"

  if [ "$nfolders" -gt 0 ]; then
    # Folder size = real bytes of every file in it (R41). du counted 4 KB disk blocks, so sizes did not add up
    # with the file sizes and an almost empty folder showed 4.0KB.
    all=$(find -L "$root" -mindepth 2 -type f | sizes_of)
    fsizes=$(printf '%s\n%s\n' "$folders" "$all" | awk -v r="$root/" '
      index($0, r) == 1 && !/ / { f[$0] = 0; next }
      { p = $0; sub(/^[0-9]+ /, "", p); sub("^" r, "", p); sub(/\/.*/, "", p); k = r p; if (k in f) f[k] += $1 }
      END { for (k in f) print f[k], k }')
    echo "  avg folder size: $(human "$(printf '%s\n' "$fsizes" | awk '{s+=$1; n++} END{print n ? int(s/n) : 0}')")"
    extremes "$fsizes" folder
  fi
  if [ "$nfiles" -gt 0 ]; then
    echo "  avg file size:   $(human "$((total / nfiles))")"
    extremes "$sizes" file
  fi
  echo
}

# System version first: every session's pasted stats say which version produced them (R23).
echo "== SYSTEM =="
echo "  version: $(head -n1 VERSION 2>/dev/null | tr -d '[:space:]' | grep . || echo 'none (no VERSION file)')   system files: $( (wc -l < scripts/.system-manifest) 2>/dev/null | tr -d ' ' | grep . || echo 0)"
echo

section KNOWLEDGE
section MEMORY
section SKILLS

# Bootstrap cost: est. tokens = bytes ÷ 4 (same rule as rebuild-index.sh), not an exact tokenizer count.
bootstrap_cost () {
  local total=0 n=0
  row () { # $1 = label, $2 = file
    [ -f "$2" ] || { printf '%7s  %s  (MISSING)\n' "-" "$1"; return; }
    n=$((n + 1))
    local t=$(( $(wc -c < "$2") / 4 ))
    total=$((total + t))
    printf '%7d  %s\n' "$t" "$1"
  }
  echo "== BOOTSTRAP LOAD: every file read, paths relative to <root> (est. tokens) =="
  # The bootstrap prompt: MAIN_PROMPT.md inside the root (every installer puts it there),
  # else a context.md beside the root (an instance kept as a subfolder of a repo that
  # holds the prompt at its top). Inside first, so an unrelated project file is never picked.
  BOOT=""
  # ../MAIN_PROMPT.md: beside the root, as bump-version.sh and validate.sh accept it (R22).
  for c in MAIN_PROMPT.md ../MAIN_PROMPT.md ../context.md; do [ -f "$c" ] && { BOOT=$c; break; }; done
  [ -n "$BOOT" ] && row "$(basename "$BOOT")" "$BOOT"
  # The rules, in the order bootstrap.sh lists them (R45).
  while IFS= read -r pf; do [ -f "$pf" ] && row "$pf" "$pf"; done < <(LC_ALL=C; export LC_ALL; printf '%s\n' POLICIES/*.md)
  row "KNOWLEDGE/SKILL.md"   "KNOWLEDGE/SKILL.md"
  row "KNOWLEDGE/INDEX.md"   "KNOWLEDGE/INDEX.md"
  row "MEMORY/SKILL.md"      "MEMORY/SKILL.md"
  row "MEMORY/INDEX.md"      "MEMORY/INDEX.md"
  row "SKILLS/SKILL.md"      "SKILLS/SKILL.md"
  row "SKILLS/INDEX.md"      "SKILLS/INDEX.md"
  [ -f "$HOME/FOLDER-INDEX.md" ] && row "~/FOLDER-INDEX.md" "$HOME/FOLDER-INDEX.md"
  # [CORE] KNOWLEDGE docs are loaded at start; names come from the index.
  while read -r f; do row "KNOWLEDGE/$f [CORE]" "KNOWLEDGE/$f"; done < <(
    grep -F '` — [CORE]' KNOWLEDGE/INDEX.md 2>/dev/null | sed -n 's/^- `\([^`]*\)`.*/\1/p')
  # Drift check: root-level .md files that the bootstrap prompt names but the list above doesn't cover.
  # Names may hold digits, dots and hyphens (HANDOFF-2.md): [A-Za-z_] missed those.
  local drift=""   # CHANGELOG.md and REQUIREMENTS.md are exempt: the prompt names them (history, the spec to edit), never loads them
  while read -r m; do
    [ -f "$m" ] || continue
    case " MAIN_PROMPT.md CHANGELOG.md REQUIREMENTS.md " in *" $m "*) continue ;; esac
    drift="$drift $m"
  done < <([ -n "$BOOT" ] && grep -o '`\(<root>/\)\?[A-Za-z0-9_.-]*\.md`' "$BOOT" | tr -d '`' | sed 's|<root>/||' | sort -u)
  echo "-------"
  [ -n "$drift" ] && echo "WARNING: the bootstrap prompt names root files not in this list:$drift"
  printf '%7d  TOTAL (%d files read at bootstrap)\n' "$total" "$n"
  # Budget (R41): POLICIES/CONTEXT_BUDGET.md sets no token number for the load, so this is the default.
  local budget=${AGENTIC_BOOTSTRAP_BUDGET:-15000}
  # R54: the load's trend. One "date tokens" line per day in a history file outside the repo (one per context
  # root, as bootstrap.sh's stamp); compared with the newest entry at least 7 days old.
  local hdir="${XDG_CACHE_HOME:-$HOME/.cache}/agentic-context" hist prev today_d
  hist="$hdir/$(printf '%s' "$(pwd -P)" | cksum | cut -d' ' -f1).load"; today_d=$(date +%F)
  if mkdir -p "$hdir" 2>/dev/null; then
    { [ -f "$hist" ] && awk -v d="$today_d" '$1 != d' "$hist"; echo "$today_d $total"; } | sort | tail -n 400 > "$hist.$$" && mv "$hist.$$" "$hist"   # R59: per-process temp name
    local w; w=$(days_ago 7); w="${w:0:4}-${w:4:2}-${w:6:2}"   # days_ago works on GNU and BSD date
    prev=$(awk -v c="$w" '$1 <= c { l = $0 } END { print l }' "$hist")
  fi
  printf '%7d  BUDGET (%d%% used; AGENTIC_BOOTSTRAP_BUDGET)\n' "$budget" "$(( budget > 0 ? 100 * total / (budget ? budget : 1) : 0 ))"
  # R58: this session start's time (bootstrap.sh passes it) next to the median of the last 10, kept outside the repo.
  if [ -n "${AC_BOOT_MS:-}" ] && mkdir -p "$hdir" 2>/dev/null; then
    local bh="${hist%.load}.boot" med
    local mode=${AC_BOOT_MODE:-full}   # R59: a reused (fast) start and a full rebuild differ ~50x: one median each
    med=$( [ -f "$bh" ] && awk -v m="$mode" '($3 == m || (m == "full" && $3 == "")) {print $2}' "$bh" | tail -n 10 | sort -n | awk '{a[NR]=$1} END {if (NR) print a[int((NR+1)/2)]}')
    { [ -f "$bh" ] && tail -n 199 "$bh"; echo "$(date +%FT%T) $AC_BOOT_MS $mode"; } > "$bh.$$" && mv "$bh.$$" "$bh"
    echo "  session start took ${AC_BOOT_MS} ms before stats, $mode${med:+ (median of the last 10 $mode starts: $med ms)}"
  fi
  if [ -n "${prev:-}" ]; then
    printf '%7d  A WEEK AGO (%s): %+d tokens since\n' "${prev#* }" "${prev%% *}" $(( total - ${prev#* } ))
  else echo "         (load trend: no entry 7+ days old yet; one is kept per day)"; fi
  [ "$total" -le "$budget" ] || echo "OVER BUDGET by $((total - budget)) tokens: trim POLICIES/, demote a [CORE] doc, or shorten index summaries"
  echo "Excludes: tool-call output (pull/validate/stats), system prompt, auto-memory MEMORY.md."
}

days_ago () { date -d "$1 days ago" +%Y%m%d 2>/dev/null || date -v-"$1"d +%Y%m%d; }   # GNU, then BSD/macOS
days_ahead () { date -d "$1 days" +%Y-%m-%d 2>/dev/null || date -v+"$1"d +%Y-%m-%d; }

# Search quality (R41): read from the log memory-find.sh writes (R14). The body-only rate is the measure
# that decides whether search needs more: keywords lines first, full-text search only if misses stay high.
search_stats () {
  local log="${AGENTIC_USAGE_LOG:-$(ul=agentic-context-usage.log; for f in "$HOME/logs/$ul" "$HOME/.$ul"; do [ -f "$f" ] && { echo "$f"; exit; }; done; [ -d "$HOME/logs" ] && echo "$HOME/logs/$ul" || echo "$HOME/.$ul")}" since
  echo "== SEARCH (memory-find.sh; log: ${log/#"$HOME"/\~}) =="
  if [ ! -s "$log" ]; then echo "  no searches logged yet"; echo; return; fi
  since=$(days_ago 30); since="${since:0:4}-${since:4:2}-${since:6:2}"
  awk -F'\t' -v s="$since" '
    function row(l, n, z, b) {
      if (!n) { printf "  %-9s 0 searches\n", l; return }
      printf "  %-9s %4d searches   index hit %3.0f%%   body only %3.0f%%   no hit %3.0f%%\n", l, n, 100*(n-z-b)/n, 100*b/n, 100*z/n }
    NF >= 4 { n++; z += ($3 == 0); b += ($4 == "body")
              if ($1 >= s) { rn++; rz += ($3 == 0); rb += ($4 == "body") } }
    END { row("all:", n, z, b); row("30 days:", rn, rz, rb) }' "$log"
  echo "  (body only: the finding exists but its index line lacks the words; add a '> keywords:' line. scripts/usage-report.sh lists them)"
  echo
}

# Health (R41): what needs a person, and how MEMORY is growing. Read-only, like the rest of this script.
health () {
  local d7 d30 g7 g30 arch live=0 archn=0 stale prom kn km kt mt unconf=0 vexp=0 vsoon=0 soon today
  echo "== HEALTH =="
  d7=$(days_ago 7); d30=$(days_ago 30)
  if [ -d MEMORY ]; then
    arch=$(awk -F'\t' '$2 ~ /^\[ARCHIVE\]/{print $1}' MEMORY/SLUGS.tsv 2>/dev/null)
    read -r live archn < <(find MEMORY -mindepth 2 -type f -name '*.md' ! -name 'INDEX.md' ! -name 'INDEX.full.md' \
      | awk -F/ -v arch="$arch" 'BEGIN { n = split(arch, a, "\n"); for (i = 1; i <= n; i++) A[a[i]] = 1 }
                                { if ($2 in A) x++; else l++ } END { print l+0, x+0 }')
    stale=$(grep -rl --include='*.md' '^> summary: \[STALE' MEMORY 2>/dev/null | wc -l | tr -d ' ')
    prom=$(grep -c '` — \[PROMOTE?' MEMORY/INDEX.full.md 2>/dev/null || true)
    read -r g7 g30 < <(find MEMORY -mindepth 2 -type f -name '[0-9]*.md' | awk -F/ -v a="$d7" -v b="$d30" '
      { d = substr($NF, 1, 8) } d ~ /^[0-9]+$/ && d >= a { x++ } d ~ /^[0-9]+$/ && d >= b { y++ } END { print x+0, y+0 }')
    echo "  MEMORY findings: $live live, $archn in archive slugs   superseded: $stale   promotion candidates: ${prom:-0}"
    echo "  MEMORY growth:   +$g7 findings in 7 days, +$g30 in 30 days"
    # R54: live findings older than 60 days that no task ever used (no "Used in:"): archive candidates, and the
    # complement says how much of MEMORY is reused. STALE and archive-slug findings are left out.
    local d60 unused old60
    d60=$(days_ago 60)
    read -r unused old60 < <(find MEMORY -mindepth 2 -type f -name '[0-9]*.md' 2>/dev/null | tr '\n' '\0' \
      | xargs -0 awk -v cut="$d60" -v arch="$arch" '
          BEGIN { n = split(arch, a, "\n"); for (i = 1; i <= n; i++) A[a[i]] = 1 }
          function done() { if (cur != "" && ok) { o++; if (!used) u++ } }
          FNR == 1 { done(); cur = FILENAME; split(cur, p, "/"); d = substr(p[length(p)], 1, 8)
                     ok = (d ~ /^[0-9]{8}$/ && d < cut && !(p[2] in A)); used = 0 }
          /^> summary: \[STALE/ { ok = 0 }
          /^\*\*Used in:\*\* *[^ ]/ { used = 1 }
          END { done(); print u+0, o+0 }' /dev/null)
    echo "  never used:      $unused of $old60 live findings older than 60 days have no 'Used in:' ($(( old60 ? 100 * unused / (old60 ? old60 : 1) : 0 ))%; archive candidates)"
    # R58: the most used findings: most distinct domains in "Used in:" (opens are not logged; this is what
    # mark-used.sh records). Ties: newest first. Promotion candidates sit at the top of this list.
    local top
    top=$(find MEMORY -mindepth 2 -type f -name '[0-9]*.md' 2>/dev/null | tr '\n' '\0' | xargs -0 awk '
        /^\*\*Used in:\*\* *[^ ]/ && !(FILENAME in seen) { seen[FILENAME] = 1; u = $0; sub(/^\*\*Used in:\*\* */, "", u)
          n = split(tolower(u), p, ","); c = 0; delete d
          for (i = 1; i <= n; i++) { gsub(/^ +| +$/, "", p[i]); if (p[i] != "" && !(p[i] in d)) { d[p[i]] = 1; c++ } }
          f = FILENAME; sub(/^MEMORY\//, "", f); printf "%d\t%s\n", c, f }' /dev/null | LC_ALL=C sort -t"$(printf '\t')" -k1,1nr -k2,2r | head -n 3)
    if [ -n "$top" ]; then echo "  most used:"; printf '%s\n' "$top" | while IFS=$'\t' read -r c f; do printf '    %2d domains  %s\n' "$c" "$f"; done; fi
  fi
  # Keyword coverage (R35): a doc whose summary lacks a search's words is found only through a body search.
  for t in KNOWLEDGE MEMORY; do
    [ -d "$t" ] || continue
    kt=$(find "$t" -mindepth 2 -type f -name '*.md' ! -name 'INDEX.md' ! -name 'INDEX.full.md' | wc -l | tr -d ' ')
    kn=$(grep -rlE --include='*.md' '^(> keywords:|\*\*Keywords:\*\*)' "$t" 2>/dev/null | grep -v "^$t/[^/]*$" | wc -l | tr -d ' ')
    printf '  %-10s keywords lines: %s of %s docs (%s%%)\n' "$t" "$kn" "$kt" "$(( kt ? 100 * kn / (kt ? kt : 1) : 0 ))"
  done
  # Waiting on a person: summaries to re-read (validate.sh's UNCONFIRMED) and Verify-by dates.
  # bootstrap.sh passes validate.sh's count (R53): re-hashing every doc here doubled the work.
  if [ -n "${AC_UNCONFIRMED:-}" ]; then unconf=$AC_UNCONFIRMED
  elif [ -f scripts/.summary-hashes ] && [ -f scripts/lib.sh ]; then
    . scripts/lib.sh
    unconf=$(cut -f3 scripts/.summary-hashes | while IFS= read -r cf; do [ -e "$cf" ] && echo "$cf"; done | hash_table \
      | awk -F'\t' -v c=scripts/.summary-hashes 'BEGIN { while ((getline l < c) > 0) { split(l, a, "\t"); cs[a[3]] = a[1]; cb[a[3]] = a[2] } }
          ($3 in cs) && cs[$3] == $1 && cb[$3] != $2 { n++ } END { print n+0 }')
  fi
  today=$(date +%Y-%m-%d); soon=$(days_ahead 14)
  # R53: [STALE] docs skipped, as validate.sh does (a superseded fact is not re-checked), so the counts agree.
  read -r vexp vsoon < <(grep -rl --include='*.md' '^\*\*Verify-by:\*\*' KNOWLEDGE MEMORY 2>/dev/null | tr '\n' '\0' \
    | xargs -0 awk -v t="$today" -v s="$soon" '
        function count() { if (v ~ /^[0-9][0-9][0-9][0-9]-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$/ && !st) { if (v < t) e++; else if (v <= s) n++ } }
        FNR == 1 { count(); v = ""; st = 0; gotv = 0 }   # malformed dates are validate.sh BAD, not passed
        /^> summary: \[STALE/ { st = 1 }
        !gotv && /^\*\*Verify-by:\*\*/ { v = $0; sub(/^\*\*Verify-by:\*\* */, "", v); sub(/[ \t\r]+$/, "", v); gotv = 1 }
        END { count(); print e+0, n+0 }' /dev/null)
  echo "  waiting on review: $unconf summaries to re-read (validate.sh: UNCONFIRMED)   Verify-by: $vexp passed, $vsoon due within 14 days"
  echo
}

search_stats
health
bootstrap_cost
