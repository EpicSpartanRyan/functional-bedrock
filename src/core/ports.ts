/**
 * Core contracts: the ports the shell implements and the result type
 * core functions return instead of throwing across the boundary.
 *
 * The core never imports @minecraft/* — every effect goes through a
 * port, so core logic stays pure and unit-testable in Node.
 */

/** Railway-oriented result: success value or a human-readable error. */
export type Result<T> = { ok: true; value: T } | { ok: false; error: string };

/**
 * String key-value persistence. The shell implements this over world
 * dynamic properties (src/services/world-store.ts); tests use a Map.
 */
export interface KeyValueStore {
  get(key: string): string | undefined;
  set(key: string, value: string): void;
  delete(key: string): void;
}
