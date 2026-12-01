// Which language the loader and the panel show for the phone's (Packages/BrowserCore/Loader/src/language.ts,
// docs/localization.md). Each case is a phone that would otherwise read the wrong language: an
// Austrian German phone reading English, a Taiwanese phone reading Simplified Chinese.

import { expect, test } from 'bun:test';
import { pickLanguage } from '../../Packages/BrowserCore/Loader/src/language.ts';

const all = ['en', 'de', 'es', 'fr', 'it', 'ja', 'ko', 'nl', 'pt-BR', 'ru', 'tr', 'zh-Hans'];

test('the tag itself, then a language with the same base', () => {
  expect(pickLanguage('de-DE', all)).toBe('de');
  expect(pickLanguage('de-AT', all)).toBe('de');
  expect(pickLanguage('tr', all)).toBe('tr');
  expect(pickLanguage('pt-BR', all)).toBe('pt-BR');
  expect(pickLanguage('pt-PT', all)).toBe('pt-BR');
  expect(pickLanguage('en-GB', all)).toBe('en');
});

test('case and underscores do not matter', () => {
  expect(pickLanguage('PT_br', all)).toBe('pt-BR');
});

test('Chinese by script: Traditional never reads Simplified', () => {
  expect(pickLanguage('zh-CN', all)).toBe('zh-Hans');
  expect(pickLanguage('zh-Hans-CN', all)).toBe('zh-Hans');
  expect(pickLanguage('zh', all)).toBe('zh-Hans');
  expect(pickLanguage('zh-TW', all)).toBe('en');
  expect(pickLanguage('zh-Hant-HK', all)).toBe('en');
});

test('a language the remote does not have reads English', () => {
  expect(pickLanguage('fi-FI', all)).toBe('en');
  expect(pickLanguage('de-DE', ['en', 'tr'])).toBe('en');
});
