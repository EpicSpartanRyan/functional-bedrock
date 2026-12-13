# AGENTS.md — functional-bedrock

TypeScript template for Minecraft Bedrock addons. Minimal: one
behavior pack, one resource pack, one bundled `main.js`, and nothing
the user did not ask for.

## Environment

- VS Code in the devcontainer (Node 22, uv, Python 3.12, Starship).
  The container user is `node` (non-root); on creation the
  postCreateCommand fixes bind-mount ownership (Windows hosts show
  files as root), sets `core.fileMode false` (Windows mounts
  everything executable) and installs dependencies (`npm ci`), so
  the working tree starts clean. Everything else runs through
  VS Code tasks — no manual commands for the user.
- Cline (`saoudrizwan.claude-dev`) is the coding agent.
- Cline talks to local Ollama at `http://host.docker.internal:11434`
  inside the container, not `localhost`.
- Plan and Act model: `mellum-cline`.
- Local deploy runs in the devcontainer against the bind-mounted
  `com.mojang` folder (`/mnt/com.mojang`, the Windows GDK install at
  `%APPDATA%\Minecraft Bedrock\Users\Shared\games\com.mojang` on the
  host — NOT the old UWP path under `%LOCALAPPDATA%\Packages\...`,
  which may still exist but the GDK game does not read;
  `CUSTOM_DEPLOYMENT_PATH` in `.env` points there and
  `MINECRAFT_PRODUCT="Custom"` — core-build-tasks only honors the
  custom path under the `Custom` product, the named products
  resolve Windows app-data paths that do not exist in the
  container). The watch polls (`CHOKIDAR_USEPOLLING`, set in
  `just.config.ts`): inotify events do not cross the Windows bind
  mount reliably, so an event-based watch sits silent. F5 ("Debug
  with Minecraft") starts the local-deploy watch as a background
  task and proceeds after the first deploy; the watch outlives the
  debug session. In-game debugging
  attaches to the running game on port 19144. Build, test, lint,
  package and the RAG run in the container.
- Named volumes keep `/home/node/.functional-bedrock-rag` (RAG venv,
  Qdrant binary, logs) and `/home/node/.cline` (Cline provider and
  MCP settings) across container rebuilds; postCreate chowns them to
  `node` because fresh volumes mount root-owned.

## Agent skills

- Skills live in `./.agents/skills/`, installed from the committed
  `skills-lock.json` (13 skills). `.agents/` is gitignored. Restore
  with `npx skills install`, or the "Skills and MCP Servers: Install"
  task.
- The 13 skills: `functional-core-imperative-shell` (the architecture
  skill, see below); `ub-mode` (the working discipline, see below);
  `tdd`, `diagnosing-bugs`, `code-review`, `implement`;
  `verification-before-completion`, `writing-plans`;
  `investigate-first`, `caveman-commit`, `caveman-review`;
  `qdrant-clients-sdk`, `qdrant-deployment-options`.

## Working discipline: ub-mode

- `ub-mode` (unclebob) is the umbrella discipline for writing or
  changing code: First Make it Work, Then Make it Right, Practice.
  It absorbed `safe-refactor` and `surgical-patch`, which were
  removed; `tdd`, `diagnosing-bugs` and `code-review` stay for the
  depth ub-mode only states briefly.
- Two local overrides win over ub-mode's Practice section: commits
  follow this repo's flow (the user decides when work is committed
  and pushed; small ordered commits still apply), and the action log
  is reported once, at the end of the task.
- Deterministic gates, via the "Quality: Gates (CRAP + duplication)"
  task (part of "Bedrock: Verify"): crapper keeps every function in
  `src/core` and `src/services` under CRAP 10; dryer keeps `src`
  free of duplication at 0.8 similarity or above. `src/shell` is
  outside the CRAP gate because it runs only inside the Minecraft
  runtime and has no Node coverage by design; verify it in game.
- Mutation testing is the manual "Quality: Mutator" task over
  `src/core` and `src/services`: cover the uncovered, kill the
  survivors, delete dead code. It stays out of Verify because it is
  slow; run it when a core change lands.
- The tools live in `.ub-tools/` (gitignored), cloned at pinned
  commits by `scripts/ub-tools.sh`; the "Quality: Install ub tools"
  task sets them up, and the gates task installs them on first use.
- Read a skill's `SKILL.md` before using it. The skill file is the
  instruction.

## Architecture: functional core, imperative shell

- The pure core (`src/core/`) computes the next state as a pure value;
  the shell (`src/shell/`, `src/services/`) performs effects and
  commits atomically. The core never imports `@minecraft/*`.
- Parse at the boundary: zod schemas validate every input (settings,
  stored documents, form results); the core never sees raw JSON.
- Minecraft API access, persistence (world dynamic properties),
  caching and logging live in the shell, behind core ports
  (`src/core/ports.ts`). `src/shell/bootstrap.ts` is the composition
  root: constructor-style wiring, no container. tsyringe is the
  documented option if the graph outgrows manual wiring; it is not
  installed by default.
- Atomicity lives in the shell: one dynamic-property write covers one
  versioned JSON document; multi-document changes need an explicit
  ordering or a single document.
- Errors are values across the core boundary — `Result<T>` for small
  seams, Effect pipelines where composition pays — no hidden
  exception paths from core to shell.
- See the skill: `skills/functional-core-imperative-shell/SKILL.md`.

## Runtime libraries

All pure JavaScript, zero dependencies, sandbox-safe (no DOM, no
Node APIs, no `Intl`, no host timers). Roles:

- `effect` — errors as values and composed pipelines in the core.
  Its sleep/schedule combinators assume host timers: adapt them to
  `system.runTimeout`/`runInterval` in the shell.
- `remeda` — typed data pipelines (`pipe`, `map`, `filter`, …).
- `xstate` — explicit state machines for quests, combat phases and
  similar transition-heavy logic; drive delayed transitions from
  ticks, not from its default clock.
- `flatted` — JSON with circular references; use it when a stored
  document is an object graph rather than a tree.
- `memoize-one` — last-call memoization for per-tick repeats;
  `lru-cache` remains the bounded TTL cache.
- `fuse.js` — typo-tolerant search over items, quests, players.
  Building an index costs; build once, reuse.
- `eta` — generated text with loops and conditionals (loot tables,
  reports). Player-facing strings still go through the typed i18n
  dictionaries in `src/core/i18n.ts`.
- `colord` — color math for tints, particles and §-code gradients.
  Extra features (mix, names, a11y) are plugins: import and
  `extend()` them explicitly.
- `croner` — cron next-run computation for real-world schedules
  (daily rewards, timed events). Computation only: its scheduler
  assumes `setTimeout`, so the shell arms `system.runTimeout` for
  the computed delay.

## Bedrock rules of the road

- Script modules are pinned exactly, in three places that move
  together: `package.json` (`@minecraft/server` 2.12.0,
  `@minecraft/server-ui` 2.4.0), the behavior pack manifest
  dependencies, and the type-definition URLs in
  `.rag/docs/sources.json`. `min_engine_version` in both manifests
  states the oldest game the pins support.
- Scripts run in the game's sandbox: no network, no filesystem, no
  timers beyond `system.run*`. Persistence is dynamic properties;
  keep values small and chunk large documents across keys.
- The tick budget is shared with the game: heavy work goes through
  `system.runJob` generators or spread across ticks, never one long
  synchronous loop.
- Player-facing text goes through the typed dictionaries in
  `src/core/i18n.ts` (hand-rolled: the script engine has no `Intl`,
  so i18n libraries break at runtime); pack-defined names (items,
  entities) localize through resource-pack `.lang` files.
- Nothing reads world state at module load: dynamic properties and
  friends throw during early execution. `bootstrap()` defers all
  wiring to `world.afterEvents.worldLoad`.
- Debug-only logging is labelled `dev:` so production bundles strip
  it (esbuild `dropLabels`).
- Beta modules (`@minecraft/server-gametest`, `server-net`,
  `server-admin`) stay out of the template: stable track only.

## MCP servers

- Five servers, in the versioned `.vscode/cline_mcp_settings.json`,
  installed by the "MCP: Install Servers" task (it merges the repo's
  servers into the existing file, adding only the missing ones —
  never overwriting or removing — so no manual merge is ever needed).
  Settings are per-devcontainer; if a `docs-rag` entry already points
  at another project, edit that entry by hand once.
- `blackbox`: diagnostics and debugging. The extension
  (`akash-cx.blackbox-debug`) keeps a launcher at
  `~/.blackbox/blackbox-mcp.js` once it has run in a window — the MCP
  server needs that file, so open the workspace in VS Code first.
- `semgrep`: static analysis and security scanning.
- `code-review-graph`: the code graph — minimal context, callers,
  impact radius, change detection.
- `semble`: semantic code search.
- `docs-rag`: the docs RAG — `query_docs` + `get_doc` (see "Docs
  (RAG)" below). Read-only, stdio, `.rag/query-rag-mcp.py` under the
  RAG venv python (`/home/node/.functional-bedrock-rag/venv/bin/python`).

## Docs (RAG)

- Answer Script API, manifest, custom-component, Molang,
  official-sample and runtime-library questions from the docs RAG in
  Qdrant. Query it first, before writing code with those APIs, and
  ground every answer in the returned hits. See `.clinerules/rag.md`.
- Web search comes second: for Bedrock API and runtime-library
  questions, check the RAG first (`query_docs`, then `get_doc` with
  `offset` paging) — empty RAG means web time. For questions outside
  the indexed docs, go straight to the web.
- Scope boundary: the RAG holds official Bedrock documentation and
  samples plus the documentation of every runtime library declared
  in `package.json`, and that alone (minecraft-creator docs,
  bedrock-samples schemas, scripting-samples, minecraft-samples, the
  `@minecraft/server` + `server-ui` type definitions, full Effect /
  XState / Zod / Eta docs, and README + types for the remaining
  runtime libraries, pinned to the installed versions). The
  project's own code, files and identifiers live outside the
  collection. Query the RAG with API concepts only, using the API's
  own names. For the project's own code, read the repo files
  directly (or grep the repo).
- A `query_docs` call with zero useful hits gets one reformulation,
  toward the API concept. After that, read the repo code.
- Build it with the reproducible script: `bash .rag/build-rag.sh`
  (or the "RAG: Build" task, which runs in the first-time setup
  sequence after "Skills and MCP Servers: Install").
- `query_docs` searches hybrid: dense vectors + BM25 on the `text`
  payload, fused with RRF — exact class/API names match. Measure it
  with `python .rag/eval-rag-hybrid.py --mode both` (26 queries: 13
  exact-name, 13 semantic, Bedrock + runtime libraries; Recall@10/MRR
  dense vs hybrid).
- Vectors are stored int8-quantized (Scalar, quantile 0.99,
  always_ram) with rescore in the query path (oversampling 2.0,
  hnsw_ef 128). Re-run the eval after enabling it on a live
  collection to confirm the recall holds.
- The script downloads a pinned Qdrant 1.20.2 binary
  (sha256-verified), starts it as a warm server on
  http://localhost:6333, downloads the 19 sources at pinned refs
  (see `.rag/docs/sources.json`), stages doc and code
  files (.md/.mdx/.rst/.txt, plus .ts/.js/.json staged as .txt), chunks
  them, embeds them with Ollama (`nomic-embed-text`, 768-dim, GPU)
  and upserts them into the `functional-bedrock-docs` collection, one
  source at a time.
- Qdrant storage lives at `.rag/docs/qdrant/` (gitignored, never
  committed). The staged docs live at `.rag/docs/sources/` (build
  output, gitignored — the build re-downloads them from the pinned
  refs; they are the `get_doc` source). A plain run recreates the
  collection first (fresh deterministic build, no partial state);
  pass `--resume` to keep the existing collection and skip sources
  already done, or `--only <slug>` to re-ingest a single source.
- Ingest prints live progress to the terminal and the log (chunks
  embedded / total + elapsed, at most one line every 5s) — embedding
  a big source takes a while; that is normal, not a hang.
- Python deps (`qdrant-client`, `mcp`) live in a uv-managed venv at
  `$HOME/.functional-bedrock-rag/venv`. uv comes from the
  devcontainer feature
  (`ghcr.io/jsburckhardt/devcontainer-features/uv:1`); the script
  requires it and does not install it — if uv is missing, rebuild the
  devcontainer and re-run the build.
- Qdrant stays running after the build — queries hit the warm server
  (~0.1s). Stop it with
  `kill $(cat $HOME/.functional-bedrock-rag/qdrant.pid)` (only if the
  script started it; if a Qdrant was already listening on 6333 the
  script leaves it alone).
- Do not assume the collection exists — it is only built after
  running the script; if a query finds nothing, say so instead of
  guessing APIs. Query it with
  `$HOME/.functional-bedrock-rag/venv/bin/python .rag/query-rag.py "<question>"`
  (Ollama embeddings) or with the `query_docs` tool of the `docs-rag`
  MCP server. The server is installed by the "MCP: Install Servers"
  task, next to the other servers. Its `get_doc` tool returns one
  source document (source + file from a `query_docs` hit), read from
  `.rag/docs/sources/`, in ~12000-character pages — pass `offset` to
  keep reading past the first page.
- It ends with three verification searches (player form, custom block
  component, manifest dependencies).

## Diagnostics and debugging

- `workspace_get_diagnostics` (blackbox) is the source for errors in
  the code. Call it before building, running tests, or deploying, and
  again after editing. See `.clinerules/diagnostics.md`.
- Debug core logic errors under the debugger with Blackbox
  (`debug_start`, breakpoints, variables, expressions). In-game
  behavior is debugged with the Minecraft script debugger ("Debug
  with Minecraft" launch configuration). See
  `.clinerules/debugging.md`.

## Testing

- Tests run with vitest: the "Bedrock: Test" task (`npm test`).
  `tests/libs/` holds a smoke test per runtime library, so a bad
  upgrade or a sandbox-incompatible API fails in Node, not in game.
  Adding a runtime library means adding its `tests/libs/` file.
- Seams (public interfaces where tests observe behavior): core
  functions and the ports they consume (`stepCounter`,
  `parseSettings`, `loadDocument` over a fake `KeyValueStore`,
  `translator`). Test at the seam, never at internals. New core entry
  points become seams automatically.
- Before a build, test, or deploy task, call
  `workspace_get_diagnostics` first and fix what it reports.
- Verify a change in game when it touches the shell: local-deploy on
  the host and observe the behavior — a passing test suite alone is
  not the verification for shell code; the running game is.

## Verification

- Before finishing work: the "Bedrock: Verify" task (typecheck +
  test + lint + build + ub gates) and a `semgrep_scan` of the
  changed files.
  Fix what they report; hand over work with no known errors.
- Measure before claiming: run the command and quote its output;
  label unmeasured numbers as estimates and say how to measure them.

## Tasks

- Work matching a VS Code task goes through the task (Terminal → Run
  Task), not by retyping the command. See `.clinerules/tasks.md`.
- Find code with the code graph (`get_minimal_context_tool`,
  `query_graph_tool`) and Semble (`search`) instead of grepping the
  tree by hand.

## Rules for rules

- Keep rules general; do not hardcode over-specific cases. When a rule
  fails, fix the rule; do not add a case-level patch.
- Use aggressive, positive wording; avoid "no" and negatives where
  possible.
- Write "the user", never a name.
