# Docs RAG — functional-bedrock

Local retrieval over the official Minecraft Bedrock documentation and
samples plus the documentation of every runtime library in
`package.json`, so the agent answers Script API and library questions
from the docs instead of from memory. Qdrant holds the vectors;
Ollama embeds; search is hybrid (dense + BM25, RRF fusion) with int8
quantization.

## Sources (19: 5 Bedrock + 14 runtime libraries)

| Slug | Source | What is staged |
|---|---|---|
| `minecraft-creator` | MicrosoftDocs/minecraft-creator (CC BY 4.0) | `creator/ScriptAPI` (the @minecraft/server + server-ui reference), `creator/Documents` (addon + scripting guides), `creator/Reference/Content` (manifest/entity/block/item/Molang references), `creator/Commands` |
| `bedrock-samples` | Mojang/bedrock-samples (Minecraft EULA, local indexing only) | `metadata/json_schemas` + `metadata/script_modules` + README — structured schemas for validating manifests and components |
| `scripting-samples` | microsoft/minecraft-scripting-samples (MIT) | `ts-starter`, `custom-components`, `custom-commands`, `ts-starter-complete-cotta` — code included |
| `minecraft-samples` | microsoft/minecraft-samples (MIT) | `addon_starter` (start → complete tutorial) |
| `minecraft-server-types` | @minecraft/server 2.12.0 + @minecraft/server-ui 2.4.0 (MIT, npm) | The exact `index.d.ts` signatures for the pinned module versions |
| `effect-docs` | Effect-TS/website (local indexing only) | Full Effect v4 documentation (`apps/web/src/content/docs/v4`), matching effect 4.2.1 |
| `xstate-docs` | stately.ai llms-full (MIT) | Full XState v5 documentation as one Markdown file |
| `zod-docs` | zod.dev llms-full (MIT) | Full Zod 4 documentation as one Markdown file |
| `eta-docs` | eta.js.org llms (MIT) | Full Eta documentation plus the pinned type definitions |
| `colord-docs`, `croner-docs`, `flatted-docs`, `fuse-docs`, `immer-docs`, `lru-cache-docs`, `memoize-one-docs`, `mitt-docs`, `remeda-docs`, `yaml-docs` | npm, pinned to the `package.json` versions | README plus public type definitions — the whole API surface for libraries this size |

Library sources are pinned to the versions in `package.json`; bump
the registry URLs together with the dependency. The llms-full files
(xstate, zod) are unpinned upstream — re-ingest those sources after
bumping the library.

The registry is `docs/sources.json` — pinned refs and SHAs, validated
by `rag_sources.py check` on every build. Deliberate exclusions (with
reasons) live in its `excluded` list: the bedrock-samples HTML docs
(not served at the docs site; minecraft-creator covers them in
Markdown), the vanilla packs (thousands of JSON files — add the paths
locally to index them), PriorScriptAPI (legacy), the Editor samples,
and the beta script modules.

Staging rules: `.md`/`.rst`/`.txt` as-is (`.mdx` staged as `.md`), plus `.ts`/`.js`/`.json`
staged as `.txt` (`main.ts` → `main.ts.txt`) so samples and schemas
are searchable, not just their READMEs. Staged files and Qdrant
storage are gitignored build output under `docs/sources/` and
`docs/qdrant/` — never committed, re-downloaded from the pinned refs
on every build. Indexed content keeps its own license.

## First run

Run the **RAG: Build** task (or `bash .rag/build-rag.sh`). It:

1. Downloads the pinned Qdrant 1.20.2 binary (sha256-verified) into
   `$HOME/.functional-bedrock-rag/bin/` and starts it as a warm server
   on http://localhost:6333 (storage in `.rag/docs/qdrant/`).
2. Creates the Python venv at `$HOME/.functional-bedrock-rag/venv`
   with uv (from the devcontainer feature) and installs
   `qdrant-client` + `mcp`.
3. Finds Ollama (host.docker.internal, then localhost), pulls
   `nomic-embed-text` (~274 MB) if missing.
4. Recreates the `functional-bedrock-docs` collection (768-dim,
   int8 quantization, BM25 text index), then clones/fetches, stages,
   chunks (max 2000 chars), embeds and upserts each source.
5. Runs three verification searches (top score ≥ 0.3) and prints a
   summary. Qdrant stays running — queries hit the warm server.

The first run downloads everything and embeds the full corpus; expect
it to take a while. Progress prints at most one line every 5s per
source. Ollama must be running on the host.

## Rebuilds and refreshes

- Plain run: fresh deterministic build (collection recreated, every
  source re-ingested).
- `--resume`: keep the collection, skip sources already done.
- `--only <slug>`: re-ingest one source into the existing collection
  (the **RAG: Re-ingest one source** task). Use it after bumping a
  pin in `docs/sources.json` — e.g. new @minecraft/server types.
  Note: `--only` replaces that source's chunks by deterministic ID;
  files removed upstream leave stale chunks until the next full build.
- Stop Qdrant with `kill $(cat $HOME/.functional-bedrock-rag/qdrant.pid)`
  (only when the script started it). Restart it with the
  **RAG: Start Qdrant** task.

## Querying

- Agent: the `docs-rag` MCP server (`query-rag-mcp.py`, stdio,
  read-only) exposes `query_docs` + `get_doc` (~12000-char pages,
  `offset` to keep reading). Installed by the **MCP: Install Servers**
  task.
- Terminal: the **RAG: Query** task, or
  `$HOME/.functional-bedrock-rag/venv/bin/python .rag/query-rag.py "<question>"`.
- Search is hybrid: dense prefetch + BM25 `text` prefetch fused with
  RRF (k=2), int8 vectors with rescore (oversampling 2.0, hnsw_ef
  128). If the BM25 index is missing, `query_docs` falls back to
  dense-only and says so; create the index on a live collection with
  `.rag/ensure-bm25-index.py` (no re-ingest needed).
- Measure it: `.rag/eval-rag-hybrid.py --mode both` (20 queries, 10
  exact-name + 10 semantic, Recall@10/MRR dense vs hybrid). If
  exact-name Recall@10 does not rise, revert to dense-only.

## Files

- `build-rag.sh` — the build (see above).
- `rag_sources.py` — reads/validates `docs/sources.json`
  (`check` / `list` / `show <slug>`).
- `rag-ingest.py` — chunk + embed + upsert one staged dir.
- `rag_embed.py` — the embedder (Ollama / ONNX test path).
- `rag_search.py` — shared hybrid (dense + BM25, RRF) search.
- `query-rag.py` — CLI query.
- `query-rag-mcp.py` — the `docs-rag` MCP server (stdio,
  `query_docs` + `get_doc`).
- `ensure-bm25-index.py` — create the BM25 text index.
- `eval-rag-hybrid.py` — Recall@10/MRR, dense vs hybrid.
- `docs/sources.json` — the source registry.
- `docs/sources/` — staged docs (build output, gitignored).
- `docs/qdrant/` — Qdrant storage (gitignored, never committed).
- `requirements-rag.txt` — Python deps for the venv.
