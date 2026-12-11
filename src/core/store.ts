import type { KeyValueStore, Result } from "./ports";

/**
 * Versioned JSON document repository over a KeyValueStore port.
 *
 * One document = one key = one atomic write: a save either lands whole
 * or not at all, which is the atomicity unit dynamic properties give
 * us. Corrupt or outdated documents fall back instead of throwing —
 * the parse function (zod schema + migrations) decides what is valid.
 */
export function loadDocument<T>(
  kv: KeyValueStore,
  key: string,
  parse: (raw: unknown) => Result<T>,
  fallback: () => T
): T {
  const text = kv.get(key);
  if (text === undefined) {
    return fallback();
  }
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    return fallback();
  }
  const result = parse(raw);
  return result.ok ? result.value : fallback();
}

export function saveDocument<T>(kv: KeyValueStore, key: string, value: T): void {
  kv.set(key, JSON.stringify(value));
}
