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
// 4. Ask the TV for the panel and this phone's language's table (bundle v2), and run the panel with
//    one transport object (`window.tvRemote`), which hands it the table.
//
// Open on TV (docs/design/open-on-tv.md): an iOS Shortcut opens this page with a link in the
// fragment and a key this browser made for it; the link goes to the TV over the paired session.
//
// Two more ways in. A phone that cannot scan types the short code shown under the QR code: the
// TV asks "Allow a new phone?" with a number this page shows, and only Allow pairs it. And a
// paired page offers "Add to Home Screen": the TV gives it a one-time transfer secret (ten
// minutes) that goes in the address only while the user adds the page; the Home Screen copy
// pairs with it as a phone of its own. The address never holds a phone's credential.
//
// Everything from the TV goes through textContent, except the panel's markup. On the secure
// transport the panel runs only if it is byte for byte the one this loader was built with
// (`PANEL_SHA512`, set by scripts/remote/loader.mts), and with the table only if it is byte for byte
// the one built for the language asked (`TABLE_SHA512`): any host that answers with a certificate a
// link names counts as a TV, and its script would run in the origin that holds every TV's
// credential (docs/design/2026-11-16-loader-transport-security.md,
// docs/design/2026-12-03-panel-language-tables.md). The TV's own copy talks only to the TV that
// served it, which serves the page itself too.

import {
  base64url, concat, fromBase64url, fromLink, heldFor, isAnotherTV, isFresh, isPinnedPanel, isPinnedTable, isTVProof,
  MAX_PINNED, onLocalNetwork, PRE_PROOF, proofOf, tableOf, utf8, type Pairing, type Table,
} from './pairing';
import { pickLanguage } from './language';
import translations from './languages';

/** The SHA-512 of the panel this loader runs (`panelText` in pairing.ts), base64url. */
declare const PANEL_SHA512: string;
/** The SHA-512 of each language's table, by language (`en`, `de`, `pt-BR`…), base64url. */
declare const TABLE_SHA512: Record<string, string>;
/** The same, named once: the build writes the object wherever the name above appears. */
const tablePins: Record<string, string> = TABLE_SHA512;

type Message = { t?: string; [field: string]: unknown };
type Status = 'connecting' | 'open' | 'offline' | 'forgotten';

interface Nacl {
  hash(message: Uint8Array): Uint8Array;
  randomBytes(length: number): Uint8Array;
  scalarMult(n: Uint8Array, p: Uint8Array): Uint8Array;
  box: { keyPair(): { publicKey: Uint8Array; secretKey: Uint8Array } };
  secretbox: ((message: Uint8Array, nonce: Uint8Array, key: Uint8Array) => Uint8Array) & {
    open(box: Uint8Array, nonce: Uint8Array, key: Uint8Array): Uint8Array | null;
  };
}

const VERSION = 2;
const PATH = '/tvremote/v1';
/** The close code for a TV that showed a certificate this page pinned but is not this pairing's
 *  TV: 4409 when the TV says so, and a hello without the TV's proof. The pairing stays. */
const NOT_THE_TV = 4409;
const STORE = 'tvremote.v1.pairings';
/** The last TV this page paired with, without any secret: where a typed code goes. */
const LAST_TV = 'tvremote.v1.tv';
/** The short code's alphabet: digits and capitals without 0, 1, I, L and O (ShortCode.swift). */
const SHORT = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';

const EN = {
  connecting: 'Connecting to the TV…',
  offline: 'Not connected to the TV, retrying…',
  unreachable: "Can't reach the TV. If it shows a new code, scan it again.",
  unpairedTitle: 'Not paired',
  unpairedText: "On the TV, open Settings > Phone Remote > Pair a Phone, and scan the code with your phone's camera.",
  forgotten: 'The TV forgot this phone. Scan the code on the TV again.',
  full: 'The TV has as many phones as it can pair. Remove one in its Settings > Phone Remote, then scan the code again.',
  used: 'This code was already used. Scan the code on the TV again.',
  expired: 'This code is no longer valid. Scan the code on the TV again.',
  noSecure: "This browser can't open a protected connection to the TV.",
  openLocal: "Open the TV's own page (not protected) and type the code shown on the TV",
  codeLabel: 'Or type the code shown under it on the TV',
  codeHelp: 'Seven letters and digits. The TV asks you to allow this phone.',
  codeButton: 'Pair',
  codeInvalid: 'Type the 7 characters shown under the QR code on the TV.',
  codeWrong: 'That code is not right or no longer valid. Check the code on the TV.',
  codeNeedsTV: "To type a code instead, open this page once from the TV's QR code, or use the TV's own page.",
  waiting: 'Waiting for the TV',
  approve: 'Check that the TV shows %s, then choose Allow on the TV.',
  denied: 'The TV did not allow this phone.',
  homeSteps: 'Share → Add to Home Screen',
  homeOnly: 'This tab only carries the one-time pass for the Home Screen copy. It pairs nothing here.',
  homeNetwork: "TV's own page · not protected",
  secureNetwork: 'Protected connection',
  shareSending: 'Sending to TV · %s',
  sharePair: 'Pair this phone and %s goes to the TV.',
  shareNotSetUp: "Open on TV isn't set up in this browser. Pair this phone, then in the remote: This phone > Add Open on TV Shortcut.",
  shareNotYours: "This link didn't come from your Shortcut. Nothing was sent.",
  shareOld: 'This link is old. Nothing was sent. Share it again.',
  shareBad: "This link can't be sent to the TV.",
  mismatch: "This code doesn't match the TV's certificate. Scan the code on the TV again.",
  panelVersion: "This page and the TV run different versions of the remote, so nothing from the TV was run. Use the TV's own page until this page is updated.",
  newTVTitle: 'Pair with another TV?',
  newTVText: 'This page already controls a TV. This code names another one, at %s. Continue only if you just scanned it on a TV in front of you.',
  newTVCancel: 'Cancel',
};
const STRINGS: Record<string, Record<string, string>> = { en: EN, ...translations };
const lang = pickLanguage(navigator.language || 'en', Object.keys(STRINGS));
/** The panel's language: the one whose table this page asks the TV for. The same choice as `lang`
 *  over the tables this page pinned (lint:strings keeps the two lists the same); English when the
 *  phone's language has none. */
const language = pickLanguage(navigator.language || 'en', Object.keys(tablePins));
// The page's language is the one its text is in: VoiceOver reads it with that voice, and the
// panel's round keys hyphenate a long word by its rules.
document.documentElement.lang = lang;
const t = (key: string): string => STRINGS[lang][key] ?? STRINGS.en[key] ?? key;
const $ = (id: string): HTMLElement | null => document.getElementById(id);

// ---- Pairings -----------------------------------------------------------------------------------
// Kept per TV in this origin's storage, keyed by the TV's address and HTTP port. The TV, over an
// authenticated session, changes the certificates; a link may only narrow fresh ones (`fromLink`).
// Only a 4401 from the TV removes a pairing.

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
    localStorage.setItem(LAST_TV, JSON.stringify({ host: p.host, web: p.web, port: p.port, certs: p.certs }));
  } catch {}
}

/** Whether this page runs from the Home Screen (or another installed copy) rather than a tab. */
const standalone = (): boolean =>
  (navigator as Navigator & { standalone?: boolean }).standalone === true
  || matchMedia('(display-mode: standalone)').matches;

/** The stored pairing for `p`'s TV (it changes while a session runs), else `p`. */
const current = (p: Pairing): Pairing => loadAll()[keyOf(p)] ?? p;

/** Changes some fields of the stored pairing. */
const patch = (p: Pairing, fields: Partial<Pairing>): void => save({ ...current(p), ...fields, used: Date.now() });

/** A short name for this phone, from its user agent: "iPhone · Safari". Nothing else about it. */
function deviceName(): string {
  const { device, browser } = whatThisIs();
  return [device || 'Phone', standalone() ? 'Home Screen' : browser].filter(Boolean).join(' · ');
}

/** The kind of device, its system and browser, from the user agent; what the TV lists. Safari on
 *  iOS 26 and later reports a frozen system version, so its own Version/ is used where there. */
function whatThisIs(): { device: string; os: string; browser: string } {
  const ua = navigator.userAgent;
  const pick = (list: [RegExp, string][]) => list.find(([re]) => re.test(ua))?.[1] ?? '';
  const device = /Macintosh/.test(ua) && navigator.maxTouchPoints > 1 ? 'iPad' : pick([[/iPad/, 'iPad'],
    [/iPhone|iPod/, 'iPhone'], [/Android/, 'Android'], [/Mac OS/, 'Mac'], [/Windows/, 'Windows'], [/Linux/, 'Linux']]);
  const browser = pick([[/EdgiOS|Edg\//, 'Edge'], [/FxiOS|Firefox\//, 'Firefox'], [/CriOS|Chrome\//, 'Chrome'],
    [/Safari\//, 'Safari']]);
  const version = /Version\/(\d+(?:\.\d+)?)/.exec(ua)?.[1] ?? /OS (\d+)_(\d+)/.exec(ua)?.slice(1, 3).join('.');
  const android = /Android (\d+(?:\.\d+)?)/.exec(ua)?.[1];
  const os = device === 'iPhone' || device === 'iPad' ? `iOS${version ? ` ${version}` : ''}`
    : android ? `Android ${android}` : device === 'Mac' ? 'macOS' : device;
  return { device, os, browser };
}

function forget(p: Pairing): void {
  const all = loadAll();
  delete all[keyOf(p)];
  try {
    localStorage.setItem(STORE, JSON.stringify(all));
  } catch {}
}

/** The address without its fragment: no secret stays in it. */
const clearFragment = () => history.replaceState(null, '', location.pathname + location.search);

/** The pairing in the fragment (stored, and the fragment cleared), else the last one used. The
 *  fragment holds a code (`s`, from the QR code) or a transfer secret (`x`, from "Add to Home
 *  Screen"); both only enrol. A link to a TV other than the ones this page holds is not stored
 *  yet: `confirm` asks first. */
function readPairing(): Pairing | 'transfer' | { confirm: Pairing } | null {
  const params = new URLSearchParams(location.hash.slice(1));
  // A transfer address in a tab is only there to be added to the Home Screen: it keeps its
  // fragment and pairs nothing. Launched from the Home Screen it pairs.
  if (params.has('x') && !standalone()) return 'transfer';
  if (params.has('s') || params.has('x')) clearFragment();
  const host = params.get('a') || '';
  const web = Number(params.get('w'));
  const secret = params.get('s') || params.get('x') || '';
  // A v1 code holds the same fields; its secret still enrols if the TV has not replaced it.
  // Only a TV on the local network: a host on the internet cannot pose as one.
  if ([1, VERSION].includes(Number(params.get('v'))) && onLocalNetwork(host) && web > 0
    && fromBase64url(secret)?.length === 32) {
    const certs = (params.get('c') || '').split(',').filter((h) => fromBase64url(h)?.length === 32);
    const link: Pairing = { host, web, port: Number(params.get('p')) || 0, certs, secret, used: Date.now() };
    // Already enrolled with this TV, on this port or another: keep the credential (the TV lists
    // this phone once), and the code only for the case the TV removed this phone meanwhile.
    const all = loadAll();
    const old = heldFor(link, Object.values(all));
    const fresh = fromLink(link, old, Date.now());
    if (!old && isAnotherTV(fresh, Object.values(all))) return { confirm: fresh };
    if (old && keyOf(old) !== keyOf(fresh)) forget(old);
    save(fresh);
    return fresh;
  }
  const saved = Object.values(loadAll()).sort((a, b) => b.used - a.used);
  return saved[0] ?? null;
}

// ---- Screens before the panel -------------------------------------------------------------------
// The same look as the panel (loader.css holds its tokens): a picture of the TV, a title, a line,
// and for a refusal the reason in a red banner. The panel replaces all of it once it runs.

type Tone = 'plain' | 'error';

/** An element with a class and text (always textContent). */
function el<K extends keyof HTMLElementTagNameMap>(tag: K, className: string, text?: string): HTMLElementTagNameMap[K] {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

/** A drawn TV, with a QR code on it when the step is to scan one. */
function tvArt(qr: boolean): HTMLElement {
  const art = el('div', 'tv-art');
  art.setAttribute('aria-hidden', 'true');
  if (qr) art.append(el('span', 'qr'));
  return art;
}

function show(title: string | null, text: string, link?: { href: string; label: string }, tone: Tone = 'plain'): void {
  let boot = $('boot');
  if (!boot) {
    document.body.textContent = '';
    boot = el('main', '');
    boot.id = 'boot';
    document.body.append(boot);
  }
  boot.textContent = '';
  const hero = el('div', 'hero');
  hero.append(tvArt(title === t('unpairedTitle')));
  if (title) hero.append(el('h1', '', title));
  if (tone === 'error') {
    const banner = el('p', 'banner error', text);
    banner.setAttribute('role', 'alert');
    hero.append(banner);
  } else {
    hero.append(el('p', title ? 'muted' : 'lead', text));
  }
  if (link) {
    const a = el('a', 'btn wide', link.label);
    a.href = link.href;
    hero.append(a);
  }
  boot.append(hero);
}

// ---- Transports ---------------------------------------------------------------------------------
// A link is one connection; the transport reconnects it with a jittered backoff (0.5 s doubling to
// 10 s), drops it while the page is hidden, and hands the panel the messages in order.

interface Link {
  send(message: Message): boolean;
  close(): void;
}

/** `closed` gets the TV's close code: 4401 forgotten, 4403 not allowed, 4409 a pinned certificate
 *  that is not the TV's, 4410 a used code, 4429 no room for another phone. */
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
 *  stream, and the first one is the token. A pinned certificate proves the TV only while the pin
 *  came from the TV, and a link can name any: so the session opens only on a hello whose MAC proves
 *  the pairing's key over this session's challenge and this page's nonce, and until then the loader
 *  reads nothing but `PRE_PROOF` (docs/bugs/2026-12-03-loader-trusts-unproven-tv.md). */
function secureLink(pairing: Pairing, on: LinkEvents): Link {
  const p = current(pairing);
  const secret = fromBase64url(p.secret) ?? new Uint8Array();
  // The proof names exactly these, so the TV can tell whether this connection could have ended at
  // a certificate that is not its own.
  const pinned = p.certs.slice(0, MAX_PINNED);
  // What the TV's hello must answer, so a hello made for another session proves nothing here.
  const nonce = crypto.getRandomValues(new Uint8Array(32));
  let challenge: Uint8Array | null = null;
  const hashes = pinned.map((h) => ({ algorithm: 'sha-256', value: fromBase64url(h) as Uint8Array<ArrayBuffer> }));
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
    const out = stream.writable.getWriter();
    writer = out;
    await out.write(frame({ t: 'auth', v: VERSION, token: await tokenOf(p) }));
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
        // Until the TV has proved the key, a challenge, a hello and a refusal; nothing else is read.
        if (!isOpen && !PRE_PROOF.has(String(message.t))) continue;
        const sent: unknown[] = Array.isArray(message.certs) ? message.certs : [];
        const certs = sent.filter((h): h is string => typeof h === 'string' && fromBase64url(h)?.length === 32)
          .slice(0, MAX_PINNED);
        if (message.t === 'challenge') {
          // The token only named the secret; this proves it, for this session and these pins.
          const bytes = typeof message.ch === 'string' ? fromBase64url(message.ch) : null;
          if (bytes?.length !== 32 || isOpen || challenge) throw new Error('not a challenge');
          challenge = bytes;
          const mac = await proofOf(secret, challenge, pinned);
          await out.write(frame({ t: 'proof', certs: pinned, mac, nonce: base64url(nonce) }));
        } else if (message.t === 'hello') {
          // The TV's proof covers the hashes exactly as it sent them.
          const named = Array.isArray(message.certs) && sent.every((h) => typeof h === 'string') ? sent as string[] : null;
          if (isOpen || !challenge || !named || !(await isTVProof(secret, challenge, nonce, named, message.mac))) {
            // Someone holding a certificate this page pinned, without the pairing's key: as with a
            // pinned hash the TV disowns, the pairing stays and the page asks for a new scan.
            code = NOT_THE_TV;
            throw new Error('a hello without the TV\'s proof');
          }
          isOpen = true;
          if (certs.length) patch(p, { certs, provenAt: Date.now() });
          on.open(message);
        } else if (message.t === 'certs') {
          // The next certificate, from the TV that proved itself on this session.
          if (certs.length) patch(p, { certs, provenAt: Date.now() });
        } else if (message.t === 'close') {
          code = Number(message.code) || 0;
        } else {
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
  /** For the panel: this phone's proposed name, whether it paired in this page load, whether it
   *  runs from the Home Screen. */
  phone = { name: '', justPaired: false, standalone: false };
  /** For the panel: the Home Screen transfer address, kept fresh; null from the Home Screen. */
  home: HomeOffer | null = null;
  /** For the panel: the link Open on TV is sending, and how it went. */
  share: ShareOffer = share;
  /** For the panel: This phone's Add Open on TV Shortcut and its choices; set with the panel. */
  shortcut: ShortcutSetup | null = null;
  /** For the panel: its language and table, checked and read as data; set with the panel. */
  strings: { lang: string; table: Table } | null = null;
  onstatus: ((status: Status) => void) | null = null;
  private handler: ((message: Message) => void) | null = null;
  private waiting: Message[] = [];
  private link: Link | null = null;
  private failures = 0;
  private everOpen = false;
  private retry = 0;

  /** `onOpen` runs after every hello; `onControl` sees the loader's own messages (`enrolled`,
   *  `pending`, `transfer`) and says whether it took one; `onRefused` gets a 4401, 4403, 4410 or
   *  4429 and says whether to connect again (with the code it kept). */
  constructor(private readonly make: (on: LinkEvents) => Link, secure: boolean,
    private readonly onOpen: (hello: Message) => void, private readonly onControl: (m: Message) => boolean,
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

  /** Ends this transport for good: nothing reconnects it in this page load. */
  halt(): void {
    this.drop();
    this.set('forgotten');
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
          void run(message, this);
        } else if (this.onControl(message)) {
          return;
        } else if (this.handler) {
          this.handler(message);
        } else if (this.waiting.length < 100) {
          this.waiting.push(message);
        }
      },
      closed: (code) => {
        this.link = null;
        if (code === 4401 || code === 4403 || code === 4409 || code === 4410 || code === 4429) {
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
    if (!this.everOpen && status === 'connecting') {
      show(null, share.status === 'waiting' ? t('shareSending').replace('%s', share.host)
        : t(this.failures >= 4 ? 'unreachable' : 'connecting'));
    }
    this.onstatus?.(status);
  }
}

// ---- The panel ----------------------------------------------------------------------------------

let ran = false;

/** Puts the TV's panel in the page and runs it. Its script and style become blob: URLs, which the
 *  page's CSP allows; nothing is evaluated as a string. On the secure transport only the panel
 *  this loader was built with runs, and only with the table it pinned for its language; anything
 *  else ends the session and nothing of it runs. The table is data on either transport: parsed,
 *  never run, and the panel shows its strings as text. */
async function run(bundle: Message, transport: Transport): Promise<void> {
  if (ran || typeof bundle.html !== 'string' || typeof bundle.css !== 'string' || typeof bundle.js !== 'string') return;
  ran = true;
  const files = { html: bundle.html, css: bundle.css, js: bundle.js };
  // The table the TV sent for the language this page asked for; any other is not this page's.
  const strings = typeof bundle.strings === 'string' && bundle.lang === language ? bundle.strings : '';
  const pinned = !transport.secure || (await isPinnedPanel(files, PANEL_SHA512, sha512).catch(() => false)
    && await isPinnedTable(strings, tablePins[language], sha512).catch(() => false));
  const table = pinned ? tableOf(strings) : null;
  if (!table) {
    transport.halt();
    const p = paired && current(paired);
    const way = p && transport.secure ? { href: `http://${p.host}:${p.web}/`, label: t('openLocal') } : undefined;
    return show(null, t('panelVersion'), way, 'error');
  }
  document.body.textContent = '';
  document.body.insertAdjacentHTML('afterbegin', bundle.html);
  document.documentElement.dataset.transport = transport.secure ? 'secure' : 'local';
  const style = document.createElement('link');
  style.rel = 'stylesheet';
  style.href = URL.createObjectURL(new Blob([bundle.css], { type: 'text/css' }));
  document.head.append(style);
  // The panel draws "Not protected" (from `secure`), "Name this phone" (once, right after pairing)
  // and Add to Home Screen above itself, with what the loader knows of this phone.
  transport.phone = { name: deviceName(), justPaired, standalone: standalone() };
  transport.home = offerHomeScreen(transport);
  transport.shortcut = shortcutSetup(bundle.shortcut);
  transport.strings = { lang: language, table };
  document.documentElement.lang = language;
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

/** A typed code waits for Allow on the TV: the number both screens show, big. */
function showPending(match: string): void {
  show(null, t('approve').replace('%s', match));
  const hero = document.querySelector('#boot .hero');
  if (!hero) return;
  hero.querySelector('.tv-art')?.remove();
  const number = el('div', 'match', match);
  hero.prepend(el('span', 'small muted', t('waiting')), number);
}

/** The pairing token, as the TV derives it: SHA-512 of the label and the secret. On the secure
 *  transport it only names the secret; the proof that answers the TV's challenge opens the session. */
async function tokenOf(p: Pairing): Promise<string> {
  const secret = fromBase64url(p.secret) ?? new Uint8Array();
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-512', concat(utf8('tvremote/v1/token'), secret)));
  return base64url(digest.subarray(0, 18));
}

// ---- Name this phone ----------------------------------------------------------------------------
// Once, right after pairing, the panel asks for a name for the TV's list, prefilled with
// deviceName() ("iPhone · Safari"), and sends it itself (`{"t":"name"}`).

let justPaired = false;

// ---- Add to Home Screen -------------------------------------------------------------------------
// The Home Screen copy keeps its own storage, and iOS starts it at the address it was added from:
// with no web app manifest, there is no other start_url. So the copy is added from a transfer
// address: this page's address with a one-time transfer secret from the TV in the fragment (`x=`).
// The button shares that address (navigator.share, on the public HTTPS page) or opens it in a new
// tab (the TV's own HTTP page has no navigator.share); this tab's address is never touched (owner,
// 2026-11-08). In a tab the transfer address only says "Share → Add to Home Screen"; launched from
// the Home Screen it pairs as a phone of its own. The TV's secret lasts ten minutes, so the page
// asks for a fresh one when it runs out, and the button is ready to act within the tap (sharing
// and opening a window need the tap's user activation, which a round trip to the TV can lose).

let transferFor: ((m: Message) => void) | null = null;

/** What the panel's Add to Home Screen uses: an address it can share or open within the tap. */
interface HomeOffer {
  address: string;
  onchange: (() => void) | null;
}

function offerHomeScreen(transport: Transport): HomeOffer | null {
  if (standalone() || !paired) return null;
  const offer: HomeOffer = { address: '', onchange: null };
  const refresh = () => {
    transferFor = (m) => {
      if (typeof m.secret !== 'string' || fromBase64url(m.secret)?.length !== 32) return;
      offer.address = transferAddress(paired!, m.secret);
      offer.onchange?.();
      setTimeout(refresh, Math.max(30, (Number(m.ttl) || 600) - 30) * 1000);
    };
    // Not connected now (the page was hidden): ask again shortly.
    if (!transport.send({ t: 'transfer' })) setTimeout(refresh, 5000);
  };
  refresh();
  return offer;
}

/** This page's address with the transfer secret, the TV's address and, for the public page, its
 *  port and certificate hashes. */
function transferAddress(pairing: Pairing, secret: string): string {
  const p = current(pairing);
  const secure = p.port && p.certs.length ? `&p=${p.port}&c=${p.certs.join(',')}` : '';
  return `${location.origin}${location.pathname}#v=${VERSION}&a=${p.host}&w=${p.web}${secure}&x=${secret}`;
}

// ---- Open on TV ---------------------------------------------------------------------------------
// docs/design/open-on-tv.md. The Shortcut opens `<this page>#k=<key>&t=<time>&open=<base64 of the
// link>`. The key is one this browser made when This phone > Add Open on TV Shortcut gave it to the
// Shortcut, so a link that any other page puts in this address is refused; `t` is when the
// Shortcut ran, so an address replayed from Safari's history (which keeps fragments) sends
// nothing. A link that passes waits in this origin's storage for three minutes, because pairing
// may happen in another tab, and goes to the TV once, as `open` with `share: true`, when the
// session is paired and not locked to a profile's PIN (the TV refuses that with `locked` too).

const SHARE_KEYS = 'tvremote.v1.shareKeys';
const PENDING = 'tvremote.v1.pendingOpen';
const SHARE_TARGET = 'tvremote.v1.shareTarget';
/** Keys kept per browser: one per Shortcut added here, the newest first. */
const MAX_KEYS = 4;
/** How old `t` may be, and how far ahead of this phone's clock. */
const LINK_AGE = 120_000;
const LINK_AHEAD = 30_000;
/** How long a link waits to be sent. */
const PENDING_LIFE = 180_000;

type ShareStatus = 'idle' | 'waiting' | 'locked' | 'sending' | 'opened' | 'rejected' | 'timeout' | 'invalid'
  | 'busy' | 'expired' | 'notSetUp' | 'notYours' | 'old' | 'bad';

interface ShareOffer {
  host: string;
  status: ShareStatus;
  onchange: (() => void) | null;
}

interface ShortcutSetup {
  /** The Shortcut's iCloud link from the TV's build; null when it names none. */
  link: string | null;
  /** Keys this browser holds. */
  readonly keys: number;
  /** Shared links open in a new tab (`new`, the default) or in the tab on screen (`tab`). */
  readonly target: 'new' | 'tab';
  /** Makes a key and returns the setup text for the Shortcut's Import Question. */
  add(): string;
  forget(): void;
  setTarget(target: 'new' | 'tab'): void;
}

const share: ShareOffer = { host: '', status: 'idle', onchange: null };
/** The session that sends the link, and what its last state said about a profile's PIN (`unknown`
 *  until a state came on this connection). */
let shareSession: Transport | null = null;
let sessionLock: 'unknown' | 'locked' | 'unlocked' = 'unknown';
/** What was sent and is waiting for the TV's answer. */
let sentLink: PendingLink | null = null;
let expiry = 0;

interface PendingLink {
  url: string;
  at: number;
}

const refusals: ShareStatus[] = ['notSetUp', 'notYours', 'old', 'bad'];

function setShare(status: ShareStatus, host = share.host): void {
  share.status = status;
  share.host = host;
  share.onchange?.();
}

function storedJSON(key: string): unknown {
  try {
    return JSON.parse(localStorage.getItem(key) || 'null');
  } catch {
    return null;
  }
}

function storeJSON(key: string, value: unknown): void {
  try {
    if (value == null) localStorage.removeItem(key);
    else localStorage.setItem(key, JSON.stringify(value));
  } catch {}
}

function shareKeys(): string[] {
  const keys = storedJSON(SHARE_KEYS);
  return Array.isArray(keys) ? keys.filter((k): k is string => typeof k === 'string' && fromBase64url(k)?.length === 32) : [];
}

const shareTarget = (): 'new' | 'tab' => (storedJSON(SHARE_TARGET) === 'tab' ? 'tab' : 'new');

/** Equal strings, with every character compared whatever the first difference. */
function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return difference === 0;
}

function decoded(text: string): string {
  try {
    return text.includes('%') ? decodeURIComponent(text) : text;
  } catch {
    return text;
  }
}

/** The link in `open`: Base64 in either alphabet, padding optional, of UTF-8 text that is an http
 *  or https address of at most 2,048 characters. */
function linkIn(text: string): string | null {
  const clean = decoded(text).replace(/\s/g, '').replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '');
  if (!clean || !/^[A-Za-z0-9+/]+$/.test(clean)) return null;
  try {
    const padded = clean + '='.repeat((4 - (clean.length % 4)) % 4);
    const url = new TextDecoder('utf-8', { fatal: true }).decode(Uint8Array.from(atob(padded), (c) => c.charCodeAt(0)));
    if (url.length > 2048) return null;
    const parsed = new URL(url);
    return (parsed.protocol === 'http:' || parsed.protocol === 'https:') && parsed.hostname ? url : null;
  } catch {
    return null;
  }
}

const hostOf = (url: string): string => {
  try {
    return new URL(url).hostname;
  } catch {
    return '';
  }
};

/** The fragment's fields, split by hand: `URLSearchParams` would turn the `+` of Base64 and of the
 *  time's offset into spaces. */
function rawFields(hash: string): Map<string, string> {
  const fields = new Map<string, string>();
  for (const part of hash.replace(/^#/, '').split('&')) {
    const at = part.indexOf('=');
    if (at > 0) fields.set(part.slice(0, at), part.slice(at + 1));
  }
  return fields;
}

/** The link in a fragment from the Shortcut, or why it is refused; null when there is none. */
function checkShare(fields: Map<string, string>): { url: string } | ShareStatus {
  const keys = shareKeys();
  if (!keys.length) return 'notSetUp';
  const k = fields.get('k') || '';
  // Every key is compared in full, so the time taken says nothing about which one is close.
  if (!keys.reduce((found, key) => sameText(key, k) || found, false)) return 'notYours';
  const at = Date.parse(decoded(fields.get('t') || ''));
  if (!Number.isFinite(at) || Date.now() - at > LINK_AGE || at - Date.now() > LINK_AHEAD) return 'old';
  const url = linkIn(fields.get('open') || '');
  return url ? { url } : 'bad';
}

function pendingLink(): PendingLink | null {
  const p = storedJSON(PENDING) as PendingLink | null;
  if (p && typeof p.url === 'string' && typeof p.at === 'number' && Date.now() - p.at < PENDING_LIFE && p.at <= Date.now() + 1000) {
    return p;
  }
  storeJSON(PENDING, null);
  return null;
}

/** Reads a link from the Shortcut in `hash` (cleared from the address at once), keeps it, and sends
 *  it when it can. */
function readShare(hash: string): void {
  const fields = rawFields(hash);
  if (!fields.has('open')) return;
  clearFragment();
  const result = checkShare(fields);
  if (typeof result === 'string') return setShare(result, '');
  storeJSON(PENDING, { url: result.url, at: Date.now() } satisfies PendingLink);
  setShare('waiting', hostOf(result.url));
  clearTimeout(expiry);
  expiry = setTimeout(() => {
    if ((share.status === 'waiting' || share.status === 'locked') && !pendingLink()) setShare('expired');
  }, PENDING_LIFE + 500);
  sendShare();
}

/** Sends the waiting link once the session is paired and its last state was not locked; while it
 *  is locked, says so and waits. */
function sendShare(): void {
  if (!shareSession || !paired) return;
  const link = pendingLink();
  if (!link) return;
  if (sessionLock === 'locked') {
    if (share.status !== 'locked') setShare('locked', hostOf(link.url));
    return;
  }
  if (sessionLock !== 'unlocked') return;
  // Taken out before it goes, so two tabs never both send it.
  storeJSON(PENDING, null);
  if (!shareSession.send({ t: 'open', text: link.url, newTab: shareTarget() !== 'tab', share: true })) {
    storeJSON(PENDING, link);
    return;
  }
  sentLink = link;
  setShare('sending', hostOf(link.url));
}

/** The loader's part of the TV's messages for Open on TV: a state says whether the session is
 *  locked; a notice answers the link sent. True when the panel need not see the message. */
function shareMessage(m: Message): boolean {
  if (m.t === 'state') {
    sessionLock = m.phoneLocked ? 'locked' : 'unlocked';
    sendShare();
    return false;
  }
  if (m.t !== 'notice' || share.status !== 'sending' || typeof m.code !== 'string') return false;
  const answers: Record<string, ShareStatus> = {
    opened: 'opened', 'share-rejected': 'rejected', 'share-timeout': 'timeout', 'share-invalid': 'invalid', busy: 'busy',
  };
  if (m.code === 'locked' && sentLink) {
    // The TV locked the session meanwhile: the link waits for the PIN again.
    storeJSON(PENDING, sentLink);
    sessionLock = 'locked';
    setShare('locked');
  } else if (answers[m.code]) {
    setShare(answers[m.code]);
  } else {
    return false;
  }
  sentLink = null;
  return true;
}

function shortcutSetup(link: unknown): ShortcutSetup {
  return {
    link: typeof link === 'string' && /^https:\/\/[^\s]+$/.test(link) ? link : null,
    get keys() {
      return shareKeys().length;
    },
    get target() {
      return shareTarget();
    },
    add() {
      const key = base64url(crypto.getRandomValues(new Uint8Array(32)));
      storeJSON(SHARE_KEYS, [key, ...shareKeys()].slice(0, MAX_KEYS));
      return `${location.origin}${location.pathname}#k=${key}`;
    },
    forget() {
      storeJSON(SHARE_KEYS, null);
    },
    setTarget(target) {
      storeJSON(SHARE_TARGET, target === 'tab' ? 'tab' : null);
    },
  };
}

// A link shared while this tab is open: Safari brings this tab back and changes only its fragment.
// A QR code scanned meanwhile does the same with pairing fields; the page then starts again with
// them (a waiting link is in storage).
addEventListener('hashchange', () => {
  const params = new URLSearchParams(location.hash.slice(1));
  if (params.has('s') || params.has('x')) return location.reload();
  readShare(location.hash);
});

// ---- Not paired: a typed code -------------------------------------------------------------------

/** The TV this page can reach without a QR code: the TV itself for its own copy (it alone serves
 *  nacl.js), else the last TV it paired with, when this browser can reach it securely. */
async function knownTV(): Promise<Pairing | null> {
  const ownCopy = await fetch('nacl.js', { cache: 'no-store' }).then((r) => r.ok).catch(() => false);
  if (ownCopy) {
    return { host: location.hostname, web: Number(location.port) || 80, port: 0, certs: [], secret: '', used: 0 };
  }
  try {
    const tv = JSON.parse(localStorage.getItem(LAST_TV) || 'null') as Pairing | null;
    if (tv && tv.port && tv.certs?.length && isSecureContext && typeof WebTransport === 'function') {
      return { ...tv, secret: '', used: 0 };
    }
  } catch {}
  return null;
}

/** SHA-512, with crypto.subtle where the page has it, else the TV's nacl.js. */
async function sha512(bytes: Uint8Array<ArrayBuffer>): Promise<Uint8Array> {
  if (crypto.subtle) return new Uint8Array(await crypto.subtle.digest('SHA-512', bytes));
  return (await naclOnce()).hash(bytes);
}

/** "Not paired", with the reason when the TV refused this page (`error`), and the field for the
 *  code shown under the QR code. */
async function showUnpaired(error?: string): Promise<void> {
  show(t('unpairedTitle'), t('unpairedText'));
  const hero = document.querySelector('#boot .hero');
  // Pairing here sends the waiting link (docs/design/open-on-tv.md, Pairing in place).
  const waiting = pendingLink();
  if (waiting && hero) hero.append(el('p', 'small', t('sharePair').replace('%s', hostOf(waiting.url))));
  if (error && hero) {
    const banner = el('p', 'banner error', error);
    banner.setAttribute('role', 'alert');
    hero.querySelector('h1')?.after(banner);
  }
  const tv = await knownTV();
  const boot = $('boot');
  if (!boot) return;
  if (!tv) {
    boot.append(el('p', 'card small muted', t('codeNeedsTV')));
    return;
  }
  const form = el('form', 'card');
  const label = el('label', '', t('codeLabel'));
  label.htmlFor = 'code';
  const input = el('input', 'field code');
  input.id = 'code';
  input.autocomplete = 'off';
  input.setAttribute('autocapitalize', 'characters');
  input.setAttribute('autocorrect', 'off');
  input.setAttribute('aria-describedby', 'codeHelp');
  input.spellcheck = false;
  input.maxLength = 12;
  input.placeholder = 'K7Q-4MZ8';
  const help = el('span', 'tiny muted', t('codeHelp'));
  help.id = 'codeHelp';
  const button = el('button', 'btn primary', t('codeButton'));
  button.type = 'submit';
  form.append(label, input, help, button);
  form.addEventListener('submit', (event) => {
    event.preventDefault();
    const code = input.value.toUpperCase().replace(/[\s-]/g, '');
    if (code.length !== 7 || [...code].some((c) => !SHORT.includes(c))) return void showUnpaired(t('codeInvalid'));
    sha512(concat(utf8('tvremote/v2/short'), utf8(code))).then((digest) => {
      const pairing: Pairing = { ...tv, secret: base64url(digest.subarray(0, 32)), typed: true, used: Date.now() };
      save(pairing);
      return connectTo(pairing);
    }).catch(() => show(null, t('offline')));
  });
  boot.append(form);
  boot.append(el('p', 'tiny muted centered', tv.port && tv.certs.length && isSecureContext ? t('secureNetwork') : t('homeNetwork')));
}

// ---- Start --------------------------------------------------------------------------------------

let naclPromise: Promise<Nacl> | null = null;
const naclOnce = (): Promise<Nacl> => (naclPromise ??= loadNacl());

/** The pairing this page now runs with, once the TV took it as this phone's credential. */
let paired: Pairing | null = null;

async function connectTo(pairing: Pairing): Promise<void> {
  let transport: Transport | null = null;
  let keyPair: { publicKey: Uint8Array; secretKey: Uint8Array } | null = null;
  let nacl: Nacl | null = null;
  /** This session asked to enrol: only then is an `enrolled` taken. */
  let enrolling = false;
  // The code's secret only enrols: send this phone's name (and on the TV's own page a public key
  // the credential comes back sealed to), keep the credential that comes back. Every other hello
  // means the TV took what this phone holds as its own credential. A page that holds a credential
  // never enrols again: only a code's session is asked to, so a hello that asks it is ignored.
  const opened = (hello: Message) => {
    if (hello.enrol && !current(pairing).enrolled) {
      enrolling = true;
      keyPair = nacl?.box.keyPair() ?? null;
      const pk = keyPair ? { pk: base64url(keyPair.publicKey) } : {};
      const { os, browser } = whatThisIs();
      return transport?.send({ t: 'enrol', name: deviceName(), os, browser, home: standalone(), ...pk });
    }
    const p = current(pairing);
    if (!p.enrolled || p.code || p.typed) patch(p, { enrolled: true, code: undefined, typed: undefined });
    paired = current(pairing);
    // A new session may be locked to a profile's PIN: its first state says.
    shareSession = transport;
    sessionLock = 'unknown';
    if (!ran) transport?.send({ t: 'bundle', lang: language });
  };
  const control = (m: Message): boolean => {
    if (shareMessage(m)) return true;
    if (m.t === 'pending') {
      showPending(String(m.match ?? ''));
      return true;
    }
    if (m.t === 'transfer') {
      transferFor?.(m);
      transferFor = null;
      return true;
    }
    if (m.t !== 'enrolled') return false;
    // A credential this session did not ask for replaces nothing.
    if (!enrolling) return true;
    let secret = typeof m.secret === 'string' ? m.secret : '';
    // Sealed to this page's key: X25519 with the TV's key for this answer, then SHA-512.
    if (keyPair && nacl && typeof m.pk === 'string' && typeof m.box === 'string') {
      const tvKey = fromBase64url(m.pk);
      const box = fromBase64url(m.box);
      if (tvKey?.length === 32 && box && box.length > 24) {
        const key = nacl.hash(concat(utf8('tvremote/v2/enrol'), nacl.scalarMult(keyPair.secretKey, tvKey))).subarray(0, 32);
        const plain = nacl.secretbox.open(box.subarray(24), box.subarray(0, 24), key);
        secret = plain ? base64url(plain) : '';
      }
    }
    if (fromBase64url(secret)?.length !== 32) return true;
    enrolling = false;
    patch(pairing, { secret, enrolled: true, code: undefined, typed: undefined });
    justPaired = true;
    paired = current(pairing);
    shareSession = transport;
    sessionLock = 'unknown';
    if (!ran) transport?.send({ t: 'bundle', lang: language });
    return true;
  };
  // A removed phone that was scanned again tries the code once; otherwise the pairing is gone. A
  // phone that never enrolled held a code: a used one (4410), one the TV replaced or a wrong typed
  // one (4401), or a typed one the TV did not allow (4403).
  //
  // On the secure transport a refusal comes before the TV can prove anything, from whoever holds a
  // certificate this page pinned. The kept code is tried only when the pins came from a TV that
  // proved the key (`isFresh`): with pins from a link, a 4401 may be the link's author, and the code
  // it carried theirs. And 4403, 4410 and 4429 answer a code, never a credential, so a paired page
  // keeps its pairing on them and asks for a scan.
  const refused = (code: number) => {
    const p = current(pairing);
    const secure = transport?.secure ?? false;
    // The pairing is right; the certificate a link added is not the TV's. A fresh scan fixes it.
    if (code === 4409 || (secure && p.enrolled && (code === 4403 || code === 4410 || code === 4429))) {
      void showUnpaired(t('mismatch'));
      return false;
    }
    if (code === 4401 && p.code && (!secure || isFresh(p, Date.now()))) {
      patch(p, { secret: p.code, enrolled: false, code: undefined });
      return true;
    }
    forget(p);
    const what = code === 4429 ? 'full' : code === 4403 ? 'denied' : code === 4410 ? 'used'
      : p.enrolled ? 'forgotten' : p.typed ? 'codeWrong' : 'expired';
    void showUnpaired(t(what));
    return false;
  };
  // The TV's own copy talks to the TV it came from; every other copy needs the pinned certificate.
  const servedByTV = location.host.toLowerCase() === `${pairing.host.toLowerCase()}:${pairing.web}`
    || (location.hostname.toLowerCase() === pairing.host.toLowerCase() && !location.port && pairing.web === 80);
  if (servedByTV) {
    nacl = await naclOnce();
    const box = nacl;
    transport = new Transport((on) => socketLink(pairing, box, on), false, opened, control, refused);
    return transport.connect();
  }
  // No secure connection from this browser: offer the TV's own page, with no secret in the link (a
  // link can be shared). There the phone pairs anew with the typed code, which the TV approves.
  if (!isSecureContext || typeof WebTransport !== 'function' || !pairing.port || !pairing.certs.length) {
    return show(null, t('noSecure'), { href: `http://${pairing.host}:${pairing.web}/`, label: t('openLocal') }, 'error');
  }
  transport = new Transport((on) => secureLink(pairing, on), true, opened, control, refused);
  transport.connect();
}

async function start(): Promise<void> {
  // The public copy opens offline after its first visit. The TV's copy is on plain HTTP, where
  // browsers have no service workers.
  if (isSecureContext && 'serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});
  const hash = location.hash;
  const pairing = readPairing();
  if (pairing === 'transfer') return show(t('homeSteps'), t('homeOnly'));
  readShare(hash);
  const refused = refusals.includes(share.status) ? t(`share${share.status[0].toUpperCase()}${share.status.slice(1)}`) : undefined;
  if (!pairing) return showUnpaired(refused);
  if ('confirm' in pairing) return confirmAnotherTV(pairing.confirm);
  return connectTo(pairing);
}

/** A link names a TV this page has never paired with, while it holds another: ask before it
 *  becomes the TV this page opens. Cancel goes back to the last TV used. */
function confirmAnotherTV(link: Pairing): void {
  show(t('newTVTitle'), t('newTVText').replace('%s', link.host));
  const hero = document.querySelector('#boot .hero');
  if (!hero) return;
  const pair = el('button', 'btn primary wide', t('codeButton'));
  pair.id = 'pairAnother';
  pair.addEventListener('click', () => {
    save(link);
    void connectTo(link);
  });
  const cancel = el('button', 'btn wide', t('newTVCancel'));
  cancel.id = 'keepTV';
  cancel.addEventListener('click', () => {
    const last = Object.values(loadAll()).sort((a, b) => b.used - a.used)[0];
    if (last) void connectTo(last);
    else void showUnpaired();
  });
  hero.append(pair, cancel);
}

start().catch(() => show(null, t('offline')));
