// A reading of filter rules that does not use the vendored converter: what uBlock Origin and
// AdGuard themselves make of a rule, written from their documentation and their parsers' source
// (read on GitHub, nothing of theirs is run or copied in). compare.mts holds the app's pipeline
// (rule-dump) against it, so a change in how the converter reads a rule shows up as a
// difference (docs/testing.md, "Comparing the conversion with uBO's and AdGuard's reading").
//
// Sources, read 2026-11-08:
// - uBO scriptlet arguments: src/js/arglist-parser.js (ArglistParser.nextArg, normalizeArg) and
//   src/js/static-filtering-parser.js (parseExtPatternScriptletArgs: the first argument is the
//   name, without a trailing ".js").
// - AdGuard scriptlet arguments: tsurlfilter packages/agtree/src/parser/cosmetic/scriptlet-body/
//   adg-scriptlet-injection-body-parser.ts (every argument quoted, one kind of quote per call, the
//   closing quote is the next one not preceded by a backslash) and src/utils/quotes.ts
//   (removeQuotesAndUnescape: only a backslash before the argument's own quote goes, and not
//   when that backslash is itself preceded by one).
// - Rule syntax and modifiers: the uBO wiki's "Static filter syntax" and AdGuard's knowledge base
//   "How to create your own ad filters".

/** What a scriptlet function is called with: its name and arguments. */
export type ScriptletCall = { name: string; args: string[] };
export type ScriptletReading = ScriptletCall | { error: string };

export type CosmeticWhat =
  | 'hide' // a selector WebKit can apply: goes into the JSON
  | 'hide-extended' // a selector only AdGuard's Extended CSS applies
  | 'hide-unsupported' // a uBO operator neither WebKit nor Extended CSS has
  | 'css' // selector { style }
  | 'css-extended'
  | 'scriptlet'
  | 'script' // raw JavaScript, which the app never runs
  | 'snippet' // Adblock Plus snippet
  | 'html'; // HTML filtering, which Safari cannot do

export type CosmeticReading = {
  kind: 'cosmetic';
  allow: boolean;
  syntax: 'ubo' | 'adguard' | 'abp' | 'common';
  what: CosmeticWhat;
  domains: string[];
  notDomains: string[];
  /** The selector, `selector { style }`, the script, or the scriptlet call's text. */
  content: string;
  /** For `what: 'hide-unsupported'`: the operator. */
  operator?: string;
  /** AdGuard's `[$path=…]` modifier. */
  path?: string;
  scriptlet?: ScriptletReading;
};

export type NetworkOption = { name: string; negated: boolean; value?: string };

export type NetworkReading = {
  kind: 'network';
  allow: boolean;
  pattern: string;
  options: NetworkOption[];
};

export type Reading = { kind: 'comment' } | CosmeticReading | NetworkReading | { kind: 'invalid'; reason: string };

// MARK: - Scriptlet arguments

const QUOTES = new Set(['"', "'", '`']);

/** True when the character at `index` follows an odd number of backslashes. */
function oddEscaped(text: string, index: number): boolean {
  let count = 0;
  for (let i = index - 1; i >= 0 && text[i] === '\\'; i -= 1) count += 1;
  return count % 2 === 1;
}

/** The next `char` at or after `from` not preceded by an odd run of backslashes (uBO's test). */
function nextUnescaped(text: string, char: string, from: number): number {
  for (let i = text.indexOf(char, from); i !== -1; i = text.indexOf(char, i + 1)) {
    if (!oddEscaped(text, i)) return i;
  }
  return -1;
}

/** uBO's normalizeArg: one backslash goes before each `char` an odd run of them escapes. */
function uboUnescape(arg: string, char: string): string {
  let out = '';
  for (let i = 0; i < arg.length; i += 1) {
    if (arg[i] === char && oddEscaped(arg, i)) out = out.slice(0, -1);
    out += arg[i];
  }
  return out;
}

/** `\s` as JavaScript reads it, which is what uBO's trimming regular expressions use. */
const isSpace = (c: string | undefined) => c !== undefined && /\s/.test(c);

/**
 * uBO's reading of the text inside `+js(…)`: arguments separated by unescaped commas and
 * trimmed of whitespace; `\,` is a comma; an argument enclosed in `"`, `'` or `` ` `` followed by
 * nothing but whitespace before the next comma (or the end) is taken from inside the quotes,
 * with `\` before that quote removed. Every other backslash stays. The first argument is the
 * scriptlet's name, without a trailing `.js`.
 */
export function uboScriptletArguments(text: string): string[] {
  const args: string[] = [];
  let i = 0;
  const length = text.length;
  if (length === 0) return args;
  for (;;) {
    while (i < length && isSpace(text[i])) i += 1;
    const quote = text[i];
    let taken = false;
    if (quote !== undefined && QUOTES.has(quote)) {
      const end = nextUnescaped(text, quote, i + 1);
      if (end !== -1) {
        let after = end + 1;
        while (after < length && isSpace(text[after])) after += 1;
        if (after === length || text[after] === ',') {
          args.push(uboUnescape(text.slice(i + 1, end), quote));
          taken = true;
          if (after === length) return args;
          i = after + 1;
        }
      }
    }
    if (taken) continue;
    let end = nextUnescaped(text, ',', i);
    const last = end === -1;
    if (last) end = length;
    let raw = text.slice(i, end);
    raw = raw.replace(/\s+$/, '');
    args.push(uboUnescape(raw, ','));
    if (last) return args;
    i = end + 1;
  }
}

/** A uBO scriptlet call, from the text inside `+js(…)`. */
export function uboScriptlet(inner: string): ScriptletCall {
  const args = uboScriptletArguments(inner);
  if (args.length === 0) return { name: '', args: [] };
  let name = args[0] ?? '';
  if (name.endsWith('.js')) name = name.slice(0, -3);
  return { name, args: args.slice(1) };
}

/** AdGuard's removeQuotesAndUnescape, for one argument with its quotes. */
function adguardUnquote(quoted: string): string {
  const quote = quoted[0] ?? '';
  const inner = quoted.slice(1, -1);
  let result = '';
  for (let i = 0; i < inner.length; i += 1) {
    if (inner[i] === quote && inner[i - 1] === '\\' && (i === 1 || inner[i - 2] !== '\\')) {
      result = result.slice(0, -1);
    }
    result += inner[i];
  }
  return result;
}

/**
 * AdGuard's reading of `//scriptlet(…)`: no space before `(`, a `)` at the end not preceded by a
 * backslash, every argument in `'` or `"` (the same kind throughout), separated by commas; the
 * closing quote is the next one of that kind not directly preceded by a backslash.
 */
export function adguardScriptlet(body: string): ScriptletReading {
  const mask = '//scriptlet';
  const text = body.trim();
  if (!text.startsWith(mask)) return { error: 'no //scriptlet mask' };
  let offset = mask.length;
  if (text[offset] !== '(') return { error: 'no ( after //scriptlet' };
  const open = offset;
  const close = text.length - 1;
  if (text[close] !== ')' || text[close - 1] === '\\') return { error: 'no closing )' };
  const args: string[] = [];
  offset = open + 1;
  const skip = () => {
    while (offset < close && (text[offset] === ' ' || text[offset] === '\t')) offset += 1;
  };
  skip();
  if (offset === close) return { name: '', args: [] };
  let quote: string | undefined;
  while (offset < close) {
    skip();
    if (args.length > 0) {
      if (text[offset] !== ',') return { error: `expected a comma, got ${JSON.stringify(text[offset])}` };
      offset += 1;
      skip();
    }
    const c = text[offset];
    if (c !== "'" && c !== '"') return { error: `expected a quote, got ${JSON.stringify(c)}` };
    if (quote === undefined) quote = c;
    else if (quote !== c) return { error: 'inconsistent quotes' };
    let end = -1;
    for (let i = offset + 1; i < close + 1; i += 1) {
      if (text[i] === quote && text[i - 1] !== '\\') {
        end = i;
        break;
      }
    }
    if (end === -1 || end >= close) return { error: 'unclosed argument' };
    args.push(adguardUnquote(text.slice(offset, end + 1)));
    offset = end + 1;
    skip();
  }
  const [name, ...rest] = args;
  return { name: name ?? '', args: rest };
}

// MARK: - Rule syntax

/** Cosmetic markers, longest first at each position. */
const COSMETIC_MARKERS = ['#@$?#', '#@$#', '#@%#', '#@?#', '#@#', '#$?#', '#$#', '#%#', '#?#', '##'];
const HTML_MARKERS = ['$@$', '$$'];

/**
 * One entry of a cosmetic rule's domain list: a hostname, `*`, an entity (`example.*`), a
 * `/regex/`, or (uBO, `DOMAIN_CAN_HAVE_PATH`) a hostname followed by a path.
 */
const DOMAIN_ENTRY = /^~?(?:\*|[^\s,|"'`#$@/\\^]+(?:\/[^\s,|"'`#$@\\^]*)?|\/.+\/)$/u;

function validDomains(text: string): boolean {
  if (text === '' || text === '*') return true;
  if (text.startsWith('||') || text.startsWith('|') || text.startsWith('@@')) return false;
  return splitDomains(text).every((entry) => DOMAIN_ENTRY.test(entry));
}

/** Splits a cosmetic rule's domains at commas outside a `/regex/`. */
function splitDomains(text: string): string[] {
  const out: string[] = [];
  let current = '';
  let inRegex = false;
  for (let i = 0; i < text.length; i += 1) {
    const c = text[i];
    if (c === '/' && (current === '' || current === '~') && !inRegex) inRegex = true;
    else if (c === '/' && inRegex && text[i - 1] !== '\\') inRegex = false;
    if (c === ',' && !inRegex) {
      out.push(current);
      current = '';
    } else current += c;
  }
  out.push(current);
  return out.map((s) => s.trim()).filter((s) => s !== '');
}

/** A hostname as the converter and WebKit hold it: lower case, IDNs in punycode. */
export function normalizeDomain(domain: string): string {
  if (domain.startsWith('/') || domain.includes('*')) return domain;
  const slash = domain.indexOf('/');
  if (slash > 0) return normalizeDomain(domain.slice(0, slash)) + domain.slice(slash);
  try {
    return new URL(`http://${domain}/`).hostname;
  } catch {
    return domain.toLowerCase();
  }
}

function domainLists(text: string, separator: ',' | '|'): { domains: string[]; notDomains: string[] } {
  const entries = separator === ',' ? splitDomains(text) : text.split('|').map((s) => s.trim());
  const domains: string[] = [];
  const notDomains: string[] = [];
  for (const entry of entries) {
    if (entry === '' || entry === '*') continue;
    if (entry.startsWith('~')) notDomains.push(normalizeDomain(entry.slice(1)));
    else domains.push(normalizeDomain(entry));
  }
  return { domains, notDomains };
}

/** Where a cosmetic rule's marker is, or nothing for a network rule. */
function findCosmeticMarker(line: string): { index: number; marker: string } | undefined {
  // AdGuard's leading `[$modifiers]` block.
  let start = 0;
  if (line.startsWith('[$')) {
    const close = line.indexOf(']');
    if (close === -1) return undefined;
    start = close + 1;
  }
  for (let i = start; i < line.length; i += 1) {
    const c = line[i];
    if (c !== '#' && c !== '$') continue;
    const markers = c === '#' ? COSMETIC_MARKERS : HTML_MARKERS;
    const marker = markers.find((m) => line.startsWith(m, i));
    if (marker === undefined) continue;
    if (validDomains(line.slice(start, i))) return { index: i, marker };
    // A `#` in a network rule's address: the rest is not cosmetic either.
    if (c === '#') return undefined;
  }
  return undefined;
}

/** uBO's procedural operators, and which of them AdGuard's Extended CSS (2.x) has. */
const EXTENDED_CSS_OPERATORS = new Set([
  'has-text',
  'contains',
  '-abp-contains',
  '-abp-has',
  'matches-css',
  'matches-css-before',
  'matches-css-after',
  'matches-attr',
  'matches-property',
  'xpath',
  'nth-ancestor',
  'upward',
  'remove',
]);
const UBO_ONLY_OPERATORS = new Set([
  'if',
  'if-not',
  'matches-media',
  'matches-path',
  'matches-prop',
  'min-text-length',
  'others',
  'remove-attr',
  'remove-class',
  'shadow',
  'spath',
  'watch-attr',
]);
/** Pseudo-classes WebKit itself has, which keep a selector a plain one. */
const NATIVE_FUNCTIONAL = new Set([
  'has',
  'is',
  'not',
  'where',
  'nth-child',
  'nth-last-child',
  'nth-of-type',
  'nth-last-of-type',
  'lang',
  'dir',
]);

/**
 * The functional pseudo-classes a selector uses, outside strings and attribute values, with
 * `has>has` added when one `:has()` sits inside another: CSS does not allow that, uBO and
 * Extended CSS then apply it themselves.
 */
export function pseudoClasses(selector: string): string[] {
  const found: string[] = [];
  const open: (string | undefined)[] = [];
  let quote: string | undefined;
  let bracket = 0;
  for (let i = 0; i < selector.length; i += 1) {
    const c = selector[i];
    if (c === '\\') {
      i += 1;
      continue;
    }
    if (quote !== undefined) {
      if (c === quote) quote = undefined;
      continue;
    }
    if (c === '"' || c === "'") {
      quote = c;
      continue;
    }
    if (c === '[') bracket += 1;
    else if (c === ']') bracket = Math.max(0, bracket - 1);
    else if (bracket > 0) continue;
    else if (c === '(') open.push(undefined);
    else if (c === ')') open.pop();
    else if (c === ':') {
      const match = /^:{1,2}(-?[a-zA-Z][\w-]*)\(/.exec(selector.slice(i));
      if (match?.[1] !== undefined) {
        const name = match[1].toLowerCase();
        found.push(name);
        if (name === 'has' && open.includes('has')) found.push('has>has');
        open.push(name);
        i += match[0].length - 1;
      }
    }
  }
  return found;
}

/** What a hiding selector is: plain, for Extended CSS, or using an operator only uBO has. */
function classifySelector(selector: string, extendedMarker: boolean): { what: CosmeticWhat; operator?: string } {
  const pseudos = pseudoClasses(selector);
  const unsupported = pseudos.find((p) => UBO_ONLY_OPERATORS.has(p));
  if (unsupported !== undefined) return { what: 'hide-unsupported', operator: unsupported };
  if (extendedMarker || pseudos.some((p) => EXTENDED_CSS_OPERATORS.has(p) || p === 'has>has')) {
    return { what: 'hide-extended' };
  }
  if (selector.includes('[-ext-')) return { what: 'hide-extended' };
  const unknown = pseudos.find((p) => !NATIVE_FUNCTIONAL.has(p) && !EXTENDED_CSS_OPERATORS.has(p) && p !== 'has>has');
  if (unknown !== undefined) return { what: 'hide-unsupported', operator: unknown };
  return { what: 'hide' };
}

function readCosmetic(line: string, index: number, marker: string): Reading {
  let prefix = line.slice(0, index);
  let path: string | undefined;
  let modifierDomains: string | undefined;
  if (prefix.startsWith('[$')) {
    const close = prefix.indexOf(']');
    for (const part of prefix.slice(2, close).split(',')) {
      const [name, ...value] = part.split('=');
      if (name === 'path' && value.join('=') !== '') path = value.join('=');
      else if (name === 'path') return { kind: 'invalid', reason: 'empty $path' };
      else if (name === 'domain') modifierDomains = value.join('=');
      else return { kind: 'invalid', reason: `unknown cosmetic modifier ${name}` };
    }
    prefix = prefix.slice(close + 1);
  }
  const allow = marker.includes('@');
  const body = line.slice(index + marker.length);
  const lists = modifierDomains !== undefined ? domainLists(modifierDomains, '|') : domainLists(prefix, ',');
  const base = { kind: 'cosmetic' as const, allow, ...lists, ...(path !== undefined ? { path } : {}) };
  if (body.trim() === '') return { kind: 'invalid', reason: 'empty cosmetic body' };

  if (marker === '$$' || marker === '$@$') {
    return { ...base, syntax: 'adguard', what: 'html', content: body };
  }
  if (marker === '##' || marker === '#@#') {
    const scriptlet = /^\+js\((.*)\)$/s.exec(body);
    if (scriptlet?.[1] !== undefined || body === '+js()') {
      return { ...base, syntax: 'ubo', what: 'scriptlet', content: body, scriptlet: uboScriptlet(scriptlet?.[1] ?? '') };
    }
    if (body.startsWith('^')) return { ...base, syntax: 'ubo', what: 'html', content: body };
    const style = /^(.*?):style\((.*)\)$/s.exec(body);
    if (style?.[1] !== undefined && style[2] !== undefined) {
      const selector = style[1].trim();
      const kind = classifySelector(selector, false);
      if (kind.what === 'hide-unsupported') return { ...base, syntax: 'ubo', ...kind, content: body };
      return {
        ...base,
        syntax: 'ubo',
        what: kind.what === 'hide-extended' ? 'css-extended' : 'css',
        content: `${selector} { ${style[2].trim()} }`,
      };
    }
    // Adblock Plus's `##selector { style }`, which uBO reads as a style rule
    // (translateStyleInjectionFilter), `{ remove: true }` as `:remove()`.
    const abpStyle = /^(.+)\s*\{([^}]+)\}$/s.exec(body.trim());
    if (abpStyle?.[1] !== undefined && abpStyle[2] !== undefined) {
      const selector = abpStyle[1].trim();
      const declarations = abpStyle[2].trim();
      const kind = classifySelector(selector, false);
      if (kind.what === 'hide-unsupported') return { ...base, syntax: 'abp', ...kind, content: body };
      const remove = /^\s*remove:\s*true[; ]*$/.test(declarations);
      return {
        ...base,
        syntax: 'abp',
        what: kind.what === 'hide-extended' || remove ? 'css-extended' : 'css',
        content: `${selector} { ${declarations} }`,
      };
    }
    return { ...base, syntax: 'common', ...classifySelector(body.trim(), false), content: body.trim() };
  }
  if (marker === '#?#' || marker === '#@?#') {
    const kind = classifySelector(body.trim(), true);
    return { ...base, syntax: 'adguard', ...kind, content: body.trim() };
  }
  if (marker === '#$#' || marker === '#@$#' || marker === '#$?#' || marker === '#@$?#') {
    // The style is the last `{…}`: a selector may hold braces of its own (`/[a-z]{7}/`).
    const open = body.lastIndexOf('{');
    const css = open > 0 && body.trimEnd().endsWith('}') ? [body, body.slice(0, open), body.trimEnd().slice(open + 1, -1)] : null;
    if (css?.[1] !== undefined && css[2] !== undefined && css[1].trim() !== '') {
      const kind = classifySelector(css[1].trim(), marker.includes('?'));
      if (kind.what === 'hide-unsupported') return { ...base, syntax: 'adguard', ...kind, content: body };
      return {
        ...base,
        syntax: 'adguard',
        what: kind.what === 'hide-extended' ? 'css-extended' : 'css',
        content: `${css[1].trim()} { ${css[2].trim()} }`,
      };
    }
    return { ...base, syntax: 'abp', what: 'snippet', content: body };
  }
  // #%# and #@%#
  if (body.startsWith('//scriptlet')) {
    return { ...base, syntax: 'adguard', what: 'scriptlet', content: body, scriptlet: adguardScriptlet(body) };
  }
  return { ...base, syntax: 'adguard', what: 'script', content: body };
}

/** Splits a network rule's options at commas outside a `/regex/` value. */
function splitOptions(text: string): string[] {
  const out: string[] = [];
  let current = '';
  let inRegex = false;
  for (let i = 0; i < text.length; i += 1) {
    const c = text[i];
    if (c === '\\' && i + 1 < text.length) {
      current += c + text[i + 1];
      i += 1;
      continue;
    }
    if (c === '/' && !inRegex && (current.endsWith('=') || current.endsWith('|'))) inRegex = true;
    else if (c === '/' && inRegex) inRegex = false;
    if (c === ',' && !inRegex) {
      out.push(current);
      current = '';
    } else current += c;
  }
  out.push(current);
  return out;
}

const OPTION_START = /^~?[a-z0-9_-]+(?:=|,|$)/i;

/**
 * Where a network rule's options start: the last unescaped `$` followed by an option name; for a
 * `/regex/` pattern, only a `$` right after its closing slash.
 */
function optionsIndex(body: string): number {
  const candidates: number[] = [];
  for (let i = body.lastIndexOf('$'); i > 0; i = body.lastIndexOf('$', i - 1)) {
    if (!oddEscaped(body, i) && OPTION_START.test(body.slice(i + 1))) candidates.push(i);
  }
  // A regex pattern ends at a slash right before its options; a `$` inside it is not theirs.
  const afterRegex = candidates.find((i) => /^\/.+\/$/s.test(body.slice(0, i)));
  if (afterRegex !== undefined) return afterRegex;
  if (body.startsWith('/') && /^\/.+\/$/s.test(body)) return -1;
  if (candidates[0] !== undefined) return candidates[0];
  return body.startsWith('$') && OPTION_START.test(body.slice(1)) ? 0 : -1;
}

function readNetwork(line: string): NetworkReading {
  const allow = line.startsWith('@@');
  const body = allow ? line.slice(2) : line;
  const at = optionsIndex(body);
  const pattern = at === -1 ? body : body.slice(0, at);
  const options =
    at === -1
      ? []
      : splitOptions(body.slice(at + 1)).map((raw) => {
          const negated = raw.startsWith('~');
          const text = negated ? raw.slice(1) : raw;
          const eq = text.indexOf('=');
          const name = (eq === -1 ? text : text.slice(0, eq)).toLowerCase();
          return eq === -1 ? { name, negated } : { name, negated, value: text.slice(eq + 1) };
        });
  return { kind: 'network', allow, pattern, options };
}

/** Reads one line of a filter list. */
export function read(rawLine: string): Reading {
  const line = rawLine.trim();
  if (line === '' || line.startsWith('!') || line === '#' || line.startsWith('# ') || /^\[adblock/i.test(line)) {
    return { kind: 'comment' };
  }
  const marker = findCosmeticMarker(line);
  if (marker !== undefined) return readCosmetic(line, marker.index, marker.marker);
  return readNetwork(line);
}

// MARK: - Network option semantics

/** uBO's and AdGuard's aliases, to one name. */
export const OPTION_ALIASES: Record<string, string> = {
  '3p': 'third-party',
  '1p': 'first-party',
  xhr: 'xmlhttprequest',
  doc: 'document',
  css: 'stylesheet',
  frame: 'subdocument',
  ghide: 'generichide',
  ehide: 'elemhide',
  shide: 'specifichide',
  from: 'domain',
  queryprune: 'removeparam',
  beacon: 'ping',
  'object-subrequest': 'object',
};

/** Content types, by the bit the converter's `ContentType` gives each (for checking the dump). */
export const CONTENT_TYPE_BITS: Record<string, number> = {
  image: 1 << 0,
  stylesheet: 1 << 1,
  script: 1 << 2,
  media: 1 << 3,
  xmlhttprequest: 1 << 4,
  other: 1 << 5,
  websocket: 1 << 6,
  font: 1 << 7,
  document: 1 << 8,
  subdocument: 1 << 9,
  ping: 1 << 10,
};

/** Exception-only (and `$document`/`$popup`) options, by the bit of the converter's `Option`. */
export const OPTION_BITS: Record<string, number> = {
  elemhide: 1 << 0,
  generichide: 1 << 1,
  genericblock: 1 << 2,
  specifichide: 1 << 3,
  jsinject: 1 << 4,
  urlblock: 1 << 5,
  content: 1 << 6,
  document: 1 << 7,
  popup: 1 << 8,
};

/**
 * Options that change what a rule does in a way WebKit's content rules cannot express. A rule
 * with one must not reach the JSON as a plain block or allow rule: `$removeparam` or `$csp`
 * read as a block would block the whole page, `$redirect-rule` would block what uBO only
 * redirects when something else blocks it.
 */
export const UNSUPPORTED_OPTIONS = new Set([
  'redirect',
  'redirect-rule',
  'rewrite',
  'removeparam',
  'csp',
  'permissions',
  'header',
  'replace',
  'urltransform',
  'uritransform',
  'urlskip',
  'cookie',
  'stealth',
  'network',
  'app',
  'extension',
  'jsonprune',
  'xmlprune',
  'hls',
  'referrerpolicy',
  'inline-script',
  'inline-font',
  'empty',
  'mp4',
  'to',
  'ipaddress',
  'cname',
  'webrtc',
  'sitekey',
  'strict1p',
  'strict3p',
  'popunder',
  'object',
  'dnsrewrite',
  'dnstype',
  'client',
  'ctag',
]);

/** Options with no effect on what is blocked: uBO's `$reason` and its `_` (any number of them). */
export const INERT_OPTIONS = new Set(['reason']);
export const isInertOption = (name: string) => INERT_OPTIONS.has(name) || /^_+$/.test(name);

export function optionName(option: NetworkOption): string {
  return OPTION_ALIASES[option.name] ?? option.name;
}
