#!/usr/bin/env bash
# .rag/build-rag.sh — build the functional-bedrock docs RAG in Qdrant.
#
# Downloads a pinned Qdrant 1.20.2 binary (sha256-verified), starts it
# as a warm server on http://localhost:6333, then for each source in
# .rag/docs/sources.json (19 sources: 5 official Bedrock — minecraft-
# creator docs, bedrock-samples metadata schemas, minecraft-scripting-
# samples, minecraft-samples, and the @minecraft/server + server-ui
# type definitions — plus the documentation of every runtime library
# in package.json):
#
#   clone sources at their pinned ref (sparse checkout limited to the
#   staged paths, so even the minecraft-creator monorepo stays small),
#   fetch sources from their URLs (raw text), stage doc and code files
#   (.md/.mdx/.rst/.txt, plus .ts/.js/.json staged as .txt so samples and
#   schemas are searchable) into .rag/docs/sources/<slug>/, chunk them
#   (ATX-header sections, max 2000 chars), embed them with Ollama
#   (nomic-embed-text, 768-dim, GPU) and upsert them into the
#   `functional-bedrock-docs` collection, one source at a time.
#
# Hybrid search: BM25+RRF on the chunk `text` payload (prefetch limit
# 20, RRF k=2 defaults), plus int8 scalar quantization (quantile 0.99,
# always_ram) with rescore in the query path (oversampling 2.0,
# hnsw_ef 128). Collection recreated on a plain build (fresh
# deterministic build, no partial state); --resume keeps it and skips
# sources already done; --only <slug> re-ingests a single source.
#
# It ends with three verification searches (top score >= 0.3).
#
# Data: Qdrant storage lives at .rag/docs/qdrant/ (gitignored, never
# committed) via QDRANT__STORAGE__STORAGE_PATH; the staged docs live at
# .rag/docs/sources/ (build output, gitignored — the build re-downloads
# them from the pinned refs; they are the MCP server's get_doc source).
# Python deps (qdrant-client, mcp) live in a uv-managed venv at
# $HOME/.functional-bedrock-rag/venv. uv comes from the devcontainer
# feature (ghcr.io/jsburckhardt/devcontainer-features/uv:1); the script
# requires it and does NOT install it — rebuild the devcontainer if uv
# is missing.
# Runs inside the functional-bedrock devcontainer. Do NOT run it
# without network access: the first run downloads Qdrant (~35 MB), all
# documentation sources, and (if missing) the Ollama embedding model
# (~274 MB, pulled from the Ollama server).
#
# TESTING OVERRIDE (not the production path): RAG_EMBEDDER=onnx uses a
# local all-MiniLM-L6-v2 ONNX model (384-dim, CPU) instead of Ollama, so
# the Qdrant + chunking + staging path can be smoke-tested on a machine
# without Ollama. It needs the Xenova model files in
# ~/.cache/huggingface and installs onnxruntime + tokenizers + numpy
# into the uv-managed venv.
set -uo pipefail

# ---------------------------------------------------------------- config ---
QDRANT_VERSION="1.20.2"
QDRANT_TARBALL_URL="https://github.com/qdrant/qdrant/releases/download/v1.20.2/qdrant-x86_64-unknown-linux-musl.tar.gz"
QDRANT_TARBALL_SHA256="7c3e956b97830a9faa6391540330380c2fa4aa2f92df99bd8d1880a703b922af"
# musl static build: no glibc requirement (the GNU build needs glibc 2.43).
# Tarball contains a single top-level `qdrant` binary. Qdrant publishes
# no .sha256 file for this asset; the hash above is the sha256 of the
# v1.20.2 release download measured 2026-11-29. Re-runs verify the
# download against it.
QDRANT_URL="${QDRANT_URL:-http://localhost:6333}"
COLLECTION="functional-bedrock-docs"

OLLAMA_MODEL="nomic-embed-text"   # 768-dim, GPU-accelerated via Ollama
# Ollama runs on the host; from inside the devcontainer it is reachable
# at host.docker.internal, with localhost as fallback.
OLLAMA_URLS=("${OLLAMA_URL:-}" "http://host.docker.internal:11434" "http://localhost:11434")
OLLAMA_URL=""

EMBEDDER="${RAG_EMBEDDER:-ollama}"  # ollama (production) | onnx (testing only)
if [ "$EMBEDDER" = "onnx" ]; then EMBED_DIMS=384; else EMBED_DIMS=768; fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCES_JSON="$SCRIPT_DIR/docs/sources.json"
# The staged docs and Qdrant storage live in the repo as gitignored
# build output.
STAGE_DIR="$REPO_ROOT/.rag/docs/sources"
QDRANT_DATA="$REPO_ROOT/.rag/docs/qdrant"
RAG_DIR="${RAG_DIR:-$HOME/.functional-bedrock-rag}"
QDRANT_BIN_DIR="$RAG_DIR/bin"
QDRANT_BIN="$QDRANT_BIN_DIR/qdrant"
VENV="$RAG_DIR/venv"
UV=""
STATE_DIR="$RAG_DIR/state"
LOG_DIR="$RAG_DIR/logs"
export PATH="$HOME/.local/bin:$PATH"
# qdrant-client (httpx) breaks on bracketed IPv6 entries in NO_PROXY
# (PoC gotcha: `Invalid port: ':1]'`). Keep proxy bypass minimal.
export NO_PROXY=localhost,127.0.0.1
export no_proxy=localhost,127.0.0.1

RESUME=0
ONLY=""
FORCE=0
FAILED_COUNT=0
RAN_ANYTHING=0
PY="python3"

# Sources come from the registry, not from this script:
# .rag/docs/sources.json (read via .rag/rag_sources.py).
# Space-joined on one line: the --only validation below matches
# " <slug> " against it, which newline-separated slugs never satisfy.
SOURCES_LIST="$(python3 "$SCRIPT_DIR/rag_sources.py" "$SOURCES_JSON" list 2>/dev/null | tr '\n' ' ' || true)"
if [ -z "$SOURCES_LIST" ]; then
  echo "ERROR: could not read sources from $SOURCES_JSON (see .rag/rag_sources.py)" >&2
  exit 1
fi

mkdir -p "$STATE_DIR" "$LOG_DIR"
LOG_FILE="$LOG_DIR/build-rag-$(date -u +%Y%m%d-%H%M%S).log"
: > "$LOG_FILE"

# -------------------------------------------------------------- helpers ---
log() {
  local msg="[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*"
  echo "$msg" | tee -a "$LOG_FILE"
}

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    log "ERROR: required tool missing: $1"
    exit 1
  fi
}

done_ok() { [ -f "$STATE_DIR/done-$1" ]; }

run_source() {
  # run_source <slug> <function...>: skip if done, else run, mark done on success.
  local slug="$1"; shift
  if done_ok "$slug" && [ "$FORCE" -eq 0 ]; then
    log "[$slug] already done (skip; use --resume to redo, or a plain run for a fresh build)"
    return 0
  fi
  log "=== [$slug] start ==="
  RAN_ANYTHING=1
  if "$@"; then
    touch "$STATE_DIR/done-$slug"
    log "=== [$slug] done ==="
    return 0
  fi
  log "=== [$slug] FAILED (see $LOG_FILE) ==="
  echo "$slug" >> "$STATE_DIR/failed.log"
  FAILED_COUNT=$((FAILED_COUNT + 1))
  return 1
}

# --- Qdrant install: pinned v1.20.2 musl static binary, sha256-verified.
install_qdrant() {
  if [ -x "$QDRANT_BIN" ] && [ "$("$QDRANT_BIN" --version 2>/dev/null | awk '{print $2}')" = "$QDRANT_VERSION" ]; then
    log "qdrant $QDRANT_VERSION already installed at $QDRANT_BIN"
    return 0
  fi
  log "installing qdrant $QDRANT_VERSION ..."
  local tmp
  tmp=$(mktemp -d)
  curl -fsSL --retry 2 --max-time 300 -o "$tmp/qdrant.tar.gz" "$QDRANT_TARBALL_URL" || {
    log "ERROR: download failed: $QDRANT_TARBALL_URL"; rm -rf "$tmp"; return 1; }
  ( cd "$tmp" && echo "$QDRANT_TARBALL_SHA256  qdrant.tar.gz" | sha256sum -c - ) >>"$LOG_FILE" 2>&1 || {
    log "ERROR: sha256 mismatch for qdrant $QDRANT_VERSION"; rm -rf "$tmp"; return 1; }
  tar xzf "$tmp/qdrant.tar.gz" -C "$tmp" || { log "ERROR: extract failed"; rm -rf "$tmp"; return 1; }
  mkdir -p "$QDRANT_BIN_DIR"
  cp "$tmp/qdrant" "$QDRANT_BIN"
  chmod +x "$QDRANT_BIN"
  rm -rf "$tmp"
  [ "$("$QDRANT_BIN" --version 2>/dev/null | awk '{print $2}')" = "$QDRANT_VERSION" ] || {
    log "ERROR: installed qdrant does not report $QDRANT_VERSION"; return 1; }
  log "qdrant $QDRANT_VERSION installed"
  return 0
}

qdrant_ready() {
  curl -fsS --max-time 3 "$QDRANT_URL/readyz" >/dev/null 2>&1 || \
    curl -fsS --max-time 3 "$QDRANT_URL/" >/dev/null 2>&1
}

# --- Qdrant server: reuse one already listening on 6333, else start our
# own in the background (data under $QDRANT_DATA, i.e. .rag/docs/qdrant/).
# It is left running at the end on purpose — queries hit the warm
# server. PID is recorded in $RAG_DIR/qdrant.pid when this script
# started it.
ensure_qdrant() {
  if qdrant_ready; then
    log "qdrant already listening at $QDRANT_URL (reusing it; leaving it running)"
    return 0
  fi
  log "starting qdrant $QDRANT_VERSION (data: $QDRANT_DATA) ..."
  mkdir -p "$QDRANT_DATA"
  QDRANT__STORAGE__STORAGE_PATH="$QDRANT_DATA" nohup "$QDRANT_BIN" > "$LOG_DIR/qdrant.log" 2>&1 &
  echo $! > "$RAG_DIR/qdrant.pid"
  local i
  for i in $(seq 1 60); do
    if qdrant_ready; then
      log "qdrant up at $QDRANT_URL (pid $(cat "$RAG_DIR/qdrant.pid"))"
      return 0
    fi
    sleep 1
  done
  log "ERROR: qdrant did not become ready in 60s (see $LOG_DIR/qdrant.log)"
  return 1
}

# --- uv: required from the devcontainer feature
# (ghcr.io/jsburckhardt/devcontainer-features/uv:1).
# The script does NOT install uv itself — the user is not root, so
# installing it here is not an option. If uv is missing, rebuild the
# devcontainer and re-run this script.
ensure_uv() {
  if command -v uv >/dev/null 2>&1; then
    UV="uv"
    log "uv found: $(uv --version 2>/dev/null | head -n 1)"
    return 0
  fi
  log "ERROR: uv is not installed."
  log "ERROR: uv comes from the devcontainer feature —"
  log "ERROR: rebuild the devcontainer and re-run this script."
  return 1
}

# --- Python deps: a uv-managed venv under $RAG_DIR (qdrant-client for
# the ingest / query helpers, mcp for the .rag/query-rag-mcp.py MCP
# server; plus onnxruntime + tokenizers + numpy only for the
# RAG_EMBEDDER=onnx test path). Dep-install failures print the tool
# output instead of hiding it in the log.
ensure_python_deps() {
  local reqs="qdrant-client mcp"
  [ "$EMBEDDER" = "onnx" ] && reqs="$reqs onnxruntime tokenizers numpy"
  if [ -x "$VENV/bin/python" ]; then
    PY="$VENV/bin/python"
  elif "$UV" venv "$VENV" >"$LOG_DIR/.uv-venv.out" 2>&1; then
    PY="$VENV/bin/python"
  else
    log "ERROR: uv venv failed — output:"
    tee -a "$LOG_FILE" < "$LOG_DIR/.uv-venv.out"
    return 1
  fi
  log "installing python deps ($reqs) ..."
  # shellcheck disable=SC2086
  if ! "$UV" pip install --python "$PY" $reqs >"$LOG_DIR/.uv-pip.out" 2>&1; then
    log "ERROR: uv pip install failed ($reqs) — output:"
    tee -a "$LOG_FILE" < "$LOG_DIR/.uv-pip.out"
    return 1
  fi
  return 0
}

# --- Ollama: find a reachable server, ensure the embedding model is
# present (pull it if missing). Skipped for RAG_EMBEDDER=onnx.
ensure_ollama() {
  local u
  for u in "${OLLAMA_URLS[@]}"; do
    [ -n "$u" ] || continue
    if curl -fsS --max-time 5 "$u/api/tags" >/dev/null 2>&1; then
      OLLAMA_URL="$u"
      break
    fi
  done
  if [ -z "$OLLAMA_URL" ]; then
    log "ERROR: no Ollama server reachable (tried: host.docker.internal:11434, localhost:11434)."
    log "ERROR: Ollama must be running on the host. Override with OLLAMA_URL=http://host:11434"
    return 1
  fi
  log "ollama reachable at $OLLAMA_URL"
  if curl -fsS --max-time 10 "$OLLAMA_URL/api/tags" 2>>"$LOG_FILE" | grep -q "$OLLAMA_MODEL"; then
    log "ollama model $OLLAMA_MODEL already present"
    return 0
  fi
  log "pulling ollama model $OLLAMA_MODEL (~274 MB) ..."
  if ! curl -fsSL --max-time 900 -X POST "$OLLAMA_URL/api/pull" \
      -H 'Content-Type: application/json' \
      -d "{\"model\":\"$OLLAMA_MODEL\",\"stream\":false}" 2>>"$LOG_FILE" | grep -q '"status":"success"'; then
    log "ERROR: ollama pull failed for $OLLAMA_MODEL"
    return 1
  fi
  log "ollama model $OLLAMA_MODEL ready"
  return 0
}

# --- Collection: recreate it (wipe-before-generate). Called at start
# unless --resume or --only.
reset_collection() {
  log "recreating collection $COLLECTION (fresh build; $EMBED_DIMS-dim $EMBEDDER embeddings) ..."
  curl -fsS --max-time 30 -X DELETE "$QDRANT_URL/collections/$COLLECTION" >>"$LOG_FILE" 2>&1 || true
  local code
  code=$(curl -sS --max-time 30 -o "$LOG_DIR/.curl-out" -w "%{http_code}" -X PUT \
    "$QDRANT_URL/collections/$COLLECTION" -H 'Content-Type: application/json' \
    -d "{\"vectors\":{\"size\":$EMBED_DIMS,\"distance\":\"Cosine\"},\"quantization_config\":{\"scalar\":{\"type\":\"int8\",\"quantile\":0.99,\"always_ram\":true}}}") || {
    log "ERROR: collection create request failed"; return 1; }
  [ "$code" = "200" ] || { log "ERROR: collection create returned HTTP $code"; return 1; }
  # Qdrant silently ignores unknown fields (e.g. `vectors_config` instead
  # of `vectors`) and creates a vector-less collection that still returns
  # 200 — verify the vectors config actually landed.
  if ! curl -fsS --max-time 30 "$QDRANT_URL/collections/$COLLECTION" 2>>"$LOG_FILE" | \
      python3 -c "import json,sys; cfg=json.load(sys.stdin)['result']['config']; v=cfg['params']['vectors']; q=cfg.get('quantization_config'); exit(0 if v and q else 1)"; then
    log "ERROR: collection $COLLECTION has no vectors or quantization config after create"
    return 1
  fi
  # BM25 full-text index on the chunk `text` payload (hybrid search).
  # No re-ingest for existing collections — run
  # .rag/ensure-bm25-index.py; a fresh build creates it here.
  if ! "$PY" "$SCRIPT_DIR/ensure-bm25-index.py" \
      --collection "$COLLECTION" --qdrant-url "$QDRANT_URL" >>"$LOG_FILE" 2>&1; then
    log "ERROR: BM25 index creation failed — see $LOG_FILE"
    return 1
  fi
  log "collection $COLLECTION ready"
  return 0
}

# --- ingest one staging dir into Qdrant via .rag/rag-ingest.py.
ingest_stage() {
  local slug="$1" dir="$2"
  log "ingest stage $slug: $dir (embedding with $EMBEDDER — this may take a while; progress follows below)"
  "$PY" "$SCRIPT_DIR/rag-ingest.py" --source-dir "$dir" --source-slug "$slug" \
    --collection "$COLLECTION" --qdrant-url "$QDRANT_URL" \
    --embedder "$EMBEDDER" --ollama-url "$OLLAMA_URL" --ollama-model "$OLLAMA_MODEL" \
    2>&1 | tee -a "$LOG_FILE" || { log "ERROR: ingest failed for $slug"; return 1; }
  log "ingest stage $slug OK"
  return 0
}

# --- HTML -> text: python3 stdlib if present (strips script/style, nav/aside
# sidebars, keeps headings/paragraph breaks), plain sed fallback otherwise.
# No extra dependency: the devcontainer has python3, but the script must not
# depend on it. nav/aside are skipped with a depth counter so a docs sidebar
# (same on every page) does not pollute the index with hundreds of copies.
html_to_text() {
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import sys, html
from html.parser import HTMLParser
class T(HTMLParser):
    def __init__(self):
        super().__init__()
        self.out = []
        self.skip_depth = 0
    def handle_starttag(self, tag, attrs):
        if tag in ("script", "style", "noscript", "nav", "aside"):
            self.skip_depth += 1
        elif not self.skip_depth and tag in ("p", "div", "section", "article", "h1", "h2", "h3",
                     "h4", "h5", "h6", "li", "tr", "pre", "br"):
            self.out.append("\n")
    def handle_endtag(self, tag):
        if tag in ("script", "style", "noscript", "nav", "aside"):
            self.skip_depth = max(0, self.skip_depth - 1)
        elif not self.skip_depth and tag in ("p", "div", "section", "article", "h1", "h2", "h3",
                     "h4", "h5", "h6", "li", "tr", "pre"):
            self.out.append("\n")
    def handle_data(self, d):
        if not self.skip_depth:
            self.out.append(d)
p = T()
p.feed(sys.stdin.read())
txt = html.unescape("".join(p.out))
lines = [" ".join(l.split()) for l in txt.splitlines()]
print("\n".join(l for l in lines if l))
'
  else
    sed -e 's/<[^>]*>/ /g' -e 's/&nbsp;/ /g' -e 's/&amp;/\&/g' \
        -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&quot;/"/g' \
        -e "s/&#39;/'/g" -e 's/  */ /g' | grep -v '^[[:space:]]*$'
  fi
}

# --- fetch a docs web page as plain text into <out>. Full page text is
# ingested; the ingest step chunks it. Returns 1 (warn, not fatal) on
# fetch failure — the caller (fetch_all) skips that page and continues
# with the rest.
fetch_text() {
  local url="$1" out="$2"
  local tmp="${out}.html"
  log "fetch $url"
  if ! curl -fsSL --retry 2 --max-time 120 -o "$tmp" "$url" 2>>"$LOG_FILE"; then
    log "WARN: fetch failed: $url (skipping)"
    rm -f "$tmp"
    return 1
  fi
  html_to_text < "$tmp" > "$out"
  rm -f "$tmp"
  local bytes
  bytes=$(wc -c < "$out")
  if [ "$bytes" -lt 1024 ]; then
    log "WARN: fetched page suspiciously small ($bytes bytes): $url (skipping)"
    rm -f "$out"
    return 1
  fi
  log "fetched $out ($bytes bytes)"
  return 0
}

# --- fetch a raw text/Markdown file (e.g. the @minecraft/server
# index.d.ts from the npm package) as-is into <out>. Returns 1 (warn,
# not fatal) on fetch failure, same as fetch_text.
fetch_md() {
  local url="$1" out="$2"
  log "fetch $url"
  if ! curl -fsSL --retry 2 --max-time 120 -o "$out" "$url" 2>>"$LOG_FILE"; then
    log "WARN: fetch failed: $url (skipping)"
    rm -f "$out"
    return 1
  fi
  local bytes
  bytes=$(wc -c < "$out")
  if [ "$bytes" -lt 1024 ]; then
    log "WARN: fetched page suspiciously small ($bytes bytes): $url (skipping)"
    rm -f "$out"
    return 1
  fi
  log "fetched $out ($bytes bytes)"
  return 0
}

# --- clone a repo at a pinned ref (full SHA or tag) into a temp dir,
# with a sparse checkout limited to the listed paths (the "paths" of
# the registry entry). Blobless clone (blob:none, no checkout), then
# sparse-checkout set, then checkout the ref — only the staged paths
# ever materialize, so even the minecraft-creator monorepo stays small.
# NOTE: short SHAs do NOT work as refs (GitHub: "couldn't find remote
# ref") — always use full SHAs (the registry pins them).
clone_at() {
  local url="$1" dir="$2" ref="$3"; shift 3
  # Remaining args are the sparse-checkout paths.
  log "clone $url @ $ref -> $dir (sparse: $*)"
  rm -rf "$dir"
  git clone --filter=blob:none --no-checkout --quiet "$url" "$dir" 2>>"$LOG_FILE" || {
    log "ERROR: clone failed: $url"; return 1; }
  git -C "$dir" sparse-checkout set --no-cone "$@" 2>>"$LOG_FILE" || {
    log "ERROR: sparse-checkout failed in $dir"; rm -rf "$dir"; return 1; }
  git -C "$dir" checkout --quiet "$ref" 2>>"$LOG_FILE" || {
    log "ERROR: checkout $ref failed in $dir"; rm -rf "$dir"; return 1; }
  return 0
}

# --- stage doc and code files only, never whole repo checkouts:
# .md/.rst/.txt as-is (.rst copied as .txt, .mdx copied as .md), plus
# .ts/.js/.json staged
# as .txt (main.ts -> main.ts.txt, manifest.json -> manifest.json.txt)
# so the official samples and schemas are searchable, not just their
# READMEs. stage_paths <repo-dir> <stage-dir> <path...>: each listed
# path is a repo-relative dir (staged recursively) or file. Paths are
# preserved relative to the repo root under the stage dir, so a
# query_docs hit's "file" still shows where the doc came from.
stage_paths() {
  local src="$1" stage="$2"; shift 2
  mkdir -p "$stage"
  local p
  for p in "$@"; do
    if [ -d "$src/$p" ]; then
      ( cd "$src/$p" && find . -type f \( -name '*.md' -o -name '*.mdx' -o -name '*.rst' -o -name '*.txt' \
          -o -name '*.ts' -o -name '*.js' -o -name '*.json' \) | sort ) | \
      while IFS= read -r rel; do
        rel=${rel#./}
        case "$rel" in
          *.mdx)            dest="${rel%.mdx}.md" ;;
          *.rst)            dest="${rel%.rst}.txt" ;;
          *.ts|*.js|*.json) dest="$rel.txt" ;;
          *)                dest="$rel" ;;
        esac
        mkdir -p "$stage/$p/$(dirname "$dest")"
        cp "$src/$p/$rel" "$stage/$p/$dest"
      done
    elif [ -f "$src/$p" ]; then
      case "$p" in
        *.md|*.txt)       mkdir -p "$stage/$(dirname "$p")"; cp "$src/$p" "$stage/$p" ;;
        *.mdx)            mkdir -p "$stage/$(dirname "$p")"; cp "$src/$p" "$stage/${p%.mdx}.md" ;;
        *.rst)            mkdir -p "$stage/$(dirname "$p")"; cp "$src/$p" "$stage/${p%.rst}.txt" ;;
        *.ts|*.js|*.json) mkdir -p "$stage/$(dirname "$p")"; cp "$src/$p" "$stage/$p.txt" ;;
        *)                log "WARN: staged path $p is not a doc/code file (skipping)" ;;
      esac
    else
      log "WARN: staged path $p not found in the clone (skipping)"
    fi
  done
  log "staged $stage: $(find "$stage" -type f | wc -l) files"
}

# --- fetch every entry of a source's fetches list into <stage-dir>.
# Each entry is "url|file|format" (format html -> fetch_text, md ->
# fetch_md). A single page failing does NOT fail the source — it is
# skipped with a warning; the source fails only if NOTHING staged.
fetch_all() {
  local stage="$1"; shift
  mkdir -p "$stage"
  local ok=0 entry url rest file fmt
  for entry in "$@"; do
    url="${entry%%|*}"; rest="${entry#*|}"; file="${rest%%|*}"; fmt="${rest##*|}"
    if [ "$fmt" = "md" ]; then
      fetch_md "$url" "$stage/$file" && ok=$((ok + 1)) || true
    else
      fetch_text "$url" "$stage/$file" && ok=$((ok + 1)) || true
    fi
  done
  if [ "$ok" -eq 0 ]; then
    log "ERROR: all fetches failed for this source (nothing staged)"
    return 1
  fi
  log "fetched $ok page(s) into $stage"
  return 0
}

# --- run one registry source end to end: stage then ingest.
# run_source_for_slug <slug>: reads the entry from sources.json
# (repo/ref/kind/paths/fetches), clones to a temp dir for clone/mixed
# kinds (deleted afterwards — never committed), fetches for
# fetch/fetch_md/mixed kinds, then ingests the staged dir.
run_source_for_slug() {
  local slug="$1"
  local stage="$STAGE_DIR/$slug"
  # shellcheck disable=SC1090
  eval "$(python3 "$SCRIPT_DIR/rag_sources.py" "$SOURCES_JSON" show "$slug")"
  # SRC_NAME SRC_REPO SRC_REF SRC_SHA SRC_KIND SRC_PATHS SRC_FETCHES
  rm -rf "$stage"
  case "$SRC_KIND" in
    clone|mixed)
      local tmp_clone
      tmp_clone=$(mktemp -d)
      # shellcheck disable=SC2086
      if ! clone_at "$SRC_REPO" "$tmp_clone" "$SRC_REF" $SRC_PATHS; then
        rm -rf "$tmp_clone"
        return 1
      fi
      # shellcheck disable=SC2086
      stage_paths "$tmp_clone" "$stage" $SRC_PATHS
      rm -rf "$tmp_clone"
      ;;
    fetch|fetch_md)
      ;;
    *)
      log "ERROR: [$slug] unknown kind $SRC_KIND in $SOURCES_JSON"
      return 1
      ;;
  esac
  case "$SRC_KIND" in
    fetch|fetch_md|mixed)
      # shellcheck disable=SC2086
      fetch_all "$stage" $SRC_FETCHES || return 1
      ;;
  esac
  # Never ingest an empty stage dir (e.g. all staged paths missing from
  # the clone) — that would silently register a source with zero points.
  if [ -z "$(find "$stage" -type f | head -n 1)" ]; then
    log "ERROR: [$slug] nothing staged (empty $stage)"
    return 1
  fi
  ingest_stage "$slug" "$stage" || return 1
  return 0
}

# --------------------------------------------------------- verification ---
verify_retrieval() {
  # verify_retrieval <query>: PASS if the top hit scores >= 0.3 (PoC top
  # hits were 0.50-0.60; 0.3 is a lenient floor for "something relevant").
  local query="$1"
  log "verify search: $query"
  local out
  out=$("$PY" "$SCRIPT_DIR/query-rag.py" "$query" --collection "$COLLECTION" \
    --qdrant-url "$QDRANT_URL" --embedder "$EMBEDDER" \
    --ollama-url "$OLLAMA_URL" --ollama-model "$OLLAMA_MODEL" \
    --top 3 --repeat 1 2>&1) || { log "FAIL: search error for: $query"; return 1; }
  echo "$out" | tee -a "$LOG_FILE" | head -40
  local top
  top=$(echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d['top_hits'][0]['score'] if d.get('top_hits') else 0)" 2>/dev/null || echo 0)
  if python3 -c "exit(0 if float('$top') >= 0.3 else 1)" 2>/dev/null; then
    log "verify OK: top score $top"
    return 0
  fi
  log "FAIL: top score $top < 0.3 for: $query"
  return 1
}

collection_stats() {
  log "collection stats:"
  curl -fsS --max-time 30 "$QDRANT_URL/collections/$COLLECTION" 2>>"$LOG_FILE" | \
    python3 -c "import json,sys; d=json.load(sys.stdin)['result']; print('points:', d.get('points_count'), '| vectors:', d.get('vectors_count'), '| status:', d.get('status'))" | tee -a "$LOG_FILE"
}

# ----------------------------------------------------------------- main ---
usage() {
  cat <<EOF
Usage: bash .rag/build-rag.sh [--resume] [--only <slug>] [--force] [--onnx] [--help]

Builds the functional-bedrock documentation RAG in Qdrant at
.rag/docs/qdrant/ (override the data dir with RAG_DIR for the
binary/venv/state/logs only — the collection data always lives in
the repo), collection \`functional-bedrock-docs\`, server on
http://localhost:6333. Sources come from .rag/docs/sources.json
(19 sources: 5 official Bedrock + 14 runtime libraries).

  --resume      Keep the existing collection and skip sources already
                done (default is a fresh build: recreate the collection
                and re-ingest everything).
  --only <slug> Re-ingest a single source into the existing collection
                (no wipe). Slug must be one of:
                $(echo "$SOURCES_LIST" | tr '\n' ' ' | fold -s -w 70 | sed 's/^/                /')
  --force       Accepted for compatibility; a plain run already rebuilds
                everything. Use --resume to keep state instead.
  --onnx        Use the ONNX test embedder (384-dim, CPU) instead of
                Ollama. Testing only — not the production path.
  --ollama      Use Ollama embeddings (the default).
  --help        Show this help.

Expected duration: unmeasured for the full corpus; embeddings run on
Ollama (GPU). Run in the background:
  nohup bash .rag/build-rag.sh > /tmp/build-rag.out 2>&1 &
EOF
}

main() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --resume) RESUME=1; shift ;;
      --only)
        ONLY="$2"
        case " $SOURCES_LIST " in *" $ONLY "*) ;; *) log "ERROR: unknown source slug: $ONLY"; usage; exit 1;; esac
        shift 2 ;;
      --force) FORCE=1; log "NOTE: --force is now the default (plain runs rebuild everything); use --resume to keep state"; shift ;;
      --onnx) EMBEDDER="onnx"; EMBED_DIMS=384; shift ;;
      --ollama) EMBEDDER="ollama"; EMBED_DIMS=768; shift ;;
      --help|-h) usage; exit 0 ;;
      *) log "ERROR: unknown argument: $1"; usage; exit 1 ;;
    esac
  done

  log "build-rag start (qdrant $QDRANT_VERSION, embedder=$EMBEDDER ${EMBED_DIMS}-dim, RAG_DIR=$RAG_DIR, resume=$RESUME, only=${ONLY:-all})"
  need git; need curl; need tar; need sha256sum; need python3

  # The registry is the single source of truth — fail loudly on drift.
  python3 "$SCRIPT_DIR/rag_sources.py" "$SOURCES_JSON" check >>"$LOG_FILE" 2>&1 || {
    log "FATAL: $SOURCES_JSON failed validation (see $LOG_FILE)"; exit 1; }

  install_qdrant || { log "FATAL: qdrant install failed"; exit 1; }
  ensure_qdrant || { log "FATAL: qdrant start failed"; exit 1; }
  ensure_uv || { log "FATAL: uv setup failed"; exit 1; }
  ensure_python_deps || { log "FATAL: python deps failed"; exit 1; }
  if [ "$EMBEDDER" = "ollama" ]; then
    ensure_ollama || { log "FATAL: ollama setup failed"; exit 1; }
  else
    log "ONNX test embedder (384-dim, CPU) — testing only, not the production path"
  fi

  # Fresh build: wipe the collection and the done markers. --resume keeps
  # both; --only clears just that source's marker.
  if [ "$RESUME" -eq 0 ] && [ -z "$ONLY" ]; then
    reset_collection || { log "FATAL: collection reset failed"; exit 1; }
    rm -f "$STATE_DIR"/done-*
  elif [ -n "$ONLY" ]; then
    rm -f "$STATE_DIR/done-$ONLY"
  fi

  mkdir -p "$STAGE_DIR" "$QDRANT_DATA"
  # The summary reports this run's failures only; a stale failed.log
  # from an earlier run would list slugs that have since succeeded.
  rm -f "$STATE_DIR/failed.log"

  if [ -n "$ONLY" ]; then
    run_source "$ONLY" run_source_for_slug "$ONLY" || true
  else
    local slug
    for slug in $SOURCES_LIST; do
      run_source "$slug" run_source_for_slug "$slug" || true
    done
  fi

  collection_stats

  # Verification: three searches. With --only, only the probe for that
  # source runs (other probes would fail on a partial collection).
  log "verification searches ..."
  local probes=(
    "how to show a form to a player with ActionFormData|minecraft-creator"
    "custom block component onPlayerInteract|scripting-samples"
    "behavior pack manifest min_engine_version dependencies|minecraft-creator"
  )
  local entry q slug
  for entry in "${probes[@]}"; do
    q="${entry%%|*}"; slug="${entry##*|}"
    if [ -n "$ONLY" ] && [ "$ONLY" != "$slug" ]; then continue; fi
    verify_retrieval "$q" || FAILED_COUNT=$((FAILED_COUNT + 1))
  done

  log "================ build-rag summary ================"
  log "collection: $COLLECTION at $QDRANT_URL"
  log "data dir:   $QDRANT_DATA"
  log "staged docs: $STAGE_DIR (build output, gitignored; the get_doc source)"
  log "log file:   $LOG_FILE"
  log "failed sources/steps: $FAILED_COUNT"
  [ -f "$STATE_DIR/failed.log" ] && log "failed slugs: $(tr '\n' ' ' < "$STATE_DIR/failed.log")"
  log "query it: $PY .rag/query-rag.py \"<your question>\""
  log "or through the docs-rag MCP server (.rag/query-rag-mcp.py, stdio, read-only)"
  log "qdrant stays running (warm server); stop it with: kill \$(cat $RAG_DIR/qdrant.pid)"
  if [ "$FAILED_COUNT" -eq 0 ]; then
    log "build-rag DONE (all sources ingested, verification passed)"
    exit 0
  fi
  log "build-rag DONE WITH FAILURES ($FAILED_COUNT) — re-run with --resume to continue; done sources are skipped"
  exit 1
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
