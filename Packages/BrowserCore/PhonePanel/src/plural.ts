// A count's forms in the panel's tables (strings.ts, languages/<lang>.ts). Kept apart from
// strings.ts, which reads the phone's language when it loads, so the choice can be tested alone.

/** A count's forms by the language's plural category (CLDR): English has one and other, Russian
 *  one, few, many and other, Japanese other alone. */
export type Plural = { [Form in Intl.LDMLPluralRule]?: string } & { other: string };
/** A string, or a count's forms. */
export type Text = string | Plural;

/** The form of `entry` that `count` takes under `rules`; a string has only the one. */
export function formFor(entry: Text, count: number, rules: Intl.PluralRules): string {
  return typeof entry === 'string' ? entry : entry[rules.select(count)] ?? entry.other;
}
