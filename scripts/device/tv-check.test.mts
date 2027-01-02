// tv-check.mts without a TV: what it reads from the app's text and log, which profile it must put back,
// when it must not start, and the exit status. mise run test:scripts

import { describe, expect, test } from 'bun:test';
import {
  bridgeFaults, buildOf, exitStatus, focusOf, hasPrivateTabs, isUnused, keyboardEnter, leftovers, linesOf, plain, plan, scriptErrors, scriptLines, sinceLastLaunch,
  userscriptProbes, verdictOf, type Defaults,
} from './tv-check-logic.mts';

const OWN = '7ec4ec00';
const defaults = (change: Partial<Defaults> = {}): Defaults => ({
  last: 'default', appLanguage: null, deleted: [], ...change,
  profiles: (change.profiles ?? [{ id: 'default', test: false }, { id: 'aaaaaaaa', test: false }]),
});

describe('the app\'s text', () => {
  const text = [
    'screen: BrowserViewController', 'page: "Start Page" (start page)', 'focus: [start.first] button "A" @80,335 132x132',
    'elements (4):', '  [toolbar.back] button,disabled "Back" @428,72 66x66 actions "Tab History"',
    '* [start.first] button "A, a.example" @80,335 132x132 actions "Move Right"',
    '  field,search = "Find on" @80,60 1760x70', '  button "B, b.example" @380,335 132x132', '  … 3 more',
  ].join('\n');
  test('lists the elements only, with identifier, label and focus', () => {
    expect(linesOf(text).map((e) => [e.id, e.label, e.focused])).toEqual([
      ['toolbar.back', 'Back', false], ['start.first', 'A, a.example', true], [undefined, 'Find on', false],
      [undefined, 'B, b.example', false],
    ]);
    expect(focusOf(text)).toMatchObject({ id: 'start.first', top: 335, bottom: 467 });
  });
  test('typing ends on Next or Done, never on the key that changes the keyboard\'s language', () => {
    // As the TV, which has two keyboards, and the simulator, which has one, say it.
    const keyboard = ['* button "Next keyboard" = "Türkçe" @763,628 99x60', '  selected "Lowercase Letters" @960,628 99x60',
      '  button "next" @900,800 120x59'];
    expect(keyboardEnter(linesOf(keyboard.join('\n')))?.label).toBe('next');
    expect(keyboardEnter(linesOf('  element "a" @258,454 70x80\n  button "done" @898,800 125x59'))?.label).toBe('done');
    // The prompt's own buttons have identifiers: the keyboard is not open yet.
    expect(keyboardEnter(linesOf('  [pageEntry.primary] button "Sign In" @480,690 294x59'))).toBeUndefined();
  });
  test('a name read from a picture matches through case and Turkish\'s dots, and not when it is cut off', () => {
    expect(plain('Merak Uyandıran Giriş\nveya Selamlama')).toBe(plain('merak uyandiran GİRİŞ veya  selamlama'));
    expect(plain('Mola veya Intro')).toBe(plain('Mola veya İntro'));
    expect(plain('Beğen ve Abone Ol…')).not.toContain(plain('Beğen ve Abone Ol Hatırlatması'));
  });
});

describe('the log', () => {
  const launch = (commit: string) => `2027-01-01T13:29:44Z launch Launch 0.9.1 (1), ${commit} 2027-01-01T12:36:33Z, tvOS 27.3.1, WebKit from the process`;
  const fault = '2027-01-01T13:29:45Z engine WebKit bridge (WebKitWebView): WKWebView lacks -_foo; the web engine is unavailable';
  test('only the last launch counts: a fault of an older build is not this one\'s', () => {
    const log = sinceLastLaunch([launch('aaaaaaa'), fault, launch('bbbbbbb'), 'x engine Block list ads: 1 rules', ''].join('\n'));
    expect(buildOf(log)).toBe('bbbbbbb');
    expect(bridgeFaults(log, [])).toEqual([]);
  });
  test('a fault the list does not name is one', () => {
    expect(bridgeFaults([launch('a'), fault], [])).toEqual([fault]);
    expect(bridgeFaults([launch('a'), fault], ['WKWebView lacks -_foo'])).toEqual([]);
  });
  test('a private tab that is open stops the run, and one that closed does not', () => {
    const line = (what: string) => `2027-01-02T13:29:45Z navigation Private tabs: ${what}`;
    expect(hasPrivateTabs(sinceLastLaunch([launch('a'), line('open')].join('\n')))).toBe(true);
    expect(hasPrivateTabs([launch('a'), line('open'), line('none open')])).toBe(false);
    expect(hasPrivateTabs([launch('a'), line('open'), line('none open'), line('open'), 'x engine something else'])).toBe(true);
    // The app that had it has ended since, or is a build that does not say.
    expect(hasPrivateTabs(sinceLastLaunch([launch('a'), line('open'), launch('b')].join('\n')))).toBe(false);
  });
  test('a log without a launch line has no build', () => { expect(buildOf([])).toBeUndefined(); });
});

describe('userscripts', () => {
  const log = [
    '2027-01-02T12:50:30Z engine [profile 2] Userscript A 1.2 installed (561810 bytes)',
    '2027-01-02T12:50:39Z engine [profile 2] Userscript A: HEAD a.example answered 200',
    '2027-01-02T12:50:40Z navigation [profile 2] Probe on 127.0.0.1: {"u":"http://127.0.0.1/find"}',
    '2027-01-02T12:50:41Z engine Userscript A stopped with an error: TypeError: null',
    '2027-01-02T12:50:51Z engine [profile 2] Userscript update check: 0 of 1 have a newer version',
    '2027-01-02T12:50:52Z navigation [profile 2] Probe on a.example: no value',
    '2027-01-02T12:50:53Z navigation [profile 2] Probe on a.example: {"u":"https://a.example/","mark":1}',
  ];
  test('an error and a request are read in a profile too, whose number the line carries', () => {
    expect(scriptLines(log)).toEqual(['A: HEAD a.example answered 200', 'A stopped with an error: TypeError: null']);
    expect(scriptErrors(log)).toHaveLength(1);
  });
  test('a page\'s answers come in order, one without a value left out', () => {
    expect(userscriptProbes(log)).toEqual([{ u: 'http://127.0.0.1/find' }, { u: 'https://a.example/', mark: 1 }]);
  });
  test('the TV may do better than the simulator, not worse', () => {
    expect([verdictOf('works', 'partly'), verdictOf('no', 'no'), verdictOf('partly', 'works'), verdictOf('no', 'partly')])
      .toEqual([true, true, false, false]);
  });
});

describe('before the run', () => {
  const others = (count: number) => [{ id: 'default', test: false },
    ...Array.from({ length: count }, (_, i) => ({ id: `0000000${i}`, test: false }))];
  test('only a TV that sleeps or shows its screen saver is free; one in doubt is the owner\'s', () => {
    expect(['Asleep', 'Screensaver', 'Awake', 'Idle', 'Unknown', ''].filter(isUnused)).toEqual(['Asleep', 'Screensaver']);
  });
  test('the profile in use is the one to put back', () => {
    expect(plan(defaults({ last: 'aaaaaaaa' }), OWN)).toEqual({ owner: 'aaaaaaaa' });
  });
  test('after a killed run it is the one that run noted, not the check\'s own', () => {
    const cut = defaults({ last: OWN, profiles: [...others(0), { id: 'aaaaaaaa', test: false }, { id: OWN, test: true }] });
    expect(plan(cut, OWN, 'aaaaaaaa')).toEqual({ owner: 'aaaaaaaa' });
    // Without a note, or with one that names a profile deleted since, the default profile.
    expect(plan(cut, OWN)).toEqual({ owner: 'default' });
    expect(plan(cut, OWN, 'bbbbbbbb')).toEqual({ owner: 'default' });
  });
  test('the owner\'s later choice beats an old note', () => {
    expect(plan(defaults({ last: 'aaaaaaaa' }), OWN, 'default')).toEqual({ owner: 'aaaaaaaa' });
  });
  test('five profiles leave no room: the app would open the owner\'s instead', () => {
    expect(plan(defaults({ profiles: others(4) }), OWN)).toHaveProperty('refused');
    expect(plan(defaults({ profiles: others(3) }), OWN)).toEqual({ owner: 'default' });
  });
  test('a new profile may push out a deleted test profile for good, never one of the owner\'s', () => {
    expect(plan(defaults({ profiles: others(3), deleted: [{ id: 'cccccccc', test: false }] }), OWN)).toHaveProperty('refused');
    expect(plan(defaults({ profiles: others(3), deleted: [{ id: 'cccccccc', test: true }] }), OWN)).toEqual({ owner: 'default' });
    // Two places are left, so the oldest of two goes only when a third profile needs the room.
    expect(plan(defaults({ profiles: others(1), deleted: [{ id: 'cccccccc', test: false }, { id: 'dddddddd', test: false }] }), OWN))
      .toEqual({ owner: 'default' });
  });
});

describe('after the run', () => {
  const before = defaults({ last: 'aaaaaaaa', deleted: [{ id: 'cccccccc', test: true }] });
  test('nothing is left when the owner\'s profile is in use and the check\'s own is gone', () => {
    // A test profile pushed out of Recently Deleted is no difference the owner sees.
    expect(leftovers(before, defaults({ last: 'aaaaaaaa' }), 'aaaaaaaa', OWN)).toEqual([]);
  });
  test('each thing that is not back is named', () => {
    const own = { id: OWN, test: true };
    expect(leftovers(before, { ...before, last: OWN, profiles: [...before.profiles, own] }, 'aaaaaaaa', OWN)).toHaveLength(2);
    expect(leftovers(before, { ...before, deleted: [own] }, 'aaaaaaaa', OWN)).toHaveLength(1);
    expect(leftovers(before, { ...before, appLanguage: 'tr' }, 'aaaaaaaa', OWN)).toHaveLength(1);
    expect(leftovers(before, { ...before, profiles: before.profiles.slice(0, 1) }, 'aaaaaaaa', OWN)).toHaveLength(1);
  });
});

test('a skipped check is never a pass, and a run without results is a failure', () => {
  const result = (verdict: 'PASS' | 'FAIL' | 'SKIP') => ({ name: '', verdict, detail: '' });
  expect(exitStatus([result('PASS'), result('PASS')])).toBe(0);
  expect(exitStatus([result('PASS'), result('SKIP')])).toBe(3);
  expect(exitStatus([result('SKIP'), result('FAIL')])).toBe(1);
  expect(exitStatus([])).toBe(1);
});
