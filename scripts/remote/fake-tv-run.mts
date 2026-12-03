#!/usr/bin/env bun
// Runs the real loader (Packages/BrowserCore/Loader/src/loader.ts) under Bun against the fake TV
// of fake-tv.mts, for loader-fake-tv.test.mts, and prints one JSON line with what happened:
//
//   bun scripts/remote/fake-tv-run.mts '<FakeTVScenario JSON>'
//
// One scenario per process, so each loader starts with a fresh page. LOADER names another
// loader.ts (to run the same scenarios against another checkout's loader). The page is a small
// stand-in with just what the loader touches: location, history, storage, navigator and a
// document of plain objects. It ends when the loader asked for the panel (it took the TV), or
// showed a screen that ends this page load (a refusal), never after a fixed wait; ten seconds
// without either is reported as a timeout, which the tests count as a failure.

import { installFakeTV, type FakeTVLog, type FakeTVScenario } from './fake-tv.mts';

const scenario = JSON.parse(process.argv[2] ?? '{}') as FakeTVScenario & { language?: string };
const loader = process.env.LOADER ?? new URL('../../Packages/BrowserCore/Loader/src/loader.ts', import.meta.url).pathname;

/** An element: what the loader sets and reads on one, and a tree to search. */
class Element {
  children: Element[] = [];
  parent: Element | null = null;
  attributes: Record<string, string> = {};
  dataset: Record<string, string> = {};
  className = '';
  id = '';
  markup = '';
  private text = '';
  [property: string]: unknown;

  constructor(readonly tagName: string) {}

  get textContent(): string {
    return this.text + this.children.map((child) => child.textContent).join('');
  }

  set textContent(value: string) {
    this.children = [];
    this.text = String(value);
  }

  append(...nodes: (Element | string)[]): void {
    for (const node of nodes) {
      if (typeof node === 'string') {
        this.text += node;
        continue;
      }
      node.remove();
      node.parent = this;
      this.children.push(node);
    }
  }

  prepend(...nodes: Element[]): void {
    for (const node of [...nodes].reverse()) {
      node.remove();
      node.parent = this;
      this.children.unshift(node);
    }
  }

  after(node: Element): void {
    const parent = this.parent;
    if (!parent) return;
    node.remove();
    node.parent = parent;
    parent.children.splice(parent.children.indexOf(this) + 1, 0, node);
  }

  remove(): void {
    if (this.parent) this.parent.children = this.parent.children.filter((child) => child !== this);
    this.parent = null;
  }

  setAttribute(name: string, value: string): void {
    this.attributes[name] = String(value);
  }

  getAttribute(name: string): string | null {
    return this.attributes[name] ?? null;
  }

  addEventListener(): void {}

  insertAdjacentHTML(_where: string, html: string): void {
    this.markup += html;
  }

  /** All descendants, depth first. */
  descendants(): Element[] {
    return this.children.flatMap((child) => [child, ...child.descendants()]);
  }

  /** `tag`, `#id`, `.class` and their combinations, with descendant steps: all the loader uses. */
  querySelector(selector: string): Element | null {
    const steps = selector.trim().split(/\s+/);
    const matches = (element: Element, step: string) => {
      const [, tag, id, classes] = /^([a-z0-9]*)(?:#([\w-]+))?((?:\.[\w-]+)*)$/i.exec(step) ?? [];
      return (!tag || element.tagName === tag.toLowerCase()) && (!id || element.id === id)
        && (classes ?? '').split('.').filter(Boolean).every((name) => element.className.split(/\s+/).includes(name));
    };
    const within = (roots: Element[], index: number): Element | null => {
      for (const root of roots) {
        for (const element of root.descendants()) {
          if (!matches(element, steps[index])) continue;
          if (index === steps.length - 1) return element;
          const found = within([element], index + 1);
          if (found) return found;
        }
      }
      return null;
    };
    return within([this], 0);
  }
}

const html = new Element('html');
const head = new Element('head');
const body = new Element('body');
html.append(head, body);
const document = {
  documentElement: html, head, body, hidden: false,
  createElement: (tag: string) => new Element(tag),
  getElementById: (id: string) => html.descendants().find((element) => element.id === id) ?? null,
  querySelector: (selector: string) => html.querySelector(selector),
  addEventListener: () => {},
};
const storage = new Map<string, string>();
const location = {
  protocol: 'https:', host: 'loader.example', hostname: 'loader.example', port: '', origin: 'https://loader.example',
  pathname: '/', search: '', hash: '', reload: () => {},
};
const page = {
  document, location, isSecureContext: true,
  history: { replaceState: () => {} },
  navigator: {
    language: scenario.language ?? 'en-US', maxTouchPoints: 5,
    userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Mobile/15E148 Safari/604.1',
  },
  localStorage: {
    getItem: (key: string) => storage.get(key) ?? null,
    setItem: (key: string, value: string) => void storage.set(key, String(value)),
    removeItem: (key: string) => void storage.delete(key),
  },
  matchMedia: () => ({ matches: false }),
  fetch: () => Promise.reject(new Error('no network in this test')),
  addEventListener: () => {},
  removeEventListener: () => {},
  // The built loader carries the hashes of the panel and of each table; no test here gets that far.
  PANEL_SHA512: 'not-reached', TABLE_SHA512: { en: 'not-reached' },
};
for (const [name, value] of Object.entries(page)) {
  Object.defineProperty(globalThis, name, { value, configurable: true, writable: true });
}

installFakeTV(scenario);
await import(loader);

const log = (globalThis as unknown as { __fakeTV: FakeTVLog }).__fakeTV;
/** The loader took the TV (it asked for the panel), or ended this page load on a screen of its
 *  own: a refusal in a banner, "Not paired", or the other TV question. */
const settled = () => log.sent.includes('bundle') ? 'panel asked for'
  : body.querySelector('.banner') || body.querySelector('h1') ? 'screen' : null;
const deadline = Date.now() + 10_000;
let outcome = settled();
while (!outcome && Date.now() < deadline) {
  await new Promise((resolve) => setTimeout(resolve, 5));
  outcome = settled();
}
// Whatever the loader still does in the same turn (storage it writes after the screen) lands first.
await new Promise((resolve) => setTimeout(resolve, 0));
console.log(JSON.stringify({
  outcome: outcome ?? 'timeout', ...log,
  stored: JSON.parse(storage.get('tvremote.v1.pairings') ?? '{}'),
  screen: body.textContent, lang: html.lang ?? null,
}));
process.exit(0);
