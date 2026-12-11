import { defineConfig } from "vitest/config";

// Tests cover the pure core (and the pure seams of services) in Node —
// no Minecraft runtime needed. Shell code that touches @minecraft/server
// is verified by typecheck + lint + build, and in game via local-deploy.
export default defineConfig({
  test: {
    include: ["tests/**/*.test.ts"],
    environment: "node",
  },
});
