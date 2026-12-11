import { parse as parseYaml } from "yaml";
import { z } from "zod";
import type { Result } from "./ports";

/**
 * Addon settings, parsed at the boundary with zod: the core only ever
 * sees a valid Settings value. The document is versioned; old shapes
 * migrate forward in migrateSettings, and anything unrecognized is an
 * error the shell turns into defaults — never a crash in game.
 *
 * Settings can be authored as YAML text (parseSettingsYaml) — for
 * example pasted into a form by an admin — and stored as JSON in a
 * world dynamic property (src/core/store.ts).
 */
export const SettingsSchema = z.object({
  version: z.literal(1),
  locale: z.enum(["en", "es"]).default("en"),
  announceIntervalTicks: z.number().int().positive().default(1200),
  showWelcomeForm: z.boolean().default(true),
});

export type Settings = z.infer<typeof SettingsSchema>;

export const defaultSettings: Settings = SettingsSchema.parse({ version: 1 });

/**
 * v0 settings had no version field and called the interval `interval`.
 * Migrate them to the v1 shape; everything else passes through and is
 * judged by the schema.
 */
function migrateSettings(raw: unknown): unknown {
  if (typeof raw === "object" && raw !== null && !("version" in raw)) {
    const v0 = raw as Record<string, unknown>;
    return {
      version: 1,
      locale: v0.locale,
      announceIntervalTicks: v0.interval,
      showWelcomeForm: v0.showWelcomeForm,
    };
  }
  return raw;
}

export function parseSettings(raw: unknown): Result<Settings> {
  const result = SettingsSchema.safeParse(migrateSettings(raw));
  if (result.success) {
    return { ok: true, value: result.data };
  }
  const error = result.error.issues.map((issue) => `${issue.path.join(".") || "(root)"}: ${issue.message}`).join("; ");
  return { ok: false, error };
}

export function parseSettingsYaml(text: string): Result<Settings> {
  let raw: unknown;
  try {
    raw = parseYaml(text);
  } catch (error) {
    return { ok: false, error: error instanceof Error ? error.message : String(error) };
  }
  return parseSettings(raw);
}
