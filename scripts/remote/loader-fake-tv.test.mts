// The loader against a fake TV (fake-tv.mts): a host that holds a certificate the page pinned but
// not the pairing's key (docs/bugs/2026-12-03-loader-trusts-unproven-tv.md). Each scenario runs
// the real loader.ts in a process of its own (fake-tv-run.mts) and reads what it did: what it
// sent, what it stored, which screen it ended on. A refusal is proved by that screen or by the
// loader closing the session, and a take by its asking for the panel; nothing waits a fixed time.
// LOADER=<path to another loader.ts> runs the same scenarios against another checkout.

import { expect, test } from 'bun:test';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { FakeTVLog, FakeTVScenario } from './fake-tv.mts';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const runner = join(root, 'scripts/remote/fake-tv-run.mts');

const hash = (label: string) => createHash('sha256').update(label).digest('base64url');
const secretOf = (label: string) => createHash('sha256').update(`secret ${label}`).digest('base64url');
/** The token the loader sends for a secret, as the TV derives it (RemotePairing.token). */
const tokenOf = (secret: string) => createHash('sha512').update(Buffer.concat([Buffer.from('tvremote/v1/token'),
  Buffer.from(secret, 'base64url')])).digest().subarray(0, 18).toString('base64url');

const A = hash('in use'), B = hash('next'), X = hash('fake TV'), Y = hash('fake TV, next');
const credential = secretOf('credential'), code = secretOf('code on screen'), evil = secretOf('the fake TV\'s');
const now = Date.now();
/** A phone paired with tv.local, whose TV proved itself an hour ago (`certsAt` for the loader
 *  before 2026-12-04, which read that field). */
const paired = {
  host: 'tv.local', web: 47801, port: 47801, certs: [A, B], provenAt: now - 3_600_000, certsAt: now - 3_600_000,
  secret: credential, enrolled: true, used: now - 60_000,
};
const stale = { ...paired, provenAt: undefined, certsAt: now - 30 * 86_400_000, code };

interface Run extends FakeTVLog {
  outcome: 'panel asked for' | 'screen' | 'timeout';
  stored: Record<string, typeof paired>;
  screen: string;
  lang: string | null;
}

function run(scenario: FakeTVScenario): Run {
  const result = Bun.spawnSync(['bun', runner, JSON.stringify(scenario)], { cwd: root, env: process.env });
  const line = result.stdout.toString().trim().split('\n').pop() ?? '';
  try {
    return JSON.parse(line) as Run;
  } catch {
    throw new Error(`fake-tv-run.mts printed no result: ${result.stderr.toString().slice(-800)}`);
  }
}

const held = { 'tv.local:47801': paired };
const unchanged = (got: Run) => {
  expect(got.stored['tv.local:47801']?.secret).toBe(credential);
  expect(got.stored['tv.local:47801']?.certs).toEqual([A, B]);
  expect(got.stored['tv.local:47801']?.provenAt).toBe(paired.provenAt);
};

test('a positive control: a TV that proves the key opens the session, and its hashes are stored as proven', () => {
  const got = run({ stored: held, secret: credential, afterProof: [{ hello: { mac: 'valid', certs: [A, B] } }] });
  expect(got.outcome).toBe('panel asked for');
  expect(got.sent).toEqual(['auth', 'proof', 'bundle']);
  expect(got.stored['tv.local:47801']?.provenAt).toBeGreaterThanOrEqual(now);
});

test('a hello without the TV\'s proof opens nothing, stores nothing, and the loader ends the session', () => {
  const got = run({ stored: held, afterProof: [{ hello: { mac: 'none', certs: [X, Y] } }] });
  expect(got.outcome).toBe('screen');
  expect(got.closedByLoader).toBe(true);
  expect(got.sent).toEqual(['auth', 'proof']);
  unchanged(got);
});

test('a hello with a proof made with another secret is refused the same way', () => {
  const got = run({ stored: held, afterProof: [{ hello: { mac: 'wrong', certs: [X, Y] } }] });
  expect(got.outcome).toBe('screen');
  expect(got.closedByLoader).toBe(true);
  expect(got.sent).toEqual(['auth', 'proof']);
  unchanged(got);
});

test('a hello before any challenge is refused: there is nothing it could have proved', () => {
  const got = run({ stored: held, afterAuth: [{ hello: { mac: 'none', certs: [X, Y] } }] });
  expect(got.outcome).toBe('screen');
  expect(got.sent).toEqual(['auth']);
  unchanged(got);
});

test('a fake TV that asks a paired phone to enrol and sends its own credential replaces nothing', () => {
  const got = run({
    stored: held,
    afterProof: [{ hello: { mac: 'none', certs: [X, Y], enrol: true } }],
    afterEnrol: [{ send: { t: 'enrolled', secret: evil } }],
  });
  expect(got.sent).not.toContain('enrol');
  expect(got.outcome).toBe('screen');
  unchanged(got);
});

test('even a TV that proves the key cannot make a paired phone enrol again or take a credential it did not ask for', () => {
  const got = run({
    stored: held, secret: credential,
    afterProof: [{ hello: { mac: 'valid', certs: [A, B], enrol: true } }, { send: { t: 'enrolled', secret: evil } }],
  });
  expect(got.sent).not.toContain('enrol');
  expect(got.outcome).toBe('panel asked for');
  expect(got.stored['tv.local:47801']?.secret).toBe(credential);
});

test('a refusal on a record whose hashes came from a link forgets it, and does not try the link\'s code', () => {
  // The 4401 may come from whoever answers at a hash a link named. Trying the code that link
  // carried would pair the page with whoever wrote the link, in place of the real TV.
  const got = run({ stored: { 'tv.local:47801': stale }, afterAuth: [{ close: 4401 }] });
  expect(got.connections).toBe(1);
  expect(got.tokens).toEqual([tokenOf(credential)]);
  expect(got.outcome).toBe('screen');
  expect(got.stored).toEqual({});
});

test('a positive control: a refusal from the TV whose hashes it proved tries the scanned code once', () => {
  // The TV removed this phone; the owner scanned its code again: the page enrols with that code.
  const got = run({ stored: { 'tv.local:47801': { ...paired, code } }, afterAuth: [{ close: 4401 }] });
  expect(got.tokens).toEqual([tokenOf(credential), tokenOf(code)]);
});

/** Every message type the loader or the panel reads, from their sources, and one nobody does. */
function knownTypes(): string[] {
  const panel = join(root, 'Packages/BrowserCore/PhonePanel/src');
  const sources = [join(root, 'Packages/BrowserCore/Loader/src/loader.ts'),
    ...readdirSync(panel).filter((name) => /\.tsx?$/.test(name)).map((name) => join(panel, name))]
    .map((path) => readFileSync(path, 'utf8')).join('\n');
  const types = new Set([...sources.matchAll(/\b(?:message|m)\.t\s*[!=]==\s*'([a-z-]+)'/g)].map((m) => m[1]));
  types.add('no-such-message');
  return [...types].filter((t) => !['challenge', 'hello', 'close'].includes(t)).sort();
}

test('before the TV proves itself, every other message the loader or the panel knows has no effect', () => {
  // The design note lists what the loader reads before the proof: a challenge, a hello that
  // carries the proof, a refusal. Each other message comes before a 4409, which ends the session
  // in order: if one had an effect, it shows in what the loader sent or stored, or in the page.
  const types = knownTypes();
  expect(types).toContain('certs');
  expect(types).toContain('enrolled');
  expect(types).toContain('state');
  for (const t of types) {
    const got = run({
      stored: held, secret: credential,
      afterProof: [{
        send: {
          t, certs: [X, Y], secret: evil, match: '42', ttl: 600, html: '<p id="fake">', css: '', js: '', strings: '{}',
          lang: 'en', code: 'opened', tabs: [], favorites: [], profiles: [], phoneLocked: false,
        },
      }, { close: 4409 }],
    });
    expect([t, got.outcome, got.sent]).toEqual([t, 'screen', ['auth', 'proof']]);
    expect([t, got.stored['tv.local:47801']?.secret, got.stored['tv.local:47801']?.certs]).toEqual([t, credential, [A, B]]);
  }
});
