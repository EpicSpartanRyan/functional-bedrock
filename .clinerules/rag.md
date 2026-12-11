# Docs RAG

When answering questions about the Bedrock Script API (@minecraft/server, @minecraft/server-ui), addon manifests, custom components, Molang, or the official samples — or before writing code with them — query the docs RAG in Qdrant first, and ground the answer in the returned hits.

- Prefer the `query_docs` tool of the `docs-rag` MCP server (read-only).
- Or run: `$HOME/.functional-bedrock-rag/venv/bin/python .rag/query-rag.py "<question>"`
- The collection is `functional-bedrock-docs` (5 official sources: minecraft-creator docs, bedrock-samples schemas, scripting-samples, minecraft-samples, @minecraft/server + server-ui type definitions). If a query finds nothing, say so instead of guessing APIs.
- Never answer Script API or manifest questions from memory or by grepping the repo when the RAG is available.
