import { i18nObject } from "typesafe-i18n";

/**
 * Typed message dictionaries rendered with typesafe-i18n. Every locale
 * must provide every key — the type of `translations` makes a missing
 * translation a compile error. Placeholders use {name} syntax and
 * plural forms are supported ("{count} tick{{s}}").
 *
 * The runtime works without codegen; when translations outgrow one
 * file, the typesafe-i18n CLI generates per-message parameter types
 * from the same dictionary shape. Resource-pack .lang files remain
 * the way to localize pack-defined names (items, entities) for the
 * client.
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

/**
 * Build the translator for a locale:
 *   const t = translator("es");
 *   t.welcomeBody({ player: "Alex", count: 7 })
 */
export function translator(locale: Locale) {
  return i18nObject(locale, translations[locale]);
}

export type Translator = ReturnType<typeof translator>;
