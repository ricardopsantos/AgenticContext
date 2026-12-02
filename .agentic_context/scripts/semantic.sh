#!/usr/bin/env bash
# summary: Optional semantic search (R62): embeds each MEMORY finding's (or, with --knowledge, KNOWLEDGE doc's) index line with a local model and prints the nearest docs to a query; memory-find.sh --semantic merges it with keyword search. Run on demand, never at bootstrap.
# version: 3.8.0
# Usage: semantic.sh [--knowledge] [--all] [--top N] <query…>   (refreshes the vectors first, only for changed lines)
#        semantic.sh --build [--knowledge]                       (refresh the vectors only)
# Output: "<cosine>\t<TREE-relative path>" per hit, best first. Exit 2 when the model, llama-embedding or numpy is
# missing: semantic search is an extra, keyword search never depends on it.
# The vectors are derived and per machine: a file under ${XDG_CACHE_HOME:-~/.cache}/agentic-context/, never in the
# repo. A changed model name rebuilds them all (vectors of two models never mix).
# No service: llama-embedding runs as a command (one model load per call, ~0.1 s for a query).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TREE=MEMORY; ALL=0; TOP=50; BUILD=0
while [ $# -gt 0 ]; do
  case "$1" in
    --knowledge) TREE=KNOWLEDGE; ALL=1; shift ;; --all) ALL=1; shift ;; --build) BUILD=1; shift ;;
    --top) TOP=$2; shift 2 ;; --) shift; break ;; *) break ;;
  esac
done
[ "$BUILD" -eq 1 ] || [ $# -ge 1 ] || { echo "usage: semantic.sh [--knowledge] [--all] [--top N] <query…> | --build [--knowledge]" >&2; exit 2; }
MODEL="${AGENTIC_EMBED_MODEL:-$ROOT/models/bge-small-en-v1.5-f16.gguf}"   # shipped with the context (models/README.md)
# R64: the installer records where it put llama-embedding in models/.embed-bin (one path); then PATH, then ~/llama.cpp.
REC=""; [ -f "$ROOT/models/.embed-bin" ] && REC=$(head -n1 "$ROOT/models/.embed-bin")
BIN="${AGENTIC_EMBED_BIN:-${REC:-$(command -v llama-embedding 2>/dev/null || echo "$HOME/llama.cpp/build/bin/llama-embedding")}}"
[ -f "$MODEL" ] || { echo "semantic search off: no embedding model at $MODEL (set AGENTIC_EMBED_MODEL)" >&2; exit 2; }
[ -x "$BIN" ] || { echo "semantic search off: no llama-embedding at $BIN (set AGENTIC_EMBED_BIN)" >&2; exit 2; }
python3 -c 'import numpy' 2>/dev/null || { echo "semantic search off: python3 numpy is missing" >&2; exit 2; }
[ -f "$ROOT/$TREE/INDEX.full.md" ] || { echo "missing $ROOT/$TREE/INDEX.full.md — run scripts/rebuild-index.sh" >&2; exit 2; }
dir="${XDG_CACHE_HOME:-$HOME/.cache}/agentic-context"; mkdir -p "$dir"
key=$(printf '%s' "$(cd "$ROOT" && pwd -P)" | cksum | cut -d' ' -f1)
query="$*"
python3 - "$ROOT" "$TREE" "$ALL" "$TOP" "$BUILD" "$MODEL" "$BIN" "$dir/$key.$TREE.vec.npz" "$query" <<'PY'
import hashlib, json, os, re, subprocess, sys, tempfile
import numpy as np
root, tree, allslugs, top, build, model, binp, store, query = sys.argv[1:]
top, allslugs, build = int(top), allslugs == "1", build == "1"
SEP = "<#sep#>"
MAXC = 1200   # bge reads 512 tokens; a longer text aborted llama-embedding (GGML_ASSERT in get_rows)
QPREFIX = "Represent this sentence for searching relevant passages: "   # bge's query instruction

def docs():
    out = {}
    for l in open(os.path.join(root, tree, "INDEX.full.md"), encoding="utf-8", errors="replace"):
        if not l.startswith("- `"): continue
        p = l[3:].split("`", 1)[0]
        if p in out: continue
        t = re.sub(r" \(~[0-9.k]+ tok\)\s*$", "", l.rstrip("\n"))[2:]
        # The path's words carry meaning too (slug, topic in the file name): digits and punctuation are not.
        t = re.sub(r"[`_/.-]+|\b\d{8}\b|\b\d{6}\b", " ", t)
        out[p] = t[:MAXC]
    return out

def embed(texts):
    if not texts: return np.zeros((0, 384), dtype=np.float32)
    vecs = []
    for i in range(0, len(texts), 256):   # one model load per 256 texts keeps a full build bounded
        chunk = [t.replace(SEP, " ").replace("\n", " ") for t in texts[i:i + 256]]
        with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as f:
            f.write(SEP.join(chunk)); name = f.name
        cmd = [binp, "-m", model, "-f", name, "--embd-separator", SEP, "--embd-output-format", "array",
               "--pooling", "cls", "-c", "512", "-b", "512", "-ub", "512", "-t", str(max(1, (os.cpu_count() or 2) - 2))]
        try:
            # R77: llama-embedding can exit 0 with its output cut short (seen 1 run in 236), so an incomplete
            # answer is asked again, up to 3 times.
            for _attempt in range(3):
                r = subprocess.run(cmd, capture_output=True, text=True)
                if r.returncode != 0:
                    sys.exit("semantic search failed: llama-embedding exited %d: %s" % (r.returncode, r.stderr.strip().splitlines()[-1:] or ""))
                try: a = json.loads(r.stdout)
                except ValueError: a = None
                if a is not None and len(a) == len(chunk): break
            else:
                sys.exit("semantic search failed: llama-embedding gave incomplete output 3 times (%d texts)" % len(chunk))
        finally:
            os.unlink(name)
        vecs.append(np.asarray(a, dtype=np.float32))
    v = np.vstack(vecs); v /= np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-9)
    return v

d = docs()
paths = sorted(d)
hashes = [hashlib.sha256(d[p].encode()).hexdigest()[:16] for p in paths]
mname = os.path.basename(model)
old = {}
if os.path.exists(store):
    z = np.load(store, allow_pickle=False)
    if str(z["model"]) == mname:
        old = {(p, h): v for p, h, v in zip(z["paths"], z["hashes"], z["vecs"])}
need = [i for i, (p, h) in enumerate(zip(paths, hashes)) if (p, h) not in old]
if need or len(old) != len(paths):
    if len(need) > 20: print("(semantic: embedding %d changed docs, about %d s)" % (len(need), len(need) // 12 + 1), file=sys.stderr)
    new = embed([d[paths[i]] for i in need])
    got = dict(zip(need, new))
    vecs = np.vstack([got[i] if i in got else old[(paths[i], hashes[i])] for i in range(len(paths))]) if paths else np.zeros((0, 384), np.float32)
    tmp = store + ".%d.npz" % os.getpid()
    np.savez(tmp, model=np.array(mname), paths=np.array(paths), hashes=np.array(hashes), vecs=vecs)
    os.replace(tmp, store)
else:
    vecs = np.vstack([old[(p, h)] for p, h in zip(paths, hashes)]) if paths else np.zeros((0, 384), np.float32)
if build: sys.exit(0)

arch = set()
if not allslugs:
    try:
        for l in open(os.path.join(root, "MEMORY", "SLUGS.tsv"), encoding="utf-8"):
            s = l.rstrip("\n").split("\t")
            if len(s) > 1 and s[1].startswith("[ARCHIVE]"): arch.add(s[0])
    except FileNotFoundError: pass
q = embed([QPREFIX + query])[0]
sims = vecs @ q if len(paths) else np.zeros(0)
n = 0
for i in np.argsort(-sims):
    p = paths[i]
    if p.split("/", 1)[0] in arch: continue
    print("%.4f\t%s" % (sims[i], p)); n += 1
    if n >= top: break
PY
