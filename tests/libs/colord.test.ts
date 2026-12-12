import { colord, extend } from "colord";
import mixPlugin from "colord/plugins/mix";
import { describe, expect, it } from "vitest";

extend([mixPlugin]);

describe("colord", () => {
  it("converts between formats", () => {
    expect(colord("#ff0000").toRgb()).toEqual({ r: 255, g: 0, b: 0, a: 1 });
    expect(colord({ r: 51, g: 102, b: 153 }).toHex()).toBe("#336699");
  });

  it("lightens and darkens", () => {
    expect(colord("#336699").lighten(0.1).toHex()).toBe("#4080bf");
    expect(colord("#336699").darken(0.1).toHex()).toBe("#264d73");
  });

  it("mixes colors through the mix plugin", () => {
    // Perceptual mix, not a naive RGB average (#800080).
    expect(colord("#ff0000").mix("#0000ff").toHex()).toBe("#c10088");
  });

  it("reports invalid colors instead of throwing", () => {
    expect(colord("not-a-color").isValid()).toBe(false);
    expect(colord("#336699").isValid()).toBe(true);
  });
});
