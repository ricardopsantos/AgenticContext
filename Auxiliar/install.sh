#!/usr/bin/env bash
# Remote installer for the .agentic_context framework (AgenticContext).
#
#   curl -fsSL https://raw.githubusercontent.com/ricardopsantos/AgenticContext/main/Auxiliar/install.sh | bash
#
# Installs into the CURRENT directory by default. Options (after `bash -s --`):
#
#   curl -fsSL <url> | bash -s -- [target-project-dir] [options]
#
# Options:
#   --dir <name>   context folder name (default: .agentic_context)
#   --visible      drop the leading dot, so the folder is not hidden
#   --force        go ahead over an existing install (it is upgraded in place; content kept)
#   --fresh        DELETE an existing install and its content, then install from scratch
#   --dry-run      say what would happen; change nothing
#   --yes          never prompt; take the defaults
#   --load <m>     when a session loads the context, written into the project's AGENTS.md line: "ask" (never waits:
#                  no answer means no, "y" loads; the default), "auto" (on the first message) or "manual" (only when you write "load
#                  context"). Asked on a terminal when AGENTS.md is new; an existing AGENTS.md is never changed.
#   --semantic / --no-semantic  add (or leave out) the optional semantic search: a 67 MB bundled embedding
#                  model plus scripts/semantic.sh; needs llama.cpp's llama-embedding and python3 numpy.
#                  Asked on a terminal (default no); --yes leaves it out, except on an
#                  upgrade of an install that has it, which keeps it.
#   --user-name <name>  write POLICIES/ABOUT_USER.md ("The user name is <name>.") without asking
#   --from <path>  migrate content from a previous install at <path> instead of
#                  seeding dummy examples: copies KNOWLEDGE/, MEMORY/, every
#                  SKILLS/ category except meta/ (meta/ is framework, comes
#                  fresh), POLICIES/, .sync-repo, and scripts/.summary-hashes (preserves any pending
#                  UNCONFIRMED judgment state). <path> is the old context
#                  folder itself, e.g. /old/project/.agentic_context.
#                  If <path> IS the install destination (the common "re-run
#                  the installer here to pick up bugfixes" case), it's backed
#                  up to <path>.bak-<timestamp> and the fresh install replaces
#                  it automatically — no --force or --in-place needed.
#   --in-place     only with --from pointing elsewhere: after migrating,
#                  back up the old install to <path>.bak-<timestamp> and move
#                  the fresh install onto its old location/name, instead of
#                  leaving the fresh install where --dir/--visible put it.
#
# With no --dir/--visible/--yes/--mode and a terminal available, it asks for
# the folder name, whether to hide it, and which of the above to install.
# `curl | bash` gives the script its own stdin, so the questions are read
# from /dev/tty; with no tty it silently keeps the defaults.
#
# What it does:
#   0. Picks the context folder name (default .agentic_context; see Options).
#   1. Downloads the AgenticContext repo tarball (no git required — curl + tar only).
#   2. Copies the framework skeleton: the default rules (POLICIES/CORE_THINKING.md), MAIN_PROMPT.md,
#      the three folder SKILL.md entry points, the scripts, and SKILLS/meta/
#      (reconcile-summaries, session-debrief). Project-specific skills are NOT
#      shipped.
#   3. Seeds KNOWLEDGE/ and MEMORY/ with dummy examples (marked "delete me"); creates AGENTS.md + CLAUDE.md in the project folder when absent, so a session starts by itself.
#   4. Builds the indexes and runs the validator, so the install proves itself healthy.
#   5. On an upgrade, any failure puts the previous install back.
#
# The installed MAIN_PROMPT.md needs no patching whatever the folder is named:
# it discovers its root by walking up from the working directory and matching on
# folder *contents* (scripts/rebuild-index.sh + KNOWLEDGE/), never on the name.
#
# Refuses to touch an existing .agentic_context/ unless --force is given.
# Pin a branch/tag with: AGENTIC_CONTEXT_REF=<ref> curl ... | bash
# Install from a local tarball instead (offline, tests): AGENTIC_CONTEXT_TARBALL=<file.tar.gz>
set -euo pipefail

REPO_OWNER="ricardopsantos"
REPO_NAME="AgenticContext"
REF="${AGENTIC_CONTEXT_REF:-main}"
# codeload needs to know whether REF is a branch or a tag; try both rather
# than assuming refs/heads (that made AGENTIC_CONTEXT_REF=<tag> 404 silently).
TARBALL_URL_HEADS="https://codeload.github.com/${REPO_OWNER}/${REPO_NAME}/tar.gz/refs/heads/${REF}"
TARBALL_URL_TAGS="https://codeload.github.com/${REPO_OWNER}/${REPO_NAME}/tar.gz/refs/tags/${REF}"

# --- args ---
USER_NAME=""
# stdin belongs to `curl | bash`, so anything interactive must read /dev/tty.
DEFAULT_NAME=".agentic_context"
TARGET_ARG="."
FORCE=0
ASSUME_YES=0
LOAD=""
CTX_NAME=""
VISIBLE=0
FROM_ARG=""
IN_PLACE=0
MODE=""
# The MCP server is private: publish-public.sh sets this to 0 in the public copy, so the public installer neither
# offers it nor accepts --mode mcp/both.
MCP_AVAILABLE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --force)     FORCE=1; shift ;;
    --fresh)     FRESH=1; FORCE=1; shift ;;
    --dry-run)   DRY_RUN=1; shift ;;
    --yes|-y)    ASSUME_YES=1; shift ;;
    --load)      case "${2:-}" in auto|ask|manual) LOAD="$2" ;; *) echo "ERROR: --load needs auto, ask or manual" >&2; exit 2 ;; esac; shift 2 ;;
    --load=*)    LOAD="${1#*=}"; case "$LOAD" in auto|ask|manual) shift ;; *) echo "ERROR: --load needs auto, ask or manual" >&2; exit 2 ;; esac ;;
    --semantic)  SEMANTIC=1; shift ;;
    --no-semantic) SEMANTIC=0; shift ;;
    --visible)   VISIBLE=1; shift ;;
    --dir)       CTX_NAME="${2:-}"; [ -n "$CTX_NAME" ] || { echo "ERROR: --dir needs a name"; exit 1; }; shift 2 ;;
    --dir=*)     CTX_NAME="${1#*=}"; shift ;;
    --from)      FROM_ARG="${2:-}"; [ -n "$FROM_ARG" ] || { echo "ERROR: --from needs a path"; exit 1; }; shift 2 ;;
    --from=*)    FROM_ARG="${1#*=}"; shift ;;
    --in-place)  IN_PLACE=1; shift ;;
    --user-name) USER_NAME="${2:-}"; [ -n "$USER_NAME" ] || { echo "ERROR: --user-name needs a name"; exit 1; }; shift 2 ;;
    --user-name=*) USER_NAME="${1#*=}"; shift ;;
    --mode)      MODE="${2:-}"; [ -n "$MODE" ] || { echo "ERROR: --mode needs prompt, mcp or both"; exit 1; }; shift 2 ;;
    --mode=*)    MODE="${1#*=}"; shift ;;
    -h|--help)   sed -n '2,57p' "$0" 2>/dev/null || true; exit 0 ;;
    *)           TARGET_ARG="$1"; shift ;;
  esac
done
case "$MODE" in
  ""|prompt|mcp|both) ;;
  *) echo "ERROR: --mode must be one of: prompt, mcp, both (got '$MODE')"; exit 1 ;;
esac
if [ "$MCP_AVAILABLE" -eq 0 ] && { [ "$MODE" = mcp ] || [ "$MODE" = both ]; }; then
  echo "ERROR: this copy of AgenticContext has no MCP server; --mode prompt is the only mode"; exit 1
fi
[ -d "$TARGET_ARG" ] || { echo "ERROR: target project folder does not exist: $TARGET_ARG"; exit 1; }
TARGET="$(cd "$TARGET_ARG" && pwd)"

# --- what to install: prompt scaffold, mcp server, or both ---
if [ -z "$MODE" ]; then
  if [ "$MCP_AVAILABLE" -eq 1 ] && [ "$ASSUME_YES" -eq 0 ] && [ -r /dev/tty ] && [ -t 1 ]; then
    printf 'Install [1] prompt-only scaffold  [2] MCP server only  [3] both  [1]: ' > /dev/tty
    IFS= read -r ANS_MODE < /dev/tty || ANS_MODE=""
    case "$ANS_MODE" in
      2) MODE="mcp" ;;
      3) MODE="both" ;;
      *) MODE="prompt" ;;
    esac
  else
    MODE="prompt"
  fi
fi
WANT_PROMPT=0; WANT_MCP=0
case "$MODE" in
  prompt) WANT_PROMPT=1 ;;
  mcp)    WANT_MCP=1 ;;
  both)   WANT_PROMPT=1; WANT_MCP=1 ;;
esac

# --- choose the context folder name (needed before resolving FROM, so the
# migration prompt can offer "upgrade the install found here" as the default) ---
# Rules, in order: --dir wins and is used verbatim; otherwise ask on a real
# terminal; otherwise take the default. --visible always strips a leading dot.
# No name is ever silently rewritten — what you pass is what you get.
if [ -n "$CTX_NAME" ]; then
  :                                     # explicit --dir: use verbatim
elif [ "$ASSUME_YES" -eq 0 ] && [ "$VISIBLE" -eq 0 ] && [ -r /dev/tty ] && [ -t 1 ]; then
  printf 'Context folder name [%s]: ' "$DEFAULT_NAME" > /dev/tty
  IFS= read -r ANS < /dev/tty || ANS=""
  CTX_NAME="${ANS:-$DEFAULT_NAME}"
  printf 'Hidden (leading dot)? [Y/n]: ' > /dev/tty
  IFS= read -r ANS_HIDE < /dev/tty || ANS_HIDE=""
  BASE="${CTX_NAME#.}"
  case "$ANS_HIDE" in [Nn]*) CTX_NAME="$BASE" ;; *) CTX_NAME=".$BASE" ;; esac
else
  CTX_NAME="$DEFAULT_NAME"
fi
[ "$VISIBLE" -eq 1 ] && CTX_NAME="${CTX_NAME#.}"

case "$CTX_NAME" in
  */*|""|.|..) echo "ERROR: invalid context folder name: '$CTX_NAME' (no slashes)"; exit 1 ;;
esac

DEST="$TARGET/$CTX_NAME"

# --- resolve migration source, if any ---
# --from wins verbatim; otherwise ask on a real terminal. If an install
# already exists at DEST, blank defaults to upgrading it in place; otherwise
# blank means skip. No prompt at all under --yes or without a tty.
# R66: the context a system is developed in carries .live-source; an installer never overwrites it (the repo is made
# from it with sync-from-live.sh, not the other way round).
if [ -f "$DEST/.live-source" ]; then
  echo "ERROR: $DEST is a live source context (.live-source): it is edited directly and the repo is synced from it."
  echo "       An install would replace its scripts with the public versions. Nothing was changed."
  exit 1
fi
HAD_SEMANTIC=0; [ -f "$DEST/scripts/semantic.sh" ] && HAD_SEMANTIC=1   # R63: seen before any upgrade step moves or overwrites it
FROM=""
if [ -n "$FROM_ARG" ]; then
  FROM="$FROM_ARG"
elif [ "$ASSUME_YES" -eq 0 ] && [ -r /dev/tty ] && [ -t 1 ]; then
  if [ -e "$DEST" ] && [ "${FRESH:-0}" -eq 0 ]; then
    # R66: the user's files are kept unless they choose otherwise; default Keep.
    nmem=$(find "$DEST/MEMORY" -name '2*.md' 2>/dev/null | wc -l | tr -d ' ')
    ndoc=$(find "$DEST/KNOWLEDGE" -name '*.md' ! -name 'INDEX*.md' ! -name SKILL.md 2>/dev/null | wc -l | tr -d ' ')
    printf 'Existing install found at %s (%s memories, %s KNOWLEDGE docs).\n  [K] keep your files and upgrade the system (default)\n  [d] delete everything and install fresh\nChoice [K/d]: ' "$DEST" "$nmem" "$ndoc" > /dev/tty
    IFS= read -r ANS < /dev/tty || ANS=""
    case "$ANS" in
      [dD]*)
        printf 'This deletes %s memories and %s docs in %s. Type DELETE to confirm: ' "$nmem" "$ndoc" "$DEST" > /dev/tty
        IFS= read -r ANS2 < /dev/tty || ANS2=""
        if [ "$ANS2" = DELETE ]; then FRESH=1; FORCE=1; else echo "• Not confirmed: keeping your files."; FROM="$DEST"; fi ;;
      *) FROM="$DEST" ;;
    esac
  elif [ -e "$DEST" ]; then
    :
  else
    printf 'Migrate KNOWLEDGE/MEMORY/SKILLS from a previous install? Path (blank to skip): ' > /dev/tty
    IFS= read -r FROM < /dev/tty || FROM=""
  fi
fi
# R65: an existing install is upgraded in place (its KNOWLEDGE/MEMORY/SKILLS kept), with --force and --yes too;
# only --fresh deletes it and starts over. A --force that wiped the content was one flag away from losing it all.
if [ -z "$FROM" ] && [ "${FRESH:-0}" -eq 0 ] && [ -f "$DEST/scripts/rebuild-index.sh" ] && [ -d "$DEST/KNOWLEDGE" ]; then FROM="$DEST"; fi
if [ -n "$FROM" ]; then
  [ -d "$FROM" ] || { echo "ERROR: --from path does not exist: $FROM"; exit 1; }
  FROM="$(cd "$FROM" && pwd)"
  [ -f "$FROM/scripts/rebuild-index.sh" ] && [ -d "$FROM/KNOWLEDGE" ] || {
    echo "ERROR: --from path doesn't look like an .agentic_context install (missing scripts/rebuild-index.sh or KNOWLEDGE/): $FROM"; exit 1; }
fi

# R65: --dry-run says what would happen and changes nothing.
if [ "${DRY_RUN:-0}" -eq 1 ]; then
  cnt () { [ -d "$1" ] && find "$1" -name '*.md' ! -name INDEX.md ! -name INDEX.full.md ! -name SKILL.md | wc -l | tr -d ' ' || echo 0; }
  echo "DRY RUN — nothing is changed."
  echo "  Target:  $DEST"
  if [ -n "$FROM" ] && [ "$FROM" = "$DEST" ]; then
    echo "  Action:  upgrade in place: $DEST -> ${DEST}.bak-<time> (kept), fresh system files, then copy back"
    echo "           KNOWLEDGE $(cnt "$DEST/KNOWLEDGE") docs, MEMORY $(cnt "$DEST/MEMORY") findings, SKILLS $(cnt "$DEST/SKILLS") files, POLICIES/"
    echo "  System:  $(cat "$DEST/VERSION" 2>/dev/null || echo '?') -> $(cat "${SRC:-/nonexistent}/VERSION" 2>/dev/null || echo 'the downloaded release')"
  elif [ -n "$FROM" ]; then
    echo "  Action:  fresh install, content migrated from $FROM (KNOWLEDGE $(cnt "$FROM/KNOWLEDGE"), MEMORY $(cnt "$FROM/MEMORY"))"
  elif [ -e "$DEST" ]; then
    echo "  Action:  --fresh: DELETE $DEST and its content, install from scratch"
  else
    echo "  Action:  new install"
  fi
  if [ "${SEMANTIC:-}" = 1 ] || { [ -z "${SEMANTIC:-}" ] && [ "$HAD_SEMANTIC" -eq 1 ]; }; then echo "  Semantic search: yes"
  elif [ "${SEMANTIC:-}" = 0 ]; then echo "  Semantic search: no"
  else echo "  Semantic search: asked (no under --yes)"; fi
  exit 0
fi

# Undo on failure: an upgrade moves the old install aside before anything is
# fetched or built, so a failed download or build left no install at its path.
# On any exit before DONE, put the backup back (and drop the half-built copy).
INSTALL_OK=0; TMP=""
on_exit () {
  [ -n "$TMP" ] && rm -rf "$TMP"
  [ "$INSTALL_OK" -eq 1 ] && return
  if [ -n "${AUTO_INPLACE_BACKUP:-}" ] && [ -d "$AUTO_INPLACE_BACKUP" ]; then
    rm -rf "$DEST"; mv "$AUTO_INPLACE_BACKUP" "$DEST"
    echo "INSTALL FAILED — restored the previous install at $DEST" >&2
  elif [ -n "${RELOCATE_BACKUP:-}" ] && [ -d "$RELOCATE_BACKUP" ] && [ ! -e "$RELOCATE_TARGET" ]; then
    mv "$RELOCATE_BACKUP" "$RELOCATE_TARGET"
    echo "INSTALL FAILED — restored the previous install at $RELOCATE_TARGET" >&2
  fi
}
trap on_exit EXIT

# --- in-place upgrade: back up the old install and clear its slot ---
# Two ways to end up "in place": --from already points at DEST itself (the
# ordinary re-run-here case, no extra flag needed), or --from points
# elsewhere and --in-place asks to relocate the fresh install onto it.
RELOCATE_TARGET=""
AUTO_INPLACE_BACKUP=""
if [ -n "$FROM" ] && [ "$FROM" = "$DEST" ]; then
  TS="$(date +%Y%m%d_%H%M%S)"
  AUTO_INPLACE_BACKUP="${DEST}.bak-${TS}"
  while [ -e "$AUTO_INPLACE_BACKUP" ]; do AUTO_INPLACE_BACKUP="${AUTO_INPLACE_BACKUP}_"; done   # a second upgrade in the same second must not nest inside the first backup
  echo "• Backing up existing install: $DEST -> $AUTO_INPLACE_BACKUP"
  mv "$DEST" "$AUTO_INPLACE_BACKUP"
  FROM="$AUTO_INPLACE_BACKUP"
  IN_PLACE=1
elif [ -n "$FROM" ]; then
  if [ "$IN_PLACE" -eq 0 ] && [ "$ASSUME_YES" -eq 0 ] && [ -r /dev/tty ] && [ -t 1 ]; then
    printf 'Replace the old install in place (back it up, move the fresh install to %s)? [y/N]: ' "$FROM" > /dev/tty
    IFS= read -r ANS_INPLACE < /dev/tty || ANS_INPLACE=""
    case "$ANS_INPLACE" in [Yy]*) IN_PLACE=1 ;; esac
  fi
  [ "$IN_PLACE" -eq 1 ] && RELOCATE_TARGET="$FROM"
elif [ "$IN_PLACE" -eq 1 ]; then
  echo "ERROR: --in-place needs --from <path> (or an interactive migration path)"; exit 1
fi

if [ "$WANT_PROMPT" -eq 1 ] && [ -e "$DEST" ]; then
  if [ "$FORCE" -eq 1 ]; then
    echo "• --force: removing existing $DEST"
    rm -rf "$DEST"
  else
    echo "ERROR: $DEST already exists. Re-run with --force to overwrite it:"
    echo "  curl -fsSL https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/${REF}/Auxiliar/install.sh | bash -s -- ${TARGET_ARG} --force"
    exit 1
  fi
fi
if [ "$WANT_MCP" -eq 1 ] && [ -e "$TARGET/mcp_server" ] && [ "$FORCE" -ne 1 ]; then
  echo "ERROR: $TARGET/mcp_server already exists. Re-run with --force to overwrite it."
  exit 1
fi

# --- fetch the repo tarball to a temp dir (needed by both modes) ---
command -v curl >/dev/null || { echo "ERROR: curl is required"; exit 1; }
command -v tar  >/dev/null || { echo "ERROR: tar is required";  exit 1; }
TMP="$(mktemp -d)"

TARBALL="$TMP/repo.tar.gz"
if [ -n "${AGENTIC_CONTEXT_TARBALL:-}" ]; then
  # a local tarball instead of the download (tests, offline installs); it must hold one ${REPO_NAME}-* folder
  [ -f "$AGENTIC_CONTEXT_TARBALL" ] || { echo "ERROR: AGENTIC_CONTEXT_TARBALL not found: $AGENTIC_CONTEXT_TARBALL"; exit 1; }
  echo "• Using local tarball $AGENTIC_CONTEXT_TARBALL"
  cp "$AGENTIC_CONTEXT_TARBALL" "$TARBALL"
else
  echo "• Downloading ${REPO_OWNER}/${REPO_NAME}@${REF}"
  if ! curl -fsSL "$TARBALL_URL_HEADS" -o "$TARBALL"; then
    curl -fsSL "$TARBALL_URL_TAGS" -o "$TARBALL" || {
      echo "ERROR: could not download ref '${REF}' as a branch or a tag"; exit 1; }
  fi
fi
tar -xz -C "$TMP" -f "$TARBALL"
REPO_ROOT="$(find "$TMP" -mindepth 1 -maxdepth 1 -type d -name "${REPO_NAME}-*" | head -1)"
[ -n "$REPO_ROOT" ] || { echo "ERROR: extracted tarball did not contain a ${REPO_NAME}-* folder"; exit 1; }

if [ "$WANT_PROMPT" -eq 1 ]; then
SRC="$REPO_ROOT/.agentic_context"
[ -d "$SRC" ] || { echo "ERROR: .agentic_context/ not found in the downloaded repo (ref: ${REF})"; exit 1; }

echo "• Installing framework → $DEST"
mkdir -p "$DEST/scripts" "$DEST/KNOWLEDGE/project" "$DEST/KNOWLEDGE/docs" \
         "$DEST/MEMORY/example-topic" "$DEST/SKILLS" "$DEST/POLICIES"

# --- framework skeleton (copied as-is) ---
# The rules live in POLICIES/ (seeded below); MAIN_PROMPT.md,
# README.md, and the deep-reference doc live at the repo root (source repo
# keeps the latter at documents/REFERENCE.md; installed instances get it
# flat, alongside README.md, since they have no documents/ folder). All end
# up inside the installed folder.
cp "$REPO_ROOT/MAIN_PROMPT.md"            "$DEST/MAIN_PROMPT.md"
cp "$REPO_ROOT/README.md"                 "$DEST/README.md"
cp "$REPO_ROOT/documents/REFERENCE.md"    "$DEST/REFERENCE.md"
[ -f "$REPO_ROOT/LICENSE" ] && cp "$REPO_ROOT/LICENSE" "$DEST/LICENSE"   # REFERENCE.md links it
# REFERENCE.md's own links assume a documents/ subfolder (its home in the
# source repo); here it lands flat, alongside README.md/LICENSE, so those
# links need the leading "../" stripped back off. The image links stay
# dangling either way — install has never shipped the diagram SVGs.
sed -i.bak \
  -e 's|\](\.\./README\.md)|](README.md)|' \
  -e 's|\](\.\./LICENSE)|](LICENSE)|' \
  "$DEST/REFERENCE.md" && rm -f "$DEST/REFERENCE.md.bak"
# Every script, tests included (they are small and nothing loads them): the
# version manifest lists them all, and a script missing here is a script that
# silently never ships. VERSION/CHANGELOG/REQUIREMENTS/the manifest travel with them.
for s in "$SRC"/scripts/*.sh; do cp "$s" "$DEST/scripts/$(basename "$s")"; done
cp "$SRC/scripts/.system-manifest" "$DEST/scripts/.system-manifest"
# Optional semantic search (system R62, R63): asked, default no. Without it the model and semantic.sh are left
# out, and memory-find.sh --semantic says it is unavailable; keyword search never needs them.
# An upgrade keeps it when the old install had it (system R63); an explicit --no-semantic still removes it.
[ -z "${SEMANTIC:-}" ] && { [ "$HAD_SEMANTIC" -eq 1 ] || { [ -n "${FROM:-}" ] && [ -f "$FROM/scripts/semantic.sh" ]; }; } && SEMANTIC=1
if [ -z "${SEMANTIC:-}" ]; then
  SEMANTIC=0
  if [ "$ASSUME_YES" -eq 0 ] && [ -r /dev/tty ] && [ -t 1 ] && [ -d "$SRC/models" ]; then
    printf 'Add semantic (vector) search? Finds memories by meaning; uses a 67 MB model (downloaded if this copy has none), needs llama.cpp (llama-embedding) and python3 numpy. [y/N]: ' > /dev/tty
    IFS= read -r ANS_SEM < /dev/tty || ANS_SEM=""
    case "$ANS_SEM" in [yY]|[yY][eE][sS]) SEMANTIC=1 ;; esac
  fi
fi
rm -rf "$DEST/models"
if [ "$SEMANTIC" -eq 1 ] && [ -d "$SRC/models" ]; then
  cp -R "$SRC/models" "$DEST/models"
  echo "• Semantic search added (models/; search with memory-find.sh --semantic)"
  # R70: the public release carries no model: take the old install's copy, else download it; the sha256 decides.
  MF=bge-small-en-v1.5-f16.gguf
  MURL="${AGENTIC_MODEL_URL:-https://huggingface.co/CompendiumLabs/bge-small-en-v1.5-gguf/resolve/d32f8c040ea3b516330eeb75b72bcc2d3a780ab7/$MF}"
  MSHA="${AGENTIC_MODEL_SHA256:-f0b2fef971e8366438bfd2d9aefea1b0115919389448806d290237f638bae999}"
  model_ok () { [ -f "$1" ] && [ "$( { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi; } | cut -d' ' -f1)" = "$MSHA" ]; }
  if [ ! -f "$DEST/models/$MF" ]; then
    if [ -n "${FROM:-}" ] && model_ok "$FROM/models/$MF"; then
      cp "$FROM/models/$MF" "$DEST/models/$MF"; echo "  embedding model kept from the old install"
    else
      echo "  downloading the embedding model (67 MB, huggingface.co)"
      if curl -fsSL --retry 2 -o "$DEST/models/$MF.part" "$MURL" && model_ok "$DEST/models/$MF.part"; then
        mv "$DEST/models/$MF.part" "$DEST/models/$MF"
      else
        rm -f "$DEST/models/$MF.part"; echo "  WARN: the model download failed, or its sha256 differs"
      fi
    fi
  fi
  # R64: what semantic search needs: python3 + numpy and llama.cpp's llama-embedding. Offered, never forced.
  ASK_OK=0; [ "$ASSUME_YES" -eq 0 ] && [ -r /dev/tty ] && [ -t 1 ] && ASK_OK=1
  ask_yn () { local a; printf '%s [Y/n]: ' "$1" > /dev/tty; IFS= read -r a < /dev/tty || a=""; case "$a" in [nN]*) return 1 ;; esac; return 0; }
  OS=$(uname -s); HAVE_BREW=0; command -v brew >/dev/null 2>&1 && HAVE_BREW=1
  EMB=$(command -v llama-embedding 2>/dev/null || true); [ -z "$EMB" ] && [ -x "$HOME/llama.cpp/build/bin/llama-embedding" ] && EMB="$HOME/llama.cpp/build/bin/llama-embedding"
  NEED_PY=0; command -v python3 >/dev/null 2>&1 || NEED_PY=1
  NEED_NP=0; python3 -c 'import numpy' >/dev/null 2>&1 || NEED_NP=1
  if [ "$NEED_PY" -eq 1 ] || [ "$NEED_NP" -eq 1 ]; then
    # Only what is missing: numpy alone when python3 is already there.
    if [ "$NEED_PY" -eq 1 ]; then PYWHAT="python3 and numpy"; else PYWHAT="numpy"; fi
    if [ "$OS" = Darwin ]; then [ "$NEED_PY" -eq 1 ] && PYCMD="brew install python numpy" || PYCMD="brew install numpy"
    else [ "$NEED_PY" -eq 1 ] && PYCMD="sudo apt-get install -y python3 python3-numpy" || PYCMD="sudo apt-get install -y python3-numpy"; fi
    if [ "$ASK_OK" -eq 1 ] && { [ "$OS" != Darwin ] || [ "$HAVE_BREW" -eq 1 ]; } && ask_yn "Semantic search needs $PYWHAT. Install now ($PYCMD)?"; then
      $PYCMD < /dev/tty || echo "  WARN: '$PYCMD' failed; run it by hand"
    else echo "  needs: $PYWHAT (install with: $PYCMD)"; fi
  fi
  if [ -z "$EMB" ]; then
    if [ "$OS" = Darwin ] && [ "$HAVE_BREW" -eq 1 ]; then
      if [ "$ASK_OK" -eq 1 ] && ask_yn "Semantic search needs llama.cpp (llama-embedding). Install it now (brew install llama.cpp)?"; then
        brew install llama.cpp < /dev/tty && EMB=$(command -v llama-embedding 2>/dev/null || true)
      fi
    elif [ "$ASK_OK" -eq 1 ] && ask_yn "Semantic search needs llama.cpp (llama-embedding). Build it from source now (needs git, cmake, a C++ compiler; a few minutes)?"; then
      printf 'Folder for llama.cpp [%s]: ' "$HOME/llama.cpp" > /dev/tty; IFS= read -r LDIR < /dev/tty || LDIR=""
      LDIR="${LDIR:-$HOME/llama.cpp}"; LDIR="${LDIR/#\~/$HOME}"; case "$LDIR" in /*) ;; *) LDIR="$PWD/$LDIR" ;; esac   # recorded path must work from anywhere
      if ! command -v git >/dev/null 2>&1 || ! command -v cmake >/dev/null 2>&1 || ! command -v c++ >/dev/null 2>&1; then
        BTP=""; command -v git >/dev/null 2>&1 || BTP="git"; command -v cmake >/dev/null 2>&1 || BTP="$BTP cmake"
        command -v c++ >/dev/null 2>&1 || BTP="$BTP build-essential"; BTP="${BTP# }"   # only the missing ones
        BTCMD="sudo apt-get install -y $BTP"
        if command -v apt-get >/dev/null 2>&1 && ask_yn "Building llama.cpp needs $BTP. Install now ($BTCMD)?"; then
          $BTCMD < /dev/tty || echo "  WARN: '$BTCMD' failed"
        fi
      fi
      if ! command -v git >/dev/null 2>&1 || ! command -v cmake >/dev/null 2>&1 || ! command -v c++ >/dev/null 2>&1; then
        echo "  skipped the llama.cpp build: git, cmake or a C++ compiler is missing"
      elif { [ -d "$LDIR/.git" ] || git clone --depth 1 https://github.com/ggml-org/llama.cpp "$LDIR"; } \
           && cmake -S "$LDIR" -B "$LDIR/build" -DCMAKE_BUILD_TYPE=Release -DLLAMA_CURL=OFF >/dev/null \
           && cmake --build "$LDIR/build" --target llama-embedding -j "$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)" >/dev/null; then
        EMB="$LDIR/build/bin/llama-embedding"
      else echo "  WARN: the llama.cpp build in $LDIR failed; see the output above"; fi
    fi
  fi
  # R64: anything still missing is not an error: the install finishes, semantic search stays off, and the user is told how to finish later.
  MISS=""; python3 -c 'import numpy' >/dev/null 2>&1 || MISS="python3 with numpy"
  [ -f "$DEST/models/$MF" ] || MISS="${MISS:+$MISS, }the embedding model (its download failed)"
  [ -n "$EMB" ] || MISS="${MISS:+$MISS, }llama.cpp's llama-embedding (macOS: brew install llama.cpp; Linux: git cmake build-essential, then the build)"
  if [ -n "$MISS" ]; then
    echo "• Semantic search is installed but OFF until these are there: $MISS."
    echo "  Keyword search works as usual. Try again later: re-run this installer on the same folder with --semantic."
  fi
  if [ -n "$EMB" ]; then echo "$EMB" > "$DEST/models/.embed-bin"; echo "  llama-embedding: $EMB"; fi
else
  rm -f "$DEST/scripts/semantic.sh"
fi
for f in VERSION CHANGELOG.md REQUIREMENTS.md; do cp "$SRC/$f" "$DEST/$f"; done
[ ! -f "$SRC/PROTOCOL.md" ] || cp "$SRC/PROTOCOL.md" "$DEST/PROTOCOL.md"   # R73: absent in releases before 3.5.0
chmod +x "$DEST/scripts/"*.sh
cp "$SRC/KNOWLEDGE/SKILL.md" "$DEST/KNOWLEDGE/SKILL.md"
cp "$SRC/MEMORY/SKILL.md"    "$DEST/MEMORY/SKILL.md"

# --- SKILLS: entry point + meta/ only (project-specific skills stay out) ---
cp "$SRC/SKILLS/SKILL.md" "$DEST/SKILLS/SKILL.md"
cp -R "$SRC/SKILLS/meta" "$DEST/SKILLS/meta"
find "$DEST" -name '.DS_Store' -delete 2>/dev/null || true
SKILL_COUNT=$(find "$DEST/SKILLS" -mindepth 2 -name SKILL.md | wc -l | tr -d ' ')

# The prompt self-discovers its root — nothing to patch.

# --- migrate from a previous install, or seed dummy content ---
if [ -n "$FROM" ]; then
  echo "• Migrating content from $FROM"
  rm -rf "$DEST/KNOWLEDGE" "$DEST/MEMORY"
  cp -R "$FROM/KNOWLEDGE" "$DEST/KNOWLEDGE"
  cp -R "$FROM/MEMORY"    "$DEST/MEMORY"
  # R66: the user's .md files come back; the framework's own files are always the new ones (scripts/*.sh and
  # MAIN_PROMPT.md were installed fresh above and are never copied from the old install).
  cp "$SRC/KNOWLEDGE/SKILL.md" "$DEST/KNOWLEDGE/SKILL.md"
  cp "$SRC/MEMORY/SKILL.md"    "$DEST/MEMORY/SKILL.md"
  # SKILLS: keep the fresh meta/ (framework, already current); overlay every
  # other category from the old install, replacing the template version so the
  # project's own edits win.
  if [ -d "$FROM/SKILLS" ]; then
    for cat in "$FROM/SKILLS"/*; do
      name="$(basename "$cat")"
      # R66: a symlinked category (skills kept in another repo) stays a symlink, meta/ included, dangling or not.
      if [ -L "$cat" ]; then rm -rf "$DEST/SKILLS/$name"; cp -P "$cat" "$DEST/SKILLS/$name"; continue; fi
      [ -d "$cat" ] || continue
      [ "$name" = "meta" ] && continue
      rm -rf "$DEST/SKILLS/$name"
      cp -R "$cat" "$DEST/SKILLS/$name"
    done
  fi
  # R65: an upgrade keeps the old install's skill set: a bundled category it did not have (never added, or removed on
  # purpose) is not brought back. meta/ is framework and always fresh.
  if [ -d "$FROM/SKILLS" ]; then
    for cat in "$DEST/SKILLS"/*; do
      [ -d "$cat" ] && [ ! -L "$cat" ] || continue
      name="$(basename "$cat")"
      [ "$name" = "meta" ] || [ -e "$FROM/SKILLS/$name" ] || [ -L "$FROM/SKILLS/$name" ] || rm -rf "$DEST/SKILLS/$name"
    done
  fi
  # R65: the search usage log stays where the old install wrote it: if the new scripts' default log path differs and only
  # the old file exists, the new path becomes a link to it (history continues; set AGENTIC_USAGE_LOG to choose your own).
  old_log=$(sed -n 's/^LOG="\${AGENTIC_USAGE_LOG:-\(.*\)}"$/\1/p' "$FROM/scripts/memory-find.sh" 2>/dev/null | head -n1 || true)   # an old install may have no memory-find.sh
  new_log=$(sed -n 's/^LOG="\${AGENTIC_USAGE_LOG:-\(.*\)}"$/\1/p' "$DEST/scripts/memory-find.sh" 2>/dev/null | head -n1 || true)   # an old install may have no memory-find.sh
  old_log="${old_log//\$HOME/$HOME}"; new_log="${new_log//\$HOME/$HOME}"
  if [ -n "$old_log" ] && [ -n "$new_log" ] && [ "$old_log" != "$new_log" ] && [ -f "$old_log" ] && [ ! -e "$new_log" ]; then
    ln -s "$old_log" "$new_log" && echo "• Search usage log kept: $new_log -> $old_log"
  fi
  # Preserve pending UNCONFIRMED judgment state; rebuild-index.sh below only
  # refreshes entries whose summary line actually changed.
  # POLICIES/ (project rule files) and the .sync-repo opt-in marker are project content too.
  [ -d "$FROM/POLICIES" ] && cp -R "$FROM/POLICIES/." "$DEST/POLICIES/"
  # R66: an older install kept extra rule files at its root (e.g. a *_RULES.md); POLICIES/ is where rules live now,
  # so any root .md that is not a framework file moves there instead of being left behind in the backup.
  for rf in "$FROM"/*.md; do
    [ -f "$rf" ] || continue
    case "$(basename "$rf")" in AGENTS.md|CLAUDE.md|MAIN_PROMPT.md|README.md|REFERENCE.md|REQUIREMENTS.md|PROTOCOL.md|CHANGELOG.md) continue ;; esac
    if [ ! -e "$DEST/POLICIES/$(basename "$rf")" ]; then
      cp "$rf" "$DEST/POLICIES/$(basename "$rf")"; echo "  NOTE: $(basename "$rf") from the old root is now POLICIES/$(basename "$rf") (read at every session start)."
    fi
  done
  [ -f "$FROM/.sync-repo" ] && cp "$FROM/.sync-repo" "$DEST/.sync-repo"
  [ -f "$FROM/scripts/.summary-hashes" ] && cp "$FROM/scripts/.summary-hashes" "$DEST/scripts/.summary-hashes"
  [ -d "$FROM/eval" ] && cp -R "$FROM/eval" "$DEST/eval"     # the search query set (R43) is the project's own
  find "$DEST" -name '.DS_Store' -delete 2>/dev/null || true
  MIGRATED=1
else
  MIGRATED=0
fi

# --- rules: POLICIES/ is their only home (R44) ---
# A policy file the user already has is never overwritten. Before 3.0.0 the
# rules lived in <root>/AGENTS.md: an old copy the user edited (any hash the
# framework never shipped) becomes POLICIES/CORE_THINKING.md, so the edits keep
# applying; an untouched one gives way to the new default. An install already on
# 3.0.0+ keeps its POLICIES/ exactly as it was, a deleted default included.
SHIPPED_AGENTS="28abda6470b3eac21d7920207a6b4d21af13cfe7523207dda38df544791029ac 431c9da4c1be8986cd34ae4a18216bcea00ce88222bec231880003cba7869081 812c6e729fe4a56ae6cb1e43d164d9b1008607367f2a15426ad915ad3bbc2553 eb036ee45bb3d3dbde2b8ce696743dfd5c773862792b4b6b8d394d8da67b2995 ef753a7b6da2872061534e3f9775b5d340141150afa60a6ba7b41fef8fb83534"
RULES_NOTE=""
CORE="$DEST/POLICIES/CORE_THINKING.md"
if [ -z "$FROM" ]; then
  cp "$SRC/POLICIES/CORE_THINKING.md" "$CORE"
elif [ -f "$FROM/AGENTS.md" ]; then
  OLD_HASH="$(shasum -a 256 < "$FROM/AGENTS.md" | cut -c1-64)"
  case " $SHIPPED_AGENTS " in
    *" $OLD_HASH "*) [ -f "$CORE" ] || cp "$SRC/POLICIES/CORE_THINKING.md" "$CORE" ;;
    *) if [ -f "$CORE" ]; then RULES_NOTE=kept
       else grep -v '^\*\*This file belongs to the framework' "$FROM/AGENTS.md" > "$CORE"; RULES_NOTE=moved; fi ;;
  esac
fi

# --- about the user: POLICIES/ABOUT_USER.md, asked once (R47) ---
# The installer asks for the user's name (or takes --user-name) and writes it as a
# policy, so every session knows who it works with. An existing file is never
# touched; a blank answer, --yes or no terminal skips it.
ABOUT="$DEST/POLICIES/ABOUT_USER.md"
ABOUT_NOTE=""
if [ ! -f "$ABOUT" ]; then
  if [ -z "$USER_NAME" ] && [ "$ASSUME_YES" -eq 0 ] && [ -r /dev/tty ] && [ -t 1 ]; then
    printf 'Your name, for POLICIES/ABOUT_USER.md (blank to skip): ' > /dev/tty
    IFS= read -r USER_NAME < /dev/tty || USER_NAME=""
  fi
  if [ -n "$USER_NAME" ]; then
    printf '# About the user

The user name is %s.
' "$USER_NAME" > "$ABOUT"
    ABOUT_NOTE=created
  fi
fi

# --- dummy KNOWLEDGE docs (delete once real content exists; skipped when --from migrated) ---
TODAY=$(date +%Y-%m-%d)
if [ "$MIGRATED" -eq 0 ]; then
cat > "$DEST/KNOWLEDGE/project/ProjectMap.md" <<EOF
# Project Map (dummy)
> summary: [CORE] (dummy — replace me) One-line map of the project: repos, modules, and where things live.
> keywords: architecture, layout, where is, modules

Replace this file with your real always-loaded project map. Keep the \`[CORE]\`
prefix only for docs relevant to almost every task — that set must stay tiny.
Format rules: line 1 is the title, line 2 is the one-line \`> summary:\`, line 3 is
\`> keywords:\` (up to 5 search words the summary lacks), line 4
is blank. Run \`./scripts/rebuild-index.sh\` after any change.
EOF

cat > "$DEST/KNOWLEDGE/docs/ExampleReference.md" <<EOF
# Example Reference (dummy)
> summary: (dummy — delete me) Example of a lazily-loaded reference doc, opened only when this summary matches the task.
> keywords: example, reference, lazy load

This doc has no \`[CORE]\` tag, so it costs nothing at session start — the agent
sees only the summary line above (via the index) and opens the doc on match.
Group docs into family folders (like \`docs/\` or \`project/\`); files at the
KNOWLEDGE root are invisible to the index and flagged by validate.sh.
EOF

# --- MEMORY slug map: one tab-separated row per MEMORY/<slug>/ folder; rebuild-index.sh
# prints it in the slim MEMORY/INDEX.md and warns about a folder with no row ---
printf 'example-topic\tDummy slug (delete me): replace with your first real topic folder\n' > "$DEST/MEMORY/SLUGS.tsv"

# --- dummy MEMORY findings (delete once real findings exist) ---
TS=$(date +%Y%m%d_%H%M%S)
cat > "$DEST/MEMORY/example-topic/${TS}_example-finding.md" <<EOF
# Example Finding (dummy)
> summary: (dummy — delete me) Example session finding: non-obvious, will recur, too narrow for KNOWLEDGE.
> keywords: example, gotcha, "exact error text"

**Discovered:** $TODAY
**Context:** created by the installer

## Finding
Write findings the moment you discover them: what surprised you and why it
matters. Timestamped filename, one-line summary on line 2, blank line 3.

## Caveats
Never delete a finding — supersede it (new file, prefix the old summary \`[STALE]\`).
EOF

cat > "$DEST/MEMORY/example-topic/${TS}_example-usage-tracking.md" <<EOF
# Example Usage Tracking (dummy)
> summary: (dummy — delete me) Example finding with a Used-in line — at 3 distinct domains the index auto-flags it [PROMOTE?].
> keywords: example, promotion, used in

**Discovered:** $TODAY
**Context:** created by the installer
**Used in:** example-domain

## Finding
When a finding answers a task, append that task's domain to \`**Used in:**\`.
The rebuild script counts distinct domains and auto-tags the index entry
\`[PROMOTE? auto — used in N domains]\` at ≥3 — generality proven by use.
A human still confirms the actual move into KNOWLEDGE.
EOF
fi # MIGRATED

# --- build indexes + verify ---
echo "• Building indexes"
"$DEST/scripts/rebuild-index.sh"
echo "• Validating"
"$DEST/scripts/validate.sh"

# --- relocate onto the old install's path/name, if --in-place was requested
#     for a --from that pointed elsewhere (the "already in place" case above
#     never sets RELOCATE_TARGET, since DEST is already the right spot) ---
RELOCATE_BACKUP=""
if [ -n "$RELOCATE_TARGET" ]; then
  TS="$(date +%Y%m%d_%H%M%S)"
  RELOCATE_BACKUP="${RELOCATE_TARGET}.bak-${TS}"
  while [ -e "$RELOCATE_BACKUP" ]; do RELOCATE_BACKUP="${RELOCATE_BACKUP}_"; done   # a second upgrade in the same second must not nest inside the first backup
  echo "• Relocating: backing up $RELOCATE_TARGET -> $RELOCATE_BACKUP, then moving the fresh install there"
  mv "$RELOCATE_TARGET" "$RELOCATE_BACKUP"
  mv "$DEST" "$RELOCATE_TARGET" 2>/dev/null || { cp -R "$DEST" "$RELOCATE_TARGET" && rm -rf "$DEST"; }
  DEST="$RELOCATE_TARGET"
  CTX_NAME="$(basename "$DEST")"
fi

# --- project pointers: what makes a session start by itself (R44) ---
# Claude Code reads CLAUDE.md, most other agents AGENTS.md, from the project
# folder. Created only when absent; an existing file is never changed, the
# line to add is printed instead.
PROJ="$(dirname "$DEST")"; CTX_NAME="$(basename "$DEST")"
# R69: the load mode lives in this one line, so upgrades (which never change an existing AGENTS.md) keep it and
# MAIN_PROMPT.md is the same for every mode. Asked on a terminal only when the line is about to be created.
LOAD_GIVEN="$LOAD"
if [ -z "$LOAD" ] && [ ! -e "$PROJ/AGENTS.md" ] && [ "$ASSUME_YES" -eq 0 ] && [ -r /dev/tty ] && [ -t 1 ]; then
  printf 'When should a session load the context? [1] when you answer y (never waits)  [2] automatically  [3] only when you write "load context"  [1]: ' > /dev/tty
  IFS= read -r ANS_LOAD < /dev/tty || ANS_LOAD=""
  case "$ANS_LOAD" in 2|auto) LOAD=auto ;; 3|manual) LOAD=manual ;; esac
fi
LOAD="${LOAD:-ask}"
case "$LOAD" in
  auto)   POINTER="Before your first reply in every session, whatever the first message is (even \"hi\"), read \`$CTX_NAME/MAIN_PROMPT.md\` and follow it." ;;
  ask)    POINTER="Default: do NOT load the agentic context. Never ask about it, never stop or wait for an answer: a message that does not answer counts as \"n\", so do what it asks at once. Only when the user says so, at any point in the session (\"y\" to the start banner, \"load context\"), read \`$CTX_NAME/MAIN_PROMPT.md\` and follow it, then do any request still pending; a bare \"n\" loads nothing. A scheduled or headless run that needs the context says \"load context\" in its prompt." ;;
  manual) POINTER="Do not load the agentic context on your own. Only when the user writes \"load context\" (or \"load main prompt\", \"load MAIN_PROMPT.md\"), read \`$CTX_NAME/MAIN_PROMPT.md\` and follow it." ;;
esac
POINTERS_MADE=""; POINTERS_TODO=""
if [ ! -e "$PROJ/AGENTS.md" ]; then printf '%s\n' "$POINTER" > "$PROJ/AGENTS.md"; POINTERS_MADE="AGENTS.md"
elif ! grep -qF "$CTX_NAME/MAIN_PROMPT.md" "$PROJ/AGENTS.md" || { [ -n "$LOAD_GIVEN" ] && ! grep -qxF -- "$POINTER" "$PROJ/AGENTS.md"; }; then POINTERS_TODO="AGENTS.md"; fi
if [ ! -e "$PROJ/CLAUDE.md" ]; then printf '@AGENTS.md\n' > "$PROJ/CLAUDE.md"; POINTERS_MADE="${POINTERS_MADE:+$POINTERS_MADE, }CLAUDE.md"
elif ! grep -qF "@AGENTS.md" "$PROJ/CLAUDE.md" && ! grep -qF "$CTX_NAME/MAIN_PROMPT.md" "$PROJ/CLAUDE.md"; then POINTERS_TODO="${POINTERS_TODO:+$POINTERS_TODO }CLAUDE.md"; fi

HIDDEN_NOTE="hidden"; [ "${CTX_NAME#.}" = "$CTX_NAME" ] && HIDDEN_NOTE="visible"
echo
INSTALL_OK=1
echo "DONE — installed at $DEST"
echo "  Context folder:      $CTX_NAME/ ($HIDDEN_NOTE)"
[ "$CTX_NAME" = "$DEFAULT_NAME" ] && \
  echo "                       default — override with: --dir <name> [--visible]"
echo "  Skills installed:    $SKILL_COUNT (meta only — add your own under SKILLS/<category>/)"
if [ -n "$RELOCATE_BACKUP" ]; then
  echo "  Upgraded in place:   old install at $RELOCATE_TARGET backed up to $RELOCATE_BACKUP"
  echo "  (KNOWLEDGE, MEMORY, and non-meta SKILLS carried over; no dummy content seeded.)"
elif [ -n "$AUTO_INPLACE_BACKUP" ]; then
  echo "  Upgraded in place:   old install backed up to $AUTO_INPLACE_BACKUP"
  echo "  (KNOWLEDGE, MEMORY, and non-meta SKILLS carried over; no dummy content seeded.)"
elif [ "$MIGRATED" -eq 1 ]; then
  echo "  Migrated from:       $FROM"
  echo "  (KNOWLEDGE, MEMORY, and non-meta SKILLS carried over; no dummy content seeded.)"
else
  echo "  Dummy KNOWLEDGE:     2 (marked 'delete me' — replace with real docs)"
  echo "  Dummy MEMORY:        2 (marked 'delete me' — replace with real findings)"
fi
[ -n "$POINTERS_MADE" ] && echo "  Session start:       created $POINTERS_MADE in $PROJ (delete them to opt out)"
case " $POINTERS_MADE" in *AGENTS.md*) echo "  Load mode:           $LOAD (change it with --load auto|ask|manual)" ;; esac
[ "$ABOUT_NOTE" = created ] && echo "  About you:           $ABOUT (edit it to add more about yourself)"
OLD_AGENTS="${RELOCATE_BACKUP:-$FROM}/AGENTS.md"
if [ "$RULES_NOTE" = moved ]; then
  echo "  NOTE: your old AGENTS.md had your own edits, so it is now $CORE."
  echo "        Rules now live only in POLICIES/; check that file for lines that still mention AGENTS.md."
elif [ "$RULES_NOTE" = kept ]; then
  echo "  NOTE: your old AGENTS.md has edits of yours and $CORE already exists, so it was kept."
  echo "        Old copy: $OLD_AGENTS — move any rules you still want into $DEST/POLICIES/."
fi
for f in $POINTERS_TODO; do
  if [ "$f" = AGENTS.md ]; then
    if grep -qF "$CTX_NAME/MAIN_PROMPT.md" "$PROJ/AGENTS.md"; then echo "  NOTE: $PROJ/AGENTS.md exists and was left as it is; for --load $LOAD replace its MAIN_PROMPT.md line with:"
    else echo "  NOTE: $PROJ/AGENTS.md exists and was left as it is; add this line (load mode: $LOAD):"; fi
    echo "        $POINTER"
  else echo "  NOTE: $PROJ/CLAUDE.md exists and was left as it is; add the line '@AGENTS.md' so Claude Code sessions start by themselves."; fi
done
echo
echo "Next steps:"
case "$([ -n "$POINTERS_MADE" ] && echo "$LOAD")" in
  auto)   echo "  1. Start your agent in $PROJ and say hi: CLAUDE.md/AGENTS.md there load" ;;
  ask)    echo "  1. Start your agent in $PROJ and say hi, then answer y: CLAUDE.md/AGENTS.md there load" ;;
  manual) echo "  1. Start your agent in $PROJ and write \"load context\": CLAUDE.md/AGENTS.md there then load" ;;
  *)      echo "  1. Start your agent in $PROJ (its AGENTS.md line decides when it loads): that loads" ;;
esac
echo "     $CTX_NAME/MAIN_PROMPT.md, which runs the bootstrap. (A tool that reads"
echo "     neither file: paste MAIN_PROMPT.md at the start of the session.)"
echo "     Renaming $CTX_NAME/ later? Update the path in $PROJ/AGENTS.md too."
if [ "$MIGRATED" -eq 0 ]; then
  echo "  2. Replace the dummy docs/findings, then run scripts/rebuild-index.sh."
fi
fi # WANT_PROMPT

# --- MCP server: copy from the downloaded tarball, venv, pip install ---
if [ "$WANT_MCP" -eq 1 ]; then
  MCP_SRC="$REPO_ROOT/mcp_server"
  [ -d "$MCP_SRC" ] || { echo "ERROR: mcp_server/ not found in the downloaded repo (ref: ${REF})"; exit 1; }
  MCP_DEST="$TARGET/mcp_server"
  [ -e "$MCP_DEST" ] && rm -rf "$MCP_DEST"
  echo "• Installing MCP server → $MCP_DEST"
  mkdir -p "$MCP_DEST"
  cp -R "$MCP_SRC/agentic_context_mcp" "$MCP_DEST/agentic_context_mcp"
  cp "$MCP_SRC/pyproject.toml" "$MCP_DEST/pyproject.toml"
  cp "$MCP_SRC/README.md"      "$MCP_DEST/README.md"
  find "$MCP_DEST" -name '__pycache__' -o -name '.DS_Store' | xargs rm -rf 2>/dev/null || true

  command -v python3 >/dev/null || { echo "ERROR: python3 is required to set up the MCP server venv"; exit 1; }
  echo "• Creating venv and installing agentic_context_mcp"
  python3 -m venv "$MCP_DEST/.venv"
  "$MCP_DEST/.venv/bin/pip" install -q --upgrade pip
  "$MCP_DEST/.venv/bin/pip" install -q -e "$MCP_DEST"

  echo
  echo "MCP server installed at $MCP_DEST"
  echo "  Venv:  $MCP_DEST/.venv"
  echo "  Verify it runs standalone: $MCP_DEST/.venv/bin/python -m agentic_context_mcp.server"
  echo "  (should hang waiting on stdin — Ctrl-C to stop; that's correct with no client attached)"
  echo "  Next: wire it into a client's config (command = that venv's python, args = [-m, agentic_context_mcp.server, <root>])."
  echo "  See $MCP_DEST/README.md for the tool list, or https://github.com/${REPO_OWNER}/${REPO_NAME}/blob/${REF}/documents/MCP_SERVER_INSTALL.md for the full Claude Desktop walkthrough."
fi
INSTALL_OK=1
