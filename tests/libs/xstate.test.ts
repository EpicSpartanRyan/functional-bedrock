import { describe, expect, it } from "vitest";
import { assign, createActor, createMachine } from "xstate";

describe("xstate", () => {
  it("transitions through quest states with context", () => {
    const machine = createMachine({
      context: { kills: 0 },
      initial: "offered",
      states: {
        offered: { on: { ACCEPT: "active" } },
        active: {
          on: {
            KILL: { actions: assign({ kills: ({ context }) => context.kills + 1 }) },
            COMPLETE: "done",
          },
        },
        done: { type: "final" },
      },
    });

    const actor = createActor(machine).start();
    expect(actor.getSnapshot().value).toBe("offered");

    actor.send({ type: "ACCEPT" });
    actor.send({ type: "KILL" });
    actor.send({ type: "KILL" });
    expect(actor.getSnapshot().value).toBe("active");
    expect(actor.getSnapshot().context.kills).toBe(2);

    actor.send({ type: "COMPLETE" });
    expect(actor.getSnapshot().value).toBe("done");
    expect(actor.getSnapshot().status).toBe("done");
  });

  it("ignores events the current state does not handle", () => {
    const machine = createMachine({
      initial: "idle",
      states: { idle: { on: { START: "running" } }, running: {} },
    });
    const actor = createActor(machine).start();
    actor.send({ type: "START" });
    actor.send({ type: "START" });
    expect(actor.getSnapshot().value).toBe("running");
  });
});
