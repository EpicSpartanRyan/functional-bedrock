/**
 * Leveled logger over the script console (Content Log in game,
 * debugger console when attached). Prefix every line with the addon
 * name so log output stays attributable next to other addons.
 */
const PREFIX = "[functional-bedrock]";

export const logger = {
  info(message: string): void {
    console.warn(`${PREFIX} ${message}`);
  },
  error(message: string): void {
    console.error(`${PREFIX} ${message}`);
  },
};
