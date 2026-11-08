// The phone remote's loader, protocol v1 (docs/remote.md). One page, published on a public HTTPS
// host and served by the TV itself over HTTP; `scripts/remote/loader.mts` builds it into
// loader.html. It always runs the same steps, only the transport differs:
//
// 1. Read the pairing from the QR code's fragment (which never leaves the phone), keep it in this
//    origin's storage, and take the fragment out of the address bar.
// 2. Connect. On the TV's own copy: the TV's WebSocket, every message sealed with nacl.secretbox,
//    "not protected against your network". Anywhere else: WebTransport to the TV, which must show
//    the certificate whose SHA-256 the QR code carried, and the pairing token as the first message.
// 3. Ask the TV for the panel and run it, with one transport object (`window.tvRemote`).
//
// Everything from the TV goes through textContent, except the panel's markup, which is the TV's
// own (authenticated by the pinned certificate on the secure transport).

type Message = { t?: string; [field: string]: unknown };
type Status = 'connecting' | 'open' | 'offline' | 'forgotten';

/** One TV this phone is paired with. */
interface Pairing {
  host: string;
  /** HTTP port: the TV's own copy of this page and its WebSocket. */
  web: number;
  /** UDP port of the secure transport. */
  port: number;
  /** Base64url SHA-256 of the certificates the TV may show (in use, next). */
  certs: string[];
  secret: string;
  used: number;
}

interface Nacl {
  hash(message: Uint8Array): Uint8Array;
  randomBytes(length: number): Uint8Array;
  secretbox: ((message: Uint8Array, nonce: Uint8Array, key: Uint8Array) => Uint8Array) & {
    open(box: Uint8Array, nonce: Uint8Array, key: Uint8Array): Uint8Array | null;
  };
}

const VERSION = 1;
const PATH = '/tvremote/v1';
const STORE = 'tvremote.v1.pairings';

const STRINGS: Record<string, Record<string, string>> = {
  en: {
    connecting: 'Connecting to the TV…',
    offline: 'Not connected to the TV, retrying…',
    unreachable: "Can't reach the TV. If it shows a new code, scan it again.",
    unpairedTitle: 'Not paired',
    unpairedText: "On the TV, open the menu, choose Phone Remote, and scan the code with your phone's camera.",
    forgotten: 'The TV forgot this phone. Scan the code on the TV again.',
    noSecure: "This browser can't open a protected connection to the TV.",
    openLocal: "Open the TV's own page (not protected)",
    notProtected: 'Not protected against others on this network.',
  },
  tr: {
    connecting: 'TV’ye bağlanıyor…',
    offline: 'TV’ye bağlı değil, yeniden deneniyor…',
    unreachable: 'TV’ye ulaşılamıyor. TV yeni bir kod gösteriyorsa yeniden okutun.',
    unpairedTitle: 'Eşleşmedi',
    unpairedText: 'TV’de menüyü açın, Telefon Kumandası’nı seçin ve kodu telefonunuzun kamerasıyla okutun.',
    forgotten: 'TV bu telefonu unuttu. TV’deki kodu yeniden okutun.',
    noSecure: 'Bu tarayıcı TV’ye korumalı bir bağlantı açamıyor.',
    openLocal: 'TV’nin kendi sayfasını aç (korumasız)',
    notProtected: 'Bu ağdaki başkalarına karşı korumalı değil.',
  },
};
const lang = (navigator.language || 'en').toLowerCase().startsWith('tr') ? 'tr' : 'en';
const t = (key: string): string => STRINGS[lang][key] ?? STRINGS.en[key] ?? key;
const $ = (id: string): HTMLElement | null => document.getElementById(id);

// ---- Bytes --------------------------------------------------------------------------------------

const utf8 = (text: string): Uint8Array<ArrayBuffer> => new TextEncoder().encode(text);
const concat = (a: Uint8Array, b: Uint8Array): Uint8Array<ArrayBuffer> => {
  const out = new Uint8Array(a.length + b.length);
  out.set(a, 0);
  out.set(b, a.length);
  return out;
};
const base64url = (bytes: Uint8Array): string =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
function fromBase64url(text: string): Uint8Array | null {
  if (!/^[A-Za-z0-9_-]+$/.test(text)) return null;
  let s = text.replace(/-/g, '+').replace(/_/g, '/');
  while (s.length % 4) s += '=';
  try {
    return Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
  } catch {
    return null;
  }
}

// ---- Pairings -----------------------------------------------------------------------------------
// Kept per TV in this origin's storage, keyed by the TV's address and HTTP port. Only the TV, over
// an authenticated session, changes the certificates; only a 4401 from the TV removes a pairing.

const keyOf = (p: Pairing): string => `${p.host.toLowerCase()}:${p.web}`;

function loadAll(): Record<string, Pairing> {
  try {
    return JSON.parse(localStorage.getItem(STORE) || '{}') as Record<string, Pairing>;
  } catch {
    return {};
  }
}

function save(p: Pairing): void {
  const all = loadAll();
  all[keyOf(p)] = p;
  try {
    localStorage.setItem(STORE, JSON.stringify(all));
  } catch {}
}

function forget(p: Pairing): void {
  const all = loadAll();
  delete all[keyOf(p)];
  try {
    localStorage.setItem(STORE, JSON.stringify(all));
  } catch {}
}

/** The pairing in the fragment (stored, and the fragment cleared), else the last one used. */
function readPairing(): Pairing | null {
  const params = new URLSearchParams(location.hash.slice(1));
  if (params.has('s')) history.replaceState(null, '', location.pathname + location.search);
  const host = params.get('a') || '';
  const web = Number(params.get('w'));
  const secret = params.get('s') || '';
  if (Number(params.get('v')) === VERSION && /^[A-Za-z0-9.-]+$/.test(host) && web > 0
    && fromBase64url(secret)?.length === 32) {
    const certs = (params.get('c') || '').split(',').filter((h) => fromBase64url(h)?.length === 32);
    const fresh: Pairing = { host, web, port: Number(params.get('p')) || 0, certs, secret, used: Date.now() };
    save(fresh);
    return fresh;
  }
  const saved = Object.values(loadAll()).sort((a, b) => b.used - a.used);
  return saved[0] ?? null;
}

// ---- Screens before the panel -------------------------------------------------------------------

function show(title: string | null, text: string, link?: { href: string; label: string }): void {
  const boot = $('boot');
  if (!boot) {
    document.body.textContent = '';
    const fresh = document.createElement('main');
    fresh.id = 'boot';
    document.body.append(fresh);
    return show(title, text, link);
  }
  boot.textContent = '';
  if (title) {
    const h = document.createElement('h1');
    h.textContent = title;
    boot.append(h);
  }
  const p = document.createElement('p');
  p.textContent = text;
  boot.append(p);
  if (link) {
    const a = document.createElement('a');
    a.href = link.href;
    a.textContent = link.label;
    boot.append(a);
  }
}

// ---- Transports ---------------------------------------------------------------------------------
// A link is one connection; the transport reconnects it with a jittered backoff (0.5 s doubling to
// 10 s), drops it while the page is hidden, and hands the panel the messages in order.

interface Link {
  send(message: Message): boolean;
  close(): void;
}

type LinkEvents = { open(): void; message(m: Message): void; closed(forgotten: boolean): void };

/** The TV's own WebSocket: sealed messages, a per-connection challenge and counters. */
function socketLink(p: Pairing, nacl: Nacl, on: LinkEvents): Link {
  const secret = fromBase64url(p.secret) ?? new Uint8Array();
  const derive = (label: string) => nacl.hash(concat(utf8(label), secret));
  const key = derive('tvremote/v1/key').subarray(0, 32);
  const token = base64url(derive('tvremote/v1/token').subarray(0, 18));
  const ws = new WebSocket(`ws://${location.host}/ws`, ['tvremote.v1', `tvremote.token.${token}`]);
  ws.binaryType = 'arraybuffer';
  let challenge: unknown = null;
  let sent = 0;
  let received = 0;
  let done = false;
  ws.onmessage = (event) => {
    const bytes = new Uint8Array(event.data as ArrayBuffer);
    if (bytes.length < 40) return;
    const plain = nacl.secretbox.open(bytes.subarray(24), bytes.subarray(0, 24), key);
    if (!plain) return;
    let message: Message;
    try {
      message = JSON.parse(new TextDecoder().decode(plain)) as Message;
    } catch {
      return;
    }
    // The TV counts its messages; an old one replayed into this socket is dropped.
    if (typeof message.n !== 'number' || message.n <= received) return;
    received = message.n;
    if (message.t === 'hello') {
      challenge = message.ch;
      on.open();
    } else {
      on.message(message);
    }
  };
  ws.onclose = (event) => {
    if (done) return;
    done = true;
    on.closed(event.code === 4401);
  };
  return {
    send(message) {
      if (ws.readyState !== WebSocket.OPEN || !challenge) return false;
      const nonce = nacl.randomBytes(24);
      const body = utf8(JSON.stringify({ ...message, ch: challenge, n: ++sent }));
      ws.send(concat(nonce, nacl.secretbox(body, nonce, key)));
      return true;
    },
    close() {
      done = true;
      ws.close(1000);
    },
  };
}

/** WebTransport to the TV, pinned to its certificate; messages are length-prefixed JSON on one
 *  stream, and the first one is the pairing token. */
function secureLink(p: Pairing, token: string, on: LinkEvents): Link {
  const hashes = p.certs.map((h) => ({ algorithm: 'sha-256', value: fromBase64url(h) as Uint8Array<ArrayBuffer> }));
  const wt = new WebTransport(`https://${p.host}:${p.port}${PATH}`, { serverCertificateHashes: hashes });
  let writer: WritableStreamDefaultWriter<Uint8Array> | null = null;
  let isOpen = false;
  let done = false;
  let forgotten = false;
  const finish = () => {
    if (done) return;
    done = true;
    on.closed(forgotten);
  };
  const frame = (message: Message): Uint8Array => {
    const body = utf8(JSON.stringify(message));
    const out = new Uint8Array(4 + body.length);
    new DataView(out.buffer).setUint32(0, body.length);
    out.set(body, 4);
    return out;
  };
  (async () => {
    await wt.ready;
    const stream = await wt.createBidirectionalStream();
    writer = stream.writable.getWriter();
    await writer.write(frame({ t: 'auth', v: VERSION, token }));
    const reader = stream.readable.getReader();
    let buffer = new Uint8Array();
    for (;;) {
      const { value, done: ended } = await reader.read();
      if (ended) break;
      buffer = concat(buffer, value);
      while (buffer.length >= 4) {
        const length = new DataView(buffer.buffer, buffer.byteOffset).getUint32(0);
        if (buffer.length < 4 + length) break;
        const message = JSON.parse(new TextDecoder().decode(buffer.subarray(4, 4 + length))) as Message;
        buffer = buffer.slice(4 + length);
        if (message.t === 'hello' || message.t === 'certs') {
          const sent: unknown[] = Array.isArray(message.certs) ? message.certs : [];
          const certs = sent.filter((h): h is string => typeof h === 'string' && fromBase64url(h)?.length === 32);
          if (certs.length) save({ ...p, certs, used: Date.now() });
          if (message.t === 'hello') {
            isOpen = true;
            on.open();
          }
        } else if (message.t === 'close') {
          forgotten = message.code === 4401;
        } else if (isOpen) {
          on.message(message);
        }
      }
    }
  })().catch(() => {}).finally(() => {
    try {
      wt.close();
    } catch {}
    finish();
  });
  wt.closed.then((info) => {
    if (info.closeCode === 4401) forgotten = true;
  }).catch(() => {}).finally(finish);
  return {
    send(message) {
      if (!isOpen || !writer) return false;
      writer.write(frame(message)).catch(() => {});
      return true;
    },
    close() {
      done = true;
      try {
        wt.close();
      } catch {}
    },
  };
}

class Transport {
  status: Status = 'connecting';
  readonly secure: boolean;
  onstatus: ((status: Status) => void) | null = null;
  private handler: ((message: Message) => void) | null = null;
  private waiting: Message[] = [];
  private link: Link | null = null;
  private failures = 0;
  private everOpen = false;
  private retry = 0;

  /** `onOpen` runs after every hello; `onForgotten` when the TV no longer knows the pairing. */
  constructor(private readonly make: (on: LinkEvents) => Link, secure: boolean,
    private readonly onOpen: () => void, private readonly onForgotten: () => void) {
    this.secure = secure;
    document.addEventListener('visibilitychange', () => (document.hidden ? this.drop() : this.connect()));
    addEventListener('pagehide', () => this.drop());
    addEventListener('pageshow', () => this.connect());
  }

  /** The panel's message handler; messages that came before it are handed over first. */
  set onmessage(handler: ((message: Message) => void) | null) {
    this.handler = handler;
    const queued = this.waiting;
    this.waiting = [];
    if (handler) queued.forEach(handler);
  }

  get onmessage(): ((message: Message) => void) | null {
    return this.handler;
  }

  send(message: Message): boolean {
    return this.link?.send(message) ?? false;
  }

  close(): void {
    this.drop();
    this.set('offline');
  }

  connect(): void {
    if (this.link || this.status === 'forgotten' || document.hidden) return;
    clearTimeout(this.retry);
    this.set('connecting');
    this.link = this.make({
      open: () => {
        this.failures = 0;
        this.everOpen = true;
        this.set('open');
        this.onOpen();
      },
      message: (message) => {
        if (message.t === 'bundle') {
          run(message, this);
        } else if (this.handler) {
          this.handler(message);
        } else if (this.waiting.length < 100) {
          this.waiting.push(message);
        }
      },
      closed: (forgotten) => {
        this.link = null;
        if (forgotten) {
          this.set('forgotten');
          return this.onForgotten();
        }
        this.set('offline');
        if (document.hidden) return;
        const delay = Math.min(10000, 500 * 2 ** this.failures) * (0.75 + Math.random() * 0.5);
        this.failures = Math.min(this.failures + 1, 6);
        this.retry = setTimeout(() => this.connect(), delay);
      },
    });
  }

  private drop(): void {
    clearTimeout(this.retry);
    const link = this.link;
    this.link = null;
    link?.close();
  }

  private set(status: Status): void {
    this.status = status;
    if (!this.everOpen && status === 'connecting') show(null, t(this.failures >= 4 ? 'unreachable' : 'connecting'));
    this.onstatus?.(status);
  }
}

// ---- The panel ----------------------------------------------------------------------------------

let ran = false;

/** Puts the TV's panel in the page and runs it. Its script and style become blob: URLs, which the
 *  page's CSP allows; nothing is evaluated as a string. */
function run(bundle: Message, transport: Transport): void {
  if (ran || typeof bundle.html !== 'string' || typeof bundle.css !== 'string' || typeof bundle.js !== 'string') return;
  ran = true;
  document.body.textContent = '';
  document.body.insertAdjacentHTML('afterbegin', bundle.html);
  if (!transport.secure) {
    const note = document.createElement('div');
    note.id = 'unprotected';
    note.textContent = t('notProtected');
    document.body.prepend(note);
  }
  document.documentElement.dataset.transport = transport.secure ? 'secure' : 'local';
  const style = document.createElement('link');
  style.rel = 'stylesheet';
  style.href = URL.createObjectURL(new Blob([bundle.css], { type: 'text/css' }));
  document.head.append(style);
  (window as unknown as { tvRemote: Transport }).tvRemote = transport;
  const script = document.createElement('script');
  script.src = URL.createObjectURL(new Blob([bundle.js], { type: 'text/javascript' }));
  document.body.append(script);
}

// ---- Start --------------------------------------------------------------------------------------

/** nacl.js from the TV's own copy, run as a blob: script (the CSP allows no other). */
async function loadNacl(): Promise<Nacl> {
  const text = await (await fetch('nacl.js', { cache: 'no-store' })).text();
  await new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = URL.createObjectURL(new Blob([text], { type: 'text/javascript' }));
    script.onload = resolve;
    script.onerror = reject;
    document.head.append(script);
  });
  return (window as unknown as { nacl: Nacl }).nacl;
}

/** The pairing token, as the TV derives it: SHA-512 of the label and the secret. */
async function tokenOf(p: Pairing): Promise<string> {
  const secret = fromBase64url(p.secret) ?? new Uint8Array();
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-512', concat(utf8('tvremote/v1/token'), secret)));
  return base64url(digest.subarray(0, 18));
}

async function start(): Promise<void> {
  // The public copy opens offline after its first visit. The TV's copy is on plain HTTP, where
  // browsers have no service workers.
  if (isSecureContext && 'serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});
  const pairing = readPairing();
  if (!pairing) return show(t('unpairedTitle'), t('unpairedText'));
  const forgotten = () => {
    forget(pairing);
    show(null, t('forgotten'));
  };
  // Until the panel runs, every hello asks for it.
  const askForPanel = (transport: Transport | null) => {
    if (!ran) transport?.send({ t: 'bundle' });
  };
  // The TV's own copy talks to the TV it came from; every other copy needs the pinned certificate.
  const servedByTV = location.host.toLowerCase() === `${pairing.host.toLowerCase()}:${pairing.web}`;
  if (servedByTV) {
    const nacl = await loadNacl();
    let transport: Transport | null = null;
    transport = new Transport((on) => socketLink(pairing, nacl, on), false, () => askForPanel(transport), forgotten);
    return transport.connect();
  }
  if (!isSecureContext || typeof WebTransport !== 'function' || !pairing.port || !pairing.certs.length) {
    const fragment = `v=${VERSION}&a=${pairing.host}&w=${pairing.web}&s=${pairing.secret}`;
    return show(null, t('noSecure'), { href: `http://${pairing.host}:${pairing.web}/#${fragment}`, label: t('openLocal') });
  }
  const token = await tokenOf(pairing);
  let transport: Transport | null = null;
  transport = new Transport((on) => secureLink(loadAll()[keyOf(pairing)] ?? pairing, token, on), true,
    () => askForPanel(transport), forgotten);
  transport.connect();
}

start().catch(() => show(null, t('offline')));
