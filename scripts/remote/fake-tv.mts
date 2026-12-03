// A fake TV for the loader's secure transport (docs/design/2026-11-16-loader-transport-security.md,
// What the loader reads before the TV proves itself). It replaces `WebTransport` in a page and
// plays a TV from a script: what it sends after the loader's `auth`, `proof` and `enrol`. It never
// touches a network. Two places run it:
//
// - loader-fake-tv.test.mts runs the real loader.ts under Bun against it (fake-tv-run.mts gives
//   the loader a small stand-in for the page), one scenario per process;
// - e2e-secure.mts injects it, as text, into the built loader page in WebKit (wk-page.swift
//   --script), before the page's own script runs.
//
// So `installFakeTV` must stay self-contained: no imports, nothing from this module's scope. What
// the loader did goes to `globalThis.__fakeTV` (FakeTVLog).

/** One thing the fake TV sends. A hello's `mac` is the TV's proof (SecureAuth.helloMAC): `valid`
 *  with the scenario's secret, `wrong` with another, `none` without one. */
export type FakeTVStep =
  | { challenge: true }
  | { hello: { mac: 'valid' | 'wrong' | 'none'; certs: string[]; enrol?: boolean } }
  | { close: number }
  | { send: Record<string, unknown> };

export interface FakeTVScenario {
  /** Written to the page's storage before the loader runs: its pairings, by `host:port`. */
  stored?: Record<string, unknown>;
  /** The secret a TV that knows the key proves with (base64url). */
  secret?: string;
  /** After each `auth`; without it, a challenge. */
  afterAuth?: FakeTVStep[];
  /** After the loader's `proof`. */
  afterProof?: FakeTVStep[];
  /** After the loader's `enrol`. */
  afterEnrol?: FakeTVStep[];
}

export interface FakeTVLog {
  /** The `t` of every message the loader sent, in order. */
  sent: string[];
  /** The token of each `auth`: which secret the loader connected with. */
  tokens: string[];
  connections: number;
  /** The loader ended a session itself (it refused what the TV said). */
  closedByLoader: boolean;
}

export function installFakeTV(scenario: FakeTVScenario): void {
  const log: FakeTVLog = { sent: [], tokens: [], connections: 0, closedByLoader: false };
  (globalThis as unknown as { __fakeTV: FakeTVLog }).__fakeTV = log;
  if (scenario.stored) localStorage.setItem('tvremote.v1.pairings', JSON.stringify(scenario.stored));
  const enc = new TextEncoder();
  const join = (...parts: Uint8Array[]): Uint8Array<ArrayBuffer> => {
    const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
    let at = 0;
    for (const part of parts) {
      out.set(part, at);
      at += part.length;
    }
    return out;
  };
  const toB64u = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  const fromB64u = (text: string) => Uint8Array.from(atob(text.replace(/-/g, '+').replace(/_/g, '/')
    .padEnd(Math.ceil(text.length / 4) * 4, '=')), (c) => c.charCodeAt(0));
  /** SecureAuth.helloMAC: HMAC-SHA-256 under the proof key over the label, the challenge, the
   *  phone's nonce and the hashes the TV names. */
  const helloMac = async (secret: Uint8Array, challenge: Uint8Array, nonce: Uint8Array, certs: string[]) => {
    const digest = new Uint8Array(await crypto.subtle.digest('SHA-512', join(enc.encode('tvremote/v2/auth'), secret)));
    const key = await crypto.subtle.importKey('raw', digest.slice(0, 32), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    const message = join(enc.encode('tvremote/v2/hello\n'), challenge, nonce, enc.encode(certs.join(',')));
    return toB64u(new Uint8Array(await crypto.subtle.sign('HMAC', key, message)));
  };

  class FakeWebTransport {
    ready = Promise.resolve();
    closed: Promise<{ closeCode?: number }>;
    private end: (info: { closeCode?: number }) => void = () => {};
    private ended = false;

    constructor() {
      log.connections += 1;
      this.closed = new Promise((resolve) => (this.end = resolve));
    }

    async createBidirectionalStream() {
      let output: ReadableStreamDefaultController<Uint8Array> | null = null;
      const readable = new ReadableStream<Uint8Array>({ start: (controller) => { output = controller; } });
      const challenge = crypto.getRandomValues(new Uint8Array(32));
      let nonce = new Uint8Array(0);
      let buffer = new Uint8Array(0);
      const send = (message: Record<string, unknown>) => {
        if (this.ended) return;
        const body = enc.encode(JSON.stringify(message));
        const frame = new Uint8Array(4 + body.length);
        new DataView(frame.buffer).setUint32(0, body.length);
        frame.set(body, 4);
        output?.enqueue(frame);
      };
      const play = async (steps: FakeTVStep[]) => {
        for (const step of steps) {
          if ('challenge' in step) {
            send({ t: 'challenge', ch: toB64u(challenge) });
          } else if ('hello' in step) {
            const { mac, certs, enrol } = step.hello;
            const secret = mac === 'valid' && scenario.secret ? fromB64u(scenario.secret) : crypto.getRandomValues(new Uint8Array(32));
            const hello: Record<string, unknown> = { t: 'hello', v: 2, certs };
            if (mac !== 'none') hello.mac = await helloMac(secret, challenge, nonce, certs);
            if (enrol) hello.enrol = true;
            send(hello);
          } else if ('close' in step) {
            // As the TV ends a refused session: the code on the stream, then the session's own.
            send({ t: 'close', code: step.close });
            this.ended = true;
            output?.close();
            this.end({ closeCode: step.close });
          } else {
            send(step.send);
          }
        }
      };
      const writable = new WritableStream<Uint8Array>({
        write: async (chunk) => {
          buffer = join(buffer, chunk);
          while (buffer.length >= 4) {
            const length = new DataView(buffer.buffer, buffer.byteOffset).getUint32(0);
            if (buffer.length < 4 + length) break;
            const message = JSON.parse(new TextDecoder().decode(buffer.subarray(4, 4 + length))) as Record<string, unknown>;
            buffer = buffer.slice(4 + length);
            log.sent.push(String(message.t));
            if (message.t === 'auth') {
              log.tokens.push(String(message.token));
              await play(scenario.afterAuth ?? [{ challenge: true }]);
            } else if (message.t === 'proof') {
              nonce = typeof message.nonce === 'string' ? fromB64u(message.nonce) : new Uint8Array(0);
              await play(scenario.afterProof ?? []);
            } else if (message.t === 'enrol') {
              await play(scenario.afterEnrol ?? []);
            }
          }
        },
      });
      return { readable, writable };
    }

    close() {
      if (!this.ended) log.closedByLoader = true;
      this.ended = true;
      this.end({ closeCode: 0 });
    }
  }
  (globalThis as unknown as { WebTransport: unknown }).WebTransport = FakeWebTransport;
}
