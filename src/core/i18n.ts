/**
 * Typed message dictionaries. Every locale must provide every key —
 * the type of `translations` makes a missing translation a compile
 * error, and placeholder names are extracted from the English string
 * at the type level, so `t.welcomeBody({ player, count })` is checked
 * too. Placeholders use {name} syntax.
 *
 * Hand-rolled on purpose: the Bedrock script engine has no `Intl`,
 * which i18n libraries (typesafe-i18n included) assume at runtime.
 * This stays dependency-free and pure. Resource-pack .lang files
 * remain the way to localize pack-defined names (items, entities)
 * for the client.
 */
export const translations = {
  en: {
    welcomeTitle: "Welcome",
    welcomeBody: "Welcome, {player}! This world has ticked {count} times since the addon loaded.",
    welcomeButton: "Got it",
    resetButton: "Reset counter",
    tickAnnouncement: "Tick {count}",
    counterReset: "The counter was reset by {player}.",
  },
  es: {
    welcomeTitle: "Bienvenido",
    welcomeBody: "¡Bienvenido, {player}! Este mundo lleva {count} ticks desde que cargó el addon.",
    welcomeButton: "Entendido",
    resetButton: "Reiniciar contador",
    tickAnnouncement: "Tick {count}",
    counterReset: "{player} reinició el contador.",
  },
} as const;

export type Locale = keyof typeof translations;
export type MessageKey = keyof (typeof translations)["en"];

export const supportedLocales = Object.keys(translations) as Locale[];

export function isLocale(value: string): value is Locale {
  return value in translations;
}

type PlaceholderNames<S extends string> = S extends `${string}{${infer Name}}${infer Rest}`
  ? Name | PlaceholderNames<Rest>
  : never;

type MessageFn<S extends string> = [PlaceholderNames<S>] extends [never]
  ? () => string
  : (params: Record<PlaceholderNames<S>, string | number>) => string;

export type Translator = {
  [K in MessageKey]: MessageFn<(typeof translations)["en"][K]>;
};

/**
 * Build the translator for a locale:
 *   const t = translator("es");
 *   t.welcomeBody({ player: "Alex", count: 7 })
 */
export function translator(locale: Locale): Translator {
  const dict = translations[locale];
  const result = {} as Record<MessageKey, (params?: Record<string, string | number>) => string>;
  for (const key of Object.keys(dict) as MessageKey[]) {
    const template: string = dict[key];
    result[key] = (params) =>
      params
        ? template.replace(/\{(\w+)\}/g, (_match, name: string) => String(params[name] ?? `{${name}}`))
        : template;
  }
  return result as Translator;
}
