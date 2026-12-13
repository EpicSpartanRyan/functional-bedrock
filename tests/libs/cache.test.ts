import { describe, expect, it } from "vitest";
import { createTtlCache } from "../../src/services/cache";

describe("createTtlCache", () => {
  it("stores and returns values", () => {
    const cache = createTtlCache<{ name: string }>();
    cache.set("player:1", { name: "Alex" });
    expect(cache.get("player:1")).toEqual({ name: "Alex" });
    expect(cache.get("player:missing")).toBeUndefined();
  });

  it("evicts least-recently-used entries past the cap", () => {
    const cache = createTtlCache<{ n: number }>({ max: 2 });
    cache.set("a", { n: 1 });
    cache.set("b", { n: 2 });
    cache.set("c", { n: 3 });
    expect(cache.get("a")).toBeUndefined();
    expect(cache.get("c")).toEqual({ n: 3 });
  });

  it("honours explicit zero options instead of the defaults", () => {
    // ttlMs: 0 means no expiry in lru-cache; the 60s default would expire.
    const cache = createTtlCache<{ n: number }>({ ttlMs: 0 });
    cache.set("a", { n: 1 });
    expect(cache.ttl).toBe(0);
    expect(cache.get("a")).toEqual({ n: 1 });
    // max: 0 must surface as 0, not silently become the 500 default.
    expect(createTtlCache({ max: 0 }).max).toBe(0);
  });

  it("expires entries after the TTL", async () => {
    // Real timers: lru-cache reads performance.now(), which fake
    // timers do not reliably advance.
    const cache = createTtlCache<{ n: number }>({ ttlMs: 10 });
    cache.set("a", { n: 1 });
    expect(cache.get("a")).toEqual({ n: 1 });
    await new Promise((resolve) => setTimeout(resolve, 40));
    expect(cache.get("a")).toBeUndefined();
  });
});
