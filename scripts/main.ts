/**
 * Script entry point (behavior pack manifest: scripts/main.js).
 *
 * Layout — functional core, imperative shell:
 *   src/core/      pure logic, no @minecraft imports, unit-tested
 *   src/services/  effectful building blocks (persistence, cache,
 *                  events, logging) behind core ports
 *   src/shell/     composition root: wires Minecraft events to core
 *   scripts/       this entry only; esbuild bundles everything into
 *                  one main.js (@minecraft/server stays external,
 *                  provided by the game)
 */
import { bootstrap } from "../src/shell/bootstrap";

bootstrap();
