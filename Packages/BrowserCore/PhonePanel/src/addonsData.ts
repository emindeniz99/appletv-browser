// Add-ons in the Library (docs/remote.md, Add-ons on the phone): the TV answers `list` to this phone
// only, and the state's `library.addOns` says when it changed, so the page asks again. Installing,
// a new script and an edit that changes what a script may do all open the TV's install sheet; this
// keeps what the phone sent last and how far the TV got with it (`request`), and the editor's code.

import { useSyncExternalStore } from 'react';
import { OwnEdits } from './edits';
import { listen, parts, send, sendParts } from './store';
import type { Message } from './types';

export interface AddOnOrigin {
  /** `builtin`, `address` (v: the host), `file` (v: its name) or `phone` (written there). */
  k: string;
  v?: string;
}

export interface ScriptItem {
  id: string;
  name: string;
  version: string;
  on: boolean;
  priv: boolean;
  builtin: boolean;
  edited: boolean;
  broken: boolean;
  bytes: number;
  from: AddOnOrigin;
  /** A newer version the TV's daily check found. */
  update?: string;
}

export interface ExtensionItem {
  id: string;
  name: string;
  version: string;
  on: boolean;
  priv: boolean;
  broken: boolean;
  bytes: number;
  from: AddOnOrigin;
  options: boolean;
  popup: boolean;
}

export interface SiteItem {
  site: string;
  css: string;
  hidden: { id: string; sel: string }[];
}

export interface AddOnList {
  scripts: ScriptItem[];
  extensions: ExtensionItem[];
  sites: SiteItem[];
}

/** What the phone asked the TV for that goes through its install sheet, or the editor's save. */
export type Request = { id: string; kind: 'install' | 'file' | 'update' | 'save' | 'new'; name: string } & (
  | { phase: 'sending'; sent: number; total: number }
  /** Sent; the TV has not shown its sheet yet (or, for a save, not answered). */
  | { phase: 'waiting' }
  /** The TV shows its install sheet and waits for the owner. */
  | { phase: 'open' }
  | { phase: 'closed'; installed: string | null }
  | { phase: 'saved' }
  | { phase: 'failed'; code: string }
);

/** The editor's code: an installed script's (`id`) or New Userscript's (`id` null). */
export interface Code {
  id: string | null;
  text: string;
  edited: boolean;
}

interface AddOns {
  list: AddOnList | null;
  request: Request | null;
  code: Code | null;
}

let addOns: AddOns = { list: null, request: null, code: null };
const listeners = new Set<() => void>();
function update(fields: Partial<AddOns>): void {
  addOns = { ...addOns, ...fields };
  for (const listener of listeners) listener();
}
export function useAddOns(): AddOns {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => addOns);
}

const array = <T>(value: unknown): T[] => (Array.isArray(value) ? (value as T[]) : []);

/** The editor's code from the TV, in parts. */
let incoming: { id: string; parts: string[] } | null = null;

/** The list as the TV sent it last, and this phone's saved CSS it does not show yet (edits.ts). */
let tvList: AddOnList | null = null;
const ownCSS = new OwnEdits<SiteItem>((item) => item.site);
function showList(): void {
  if (!tvList) return update({ list: null });
  // A site's first CSS: the TV lists the site only once it has some.
  const listed = new Set(tvList.sites.map((item) => item.site));
  const added = ownCSS.keys().filter((site) => !listed.has(site)).map((site) => ({ site, css: '', hidden: [] }));
  const sites = ownCSS.over([...tvList.sites, ...added]).filter((item) => listed.has(item.site) || item.css);
  update({ list: { ...tvList, sites } });
}

listen((message: Message) => {
  if (message.t === 'notice' && message.warn !== false) {
    ownCSS.clear();
    if (tvList) showList();
  }
  const request = addOns.request;
  // The request's own fields, with a new phase.
  const base = request ? { id: request.id, kind: request.kind, name: request.name } : null;
  const ours = !!base && message.id === base.id;
  if (message.t === 'notice' && message.warn !== false && base
    && (request?.phase === 'waiting' || request?.phase === 'sending')) {
    // The TV refused it (Guest, locked, a sheet open already, a file it cannot read).
    update({ request: { ...base, phase: 'failed', code: String(message.code ?? 'busy') } });
    return;
  }
  if (message.t === 'addon' && message.op === 'failed' && base && ours) {
    update({ request: { ...base, phase: 'failed', code: String(message.code ?? 'addon-upload-failed') } });
    return;
  }
  if (message.t !== 'addons') return;
  if (message.op === 'list') {
    tvList = { scripts: array(message.scripts), extensions: array(message.extensions), sites: array(message.sites) };
    showList();
  } else if (message.op === 'sheet' && base && ours) {
    update({ request: message.open === true ? { ...base, phase: 'open' }
      : { ...base, phase: 'closed', installed: typeof message.installed === 'string' ? message.installed : null } });
  } else if (message.op === 'saved' && base && ours) {
    update({ request: { ...base, phase: 'saved' } });
  } else if (message.op === 'template' && typeof message.source === 'string') {
    update({ code: { id: null, text: message.source, edited: false } });
  } else if (message.op === 'code' && typeof message.data === 'string' && typeof message.id === 'string') {
    if (Number(message.seq) === 0) incoming = { id: message.id, parts: [] };
    if (!incoming || incoming.id !== message.id) return;
    incoming.parts.push(message.data);
    if (message.last === true) {
      update({ code: { id: incoming.id, text: incoming.parts.join(''), edited: message.edited === true } });
      incoming = null;
    }
  }
});

function randomID(): string {
  return [...crypto.getRandomValues(new Uint8Array(6))].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export const loadAddOns = () => send({ t: 'addons', op: 'list' });

export function setSwitch(kind: 'script' | 'ext', id: string, field: 'on' | 'priv', value: boolean): void {
  send({ t: 'addons', op: 'switch', kind, id, [field]: value });
}

export const removeAddOn = (kind: 'script' | 'ext', id: string) => send({ t: 'addons', op: 'delete', kind, id });
export const openPage = (id: string, page: 'options' | 'popup') => send({ t: 'addons', op: 'page', id, page });
export const closeRequest = () => update({ request: null });

/** Check for Updates: the TV's sheet looks for a newer version. */
export function checkUpdate(kind: 'script' | 'ext', id: string, name: string): void {
  const request = randomID();
  if (send({ t: 'addons', op: 'update', kind, id, request })) update({ request: { id: request, kind: 'update', name, phase: 'waiting' } });
}

/** A typed or pasted address: the TV's install sheet for it. */
export function installAddress(url: string): void {
  const id = randomID();
  if (send({ t: 'addons', op: 'install', id, url })) update({ request: { id, kind: 'install', name: url, phase: 'waiting' } });
}

/** The TV's limit for a file (`AddOnUploads.maxFileBytes`, the size it downloads an extension to)
 *  and a userscript's (`UserscriptEdit.maxBytes`). */
export const MAX_FILE = 32 * 1024 * 1024;
export const MAX_SCRIPT = 5 * 1024 * 1024;
export const FILE_TYPES = ['.user.js', '.crx', '.xpi', '.zip'];

/** Sends `text` as the upload `id` for `purpose`, in parts within the message rate. */
async function upload(id: string, text: string, begin: Message, request: Request): Promise<void> {
  const all = parts(text, id, 'addon');
  const current = () => addOns.request?.id === id && addOns.request.phase === 'sending';
  update({ request: { ...request, phase: 'sending', sent: 0, total: all.length } as Request });
  if (!send({ t: 'addons', op: 'begin', id, ...begin })) {
    return update({ request: { ...request, phase: 'failed', code: 'addon-upload-failed' } as Request });
  }
  const sent = await sendParts(all, current, (count) => {
    if (current() && (count % 20 === 0 || count === all.length)) {
      update({ request: { ...request, phase: 'sending', sent: count, total: all.length } as Request });
    }
  });
  if (!current()) return;
  update({ request: sent ? { ...request, phase: 'waiting' } as Request
    : { ...request, phase: 'failed', code: 'addon-upload-failed' } as Request });
}

/** A file from Files: a userscript as text, an extension as base64. The TV opens its install sheet. */
export async function installFile(file: File): Promise<void> {
  const id = randomID();
  const name = file.name || 'addon';
  const request: Request = { id, kind: 'file', name, phase: 'waiting' };
  const fail = (code: string) => update({ request: { ...request, phase: 'failed', code } });
  const lower = name.toLowerCase();
  if (!FILE_TYPES.some((type) => lower.endsWith(type))) return fail('addon-unknown-file');
  const script = lower.endsWith('.user.js');
  if (file.size > (script ? MAX_SCRIPT : MAX_FILE)) return fail('addon-too-large');
  update({ request: { ...request, phase: 'sending', sent: 0, total: 0 } });
  let text: string;
  try {
    text = script ? await file.text() : await base64(file);
  } catch {
    return fail('addon-upload-failed');
  }
  await upload(id, text, { purpose: 'file', name, base64: !script }, request);
}

/** The file's bytes as base64, without loading them into a string of characters first. */
function base64(file: File): Promise<string> {
  return new Promise((done, failed) => {
    const reader = new FileReader();
    reader.onload = () => {
      const url = String(reader.result ?? '');
      done(url.slice(url.indexOf(',') + 1));
    };
    reader.onerror = () => failed(reader.error);
    reader.readAsDataURL(file);
  });
}

/** Asks for an installed script's code, or New Userscript's template. */
export function loadCode(id: string | null): void {
  update({ code: null });
  send(id ? { t: 'addons', op: 'code', id } : { t: 'addons', op: 'template' });
}

/** Saves the editor's code: the TV saves it, or shows its sheet when what it may do changed. */
export async function saveCode(id: string | null, name: string, text: string): Promise<void> {
  const uploadID = randomID();
  const request: Request = { id: uploadID, kind: id ? 'save' : 'new', name, phase: 'waiting' };
  if (new TextEncoder().encode(text).length > MAX_SCRIPT) {
    return update({ request: { ...request, phase: 'failed', code: 'addon-too-large' } });
  }
  await upload(uploadID, text, id ? { purpose: 'save', script: id } : { purpose: 'new' }, request);
}

/** A site's CSS, whole: it shows here at once, so the page opened again starts from it. */
export function saveCSS(site: SiteItem, css: string): void {
  if (!send({ t: 'addons', op: 'css', site: site.site, css })) return;
  ownCSS.put(site, { css });
  showList();
}

export function unhide(site: string, ids: string[] | 'all'): void {
  send(ids === 'all' ? { t: 'addons', op: 'unhide', site, all: true } : { t: 'addons', op: 'unhide', site, ids });
}
