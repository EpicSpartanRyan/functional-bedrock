#!/usr/bin/env python3
"""Measure Recall@10 and MRR of the docs RAG: dense-only vs hybrid BM25+RRF.

26 queries: 13 exact-name (symbols/APIs — the ones dense search misses)
and 13 semantic (concepts), covering Bedrock and the runtime libraries. Each query has an expected (source,
file-substring): a hit counts when its source matches and the substring
appears in its file path. Expectations are best-effort — edit QUERIES
below if one is wrong; per-query results make a wrong expectation
visible instead of silently dragging the score.

Run after the build, against the LIVE Qdrant in the devcontainer. The
eval measures the baseline itself: --mode dense runs the old path, so
one `--mode both` run gives the before/after on identical queries,
same embedder, same process:

    $HOME/.functional-bedrock-rag/venv/bin/python .rag/eval-rag-hybrid.py --mode both

Revert criterion: if Recall@10 on the 10 exact-name queries does not
rise, revert the hybrid and keep dense-only (see .rag/README.md).

Needs Ollama (nomic-embed-text) and a warm Qdrant on localhost:6333.
Hybrid mode needs the BM25 text index — run
`.rag/ensure-bm25-index.py` first if it reports it missing.
"""

import argparse
import json
import os
import sys

# qdrant-client (httpx) breaks on bracketed IPv6 entries in NO_PROXY
# (PoC gotcha: `Invalid port: ':1]'`). Keep proxy bypass minimal.
os.environ["NO_PROXY"] = "localhost,127.0.0.1"
os.environ["no_proxy"] = "localhost,127.0.0.1"

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from qdrant_client import QdrantClient

from rag_embed import get_embedder
from rag_search import BM25IndexMissing, bm25_index_status, search_dense, search_hybrid

TOP = 10

# Each entry: the question, the source slug it must come from, and a
# substring of the file path that must appear in the hit. "exact" queries
# name a symbol/API; "semantic" queries ask a concept.
QUERIES = [
    # --- exact-name (dense search misses these) ---
    {"kind": "exact", "q": "world.sendMessage", "source": "minecraft-creator", "file_contains": "ScriptAPI"},
    {"kind": "exact", "q": "system.runInterval tick scheduling", "source": "minecraft-creator", "file_contains": "ScriptAPI"},
    {"kind": "exact", "q": "ActionFormData button show player", "source": "minecraft-creator", "file_contains": "server-ui"},
    {"kind": "exact", "q": "setDynamicProperty getDynamicProperty", "source": "minecraft-server-types", "file_contains": "server-index"},
    {"kind": "exact", "q": "min_engine_version manifest header", "source": "minecraft-creator", "file_contains": "Manifest"},
    {"kind": "exact", "q": "BlockCustomComponent onPlayerInteract", "source": "scripting-samples", "file_contains": "custom-components"},
    {"kind": "exact", "q": "just-scripts local-deploy mcaddon", "source": "scripting-samples", "file_contains": "ts-starter"},
    {"kind": "exact", "q": "custom command registration sample", "source": "scripting-samples", "file_contains": "custom-commands"},
    {"kind": "exact", "q": "aop_mobs biceson entity", "source": "minecraft-samples", "file_contains": "addon_starter"},
    {"kind": "exact", "q": "minecraft:entity component schema", "source": "bedrock-samples", "file_contains": "json_schemas"},
    {"kind": "exact", "q": "Effect.catch error handling", "source": "effect-docs", "file_contains": "docs/v4"},
    {"kind": "exact", "q": "createMachine createActor assign context", "source": "xstate-docs", "file_contains": "xstate-docs"},
    {"kind": "exact", "q": "Cron nextRun pattern timezone", "source": "croner-docs", "file_contains": "readme"},
    # --- semantic (concepts; dense search should already do well) ---
    {"kind": "semantic", "q": "how to show a form to a player", "source": "minecraft-creator", "file_contains": "scripting"},
    {"kind": "semantic", "q": "how to register a custom block component", "source": "minecraft-creator", "file_contains": "scripting"},
    {"kind": "semantic", "q": "how to persist data between world loads", "source": "minecraft-creator", "file_contains": "scripting"},
    {"kind": "semantic", "q": "behavior pack manifest dependencies module version", "source": "minecraft-creator", "file_contains": "Manifest"},
    {"kind": "semantic", "q": "how to package an addon as mcaddon", "source": "scripting-samples", "file_contains": "ts-starter"},
    {"kind": "semantic", "q": "tick scheduling runJob performance", "source": "minecraft-creator", "file_contains": "scripting"},
    {"kind": "semantic", "q": "entity spawn rules and loot tables in the starter addon", "source": "minecraft-samples", "file_contains": "addon_starter"},
    {"kind": "semantic", "q": "Molang query variable reference", "source": "minecraft-creator", "file_contains": "Reference"},
    {"kind": "semantic", "q": "server-ui modal form text field", "source": "minecraft-creator", "file_contains": "server-ui"},
    {"kind": "semantic", "q": "how to debug scripts with the Minecraft debugger", "source": "minecraft-creator", "file_contains": "scripting"},
    {"kind": "semantic", "q": "how to define a schema and infer its TypeScript type", "source": "zod-docs", "file_contains": "zod-docs"},
    {"kind": "semantic", "q": "fuzzy search tolerating typos in a list of items", "source": "fuse-docs", "file_contains": "readme"},
    {"kind": "semantic", "q": "serialize an object graph with circular references to JSON", "source": "flatted-docs", "file_contains": "readme"},
]


def first_expected_rank(hits, source: str, file_contains: str):
    """1-based rank of the first hit matching (source, file substring)."""
    for i, h in enumerate(hits, 1):
        payload = h.payload or {}
        if payload.get("source") == source and file_contains in (payload.get("file") or ""):
            return i
    return None


def recall_at_k(ranks, k: int) -> float:
    """Fraction of queries with an expected hit at rank <= k."""
    if not ranks:
        return 0.0
    return sum(1 for r in ranks if r is not None and r <= k) / len(ranks)


def mrr(ranks) -> float:
    """Mean reciprocal rank (0 for a miss)."""
    if not ranks:
        return 0.0
    return sum((1.0 / r) if r is not None else 0.0 for r in ranks) / len(ranks)


def run_mode(client, embedder, collection: str, mode: str, queries, top: int) -> dict:
    """Run every query in one mode; returns per-query ranks + aggregates."""
    ranks = []
    per_query = []
    for entry in queries:
        if mode == "hybrid":
            hits = search_hybrid(client, embedder, collection, entry["q"], top)
        else:
            hits = search_dense(client, embedder, collection, entry["q"], top)
        rank = first_expected_rank(hits, entry["source"], entry["file_contains"])
        ranks.append(rank)
        per_query.append({**entry, "rank": rank})
    by_kind = {}
    for kind in ("exact", "semantic"):
        kind_ranks = [r for r, e in zip(ranks, queries) if e["kind"] == kind]
        by_kind[kind] = {
            "recall@10": round(recall_at_k(kind_ranks, top), 3),
            "mrr": round(mrr(kind_ranks), 3),
            "n": len(kind_ranks),
        }
    return {
        "mode": mode,
        "recall@10": round(recall_at_k(ranks, top), 3),
        "mrr": round(mrr(ranks), 3),
        "by_kind": by_kind,
        "per_query": per_query,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Recall@10/MRR: dense vs hybrid.")
    ap.add_argument("--qdrant-url", default="http://localhost:6333")
    ap.add_argument("--collection", default="functional-bedrock-docs")
    ap.add_argument("--ollama-url", default=os.environ.get("OLLAMA_URL", ""))
    ap.add_argument("--ollama-model", default="nomic-embed-text")
    ap.add_argument("--embedder", default=os.environ.get("RAG_EMBEDDER", "ollama"))
    ap.add_argument("--mode", choices=["dense", "hybrid", "both"], default="both")
    ap.add_argument("--top", type=int, default=TOP)
    ap.add_argument("--queries-file", default=None,
                    help="JSON list of {kind, q, source, file_contains} to use instead of QUERIES")
    args = ap.parse_args()

    queries = QUERIES
    if args.queries_file:
        with open(args.queries_file, encoding="utf-8") as f:
            queries = json.load(f)

    top = args.top

    embedder = get_embedder(
        args.embedder,
        ollama_url=args.ollama_url or None,
        ollama_model=args.ollama_model,
    )
    client = QdrantClient(url=args.qdrant_url)
    try:
        client.get_collection(collection_name=args.collection)
    except Exception as e:  # noqa: BLE001 - CLI: report and exit non-zero
        print(f"ERROR: cannot reach collection {args.collection!r} at {args.qdrant_url}: {e}",
              file=sys.stderr)
        return 1

    # Report the collection's quantization so the numbers are read
    # against the right configuration (int8 + rescore vs float32).
    try:
        info = client.get_collection(collection_name=args.collection)
        quant = info.config.quantization_config
        print(f"collection {args.collection!r}: quantization={quant if quant is not None else 'none (float32 vectors)'}")
    except Exception:  # noqa: BLE001 - CLI: status is informational only
        print(f"collection {args.collection!r}: quantization status unknown")

    modes = ["dense", "hybrid"] if args.mode == "both" else [args.mode]
    results = {}
    for mode in modes:
        if mode == "hybrid":
            available, detail = bm25_index_status(client, args.collection)
            if not available:
                print(f"ERROR: hybrid mode needs the BM25 index ({detail}); run "
                      "`python .rag/ensure-bm25-index.py` first.", file=sys.stderr)
                if args.mode == "both":
                    print("dense results below; hybrid SKIPPED.", file=sys.stderr)
                    results["hybrid"] = {"mode": "hybrid", "skipped": detail}
                    continue
                return 1
        try:
            results[mode] = run_mode(client, embedder, args.collection, mode, queries, top)
        except BM25IndexMissing as e:
            print(f"ERROR: {e}", file=sys.stderr)
            return 1
        except Exception as e:  # noqa: BLE001 - CLI: report and exit non-zero
            print(f"ERROR: {mode} run failed: {e}", file=sys.stderr)
            return 1

    for mode, res in results.items():
        if res.get("skipped"):
            print(f"\n== {mode}: SKIPPED ({res['skipped']}) ==")
            continue
        print(f"\n== {mode}: Recall@10 {res['recall@10']:.3f}  MRR {res['mrr']:.3f} "
              f"(exact {res['by_kind']['exact']['recall@10']:.3f} / "
              f"semantic {res['by_kind']['semantic']['recall@10']:.3f}) ==")
        for i, pq in enumerate(res["per_query"], 1):
            rank = f"#{pq['rank']}" if pq["rank"] is not None else "miss"
            print(f"  {pq['kind']:<8} {i:>2} {rank:<5} {pq['q']}")
    if "dense" in results and "hybrid" in results and not results["hybrid"].get("skipped"):
        d, h = results["dense"], results["hybrid"]
        print(f"\n== delta (hybrid - dense): Recall@10 {h['recall@10'] - d['recall@10']:+.3f} "
              f"(exact {h['by_kind']['exact']['recall@10'] - d['by_kind']['exact']['recall@10']:+.3f}) "
              f"MRR {h['mrr'] - d['mrr']:+.3f} ==")
        if h["by_kind"]["exact"]["recall@10"] <= d["by_kind"]["exact"]["recall@10"]:
            print("NOTE: exact-name Recall@10 did not rise — per the PR, "
                  "revert the hybrid and keep dense-only.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
