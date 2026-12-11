import { describe, expect, it } from "vitest";
import { renderTemplate } from "../src/core/text";

describe("renderTemplate", () => {
  it("substitutes string and number placeholders", () => {
    expect(renderTemplate("Welcome, {player}! Tick {count}.", { player: "Alex", count: 42 })).toBe(
      "Welcome, Alex! Tick 42."
    );
  });

  it("leaves unknown placeholders visible", () => {
    expect(renderTemplate("Hello {player} from {place}", { player: "Alex" })).toBe("Hello Alex from {place}");
  });

  it("substitutes repeated placeholders", () => {
    expect(renderTemplate("{player} vs {player}", { player: "Alex" })).toBe("Alex vs Alex");
  });
});
