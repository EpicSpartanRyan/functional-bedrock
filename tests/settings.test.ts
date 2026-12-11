import { describe, expect, it } from "vitest";
import { defaultSettings, parseSettings, parseSettingsYaml } from "../src/core/settings";

describe("parseSettings", () => {
  it("fills defaults for a bare v1 document", () => {
    const result = parseSettings({ version: 1 });
    expect(result).toEqual({ ok: true, value: defaultSettings });
  });

  it("keeps explicit values", () => {
    const result = parseSettings({
      version: 1,
      locale: "es",
      announceIntervalTicks: 600,
      showWelcomeForm: false,
    });
    expect(result).toEqual({
      ok: true,
      value: { version: 1, locale: "es", announceIntervalTicks: 600, showWelcomeForm: false },
    });
  });

  it("migrates v0 documents (no version, `interval` field)", () => {
    const result = parseSettings({ locale: "es", interval: 300 });
    expect(result.ok).toBe(true);
    if (result.ok) {
      expect(result.value.version).toBe(1);
      expect(result.value.locale).toBe("es");
      expect(result.value.announceIntervalTicks).toBe(300);
      expect(result.value.showWelcomeForm).toBe(true);
    }
  });

  it("rejects unknown versions and bad values with a readable error", () => {
    const badVersion = parseSettings({ version: 99 });
    expect(badVersion.ok).toBe(false);
    const badInterval = parseSettings({ version: 1, announceIntervalTicks: -5 });
    expect(badInterval.ok).toBe(false);
    if (!badInterval.ok) {
      expect(badInterval.error).toContain("announceIntervalTicks");
    }
  });
});

describe("parseSettingsYaml", () => {
  it("parses YAML settings text", () => {
    const result = parseSettingsYaml("version: 1\nlocale: es\nannounceIntervalTicks: 600\n");
    expect(result.ok).toBe(true);
    if (result.ok) {
      expect(result.value.locale).toBe("es");
      expect(result.value.announceIntervalTicks).toBe(600);
    }
  });

  it("reports YAML syntax errors instead of throwing", () => {
    const result = parseSettingsYaml("version: [1,\n");
    expect(result.ok).toBe(false);
  });
});
