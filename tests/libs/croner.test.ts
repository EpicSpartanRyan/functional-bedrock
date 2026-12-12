import { Cron } from "croner";
import { describe, expect, it } from "vitest";

describe("croner", () => {
  it("computes the next run without scheduling anything", () => {
    const daily = new Cron("0 12 * * *", { paused: true });
    const next = daily.nextRun(new Date("2026-12-11T10:00:00"));
    expect(next).toBeInstanceOf(Date);
    expect(next?.getHours()).toBe(12);
    expect(next?.getDate()).toBe(11);
  });

  it("rolls over to the next day after the scheduled time", () => {
    const daily = new Cron("0 12 * * *", { paused: true });
    const next = daily.nextRun(new Date("2026-12-11T13:00:00"));
    expect(next?.getDate()).toBe(12);
    expect(next?.getHours()).toBe(12);
  });

  it("rejects invalid patterns", () => {
    expect(() => new Cron("not a cron", { paused: true })).toThrow();
  });
});
