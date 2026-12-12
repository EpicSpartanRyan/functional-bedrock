import { Eta } from "eta";
import { describe, expect, it } from "vitest";

describe("eta", () => {
  const eta = new Eta();

  it("renders values into a template", () => {
    expect(eta.renderString("Hola <%= it.name %>, nivel <%= it.level %>", { name: "Alex", level: 7 })).toBe(
      "Hola Alex, nivel 7"
    );
  });

  it("renders loops for generated text like loot tables", () => {
    const template = "<% it.drops.forEach(function (drop) { %>- <%= drop %>\n<% }) %>";
    // Default autoTrim eats the newlines; disable it to keep line breaks.
    expect(eta.renderString(template, { drops: ["apple", "arrow"] })).toBe("- apple- arrow");
    expect(new Eta({ autoTrim: false }).renderString(template, { drops: ["apple", "arrow"] })).toBe(
      "- apple\n- arrow\n"
    );
  });

  it("renders conditionals", () => {
    const template = "<% if (it.boss) { %>¡Jefe!<% } else { %>Tranquilo<% } %>";
    expect(eta.renderString(template, { boss: true })).toBe("¡Jefe!");
    expect(eta.renderString(template, { boss: false })).toBe("Tranquilo");
  });
});
