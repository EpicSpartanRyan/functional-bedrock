import { Effect, pipe } from "effect";
import { describe, expect, it } from "vitest";

describe("effect", () => {
  it("runs a composed pipeline synchronously", () => {
    const program = pipe(
      Effect.succeed(20),
      Effect.map((hp) => hp + 5),
      Effect.map((hp) => hp * 2)
    );
    expect(Effect.runSync(program)).toBe(50);
  });

  it("keeps failures as values until the boundary", () => {
    const program = pipe(
      Effect.fail("not-enough-mana" as const),
      Effect.catch((error) => Effect.succeed(`recovered:${error}`))
    );
    expect(Effect.runSync(program)).toBe("recovered:not-enough-mana");
  });

  it("short-circuits on the first failure", () => {
    let ran = false;
    const program = pipe(
      Effect.fail("boom" as const),
      Effect.tap(() =>
        Effect.sync(() => {
          ran = true;
        })
      )
    );
    expect(() => Effect.runSync(program)).toThrow();
    expect(ran).toBe(false);
  });
});
