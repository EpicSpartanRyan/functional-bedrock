import { describe, expect, it } from "vitest";
import { isLocale, supportedLocales, translator, translations } from "../src/core/i18n";

describe("translator", () => {
  it("renders the welcome message in both locales", () => {
    expect(translator("en").welcomeBody({ player: "Alex", count: 7 })).toContain("Alex");
    expect(translator("es").welcomeBody({ player: "Alex", count: 7 })).toContain("Bienvenido");
  });

  it("renders falsy parameter values instead of the placeholder", () => {
    expect(translator("en").welcomeBody({ player: "Alex", count: 0 })).toContain("ticked 0 times");
  });

  it("every locale provides every key", () => {
    const referenceKeys = Object.keys(translations.en).sort();
    for (const locale of supportedLocales) {
      expect(Object.keys(translations[locale]).sort()).toEqual(referenceKeys);
    }
  });

  it("isLocale accepts supported locales only", () => {
    expect(isLocale("en")).toBe(true);
    expect(isLocale("es")).toBe(true);
    expect(isLocale("fr")).toBe(false);
  });
});
