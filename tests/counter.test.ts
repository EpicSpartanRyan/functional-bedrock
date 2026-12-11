import { describe, expect, it } from "vitest";
import { initialCounterState, stepCounter } from "../src/core/counter";

describe("stepCounter", () => {
  it("increments on tick", () => {
    const next = stepCounter(initialCounterState, { type: "tick" });
    expect(next.count).toBe(1);
    expect(next.lastPlayerName).toBeNull();
  });

  it("records the last player who joined", () => {
    const next = stepCounter(initialCounterState, { type: "player-joined", playerName: "Alex" });
    expect(next.lastPlayerName).toBe("Alex");
    expect(next.count).toBe(0);
  });

  it("resets count and last player", () => {
    const joined = stepCounter(initialCounterState, { type: "player-joined", playerName: "Alex" });
    const ticked = stepCounter(joined, { type: "tick" });
    const reset = stepCounter(ticked, { type: "reset" });
    expect(reset).toEqual(initialCounterState);
  });

  it("never mutates the input state", () => {
    const before = { count: 41, lastPlayerName: "Alex" };
    const next = stepCounter(before, { type: "tick" });
    expect(before.count).toBe(41);
    expect(next.count).toBe(42);
    expect(next).not.toBe(before);
  });
});
