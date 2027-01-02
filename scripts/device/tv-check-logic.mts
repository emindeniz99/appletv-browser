// What tv-check.mts decides without a TV: reading the app's screen text and log, whether the run may
// start and which profile it must put back, and the verdict. Tested by tv-check.test.mts.

/** One element of the app's screen, from a line of agent access's text (docs/remote.md#agent-access). */
export interface Element { id?: string; label: string; line: string; focused: boolean; top: number; bottom: number }

/** The elements in what `ui` answers: lines such as `* [toolbar.address] button "127.0.0.1" @660,78 546x54`. */
export function linesOf(text: string): Element[] {
  return text.split('\n').flatMap((line) => {
    const match = /^([* ]) (?:\[([^\]]+)\] )?.*?@-?\d+,(-?\d+) \d+x(\d+)/.exec(line);
    if (!match) return [];
    const top = Number(match[3]);
    return [{ id: match[2], label: /"([^"]*)"/.exec(line)?.[1] ?? '', line: line.slice(2), focused: match[1] === '*',
      top, bottom: top + Number(match[4]) }];
  });
}

export const focusOf = (text: string): Element | undefined => linesOf(text).find((element) => element.focused);

/** The button of tvOS's keyboard that ends the typing, Next or Done: the lowest one. With a second
 *  keyboard language there is a button above it, Next Keyboard, which changes the TV's own choice. */
export const keyboardEnter = (elements: Element[]): Element | undefined =>
  elements.filter((e) => e.line.startsWith('button')).sort((a, b) => b.top - a.top)[0];

/** The log's lines from the last launch on. */
export function sinceLastLaunch(log: string): string[] {
  const lines = log.split('\n').filter(Boolean);
  return lines.slice(Math.max(0, lines.findLastIndex((line) => / launch Launch /.test(line))));
}

/** The commit in the log's launch line, `-dirty` included; undefined without one. */
export const buildOf = (log: string[]): string | undefined => / launch Launch [^,]*, (\S+) /.exec(log[0] ?? '')?.[1];

/** Whether the running app has a private tab with a page, as its log last said (`TabManager.notePrivateTabs`):
 *  such a tab is in memory only and goes when the app ends. A build from before 2027-01-02 says nothing. */
export const hasPrivateTabs = (log: string[]): boolean =>
  / Private tabs: open$/.test(log.findLast((line) => / Private tabs: /.test(line)) ?? '');

/** What the log says WebKit lacks (`BridgeCheck`), less what `known` already names. */
export const bridgeFaults = (log: string[], known: readonly string[]): string[] =>
  log.filter((line) => line.includes('WebKit bridge (') && !known.some((name) => line.includes(name)));

/** Text as one line, without case or the dots of Turkish's i, which a reading of a picture mixes up. */
export const plain = (text: string): string => text.normalize('NFKD').replace(/\p{M}/gu, '').replace(/[Iı]/g, 'i')
  .toLowerCase().replace(/\s+/g, ' ').trim();

// ---- userscripts ------------------------------------------------------------------------------

/** What a userscript did: works, partly (it ran), or no. */
export type Level = 'works' | 'partly' | 'no';
const LEVELS: Level[] = ['no', 'partly', 'works'];

/** Whether the TV is not behind what the simulator showed. */
export const verdictOf = (seen: Level, expected: Level): boolean => LEVELS.indexOf(seen) >= LEVELS.indexOf(expected);

/** What a page answered to `-WBPageProbe`: its address `u`, and what was asked. */
export type Probe = Record<string, any>;

/** Every page's answer, in the order they came. */
export const userscriptProbes = (log: string[]): Probe[] => log.flatMap((line) => {
  const answer = / Probe on [^:]*: (\{.*\})$/.exec(line)?.[1];
  return answer ? [JSON.parse(answer) as Probe] : [];
});

/** What the log says about userscripts after their install, without the time. */
export const scriptLines = (log: string[]): string[] => [...new Set(log.flatMap((line) =>
  / engine (?:\[[^\]]*\] )?Userscript (?!update check)(.*)$/.exec(line)?.[1] ?? []).filter((line) => !/ installed \(\d+ bytes\)$/.test(line)))];
export const scriptErrors = (log: string[]): string[] => scriptLines(log).filter((line) => line.includes(' stopped with an error'));

// ---- before and after --------------------------------------------------------------------------

/** From app_defaults.py. */
export interface Defaults {
  last: string;
  appLanguage: string | null;
  profiles: { id: string; test: boolean }[];
  deleted: { id: string; test: boolean }[];
}

/** The profiles the app holds besides the default one (`ProfileList.maxOthers`), deleted ones included. */
const MAX_OTHERS = 4;

/** Whether nobody uses a TV that says `attention`. pyatv names two states it has not verified, Idle and
 *  Unknown: in doubt the TV is the owner's, as for `owner-hold.py`. */
export const isUnused = (attention: string): boolean => attention === 'Asleep' || attention === 'Screensaver';

/** Which profile the owner had in use, or why a run may not start. `noted` is what an earlier run wrote
 *  down and never took back, because it was killed: its own profile may still be the one in use. */
export function plan(now: Defaults, own: string, noted?: string): { owner: string } | { refused: string } {
  const exists = (id?: string) => id !== undefined && id !== own && now.profiles.some((profile) => profile.id === id);
  const owner = exists(now.last) ? now.last : exists(noted) ? noted! : 'default';
  const others = now.profiles.filter((profile) => profile.id !== 'default' && profile.id !== own);
  if (others.length >= MAX_OTHERS) return { refused: `the TV has ${others.length + 1} profiles, all it can hold; the check needs one of its own` };
  // A new profile takes the room of the oldest deleted ones, for good (`RecentlyDeleted.overBudget`).
  const kept = now.deleted.filter((profile) => profile.id !== own);
  const pushedOut = kept.slice(0, Math.max(0, kept.length - (MAX_OTHERS - others.length - 1)));
  if (pushedOut.some((profile) => !profile.test)) {
    return { refused: 'a profile under Recently Deleted would be deleted for good to make room for the check\'s own' };
  }
  return { owner };
}

/** What is not as it was before the run; empty when everything is. */
export function leftovers(before: Defaults, after: Defaults, owner: string, own: string): string[] {
  const ids = (list: { id: string }[]) => list.map((profile) => profile.id).filter((id) => id !== own).join(' ');
  return [
    after.last === owner ? '' : 'the owner\'s profile is not the one in use',
    [...after.profiles, ...after.deleted].some((profile) => profile.id === own) ? 'the check\'s own profile is still there' : '',
    ids(after.profiles) === ids(before.profiles) ? '' : 'the list of profiles changed',
    after.appLanguage === before.appLanguage ? '' : 'App Language changed',
  ].filter(Boolean);
}

// ---- the verdict -------------------------------------------------------------------------------

export interface Result { name: string; verdict: 'PASS' | 'FAIL' | 'SKIP'; detail: string }

/** 0 when every check passed, 1 when one failed, 3 when none failed and some did not run: a skipped
 *  check is never read as a pass. */
export const exitStatus = (results: readonly Result[]): number =>
  results.length === 0 || results.some((r) => r.verdict === 'FAIL') ? 1 : results.some((r) => r.verdict === 'SKIP') ? 3 : 0;
