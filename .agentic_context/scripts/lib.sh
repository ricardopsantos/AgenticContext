#!/usr/bin/env bash
# summary: Shared one-pass scanners for rebuild-index.sh and validate.sh (header fields and summary/body hashes for many docs in a few processes); sourced, never run.
# version: 3.8.0
# Why this exists (R31): the scripts used to start ~10 processes per doc. At
# ~700 docs that made rebuild + validate take ~80 s of every session bootstrap.
# Both scanners read file paths on stdin (one per line, relative to the root).

# sha256 of files or stdin, "hash  name" lines: coreutils sha256sum where present (shasum is Perl: ~30 ms a
# start and ~4x slower per byte), shasum on macOS. Same output, so .summary-hashes stays valid across machines.
if command -v sha256sum >/dev/null 2>&1; then AC_SHA256="sha256sum"; else AC_SHA256="shasum -a 256"; fi
ac_sha256 () { $AC_SHA256 "$@"; }   # word-split on purpose: AC_SHA256 is a command plus its flags
# ac_nchar <text>: AC_NC = its length in characters, the same on every machine (R53). ${#s} counts bytes under
# LC_ALL=C and characters under a UTF-8 locale, so "—" was 3 on one machine and 1 on another; dropping UTF-8
# continuation bytes in the C locale counts characters everywhere.
ac_nchar () { local LC_ALL=C; local s=${1//[$'\x80'-$'\xbf']/}; AC_NC=${#s}; }
US=$'\x1f'   # field separator: not whitespace, so `IFS=$US read` keeps empty fields

# scan_docs → one row per non-empty file, fields separated by $US:
#   path, bytes, count of summary lines, summary, line after the first summary,
#   has-Used-in (0/1), Used in, Superseded-by, Keywords, has-Verify-by (0/1), Verify-by
# Each value is the first matching line with its "**Field:** " prefix removed.
scan_docs () {
  tr '\n' '\0' | LC_ALL=C xargs -0 awk -v s="$US" '
    function emit() {
      if (cur == "") return
      gsub(/[ \t\r]+$/, "", ver)
      # R53: also the summary and keyword lengths in characters (UTF-8 continuation bytes dropped, the same on
      # every machine) and the keyword count, so validate.sh needs no per-doc shell work for them.
      sl = sum; gsub(/[\200-\277]/, "", sl); kl = kw; gsub(/[\200-\277]/, "", kl)
      nt = (kw == "") ? 0 : split(kw, _t, ",")
      printf "%s%s%d%s%d%s%s%s%s%s%d%s%s%s%s%s%s%s%d%s%s%s%d%s%d%s%d\n", cur, s, bytes, s, nsum, s, sum, s, after, s, hasu, s, used, s, sup, s, kw, s, hasv, s, ver, s, length(sl), s, length(kl), s, nt
    }
    FNR == 1 { emit(); cur = FILENAME; bytes = 0; nsum = 0; sum = after = used = sup = kw = ver = ""; hasu = hasv = hass = hask = 0; want = 0 }
    { bytes += length($0) + 1; sub(/\r$/, "") }   # R57: a CRLF file must not leak \r into indexes and checks
    want { after = $0; want = 0 }
    /^> summary:/ { nsum++; if (nsum == 1) { sum = $0; sub(/^> summary: /, "", sum); want = 1 } }
    !hasu && /^\*\*Used in:\*\*/        { hasu = 1; used = $0; sub(/^\*\*Used in:\*\* */, "", used) }
    !hass && /^\*\*Superseded-by:\*\*/  { hass = 1; sup = $0;  sub(/^\*\*Superseded-by:\*\* */, "", sup) }
    !hask && /^\*\*Keywords:\*\*/       { hask = 1; kw = $0;   sub(/^\*\*Keywords:\*\* */, "", kw) }
    !hask && /^> keywords:/             { hask = 1; kw = $0;   sub(/^> keywords: */, "", kw) }   # R35
    !hasv && /^\*\*Verify-by:\*\*/      { hasv = 1; ver = $0;  sub(/^\*\*Verify-by:\*\* */, "", ver) }
    END { emit() }
  ' /dev/null
}

# hash_table → "summary-hash<TAB>body-hash<TAB>path" per file. Same definitions
# as scripts/.summary-hashes has always used: sha256 of the first summary line
# (description: line under SKILLS/) without its newline, and sha256 of the file
# with every such line removed. A file with no row gets the empty-input hash.
hash_table () {
  local tmp list; tmp=$(mktemp -d); list=$(mktemp)
  cat > "$list"
  tr '\n' '\0' < "$list" | LC_ALL=C xargs -0 awk -v d="$tmp" '
    FNR == 1 {
      if (out != "") { close(out ".s"); close(out ".b") }
      n = FILENAME; gsub("%", "%25", n); gsub("/", "%2F", n); out = d "/" n   # % first: a "%" in a name decoded to "/"
      pat = (FILENAME ~ /^SKILLS\//) ? "^description:" : "^> summary:"
      printf "" > (out ".s"); printf "" > (out ".b"); got = 0
    }
    $0 ~ pat { if (!got) { printf "%s", $0 > (out ".s"); got = 1 } next }
    { print > (out ".b") }
  ' /dev/null
  ( cd "$tmp" && find . -type f | sed 's|^\./||' | tr '\n' '\0' | xargs -0 $AC_SHA256 2>/dev/null ) > "$list.sums"
  awk -v sums="$list.sums" -v empty="e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" '
    BEGIN { while ((getline l < sums) > 0) {
              h = l; sub(/ .*/, "", h); n = l; sub(/^[0-9a-f]+ [ *]/, "", n)
              kind = substr(n, length(n)); n = substr(n, 1, length(n) - 2); gsub("%2F", "/", n); gsub("%25", "%", n)
              if (kind == "s") S[n] = h; else B[n] = h } }
    { printf "%s\t%s\t%s\n", ($0 in S ? S[$0] : empty), ($0 in B ? B[$0] : empty), $0 }
  ' "$list"
  rm -rf "$tmp" "$list" "$list.sums"
}

# ac_lock → one writer at a time across agent sessions (R37). mkdir is atomic
# and portable (macOS ships no flock). A lock older than 120 s is a crashed
# writer's and is taken over; a waiter gives up only after that (150 s), so a
# fresh crash never fails a waiter before it may be taken over. The takeover
# itself holds a second mkdir lock and re-checks the age, so two waiters never
# both remove it (the second would delete the first one's new lock).
# Re-entrant via AC_LOCKED, which names the lock held: a child script of the same
# context skips it (bootstrap → rebuild-index), one of another context does not.
ac_lock () {
  local d n=0
  d="$(pwd -P)/scripts/.lock"
  [ "${AC_LOCKED:-}" = "$d" ] && return 0
  until mkdir "$d" 2>/dev/null; do
    if [ "$(ac_age "$d")" -gt 120 ] && mkdir "$d.takeover" 2>/dev/null; then
      [ "$(ac_age "$d")" -gt 120 ] && rmdir "$d" 2>/dev/null
      rmdir "$d.takeover"
      continue
    fi
    [ "$(ac_age "$d.takeover")" -gt 10 ] && rmdir "$d.takeover" 2>/dev/null   # a waiter died mid-takeover
    n=$((n + 1)); [ "$n" -gt 750 ] && { echo "ERROR: $d held for 150 s by another session; remove it if no agent is writing" >&2; exit 3; }
    sleep 0.2
  done
  export AC_LOCKED="$d"
  # shellcheck disable=SC2064   # expand now: the absolute path, whatever the cwd at exit
  trap "rmdir '$d' 2>/dev/null" EXIT
}
ac_age () { # $1 path → seconds since its mtime (0 when it is gone)
  local m
  m=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null) || { echo 0; return; }
  echo $(( $(date +%s) - m ))
}

# ac_domains "<a, B, b>" → AC_N = distinct non-empty domains, AC_DUPS = the ones
# listed more than once (each once, lowercased). Comma-separated, spaces trimmed,
# case-blind (R39). Builtins only on bash 4+ (R31): it runs once per finding with
# a "Used in:" line, where a tr|sed|grep|sort pipeline cost ~0.2 s per script.
ac_domains () {
  local s=$1 d seen="$US" dups="$US" parts
  if [ "${BASH_VERSINFO[0]}" -ge 4 ]; then s=${s,,}
  else s=$(printf '%s' "$s" | tr '[:upper:]' '[:lower:]'); fi   # macOS bash 3.2: no ${s,,}
  AC_N=0; AC_DUPS=""
  IFS=, read -r -a parts <<<"$s"
  for d in "${parts[@]+"${parts[@]}"}"; do
    d="${d#"${d%%[! ]*}"}"; d="${d%"${d##*[! ]}"}"
    [ -n "$d" ] || continue
    case "$seen" in
      *"$US$d$US"*) case "$dups" in *"$US$d$US"*) ;; *) dups+="$d$US"; AC_DUPS+="${AC_DUPS:+ }$d" ;; esac ;;
      *) seen+="$d$US"; AC_N=$((AC_N + 1)) ;;
    esac
  done
}

# R72: the files a session reads at start, kept in this one place for bootstrap.sh, stats.sh and
# show-context.sh. All run from the context root and print paths relative to it.
# The bootstrap prompt: MAIN_PROMPT.md inside the root (every installer puts it there), else beside it,
# else a context.md beside the root (an instance kept as a subfolder of a repo that holds the prompt at its
# top). Inside first, so an unrelated project file is never picked (R22).
ac_boot_prompt () {
  local c
  for c in MAIN_PROMPT.md ../MAIN_PROMPT.md ../context.md; do [ -f "$c" ] && { echo "$c"; return; }; done
  return 0
}
# POLICIES/*.md in byte order of their names (R34, R45): the same on every machine, whatever its locale.
ac_policy_files () ( LC_ALL=C; export LC_ALL; for f in POLICIES/*.md; do [ -f "$f" ] && echo "$f"; done; true )
# Each folder's SKILL.md and INDEX.md, listed even when absent so the callers can say MISSING.
ac_folder_files () { local d; for d in KNOWLEDGE MEMORY SKILLS; do printf '%s\n' "$d/SKILL.md" "$d/INDEX.md"; done; }
# [CORE] KNOWLEDGE docs, named by the index. R60: the tag starts the summary; a mention elsewhere is not one.
ac_core_files () { grep -F '` — [CORE]' KNOWLEDGE/INDEX.md 2>/dev/null | sed -n 's/^- `\([^`]*\)`.*/KNOWLEDGE\/\1/p'; return 0; }
