// The phone side of the remote's channel (docs/remote.md): the key and token from a secret (the
// code's, or a phone's own credential), finding the TV's port, enrolling with the code, and a
// WebSocket whose messages are sealed with the same nacl.js the panel loads. Shared by e2e.mts,
// e2e-secure.mts, wb.mts and the monkey. Runs on Bun (global WebSocket).

import { createHash } from 'node:crypto';
import { request, type IncomingHttpHeaders, type OutgoingHttpHeaders } from 'node:http';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

/** The parts of the vendored tweetnacl-js the scripts use. */
export interface Nacl {
  hash(message: Uint8Array): Uint8Array;
  randomBytes(length: number): Uint8Array;
  secretbox: ((message: Uint8Array, nonce: Uint8Array, key: Uint8Array) => Uint8Array) & {
    open(box: Uint8Array, nonce: Uint8Array, key: Uint8Array): Uint8Array | null;
  };
}

/** A decoded message from the TV: `t` names its kind, the rest is the JSON the app sent. */
export type Message = { t: string; [field: string]: any };

/** What the TV publishes (RemoteState and RemoteScreen in BrowserRemote); optionals are left out
 *  when empty. */
export interface Tab { id: string; title: string; url: string; active: boolean; letter?: string; color?: string; darkInk: boolean }
export interface ScreenControl { l: string; v?: string; h?: string; k: string; f?: boolean; d?: boolean; s?: boolean; x?: boolean }
export interface Screen { id: number; sections: { title?: string; controls: ScreenControl[] }[] }
export interface SiteSetting { key: string; value?: string; fallback?: string; enabled: boolean; choices?: string[] }
export interface State extends Message {
  page?: { title: string; url: string };
  tabs: Tab[];
  /** The start page's favourites (StartPageShelf.shownFavorites), each with the tile the TV draws. */
  favorites: { id: string; title: string; url: string; letter?: string; color: string; darkInk: boolean }[];
  prompt?: { title?: string; secure: boolean };
  media?: { title?: string; playing: boolean; time: number; duration?: number; rate: number; native: boolean };
  site?: { name?: string; isPrivate: boolean; zoom: number; settings: SiteSetting[]; actions: Record<string, boolean> };
  screen?: Screen;
  profile?: { id: string; name: string; symbol?: string; color?: string; guest?: boolean };
  profiles?: { id: string; name: string; symbol?: string; color?: string; guest?: boolean }[];
  pin?: {
    profile: string; digits: number; step: 'current' | 'new' | 'confirm'; msg?: 'wrong' | 'mismatch' | 'wait';
    /** A direction pattern's pad, and its length; absent for a PIN. */
    kind?: 'pattern'; of?: number;
  };
  /** This session waits for the active profile's PIN (`SessionLocks`). */
  phoneLocked?: boolean;
}

export interface RawResponse {
  status: number | undefined;
  headers?: IncomingHttpHeaders;
  body: string;
}

const here = dirname(fileURLToPath(import.meta.url));
export const nacl: Nacl = createRequire(import.meta.url)(
  join(here, '../../Packages/BrowserCore/Sources/BrowserRemote/Panel/nacl.js'));

/** The ports the TV's remote may listen on: 47801 to 47803, or a simulator's own range once
 *  `usePortBase` moved them (`-WBRemotePortBase`, scripts/sim/ports.mts). */
export const ports = [47801, 47802, 47803];
/** Moves `ports` to `base`, `base + 1` and `base + 2`, the range the app was launched with. */
export function usePortBase(base: number): void {
  ports.splice(0, ports.length, base, base + 1, base + 2);
}
/** The WebSocket protocol of loader protocol v2. */
export const PROTOCOL = 'tvremote.v2';
export const b64url = (bytes: Uint8Array): string => Buffer.from(bytes).toString('base64url');
export const utf8 = (text: string): Uint8Array => new Uint8Array(Buffer.from(text, 'utf8'));
export const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

/** For a check that something does not happen where nothing can prove it sooner: no answer of the
 *  TV's to wait for, and no order to lean on (a second connection, a handshake WebKit leaves
 *  pending). Waits `ms` and returns the words the check prints with its result, so a pass says it
 *  rested on a fixed wait, which a busy Mac can fool: the thing may happen after the check looked
 *  (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md). `lint:refusals` takes a wait
 *  right before a check only in this form. */
export async function fixedWait(ms: number, why: string): Promise<string> {
  await sleep(ms);
  return `a fixed wait of ${ms / 1000} s: ${why}`;
}

/** The short code the TV shows under the QR code for `code` (ShortCode.of in BrowserRemote). */
export function shortCodeOf(code: Uint8Array): string {
  const alphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
  const digest = createHash('sha512').update(Buffer.concat([Buffer.from('tvremote/v2/short-of'), code])).digest();
  let value = digest.readBigUInt64BE(0);
  let text = '';
  for (let i = 0; i < 7; i++) {
    text += alphabet[Number(value % 31n)];
    value /= 31n;
  }
  return text;
}

/** The secret a typed short code stands for (ShortCode.pairing in BrowserRemote). */
export function typedSecret(short: string): Uint8Array {
  return new Uint8Array(createHash('sha512').update(`tvremote/v2/short${short}`).digest().subarray(0, 32));
}

/** The key and token both sides derive from a 32-byte secret. */
export function pairingKeys(secret: Uint8Array): { key: Uint8Array; token: string } {
  const derive = (label: string) => nacl.hash(new Uint8Array([...utf8(label), ...secret]));
  return { key: derive('tvremote/v1/key').slice(0, 32), token: b64url(derive('tvremote/v1/token').slice(0, 18)) };
}

/** A plain HTTP request with exactly the headers given, for requests a browser would not make. */
export function raw(host: string, port: number, method: string, path: string,
  headers: OutgoingHttpHeaders): Promise<RawResponse> {
  return new Promise((resolve) => {
    const req = request({ host, port, method, path, headers, setHost: false, timeout: 5000 }, (res) => {
      let body = '';
      res.on('data', (chunk) => { body += chunk; });
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body }));
    });
    req.on('error', (error) => resolve({ status: 0, body: String(error) }));
    req.on('timeout', () => req.destroy(new Error('timeout')));
    req.end();
  });
}

/** The first port where the TV serves the panel, trying for `ms`; null when none answers. With a
 *  `token`, only a port whose WebSocket accepts it: simulators share the Mac's loopback, so an app
 *  launched without its simulator's range (`usePortBase`) can still hold one of these. */
export async function findPort(host: string, ms = 20000, token: string | null = null): Promise<number | null> {
  for (let waited = 0; waited <= ms; waited += 500) {
    for (const port of ports) {
      const response = await raw(host, port, 'GET', '/', { Host: `${host}:${port}` });
      if (response.status === 200 && response.body.includes('nacl.js') && (!token || await accepts(host, port, token))) {
        return port;
      }
    }
    await sleep(500);
  }
  return null;
}

/** Whether the WebSocket on `port` says hello to `token`. An unknown token gets a socket too, which
 *  the TV closes with 4401 before any message. */
function accepts(host: string, port: number, token: string): Promise<boolean> {
  return new Promise((resolve) => {
    const ws = new WebSocket(`ws://${host}:${port}/ws`, [PROTOCOL, `tvremote.token.${token}`]);
    const done = (ok: boolean) => { clearTimeout(timer); ws.onmessage = ws.onclose = ws.onerror = null; ws.close(); resolve(ok); };
    const timer = setTimeout(() => done(false), 3000);
    ws.onmessage = () => done(true);
    ws.onclose = ws.onerror = () => done(false);
  });
}

/** The close code a socket opened with `token` ends with, or null when it says hello instead. */
export function closeCode(host: string, port: number, token: string, protocol = PROTOCOL): Promise<number | null> {
  return new Promise((resolve) => {
    const ws = new WebSocket(`ws://${host}:${port}/ws`, [protocol, `tvremote.token.${token}`]);
    const timer = setTimeout(() => { ws.close(); resolve(null); }, 3000);
    ws.onmessage = () => { clearTimeout(timer); ws.onclose = null; ws.close(); resolve(null); };
    ws.onclose = (event) => { clearTimeout(timer); resolve(event.code); };
    ws.onerror = () => {};
  });
}

/** Enrols a phone named `name` with the code's secret: its own credential (32 bytes), or null. */
export async function enrol(host: string, port: number, code: Uint8Array, name: string): Promise<Uint8Array | null> {
  const channel = new Channel({ host, port, ...pairingKeys(code) });
  try {
    await channel.open();
  } catch {
    return null;
  }
  const hello = channel.hello;
  const answer = channel.next((m) => m.t === 'enrolled');
  if (hello?.enrol === true) channel.send({ t: 'enrol', name });
  const enrolled = hello?.enrol === true ? await answer : null;
  channel.close();
  const secret = typeof enrolled?.secret === 'string' ? new Uint8Array(Buffer.from(enrolled.secret, 'base64url')) : null;
  return secret?.length === 32 ? secret : null;
}

export interface ChannelOptions {
  host: string;
  port: number;
  key: Uint8Array;
  token: string;
}

/** One paired WebSocket: opens, says hello, seals what it sends and opens what it receives. */
export class Channel {
  host: string;
  port: number;
  key: Uint8Array;
  token: string;
  sent = 0;
  closed: number | null = null;
  listeners: ((message: Message) => void)[] = [];
  challenge?: string;
  /** The TV's first message; `enrol` is set when the secret was the code's. */
  hello?: Message;
  ws!: WebSocket;

  constructor({ host, port, key, token }: ChannelOptions) {
    this.host = host;
    this.port = port;
    this.key = key;
    this.token = token;
  }

  open(): Promise<this> {
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(`ws://${this.host}:${this.port}/ws`, [PROTOCOL, `tvremote.token.${this.token}`]);
      ws.binaryType = 'arraybuffer';
      this.ws = ws;
      ws.onmessage = (event) => {
        const bytes = new Uint8Array(event.data as ArrayBuffer);
        const plain = nacl.secretbox.open(bytes.subarray(24), bytes.subarray(0, 24), this.key);
        if (!plain) return;
        const message: Message = JSON.parse(Buffer.from(plain).toString('utf8'));
        if (message.t === 'hello') { this.challenge = message.ch; this.hello = message; resolve(this); }
        this.receive(message);
        for (const listener of this.listeners) listener(message);
      };
      ws.onclose = (event) => { this.closed = event.code; reject(new Error(`closed ${event.code}`)); };
      ws.onerror = () => {};
    });
  }

  /** Subclasses keep what they need. */
  receive(_message: Message): void {}

  seal(message: Record<string, unknown>, keyBytes: Uint8Array = this.key): Uint8Array {
    const body = { ...message, ch: this.challenge, n: ++this.sent };
    const nonce = nacl.randomBytes(24);
    const box = nacl.secretbox(utf8(JSON.stringify(body)), nonce, keyBytes);
    const frame = new Uint8Array(24 + box.length);
    frame.set(nonce); frame.set(box, 24);
    return frame;
  }

  send(message: Record<string, unknown>): Uint8Array { const frame = this.seal(message); this.ws.send(frame); return frame; }

  /** The next message that satisfies `predicate`, or null after `ms`. */
  next(predicate: (message: Message) => boolean, ms = 10000): Promise<Message | null> {
    return new Promise((resolve) => {
      const timer = setTimeout(() => { remove(); resolve(null); }, ms);
      const listener = (message: Message) => { if (predicate(message)) { clearTimeout(timer); remove(); resolve(message); } };
      const remove = () => { this.listeners = this.listeners.filter((l) => l !== listener); };
      this.listeners.push(listener);
    });
  }

  close(): void { this.ws?.close(); }
}

/** A screen list the TV sent, with when it came and its controls' labels (none for the pointer). */
export interface SentScreen { at: number; labels: string[] }

/** Records every screen list `channel` is sent from now on, until `stop()`. A check that a phone
 *  never saw a control reads every list sent meanwhile: one the TV sends for a moment is gone from
 *  the last state by the time the check reads it
 *  (docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md). */
export function recordScreens(channel: Channel): {
  /** The lists sent from `at` (`Date.now()`) on that named a control. */
  withControlsSince(at: number): SentScreen[];
  stop(): void;
} {
  const sent: SentScreen[] = [];
  const listener = (message: Message) => {
    if (message.t !== 'state') return;
    const sections = ((message as State).screen?.sections ?? []);
    sent.push({ at: Date.now(), labels: sections.flatMap((section) => section.controls.map((control) => control.l)) });
  };
  channel.listeners.push(listener);
  return {
    withControlsSince: (at) => sent.filter((screen) => screen.at >= at && screen.labels.length > 0),
    stop: () => { channel.listeners = channel.listeners.filter((l) => l !== listener); },
  };
}
