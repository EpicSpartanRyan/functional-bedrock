import { system, world, type Player } from "@minecraft/server";
import { ActionFormData, FormCancelationReason } from "@minecraft/server-ui";
import { initialCounterState, stepCounter, type CounterState } from "../core/counter";
import { translator } from "../core/i18n";
import { defaultSettings, parseSettings, type Settings } from "../core/settings";
import { loadDocument, saveDocument } from "../core/store";
import { domainEvents } from "../services/events";
import { logger } from "../services/logger";
import { worldKeyValueStore } from "../services/world-store";

/**
 * Composition root: builds the object graph and wires Minecraft events
 * to the pure core. Every effect (messages, forms, persistence) lives
 * here and in src/services/; every decision lives in src/core/.
 */
const SETTINGS_KEY = "functional-bedrock:settings";

function loadSettings(): Settings {
  try {
    const settings = loadDocument(worldKeyValueStore, SETTINGS_KEY, parseSettings, () => defaultSettings);
    // Persist back so defaults and migrations land in the world save.
    saveDocument(worldKeyValueStore, SETTINGS_KEY, settings);
    return settings;
  } catch (error) {
    logger.error(`settings load failed, using defaults: ${String(error)}`);
    return defaultSettings;
  }
}

export function bootstrap(): void {
  // World state (dynamic properties included) is not readable during
  // early execution, i.e. at module load; worldLoad is the first safe
  // point, and it fires again after /reload.
  world.afterEvents.worldLoad.subscribe(() => {
    start();
  });
}

function start(): void {
  const settings = loadSettings();
  const t = translator(settings.locale);
  let counter: CounterState = initialCounterState;

  domainEvents.on("player-joined", ({ playerName }) => {
    counter = stepCounter(counter, { type: "player-joined", playerName });
    logger.info(`${playerName} joined at tick ${counter.count}`);
  });

  domainEvents.on("counter-reset", ({ byPlayerName }) => {
    counter = stepCounter(counter, { type: "reset" });
    world.sendMessage(t.counterReset({ player: byPlayerName }));
  });

  world.afterEvents.playerSpawn.subscribe((event) => {
    if (!event.initialSpawn) {
      return;
    }
    const player = event.player;
    domainEvents.emit("player-joined", { playerName: player.name });
    const welcome = t.welcomeBody({ player: player.name, count: counter.count });
    player.sendMessage(welcome);
    if (!settings.showWelcomeForm) {
      return;
    }
    showWelcomeForm(player, 10);
  });

  // A form shown while the client is still joining (loading screen,
  // chat open, another UI up) is canceled with UserBusy instead of
  // displayed. Retry once a second until the client is free.
  function showWelcomeForm(player: Player, attemptsLeft: number): void {
    system.runTimeout(() => {
      const form = new ActionFormData()
        .title(t.welcomeTitle())
        .body(t.welcomeBody({ player: player.name, count: counter.count }))
        .button(t.welcomeButton())
        .button(t.resetButton());
      form
        .show(player)
        .then((response) => {
          if (response.canceled) {
            dev: logger.info(
              `welcome form canceled for ${player.name}: ${response.cancelationReason ?? "unknown"} (${attemptsLeft} retries left)`
            );
            if (response.cancelationReason === FormCancelationReason.UserBusy && attemptsLeft > 0) {
              showWelcomeForm(player, attemptsLeft - 1);
            }
            return;
          }
          if (response.selection === 1) {
            domainEvents.emit("counter-reset", { byPlayerName: player.name });
          }
        })
        .catch((error: unknown) => {
          logger.error(`welcome form failed for ${player.name}: ${String(error)}`);
        });
    }, 20);
  }

  system.runInterval(() => {
    counter = stepCounter(counter, { type: "tick" });
    if (counter.count % settings.announceIntervalTicks === 0) {
      world.sendMessage(t.tickAnnouncement({ count: counter.count }));
    }
  }, 1);

  // Stripped from production bundles (esbuild dropLabels: ["dev"]).
  dev: logger.info("functional-bedrock loaded (dev build)");
}
