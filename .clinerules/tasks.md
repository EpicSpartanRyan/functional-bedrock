# VS Code tasks

Work matching a VS Code task — install, build, test, package, deploy, RAG, first-time setup — goes through the task (Terminal → Run Task). Call the task; do not retype its command.

Before calling a build, test, or deploy task, call `workspace_get_diagnostics` on the `blackbox` MCP server first and fix what it reports (see `.clinerules/diagnostics.md`).

- Install dependencies with "Bedrock: Install dependencies".
- Build the bundle with "Bedrock: Build" (or "Bedrock: Build (production)" to strip `dev:`-labelled statements).
- Deploy to the local game with "Bedrock: Local deploy (watch)" — it runs where Minecraft is installed.
- Package the addon with "Bedrock: Package .mcaddon" (or the production variant).
- Test the pure core with "Bedrock: Test" (vitest); typecheck with "Bedrock: Typecheck"; lint with "Bedrock: Lint"; run the whole verification bar with "Bedrock: Verify".
- Install skills and MCP servers with "Skills and MCP Servers: Install"; install only the MCP configuration with "MCP: Install Servers".
- Build the docs RAG with "RAG: Build", refresh one source with "RAG: Re-ingest one source", start its server with "RAG: Start Qdrant", and ask it questions with "RAG: Query".
- Set up the whole environment the first time with "Environment: Run all first time recommended tasks".
- Wire Starship into the shell with "Instalar Starship en Bashrc".

Work outside every task goes through the terminal. For task work, reach for the task first.
