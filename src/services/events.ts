import mitt from "mitt";

/**
 * Internal domain events (mitt): decoupled wiring inside the shell.
 * Minecraft events enter in src/shell/bootstrap.ts and are republished
 * here as domain events, so services subscribe to what happened in the
 * domain instead of to raw game events.
 */
export type DomainEvents = {
  "player-joined": { playerName: string };
  "counter-reset": { byPlayerName: string };
};

export const domainEvents = mitt<DomainEvents>();
