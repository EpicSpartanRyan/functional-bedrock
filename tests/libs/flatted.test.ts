import { parse, stringify } from "flatted";
import { describe, expect, it } from "vitest";

describe("flatted", () => {
  it("round-trips circular references", () => {
    const guild: { name: string; leader?: unknown } = { name: "Nyx" };
    const leader: { name: string; guild?: unknown } = { name: "Alex", guild };
    guild.leader = leader;

    const restored = parse(stringify(guild)) as typeof guild & { leader: typeof leader };
    expect(restored.name).toBe("Nyx");
    expect(restored.leader.name).toBe("Alex");
    expect(restored.leader.guild).toBe(restored);
  });

  it("round-trips shared references as one object", () => {
    const shared = { hp: 20 };
    const restored = parse(stringify({ a: shared, b: shared })) as { a: unknown; b: unknown };
    expect(restored.a).toBe(restored.b);
  });
});
