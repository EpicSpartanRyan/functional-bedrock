import { world } from "@minecraft/server";
import type { KeyValueStore } from "../core/ports";

/**
 * KeyValueStore over world dynamic properties: persisted in the world
 * save, survives restarts, no external database (scripts have no
 * network or filesystem access). Keys are namespaced by the caller
 * ("functional-bedrock:settings") to avoid collisions with other
 * addons. Keep values small — chunk large documents across keys.
 */
export const worldKeyValueStore: KeyValueStore = {
  get(key: string): string | undefined {
    const value = world.getDynamicProperty(key);
    return typeof value === "string" ? value : undefined;
  },
  set(key: string, value: string): void {
    world.setDynamicProperty(key, value);
  },
  delete(key: string): void {
    world.setDynamicProperty(key, undefined);
  },
};
