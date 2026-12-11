/**
 * Minimal placeholder rendering for player-facing text:
 * renderTemplate("Welcome, {player}!", { player: "Alex" }).
 * Unknown placeholders stay as-is, so a missing value is visible in
 * game instead of silently blank.
 */
export function renderTemplate(template: string, values: Readonly<Record<string, string | number>>): string {
  return template.replace(/\{([A-Za-z0-9_]+)\}/g, (match, key: string) =>
    Object.prototype.hasOwnProperty.call(values, key) ? String(values[key]) : match
  );
}
