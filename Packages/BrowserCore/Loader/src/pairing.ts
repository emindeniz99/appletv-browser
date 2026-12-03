// The loader's rules about which TV it talks to and what it runs, kept apart from the page so
// `scripts/remote/loader-pairing.test.mts` can check them under Bun
// (docs/design/2026-11-16-loader-transport-security.md):
//
// - a link may name only a TV on the local network (a host on the internet cannot pose as one);
// - a link that names a TV this page already holds, on any port, keeps that TV's credential, and
//   cannot change the certificates a TV that proved the key sent in the last ten days;
// - the secure transport's proofs (SecureAuth.swift on the TV): HMAC-SHA-256 under a key from the
//   secret, the phone's over the TV's challenge and the hashes this page pinned, the TV's over
//   that challenge, this page's nonce and the hashes it names. Before the TV's checks out the
//   loader reads nothing but those messages and a refusal (`PRE_PROOF`);
// - the panel runs only when it is the panel this loader was built with, and takes its strings
//   only from the table this loader pinned for its language, read as data.

/** One TV this phone is paired with. */
export interface Pairing {
  host: string;
  /** HTTP port: the TV's own copy of this page and its WebSocket. */
  web: number;
  /** UDP port of the secure transport. */
  port: number;
  /** Base64url SHA-256 of the certificates the TV may show (in use, next). */
  certs: string[];
  /** When a TV that proved the pairing's key last sent `certs` (ms since 1970). Records from before
   *  2026-12-04 hold `certsAt` instead, which a host that proved nothing could set: it is not read,
   *  so those records count as stale and take the next scan's hashes. */
  provenAt?: number;
  /** What this phone connects with: the code's secret until it enrols, then its own credential. */
  secret: string;
  /** The TV accepted `secret` as this phone's own credential. */
  enrolled?: boolean;
  /** A code scanned again while enrolled: tried once if the TV no longer knows the credential. */
  code?: string;
  /** `secret` came from a typed short code: its enrolment waits for the TV's approval. */
  typed?: boolean;
  used: number;
}

/** How long certificates the TV confirmed stay the ones it presents: each is in use ten days, and
 *  the TV always sends the one in use and the next (CertificateSchedule.period). */
export const FRESH_CERTS = 10 * 24 * 60 * 60 * 1000;

/** The most hashes this page pins (SecureAuth.maxPinned): the TV sends two. A TV that sees more
 *  in a proof refuses it with 4409. */
export const MAX_PINNED = 4;

/** Whether a TV that proved the key sent this record's hashes in the last ten days: then they are
 *  still the ones it shows, and they came from the TV, not from a link. */
export const isFresh = (p: Pairing, now: number): boolean =>
  p.provenAt !== undefined && now - p.provenAt < FRESH_CERTS;
// ---- Bytes --------------------------------------------------------------------------------------

export const utf8 = (text: string): Uint8Array<ArrayBuffer> => new TextEncoder().encode(text);
export const concat = (a: Uint8Array, b: Uint8Array): Uint8Array<ArrayBuffer> => {
  const out = new Uint8Array(a.length + b.length);
  out.set(a, 0);
  out.set(b, a.length);
  return out;
};
export const base64url = (bytes: Uint8Array): string =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
export function fromBase64url(text: string): Uint8Array | null {
  if (!/^[A-Za-z0-9_-]+$/.test(text)) return null;
  let s = text.replace(/-/g, '+').replace(/_/g, '/');
  while (s.length % 4) s += '=';
  try {
    return Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
  } catch {
    return null;
  }
}

// ---- Which TV -----------------------------------------------------------------------------------

/** Whether a link's `a` can be a TV: the TV writes its `.local` name or its IPv4 address, which on
 *  a home or shared network is private (10/8, 172.16/12, 192.168/16), link-local (169.254/16),
 *  carrier-grade NAT (100.64/10), or loopback for a simulator on this Mac. */
export function onLocalNetwork(host: string): boolean {
  const name = host.toLowerCase().replace(/\.$/, '');
  if (/^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+local$/.test(name)) return true;
  const parts = name.split('.');
  if (parts.length !== 4 || !parts.every((p) => /^(0|[1-9][0-9]{0,2})$/.test(p) && Number(p) <= 255)) return false;
  const [a, b] = parts.map(Number);
  return a === 10 || a === 127 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168)
    || (a === 169 && b === 254) || (a === 100 && b >= 64 && b <= 127);
}

/** The pairing to keep for a link, given what this page already holds for that TV (`old`). An
 *  enrolled phone keeps its credential and holds the link's code only for the case the TV removed
 *  it. Hashes a TV that proved the key sent in the last ten days stay whatever the link names:
 *  narrowing them once locked a phone out until they went stale (L1 of the 2026-12-03 review), and
 *  widening them would let a link add its own. Older ones take the link's, at most `MAX_PINNED`:
 *  the TV then has to prove the key before the page opens anything (`isTVProof`), and refuses a
 *  hash that is not its own with 4409. */
export function fromLink(link: Pairing, old: Pairing | undefined, now: number): Pairing {
  const taken = { ...link, certs: link.certs.slice(0, MAX_PINNED) };
  if (!old?.enrolled) return taken;
  const fresh = isFresh(old, now);
  const certs = fresh ? old.certs : taken.certs.length ? taken.certs : old.certs;
  const code = old.secret !== link.secret ? link.secret : undefined;
  return { ...taken, certs, provenAt: fresh ? old.provenAt : undefined, secret: old.secret, enrolled: true, code };
}

/** The record this page holds for the TV a link names: the same host on any port, the newest if
 *  there are several. The TV moves to its next port when one is taken; a link that named the held
 *  host on another port used to make a second record, which a fake TV could pair with unasked. */
export function heldFor(link: Pairing, held: Pairing[]): Pairing | undefined {
  const host = link.host.toLowerCase();
  return held.filter((p) => p.host.toLowerCase() === host).sort((a, b) => b.used - a.used)[0];
}

/** Whether a link names a TV other than every one this page holds: the page then asks first. The
 *  first pairing does not ask; nor does the same TV on another port. */
export function isAnotherTV(link: Pairing, held: Pairing[]): boolean {
  const host = link.host.toLowerCase();
  return held.length > 0 && !held.some((p) => p.host.toLowerCase() === host);
}

// ---- The secure transport's proof ---------------------------------------------------------------

/** What the proof signs: the label, the TV's challenge, the pinned hashes joined by commas. */
export const proofMessage = (challenge: Uint8Array, certs: string[]): Uint8Array<ArrayBuffer> =>
  concat(concat(utf8('tvremote/v2/proof\n'), challenge), utf8(certs.join(',')));

/** The key of both proofs: an HMAC-SHA-256 key from the first 32 bytes of
 *  SHA-512(`tvremote/v2/auth` ‖ secret). Only on the secure transport, so always with WebCrypto. */
async function proofKey(secret: Uint8Array, use: 'sign' | 'verify'): Promise<CryptoKey> {
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-512', concat(utf8('tvremote/v2/auth'), secret)));
  return crypto.subtle.importKey('raw', digest.slice(0, 32), { name: 'HMAC', hash: 'SHA-256' }, false, [use]);
}

/** The proof's MAC, base64url. */
export async function proofOf(secret: Uint8Array, challenge: Uint8Array, certs: string[]): Promise<string> {
  return base64url(new Uint8Array(await crypto.subtle.sign('HMAC', await proofKey(secret, 'sign'), proofMessage(challenge, certs))));
}

/** What the TV signs in its hello: its own label, the session's challenge, this page's nonce and
 *  the hashes it names (SecureAuth.helloMAC). */
export const helloMessage = (challenge: Uint8Array, nonce: Uint8Array, certs: string[]): Uint8Array<ArrayBuffer> =>
  concat(concat(concat(utf8('tvremote/v2/hello\n'), challenge), nonce), utf8(certs.join(',')));

/** The TV's MAC for a hello, base64url (for tests and fake TVs; the loader only checks one). */
export async function helloMacOf(secret: Uint8Array, challenge: Uint8Array, nonce: Uint8Array, certs: string[]): Promise<string> {
  return base64url(new Uint8Array(await crypto.subtle.sign('HMAC', await proofKey(secret, 'sign'), helloMessage(challenge, nonce, certs))));
}

/** Whether `mac` is the TV's proof of the pairing's key for this session: a host that holds a
 *  pinned certificate but not the secret cannot make it. WebCrypto compares in constant time. */
export async function isTVProof(
  secret: Uint8Array, challenge: Uint8Array, nonce: Uint8Array, certs: string[], mac: unknown,
): Promise<boolean> {
  const bytes = typeof mac === 'string' ? fromBase64url(mac) : null;
  if (bytes?.length !== 32) return false;
  return crypto.subtle.verify('HMAC', await proofKey(secret, 'verify'), new Uint8Array(bytes), helloMessage(challenge, nonce, certs));
}

/** What the loader reads on the secure transport before the TV has proved the key: the challenge
 *  (answered with the phone's proof), the hello (opened only when its MAC checks out) and a
 *  refusal's close code. Everything else is dropped unread. The design note lists what each may do
 *  (docs/design/2026-11-16-loader-transport-security.md), and loader-fake-tv.test.mts sends every
 *  other message the loader and the panel know before the proof. */
export const PRE_PROOF: ReadonlySet<string> = new Set(['challenge', 'hello', 'close']);

// ---- The panel ----------------------------------------------------------------------------------

/** What the panel's hash covers: its three files, in one unambiguous string. */
export const panelText = (html: string, css: string, js: string): string => JSON.stringify([html, css, js]);

/** Whether the bundle is the panel whose SHA-512 (base64url) is `expected`. */
export async function isPinnedPanel(
  bundle: { html: string; css: string; js: string }, expected: string,
  sha512: (bytes: Uint8Array<ArrayBuffer>) => Promise<Uint8Array>,
): Promise<boolean> {
  return base64url(await sha512(utf8(panelText(bundle.html, bundle.css, bundle.js)))) === expected;
}

// ---- The panel's strings ------------------------------------------------------------------------
// The TV sends the panel with one language's table (`strings`, the JSON text the build wrote), and
// the loader holds the SHA-512 of every language's table (`TABLE_SHA512`), checked like the panel's.

/** One language's strings: a string, or a count's forms by plural category, for each key. */
export type Table = Record<string, string | Partial<Record<Intl.LDMLPluralRule, string>>>;

const PLURAL_FORMS = new Set(['zero', 'one', 'two', 'few', 'many', 'other']);

/** Whether `text` is the table whose SHA-512 (base64url) is `expected`; never without a pin. */
export async function isPinnedTable(
  text: string, expected: string | undefined, sha512: (bytes: Uint8Array<ArrayBuffer>) => Promise<Uint8Array>,
): Promise<boolean> {
  return typeof expected === 'string' && base64url(await sha512(utf8(text))) === expected;
}

/** The table in `text`, or null when it is not one: an object whose keys are names (a letter, then
 *  letters, digits, `_` and `-`) and whose values are strings or a count's forms with `other`. It
 *  has no prototype, so a key it lacks is not found on Object.prototype either. The panel shows
 *  each string as text (PanelStringsTests). */
export function tableOf(text: string): Table | null {
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return null;
  }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return null;
  const table: Table = Object.create(null);
  for (const [key, value] of Object.entries(parsed)) {
    if (!/^[A-Za-z][\w-]*$/.test(key)) return null;
    if (typeof value === 'string') {
      table[key] = value;
      continue;
    }
    if (!value || typeof value !== 'object' || Array.isArray(value) || typeof value.other !== 'string') return null;
    const forms: Record<string, string> = Object.create(null);
    for (const [form, word] of Object.entries(value)) {
      if (!PLURAL_FORMS.has(form) || typeof word !== 'string') return null;
      forms[form] = word;
    }
    table[key] = forms;
  }
  return table;
}
