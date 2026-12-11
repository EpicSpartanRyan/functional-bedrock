import { describe, expect, it } from "vitest";
import type { KeyValueStore } from "../src/core/ports";
import { defaultSettings, parseSettings } from "../src/core/settings";
import { loadDocument, saveDocument } from "../src/core/store";

function memoryStore(): KeyValueStore & { data: Map<string, string> } {
  const data = new Map<string, string>();
  return {
    data,
    get: (key) => data.get(key),
    set: (key, value) => {
      data.set(key, value);
    },
    delete: (key) => {
      data.delete(key);
    },
  };
}

describe("loadDocument / saveDocument", () => {
  it("falls back when the key is missing", () => {
    const kv = memoryStore();
    const loaded = loadDocument(kv, "settings", parseSettings, () => defaultSettings);
    expect(loaded).toEqual(defaultSettings);
  });

  it("falls back on corrupt JSON and on invalid documents", () => {
    const kv = memoryStore();
    kv.set("settings", "{not json");
    expect(loadDocument(kv, "settings", parseSettings, () => defaultSettings)).toEqual(defaultSettings);
    kv.set("settings", JSON.stringify({ version: 99 }));
    expect(loadDocument(kv, "settings", parseSettings, () => defaultSettings)).toEqual(defaultSettings);
  });

  it("round-trips a saved document", () => {
    const kv = memoryStore();
    const settings = { ...defaultSettings, locale: "es" as const, announceIntervalTicks: 600 };
    saveDocument(kv, "settings", settings);
    const loaded = loadDocument(kv, "settings", parseSettings, () => defaultSettings);
    expect(loaded).toEqual(settings);
  });
});
