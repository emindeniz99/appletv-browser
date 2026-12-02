// How the phone panel picks a count's form (Packages/BrowserCore/PhonePanel/src/plural.ts). With one
// form for every number the panel read "1 engines" in English, and Russian could not say "3
// закладки" and "5 закладок" both (docs/localization.md, Counts).

import { expect, test } from 'bun:test';
import { formFor } from '../../Packages/BrowserCore/PhonePanel/src/plural.ts';

const pages = { one: '{0} page', other: '{0} pages' };
const russian = { one: '{0} страница', few: '{0} страницы', many: '{0} страниц', other: '{0} страницы' };

test('English: one for 1 only', () => {
  const rules = new Intl.PluralRules('en');
  expect(formFor(pages, 1, rules)).toBe('{0} page');
  expect(formFor(pages, 0, rules)).toBe('{0} pages');
  expect(formFor(pages, 3, rules)).toBe('{0} pages');
});

test('Russian: 21 takes one, 3 and 24 few, 5 and 11 many', () => {
  const rules = new Intl.PluralRules('ru');
  expect(formFor(russian, 21, rules)).toBe('{0} страница');
  expect(formFor(russian, 3, rules)).toBe('{0} страницы');
  expect(formFor(russian, 24, rules)).toBe('{0} страницы');
  expect(formFor(russian, 5, rules)).toBe('{0} страниц');
  expect(formFor(russian, 11, rules)).toBe('{0} страниц');
});

test('French: 0 takes one, as CLDR says', () => {
  expect(formFor({ one: '{0} signet', other: '{0} signets' }, 0, new Intl.PluralRules('fr'))).toBe('{0} signet');
});

test('a form the table lacks falls back to other, and a string has one form', () => {
  expect(formFor({ other: '{0}件' }, 1, new Intl.PluralRules('ja'))).toBe('{0}件');
  expect(formFor({ one: '{0} page', other: '{0} pages' }, 5, new Intl.PluralRules('ru'))).toBe('{0} pages');
  expect(formFor('Done', 2, new Intl.PluralRules('en'))).toBe('Done');
});
