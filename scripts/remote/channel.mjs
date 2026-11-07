// The phone side of the remote's channel (docs/remote.md): the key and token from a pairing
// secret, finding the TV's port, and a WebSocket whose messages are sealed with the same nacl.js
// the panel loads. Shared by e2e.mjs and wb.mjs. Node 22 or later (global WebSocket).

import { request } from 'node:http';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
export const nacl = createRequire(import.meta.url)(
  join(here, '../../Packages/BrowserCore/Sources/BrowserRemote/Panel/nacl.js'));

export const ports = [47801, 47802, 47803];
export const b64url = (bytes) => Buffer.from(bytes).toString('base64url');
export const utf8 = (text) => new Uint8Array(Buffer.from(text, 'utf8'));
export const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/** The key and token both sides derive from the 32-byte pairing secret. */
export function pairingKeys(secret) {
  const derive = (label) => nacl.hash(new Uint8Array([...utf8(label), ...secret]));
  return { key: derive('tvremote/v1/key').slice(0, 32), token: b64url(derive('tvremote/v1/token').slice(0, 18)) };
}

/** A plain HTTP request with exactly the headers given, for requests a browser would not make. */
export function raw(host, port, method, path, headers) {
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
 *  `token`, only a port whose WebSocket accepts it: simulators share the Mac's loopback, so
 *  another simulator's app can hold 47801 while the one under test serves 47802. */
export async function findPort(host, ms = 20000, token = null) {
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

/** Whether the WebSocket on `port` opens with `token`. */
function accepts(host, port, token) {
  return new Promise((resolve) => {
    const ws = new WebSocket(`ws://${host}:${port}/ws`, ['tvremote.v1', `tvremote.token.${token}`]);
    const done = (ok) => { clearTimeout(timer); ws.onopen = ws.onclose = ws.onerror = null; ws.close(); resolve(ok); };
    const timer = setTimeout(() => done(false), 3000);
    ws.onopen = () => done(true);
    ws.onclose = ws.onerror = () => done(false);
  });
}

/** One paired WebSocket: opens, says hello, seals what it sends and opens what it receives. */
export class Channel {
  constructor({ host, port, key, token }) {
    Object.assign(this, { host, port, key, token });
    this.sent = 0;
    this.closed = null;
    this.listeners = [];
  }

  open() {
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(`ws://${this.host}:${this.port}/ws`, ['tvremote.v1', `tvremote.token.${this.token}`]);
      ws.binaryType = 'arraybuffer';
      this.ws = ws;
      ws.onmessage = (event) => {
        const bytes = new Uint8Array(event.data);
        const plain = nacl.secretbox.open(bytes.subarray(24), bytes.subarray(0, 24), this.key);
        if (!plain) return;
        const message = JSON.parse(Buffer.from(plain).toString('utf8'));
        if (message.t === 'hello') { this.challenge = message.ch; resolve(this); }
        this.receive(message);
        for (const listener of this.listeners) listener(message);
      };
      ws.onclose = (event) => { this.closed = event.code; reject(new Error(`closed ${event.code}`)); };
      ws.onerror = () => {};
    });
  }

  /** Subclasses keep what they need. */
  receive() {}

  seal(message, keyBytes = this.key) {
    const body = { ...message, ch: this.challenge, n: ++this.sent };
    const nonce = nacl.randomBytes(24);
    const box = nacl.secretbox(utf8(JSON.stringify(body)), nonce, keyBytes);
    const frame = new Uint8Array(24 + box.length);
    frame.set(nonce); frame.set(box, 24);
    return frame;
  }

  send(message) { const frame = this.seal(message); this.ws.send(frame); return frame; }

  /** The next message that satisfies `predicate`, or null after `ms`. */
  next(predicate, ms = 10000) {
    return new Promise((resolve) => {
      const timer = setTimeout(() => { remove(); resolve(null); }, ms);
      const listener = (message) => { if (predicate(message)) { clearTimeout(timer); remove(); resolve(message); } };
      const remove = () => { this.listeners = this.listeners.filter((l) => l !== listener); };
      this.listeners.push(listener);
    });
  }

  close() { this.ws?.close(); }
}
