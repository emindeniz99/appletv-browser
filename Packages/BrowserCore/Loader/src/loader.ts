// The phone remote's loader, protocol v2 (docs/remote.md). One page, published on a public HTTPS
// host and served by the TV itself over HTTP; `scripts/remote/loader.mts` builds it into
// loader.html. It always runs the same steps, only the transport differs:
//
// 1. Read the pairing from the QR code's fragment (which never leaves the phone), keep it in this
//    origin's storage, and take the fragment out of the address bar.
// 2. Connect. On the TV's own copy: the TV's WebSocket, every message sealed with nacl.secretbox,
//    "not protected against your network". Anywhere else: WebTransport to the TV, which must show
//    the certificate whose SHA-256 the QR code carried, and the token as the first message.
// 3. The first time, enrol: the code's secret only does that, once. The TV's hello says `enrol`,
//    the loader sends a short name for this phone, and keeps the credential the TV answers with in
//    place of the code's secret. (v2's one change from v1.) The TV then shows a new code; one
//    already used is answered with 4410.
// 4. Ask the TV for the panel and run it, with one transport object (`window.tvRemote`).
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
  /** What this phone connects with: the code's secret until it enrols, then its own credential. */
  secret: string;
  /** The TV accepted `secret` as this phone's own credential. */
  enrolled?: boolean;
  /** A code scanned again while enrolled: tried once if the TV no longer knows the credential. */
  code?: string;
  used: number;
}

interface Nacl {
  hash(message: Uint8Array): Uint8Array;
  randomBytes(length: number): Uint8Array;
  secretbox: ((message: Uint8Array, nonce: Uint8Array, key: Uint8Array) => Uint8Array) & {
    open(box: Uint8Array, nonce: Uint8Array, key: Uint8Array): Uint8Array | null;
  };
}

const VERSION = 2;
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
    full: 'The TV has as many phones as it can pair. Remove one in its Settings > Phone Remote, then scan the code again.',
    used: 'This code was already used. Scan the code on the TV again.',
    expired: 'This code is no longer valid. Scan the code on the TV again.',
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
    full: 'TV eşleştirebileceği kadar telefonla eşleşmiş. TV’de Ayarlar > Telefon Kumandası’ndan birini kaldırın, sonra kodu yeniden okutun.',
    used: 'Bu kod zaten kullanıldı. TV’deki kodu yeniden okutun.',
    expired: 'Bu kod artık geçerli değil. TV’deki kodu yeniden okutun.',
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

/** The stored pairing for `p`'s TV (it changes while a session runs), else `p`. */
const current = (p: Pairing): Pairing => loadAll()[keyOf(p)] ?? p;

/** Changes some fields of the stored pairing. */
const patch = (p: Pairing, fields: Partial<Pairing>): void => save({ ...current(p), ...fields, used: Date.now() });

/** A short name for this phone, from its user agent: "iPhone · Safari". Nothing else about it. */
function deviceName(): string {
  const ua = navigator.userAgent;
  const pick = (list: [RegExp, string][]) => list.find(([re]) => re.test(ua))?.[1] ?? '';
  const device = /Macintosh/.test(ua) && navigator.maxTouchPoints > 1 ? 'iPad' : pick([[/iPad/, 'iPad'],
    [/iPhone|iPod/, 'iPhone'], [/Android/, 'Android'], [/Mac OS/, 'Mac'], [/Windows/, 'Windows'], [/Linux/, 'Linux']]);
  const browser = pick([[/EdgiOS|Edg\//, 'Edge'], [/FxiOS|Firefox\//, 'Firefox'], [/CriOS|Chrome\//, 'Chrome'],
    [/Safari\//, 'Safari']]);
  return [device || 'Phone', browser].filter(Boolean).join(' · ');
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
  // A v1 code holds the same fields; its secret still enrols if the TV has not replaced it.
  if ([1, VERSION].includes(Number(params.get('v'))) && /^[A-Za-z0-9.-]+$/.test(host) && web > 0
    && fromBase64url(secret)?.length === 32) {
    const certs = (params.get('c') || '').split(',').filter((h) => fromBase64url(h)?.length === 32);
    let fresh: Pairing = { host, web, port: Number(params.get('p')) || 0, certs, secret, used: Date.now() };
    // Already enrolled with this TV: keep the credential (the TV lists this phone once), and the
    // code only for the case the TV removed this phone meanwhile.
    const old = loadAll()[keyOf(fresh)];
    if (old?.enrolled && old.secret !== secret) fresh = { ...fresh, secret: old.secret, enrolled: true, code: secret };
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

/** `closed` gets the TV's close code: 4401 forgotten, 4410 a used code, 4429 no room for another
 *  phone. */
type LinkEvents = { open(hello: Message): void; message(m: Message): void; closed(code: number): void };

/** The TV's own WebSocket: sealed messages, a per-connection challenge and counters. */
function socketLink(p: Pairing, nacl: Nacl, on: LinkEvents): Link {
  const secret = fromBase64url(current(p).secret) ?? new Uint8Array();
  const derive = (label: string) => nacl.hash(concat(utf8(label), secret));
  const key = derive('tvremote/v1/key').subarray(0, 32);
  const token = base64url(derive('tvremote/v1/token').subarray(0, 18));
  const ws = new WebSocket(`ws://${location.host}/ws`, [`tvremote.v${VERSION}`, `tvremote.token.${token}`]);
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
      on.open(message);
    } else {
      on.message(message);
    }
  };
  ws.onclose = (event) => {
    if (done) return;
    done = true;
    on.closed(event.code);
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
 *  stream, and the first one is the token. */
function secureLink(pairing: Pairing, on: LinkEvents): Link {
  const p = current(pairing);
  const hashes = p.certs.map((h) => ({ algorithm: 'sha-256', value: fromBase64url(h) as Uint8Array<ArrayBuffer> }));
  const wt = new WebTransport(`https://${p.host}:${p.port}${PATH}`, { serverCertificateHashes: hashes });
  let writer: WritableStreamDefaultWriter<Uint8Array> | null = null;
  let isOpen = false;
  let done = false;
  let code = 0;
  const finish = () => {
    if (done) return;
    done = true;
    on.closed(code);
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
    await writer.write(frame({ t: 'auth', v: VERSION, token: await tokenOf(p) }));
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
          if (certs.length) patch(p, { certs });
          if (message.t === 'hello') {
            isOpen = true;
            on.open(message);
          }
        } else if (message.t === 'close') {
          code = Number(message.code) || 0;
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
    code ||= info.closeCode ?? 0;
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

  /** `onOpen` runs after every hello, `onEnrolled` with the TV's answer to `enrol`; `onRefused`
   *  gets a 4401 or 4429 and says whether to connect again (with the code it kept). */
  constructor(private readonly make: (on: LinkEvents) => Link, secure: boolean,
    private readonly onOpen: (hello: Message) => void, private readonly onEnrolled: (m: Message) => void,
    private readonly onRefused: (code: number) => boolean) {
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
      open: (hello) => {
        this.failures = 0;
        this.everOpen = true;
        this.set('open');
        this.onOpen(hello);
      },
      message: (message) => {
        if (message.t === 'bundle') {
          run(message, this);
        } else if (message.t === 'enrolled') {
          this.onEnrolled(message);
        } else if (this.handler) {
          this.handler(message);
        } else if (this.waiting.length < 100) {
          this.waiting.push(message);
        }
      },
      closed: (code) => {
        this.link = null;
        if (code === 4401 || code === 4410 || code === 4429) {
          if (this.onRefused(code)) return this.connect();
          return this.set('forgotten');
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
  let transport: Transport | null = null;
  // The code's secret only enrols: send this phone's name, keep the credential that comes back.
  // Every other hello means the TV took what this phone holds as its own credential.
  const opened = (hello: Message) => {
    if (hello.enrol) return transport?.send({ t: 'enrol', name: deviceName() });
    const p = current(pairing);
    if (!p.enrolled || p.code) patch(p, { enrolled: true, code: undefined });
    if (!ran) transport?.send({ t: 'bundle' });
  };
  const enrolled = (m: Message) => {
    if (typeof m.secret !== 'string' || fromBase64url(m.secret)?.length !== 32) return;
    patch(pairing, { secret: m.secret, enrolled: true, code: undefined });
    if (!ran) transport?.send({ t: 'bundle' });
  };
  // A removed phone that was scanned again tries the code once; otherwise the pairing is gone. A
  // phone that never enrolled held a code: a used one (4410), or one the TV replaced (4401).
  const refused = (code: number) => {
    const p = current(pairing);
    if (code === 4401 && p.code) {
      patch(p, { secret: p.code, enrolled: false, code: undefined });
      return true;
    }
    forget(p);
    const what = code === 4429 ? 'full' : code === 4410 ? 'used' : p.enrolled ? 'forgotten' : 'expired';
    show(null, t(what));
    return false;
  };
  // The TV's own copy talks to the TV it came from; every other copy needs the pinned certificate.
  const servedByTV = location.host.toLowerCase() === `${pairing.host.toLowerCase()}:${pairing.web}`;
  if (servedByTV) {
    const nacl = await loadNacl();
    transport = new Transport((on) => socketLink(pairing, nacl, on), false, opened, enrolled, refused);
    return transport.connect();
  }
  if (!isSecureContext || typeof WebTransport !== 'function' || !pairing.port || !pairing.certs.length) {
    const fragment = `v=${VERSION}&a=${pairing.host}&w=${pairing.web}&s=${pairing.secret}`;
    return show(null, t('noSecure'), { href: `http://${pairing.host}:${pairing.web}/#${fragment}`, label: t('openLocal') });
  }
  transport = new Transport((on) => secureLink(pairing, on), true, opened, enrolled, refused);
  transport.connect();
}

start().catch(() => show(null, t('offline')));
