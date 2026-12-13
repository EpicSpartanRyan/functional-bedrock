# functional-bedrock

TypeScript template for Minecraft Bedrock addons, built like a serious
software project: functional core / imperative shell, a devcontainer,
VS Code tasks for everything, unit tests, CI, an agent setup (Cline
skills + MCP servers) and a local docs RAG over the official Bedrock
documentation. The addon workflow itself is Microsoft's official one
(`@minecraft/core-build-tasks` + just-scripts, from
[minecraft-scripting-samples/ts-starter](https://github.com/microsoft/minecraft-scripting-samples)).

Minimal: one behavior pack, one resource pack, one bundled `main.js`,
and nothing you did not ask for.

## Quickstart (tasks only, no manual commands)

1. Open the repo in VS Code and reopen it in the devcontainer
   (Node 22, uv, Python 3.12, Starship). Dependencies install on
   container creation (`npm ci`).
2. Run the task **Environment: Run all first time recommended tasks**
   (Terminal → Run Task). It installs dependencies, the agent skills
   and MCP servers, builds the docs RAG, and runs the verification
   bar. The RAG build downloads the official docs and embeds them
   locally — the first run takes a while.
3. Build with **Bedrock: Build**, test with **Bedrock: Test**, and
   package with **Bedrock: Package .mcaddon** (output:
   `dist/packages/functional-bedrock.mcaddon` — open it with Minecraft
   to import).
4. To iterate in game, run **Bedrock: Local deploy (watch)** in the
   devcontainer: it rebuilds and copies the packs into the game on
   every save. The devcontainer bind-mounts the Windows (GDK build,
   what the Microsoft Store ships today) `com.mojang` folder,
   `%APPDATA%\Minecraft Bedrock\Users\Shared\games\com.mojang`, at
   `/mnt/com.mojang`, and `.env` points `CUSTOM_DEPLOYMENT_PATH`
   there with `MINECRAFT_PRODUCT="Custom"` (core-build-tasks only
   honors the custom path under the `Custom` product; the named
   products resolve Windows `%LOCALAPPDATA%`/`%APPDATA%` paths,
   which do not exist in the container). Beware the old UWP path
   (`%LOCALAPPDATA%\Packages\Microsoft.MinecraftUWP_8wekyb3d8bbwe\
   LocalState\games\com.mojang`): it may still exist on disk, but
   the GDK game does not read it — packs copied there silently
   never appear. For another install (Preview, Education, UWP),
   change the mount source in `.devcontainer/devcontainer.json`,
   then rebuild the container. The "Debug with Minecraft"
   launch configuration (F5) runs the full **Bedrock: Verify** bar
   first (typecheck + test + lint + build; a failure stops the
   launch), then starts **Bedrock: Local deploy (watch)** as a
   background task, waits only for the first deploy to land, then
   attaches the VS Code debugger to the running game
   (port 19144); the watch keeps rebuilding on every save after
   that, including after the debug session ends. The watch polls
   the filesystem (see `just.config.ts`): inotify events do not
   cross the Windows bind mount reliably. On Windows,
   `npm run enablemcloopback` once allows the game to connect to
   localhost.

Rebuilding the container is safe: the RAG home (venv, Qdrant binary,
logs) and the Cline settings (Ollama provider, MCP servers) live in
named Docker volumes (`functional-bedrock-rag-home`,
`functional-bedrock-cline`) that survive rebuilds, and the RAG data
and staged docs live in the workspace. Only the first rebuild after
cloning starts with empty volumes.

## Structure

```
scripts/main.ts        entry point; esbuild bundles everything into one main.js
src/core/              pure logic — no @minecraft imports, unit-tested
  ports.ts             core contracts (KeyValueStore port, Result type)
  counter.ts           example pure state machine (immer)
  settings.ts          zod-validated, versioned settings + YAML parsing
  store.ts             versioned JSON document repository over a port
  i18n.ts              typed dictionaries (hand-rolled, no Intl), en + es
  text.ts              {placeholder} template rendering
src/services/          effectful building blocks behind the ports
  world-store.ts       persistence over world dynamic properties
  cache.ts             bounded TTL cache (lru-cache)
  events.ts            internal domain events (mitt)
  logger.ts            leveled logger over the script console
src/shell/
  bootstrap.ts         composition root: wires Minecraft events to the core
tests/                 vitest suite for the pure core (runs in Node)
  libs/                smoke tests for every runtime library
behavior_packs/functional-bedrock/manifest.json
resource_packs/functional-bedrock/manifest.json
.rag/                  docs RAG (Qdrant + Ollama embeddings, hybrid search)
.vscode/tasks.json     every workflow as a task
.devcontainer/         Node 22 devcontainer (no root, tasks only)
```

## Architecture: functional core, imperative shell

- The pure core computes the next state as a value; the shell performs
  effects (messages, forms, persistence) and commits atomically.
- Parse at the boundary: zod schemas validate every input (settings,
  stored documents); the core never sees raw JSON.
- All `@minecraft/server` access lives in `src/shell/` and
  `src/services/`. The core is tested in Node with vitest — no game
  runtime needed.
- Persistence is world dynamic properties behind a `KeyValueStore`
  port: one versioned JSON document per key, one atomic write per
  save, migrations on load, defaults on corruption. Scripts have no
  network or filesystem access, so there is no database to run.
- Errors are values across the core boundary (`Result<T>` for small
  seams, Effect for composed pipelines); the shell decides what the
  player sees.

## Stack

| Piece | Choice |
|---|---|
| Language / bundle | TypeScript 5.9, esbuild (single `main.js`) via `@minecraft/core-build-tasks` + just-scripts |
| Game API | `@minecraft/server` 2.12.0, `@minecraft/server-ui` 2.4.0 (exact pins, mirrored in the manifest) |
| Tests | vitest 5 (pure core, Node environment) |
| Validation | zod 4 at every boundary |
| State | immer 11 (immutable core transitions), xstate 5 (explicit state machines: quests, combat phases) |
| Functional core | effect 4 (errors as values, composed pipelines), remeda 2 (typed data pipelines) |
| Serialization | flatted 3 (JSON with circular references, for object graphs in dynamic properties) |
| Cache / events / config / i18n | lru-cache 11, memoize-one 7 (last-call memoization for per-tick repeats), mitt 3, yaml 2, hand-rolled typed dictionaries (the script engine has no `Intl`) |
| Search / templates / color / schedule | fuse.js 7 (typo-tolerant search), eta 4 (generated text with loops and conditionals), colord 2 (tint and particle color math), croner 11 (cron next-run computation) |
| Lint / format | eslint 9 + eslint-plugin-minecraft-linting, prettier 3 |
| Docs RAG | Qdrant 1.20.2 (int8 + BM25 hybrid), Ollama `nomic-embed-text` |
| CI | GitHub Actions: typecheck + test + lint + build on PR and push to main |

Every runtime library here is pure JavaScript with zero dependencies,
chosen to survive the script sandbox: no DOM, no Node APIs, no
`Intl`, no host timers. Two consequences worth knowing: croner is
used for next-run computation only (its scheduler assumes
`setTimeout`; the shell arms `system.runTimeout` instead), and
Effect's sleep/schedule combinators need the same tick adapter in
the shell. Eta generates complex text (loot tables, reports);
player-facing strings still go through the typed i18n dictionaries.

Optional, documented but not installed: `tsyringe` for dependency
injection if the composition root outgrows manual wiring (decorator
metadata is already enabled in `tsconfig.json`), `@minecraft/math` and
`@minecraft/vanilla-data` for vector helpers and typed vanilla IDs.

## Packaging

- **Bedrock: Package .mcaddon** builds and zips both packs into
  `dist/packages/functional-bedrock.mcaddon`.
- **Bedrock: Package .mcaddon (production)** does the same with
  `dev:`-labelled statements stripped from the bundle — label debug
  logging `dev:` and it never ships.
- The behavior pack manifest pins the script modules
  (`@minecraft/server` 2.12.0, `@minecraft/server-ui` 2.4.0) and
  `min_engine_version` [1, 26, 70]. Bump the three together:
  `package.json`, the manifest dependencies, and the type-definition
  URLs in `.rag/docs/sources.json`.

## Making it yours

1. Run the **Template: Rename project** task and give it the new name
   (e.g. `ChroniclesRPG`). It renames the project everywhere — slug in
   `.env`, pack folders, manifest names, devcontainer volumes, RAG
   collection — and regenerates all five manifest UUIDs (header +
   module UUIDs in both packs; the resource pack dependency is
   repointed at the new behavior pack header UUID), so the renamed
   addon never collides with the template in the same world.
2. Rebuild the devcontainer so the renamed named volumes take effect,
   re-enter the Cline settings once (the volumes start empty), and
   run **RAG: Build** for the renamed collection.
3. Replace the example core/shell with your addon logic, keeping the
   boundary: decisions in `src/core/`, effects in the shell.
4. `.env` holds project configuration only (name, product, deployment
   path) — no secrets; it is committed on purpose.

## Docs RAG

`.rag/` builds a local Qdrant collection (`functional-bedrock-docs`)
from 19 sources: five official Bedrock ones (the minecraft-creator
documentation, bedrock-samples metadata schemas, microsoft's
scripting-samples and minecraft-samples, and the `@minecraft/server`
/ `server-ui` type definitions) plus the documentation of every
runtime library in `package.json`, pinned to the installed versions
— full docs for Effect, XState, Zod and Eta, README plus types for
the rest. The agent queries it through the `docs-rag` MCP server
(`query_docs` + `get_doc`) before writing Script API or library code.
Details, rebuilds and the hybrid-search eval:
[.rag/README.md](.rag/README.md).

## License

MIT. The template code is original; the workflow follows Microsoft's
official samples (MIT). Indexed documentation keeps its own licenses
and is never committed — the RAG stages it locally as build output.
