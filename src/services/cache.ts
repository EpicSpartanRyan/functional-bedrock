import { LRUCache } from "lru-cache";

/**
 * Bounded TTL cache building block (lru-cache). Use it for derived
 * data that is expensive to recompute per tick — parsed documents,
 * per-player lookups — with a hard size cap so memory stays bounded
 * on long-running worlds.
 */
export function createTtlCache<V extends object>(options: { max?: number; ttlMs?: number } = {}): LRUCache<string, V> {
  return new LRUCache<string, V>({
    max: options.max ?? 500,
    ttl: options.ttlMs ?? 60_000,
  });
}
