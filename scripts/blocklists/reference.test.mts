// The reference reading is only worth comparing against if it reads rules the way uBO and
// AdGuard do. These cases come from their parsers' behaviour (reference.mts names the files), and
// the first ones are the 2026-11-08 bug: had the reference read `\\x` as `\x`, as the converter
// then did, the comparison would have agreed with the bug instead of finding it.
//
//   mise run test:scripts

import { describe, expect, test } from 'bun:test';
import { adguardScriptlet, read, uboScriptlet, type CosmeticReading, type NetworkReading } from './reference.mts';

const cosmetic = (line: string) => read(line) as CosmeticReading;
const network = (line: string) => read(line) as NetworkReading;

describe('uBO scriptlet arguments (arglist-parser.js)', () => {
  test('a double backslash stays two backslashes, so /\\\\x/ matches a backslash-x and not any x', () => {
    expect(uboScriptlet(String.raw`rmnt, script, /\/interstitial\?|\\x/`)).toEqual({
      name: 'rmnt',
      args: ['script', String.raw`/\/interstitial\?|\\x/`],
    });
  });

  test('\\, is a comma inside an argument; an unescaped comma separates even without a space', () => {
    expect(uboScriptlet(String.raw`rpnt, script, a\, b, c`)).toEqual({ name: 'rpnt', args: ['script', 'a, b', 'c'] });
    expect(uboScriptlet('rpnt, script, /x/g,_ , condition').args).toEqual(['script', '/x/g', '_', 'condition']);
  });

  test('every other backslash stays: before a slash, a quote or a letter', () => {
    expect(uboScriptlet(String.raw`set, a, \/path\/`).args).toEqual(['a', String.raw`\/path\/`]);
    expect(uboScriptlet(String.raw`rmnt, script, it\'s`).args).toEqual(['script', String.raw`it\'s`]);
  });

  test('a quoted argument keeps its commas and loses only the backslash before its own quote', () => {
    expect(uboScriptlet(`rpnt, script, "a, b", c`).args).toEqual(['script', 'a, b', 'c']);
    expect(uboScriptlet(String.raw`rpnt, script, 'it\'s', c`).args).toEqual(['script', "it's", 'c']);
    expect(uboScriptlet('rpnt, script, `a, b`').args).toEqual(['script', 'a, b']);
  });

  test('a quote that does not close the argument leaves it unquoted, quotes and all', () => {
    expect(uboScriptlet(`rpnt, script, "a" b, c`).args).toEqual(['script', '"a" b', 'c']);
    expect(uboScriptlet(`rpnt, script, /x"y/, z`).args).toEqual(['script', '/x"y/', 'z']);
  });

  test('the name loses a trailing .js; empty arguments stay', () => {
    expect(uboScriptlet('set-constant.js, a, ')).toEqual({ name: 'set-constant', args: ['a', ''] });
    expect(uboScriptlet("set, a, ''")).toEqual({ name: 'set', args: ['a', ''] });
  });
});

describe('AdGuard scriptlet arguments (AGTree)', () => {
  test('\\\\ stays two backslashes; only a backslash before the argument quote goes', () => {
    expect(adguardScriptlet(String.raw`//scriptlet("remove-node-text", "script", "/_0x|\\x|-a0/")`)).toEqual({
      name: 'remove-node-text',
      args: ['script', String.raw`/_0x|\\x|-a0/`],
    });
    expect(adguardScriptlet(String.raw`//scriptlet('set-constant', 'a', 'it\'s')`)).toEqual({
      name: 'set-constant',
      args: ['a', "it's"],
    });
    expect(adguardScriptlet(String.raw`//scriptlet('set-constant', 'a', '\"x\" \/')`)).toEqual({
      name: 'set-constant',
      args: ['a', String.raw`\"x\" \/`],
    });
  });

  test('every argument must be quoted, with one kind of quote', () => {
    expect(adguardScriptlet('//scriptlet(set-constant, a)')).toHaveProperty('error');
    expect(adguardScriptlet(`//scriptlet('set-constant', "a")`)).toHaveProperty('error');
    expect(adguardScriptlet('//scriptlet()')).toEqual({ name: '', args: [] });
  });
});

describe('rule syntax', () => {
  test('a uBO scriptlet rule, its domains and its exception', () => {
    const rule = cosmetic('example.com,~sub.example.com##+js(set, a, 1)');
    expect(rule).toMatchObject({ what: 'scriptlet', syntax: 'ubo', allow: false, domains: ['example.com'] });
    expect(rule.notDomains).toEqual(['sub.example.com']);
    expect(cosmetic('example.com#@#+js()')).toMatchObject({ what: 'scriptlet', allow: true, scriptlet: { name: '' } });
  });

  test('selectors: plain for WebKit, procedural for Extended CSS, uBO-only operators apart', () => {
    expect(cosmetic('example.com##.ad:has(> img)').what).toBe('hide');
    expect(cosmetic('example.com##.ad:has-text(Sponsored)').what).toBe('hide-extended');
    expect(cosmetic('example.com##div:has(span:matches-css-before(content: /Ad/))').what).toBe('hide-extended');
    expect(cosmetic('example.com##.ad:remove-attr(href)')).toMatchObject({ what: 'hide-unsupported', operator: 'remove-attr' });
    expect(cosmetic('example.com##^script:has-text(ads)').what).toBe('html');
    expect(cosmetic('example.com##div:has(> div:has(> .ad))').what).toBe('hide-extended');
  });

  test("Adblock Plus's ##selector { style }, as uBO reads it", () => {
    expect(cosmetic('example.com##.nav {top:0;}')).toMatchObject({ what: 'css', content: '.nav { top:0; }' });
    expect(cosmetic('example.com##.ad {remove:true;}')).toMatchObject({ what: 'css-extended' });
  });

  test('uBO :style() and AdGuard CSS, whose selector may hold braces of its own', () => {
    expect(cosmetic('example.com##.a:style(color: red)')).toMatchObject({ what: 'css', content: '.a { color: red }' });
    expect(cosmetic('example.com#$?#li:contains(/a{7}/) { remove: true; }')).toMatchObject({
      what: 'css-extended',
      content: 'li:contains(/a{7}/) { remove: true; }',
    });
  });

  test('network options: aliases, a $ inside a regex pattern, a uBO path in a cosmetic domain', () => {
    expect(network('||ads.example^$3p,xhr,domain=a.example|~b.example').options.map((o) => o.name)).toEqual([
      '3p',
      'xhr',
      'domain',
    ]);
    expect(network('/^https:\\/\\/a\\.example\\/x$/$script').pattern).toBe('/^https:\\/\\/a\\.example\\/x$/');
    expect(network('/banner/$image').pattern).toBe('/banner/');
    expect(cosmetic('example.com/forum/##.ad').domains).toEqual(['example.com/forum/']);
  });
});
