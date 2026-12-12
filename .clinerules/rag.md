# Docs RAG

When answering questions about the Bedrock Script API (@minecraft/server, @minecraft/server-ui), addon manifests, custom components, Molang, the official samples, or any runtime library declared in `package.json` — or before writing code with them — query the docs RAG in Qdrant first, and ground the answer in the returned hits.

- Prefer the `query_docs` tool of the `docs-rag` MCP server (read-only).
- Or run: `$HOME/.functional-bedrock-rag/venv/bin/python .rag/query-rag.py "<question>"`
- The collection is `functional-bedrock-docs` (19 sources: 5 official Bedrock — minecraft-creator docs, bedrock-samples schemas, scripting-samples, minecraft-samples, @minecraft/server + server-ui type definitions — plus the documentation of every runtime library, pinned to the installed versions). If a query finds nothing, say so instead of guessing APIs.
- Never answer Script API, manifest or runtime-library questions from memory or by grepping the repo when the RAG is available.
