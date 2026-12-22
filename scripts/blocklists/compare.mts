// Holds the app's conversion pipeline against an independent reading of the same rules, so a change
// in what a rule means on its way to the page shows up and fails loud. The 2026-11-08 scriptlet bug
// (docs/bugs/2026-11-08-scriptlet-backslash.md) changed what 149 of 776 shipped rules with a
// backslash did, and nothing noticed until a site broke.
//
//   mise run rule-compare                 # every group in $WB_WORK_ROOT/blocklists/lists
//   mise run rule-compare -- --update     # accept the current differences as the baseline
//   mise run rule-compare -- --lists <dir> --no-build
//
// For each group-<name>.txt that scripts/blocklists/build.sh left (the exact text the converter
// gets), rule-dump (scripts/blocklists/RuleDump) reports what the pipeline made of each rule:
// dropped before the converter, rewritten, parsed, written to the JSON or the advanced rules, and
// read back by the engine down to a scriptlet's name and arguments. reference.mts reads the same
// line as uBO or AdGuard does. Each disagreement gets a cause; the summary counts them per group.
//
// The baseline (rule-compare-baseline.json, next to this file) keeps every cause's count, and for
// causes where the pipeline changes or loses what a rule means, a hash of each rule (no rule text:
// the lists name sites that must not appear in the repository). The run fails on a cause the
// baseline does not have, and on a rule of a "changed" or "misread" cause the baseline did not
// accept. Counts of expected losses (HTML filtering, modifiers WebKit cannot express) only print.
// Rule texts go to <work>/findings.jsonl, outside the repository.

import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import {
  CONTENT_TYPE_BITS,
  isInertOption,
  normalizeDomain,
  OPTION_BITS,
  optionName,
  read,
  UNSUPPORTED_OPTIONS,
  type CosmeticReading,
  type NetworkReading,
  type ScriptletCall,
} from './reference.mts';

const here = dirname(new URL(import.meta.url).pathname);
const repo = join(here, '..', '..');

// MARK: - Arguments

const argv = process.argv.slice(2);
function flag(name: string): boolean {
  return argv.includes(name);
}
function option(name: string, fallback: string): string {
  const index = argv.indexOf(name);
  return index !== -1 && argv[index + 1] !== undefined ? argv[index + 1]! : fallback;
}
const workRoot = process.env.WB_WORK_ROOT ?? join(repo, 'build');
const listsDir = option('--lists', join(workRoot, 'blocklists', 'lists'));
const work = option('--work', join(workRoot, 'rule-compare'));
const baselinePath = option('--baseline', join(here, 'rule-compare-baseline.json'));
const library = join(repo, 'Browser/Resources/AdGuard/scriptlets/scriptlets.corelibs.json');
mkdirSync(work, { recursive: true });

// MARK: - Causes

/**
 * - expected: a documented loss (HTML filtering, raw JavaScript, a modifier WebKit cannot
 *   express); counted only.
 * - dropped: the reference reads a rule the pipeline loses; counted, and a new cause fails.
 * - changed: the rule reaches WebKit or the page meaning something else; each rule is accepted
 *   by hash, a new one fails.
 * - misread: the pipeline applies a rule its own syntax rejects; same as changed.
 */
type Severity = 'expected' | 'dropped' | 'changed' | 'misread';
type Finding = { group: string; cause: string; severity: Severity; rule: string; detail?: string };

const findings: Finding[] = [];
function note(group: string, severity: Severity, cause: string, rule: string, detail?: string) {
  findings.push(detail === undefined ? { group, cause, severity, rule } : { group, cause, severity, rule, detail });
}

// MARK: - The dump

type EngineReading = {
  action?: number;
  content?: string;
  domains?: string[];
  notDomains?: string[];
  name?: string;
  args?: string[];
  known?: boolean;
  error?: string;
  scriptletError?: string;
};
type DumpOutput = {
  c?: string;
  error?: string;
  comment?: boolean;
  type?: 'cosmetic' | 'network';
  allow?: boolean;
  domains?: string[];
  notDomains?: string[];
  marker?: string;
  content?: string;
  path?: string;
  dest?: 'json' | 'advanced';
  inAdvanced?: boolean;
  engine?: EngineReading;
  important?: boolean;
  options?: number;
  notOptions?: number;
  contentTypes?: number;
  notContentTypes?: number;
  pattern?: string;
  thirdParty?: boolean;
  methods?: string[];
};
type DumpRecord = { t: string; drop?: string; inAdvanced?: boolean; routed?: string; out?: DumpOutput[] };
type DumpSummary = { json: number; advanced: number; errors: number; discarded: number };

function buildDump(): string {
  const scratch = join(work, 'builder');
  if (!flag('--no-build')) {
    execFileSync(
      'swift',
      [
        'build',
        '-c',
        'release',
        '--package-path',
        join(repo, 'scripts/blocklists'),
        '--scratch-path',
        scratch,
        '--force-resolved-versions',
        '--product',
        'rule-dump',
      ],
      { stdio: ['ignore', 'ignore', 'inherit'] },
    );
  }
  return join(scratch, 'release', 'rule-dump');
}

function buildSelectorCheck(): string {
  const binary = join(work, 'selector-check');
  if (!flag('--no-build') || !existsSync(binary)) {
    execFileSync('xcrun', ['swiftc', '-O', '-o', binary, join(here, 'selector-check.swift')], { stdio: 'inherit' });
  }
  return binary;
}

/** The selectors of a selector list, split at commas outside brackets, parentheses and strings. */
function splitSelectorList(list: string): string[] {
  const out: string[] = [];
  let depth = 0;
  let quote: string | undefined;
  let current = '';
  for (let i = 0; i < list.length; i += 1) {
    const c = list[i]!;
    if (c === '\\' && i + 1 < list.length) {
      current += c + list[i + 1];
      i += 1;
      continue;
    }
    if (quote !== undefined) {
      if (c === quote) quote = undefined;
    } else if (c === '"' || c === "'") quote = c;
    else if (c === '(' || c === '[') depth += 1;
    else if (c === ')' || c === ']') depth = Math.max(0, depth - 1);
    else if (c === ',' && depth === 0) {
      out.push(current.trim());
      current = '';
      continue;
    }
    current += c;
  }
  out.push(current.trim());
  return out.filter((s) => s !== '');
}

/** The selectors WebKit rejects, by asking WebKit (selector-check.swift). */
function rejectedSelectors(selectors: string[]): Set<string> {
  const input = join(work, 'selectors.json');
  const output = join(work, 'selectors-invalid.json');
  writeFileSync(input, JSON.stringify(selectors));
  execFileSync(selectorCheck, [input, output], { stdio: 'inherit', timeout: 300_000 });
  const indices = JSON.parse(readFileSync(output, 'utf8')) as number[];
  return new Set(indices.map((i) => selectors[i]!));
}

/**
 * The group's hiding rules in WebKit's JSON: a rule whose selector WebKit rejects is dropped by
 * WebKit whole, with every selector the converter joined into it. Each rejected source selector
 * and each valid selector lost with one is a finding.
 */
function checkJSON(group: string, jsonFile: string, hidden: { rule: string; content: string }[]) {
  const entries = JSON.parse(readFileSync(jsonFile, 'utf8')) as { action: { type: string; selector?: string } }[];
  const lists = entries.filter((e) => e.action.type === 'css-display-none').map((e) => e.action.selector ?? '');
  const pieces = lists.flatMap(splitSelectorList);
  const rejected = rejectedSelectors([...new Set([...lists, ...pieces, ...hidden.map((h) => h.content)])]);
  for (const h of hidden) {
    if (rejected.has(h.content)) note(group, 'changed', 'cosmetic: selector WebKit rejects, sent to the JSON', h.rule, h.content);
  }
  // The pieces of a rejected rule's own selector list go down with it in uBO's reading too.
  const ownPieces = new Set(hidden.filter((h) => rejected.has(h.content)).flatMap((h) => splitSelectorList(h.content)));
  let skipped = 0;
  for (const list of lists) {
    if (!rejected.has(list)) continue;
    skipped += 1;
    for (const piece of splitSelectorList(list)) {
      if (!rejected.has(piece) && !ownPieces.has(piece)) {
        note(group, 'changed', 'json: valid selector lost, joined with one WebKit rejects', piece);
      }
    }
  }
  jsonSkipped[group] = { entries: lists.length, skipped };
}
const jsonSkipped: Record<string, { entries: number; skipped: number }> = {};

/**
 * AdGuard's scriptlet names, each mapped to the first name of its entry in the library, so
 * `ubo-aopr.js` and `abort-on-property-read` compare equal (uBO matches an exception to its rule
 * by the scriptlet, whatever alias either uses).
 */
const canonicalNames = (() => {
  const map = new Map<string, string>();
  const data = JSON.parse(readFileSync(library, 'utf8')) as { scriptlets: { names: string[] }[] };
  for (const entry of data.scriptlets) for (const name of entry.names) map.set(name, entry.names[0]!);
  return map;
})();
function canonicalName(call: ScriptletCall, syntax: string): string | undefined {
  const names = syntax === 'ubo' ? [`ubo-${call.name}`, `ubo-${call.name}.js`, call.name] : [call.name];
  return names.map((n) => canonicalNames.get(n)).find((n) => n !== undefined);
}
function canonical(call: ScriptletCall, syntax: string): string {
  return JSON.stringify([canonicalName(call, syntax) ?? `?${call.name}`, call.args]);
}

/**
 * A scriptlet exception works in the engine only when its converted text equals the rule's
 * (`RuleFactory.filterOutExceptions` matches the content exactly), while uBO and AdGuard match
 * the scriptlet and its arguments. An exception written with another alias, quote or spacing
 * than its rule then turns nothing off.
 */
function checkScriptletExceptions(group: string, calls: { rule: string; allow: boolean; key: string; content?: string }[]) {
  const rules = new Map<string, Set<string>>();
  for (const c of calls) {
    if (c.allow || c.content === undefined) continue;
    const set = rules.get(c.key) ?? new Set<string>();
    rules.set(c.key, set);
    set.add(c.content);
  }
  for (const c of calls) {
    if (!c.allow) continue;
    const contents = rules.get(c.key);
    if (contents === undefined) continue;
    if (c.content === undefined || !contents.has(c.content)) {
      note(group, 'changed', 'scriptlet: exception written differently from its rule, turns nothing off', c.rule);
    }
  }
}

// MARK: - Comparison

const sameSet = (a: string[], b: string[]) => {
  const x = [...new Set(a)].sort();
  const y = [...new Set(b)].sort();
  return x.length === y.length && x.every((v, i) => v === y[i]);
};
/** CSS without the whitespace that does not change it, around braces included. */
const squash = (s: string) =>
  s
    .replace(/\s+/g, ' ')
    .replace(/\s*([{}])\s*/g, '$1')
    .trim();

/** How two argument lists differ, as a short name for the cause. */
function argumentShape(expected: string[], got: string[]): string {
  if (expected.length !== got.length) return 'split differently';
  const shapes = new Set<string>();
  expected.forEach((e, i) => {
    const g = got[i] ?? '';
    if (e === g) return;
    if (e.replace(/\\/g, '') === g.replace(/\\/g, '')) shapes.add('backslashes');
    else if (e.trim() === g.trim()) shapes.add('whitespace');
    else if (e.replace(/["'`]/g, '') === g.replace(/["'`]/g, '')) shapes.add('quotes');
    else shapes.add('other');
  });
  return [...shapes].sort().join(' and ');
}

/** A scriptlet's name without the `ubo-` prefix and `.js` suffix the converter may add. */
const bareName = (name: string) => name.replace(/^ubo-/, '').replace(/\.js$/, '');

function compareScriptlet(group: string, ref: CosmeticReading, rec: DumpRecord) {
  const rule = rec.t;
  const syntax = ref.syntax === 'ubo' ? 'uBO' : 'AdGuard';
  const outs = rec.out ?? [];
  const engine = outs.find((o) => o.engine !== undefined)?.engine;
  const reached = engine?.name !== undefined;
  if (ref.scriptlet === undefined) return;
  if ('error' in ref.scriptlet) {
    if (reached) note(group, 'misread', `scriptlet: ${syntax} rejects it, the pipeline runs it`, rule, ref.scriptlet.error);
    else note(group, 'expected', `scriptlet: invalid in ${syntax} syntax`, rule, ref.scriptlet.error);
    return;
  }
  const call: ScriptletCall = ref.scriptlet;
  if (call.name === '') {
    // `#@#+js()` and `#@%#//scriptlet()`: every scriptlet off on those sites.
    if (outs.some((o) => o.error === undefined && o.type === 'cosmetic' && o.inAdvanced)) return;
    note(group, 'dropped', `scriptlet: blanket exception (${syntax} ${ref.allow ? 'all scriptlets off' : 'empty call'}) dropped`, rule);
    return;
  }
  const out = outs[0];
  if (out === undefined || out.error !== undefined) {
    note(group, 'dropped', 'scriptlet: dropped by the converter', rule, out?.error);
    return;
  }
  if (out.marker !== 'scriptlet') {
    note(group, 'changed', `scriptlet: converted to ${out.marker ?? out.type}`, rule, out.c);
    return;
  }
  if (!out.inAdvanced) {
    note(group, 'dropped', 'scriptlet: not in the group\'s advanced rules', rule);
    return;
  }
  if (engine === undefined || engine.error !== undefined || engine.scriptletError !== undefined) {
    note(group, 'dropped', 'scriptlet: the engine cannot read it', rule, engine?.error ?? engine?.scriptletError);
    return;
  }
  // The pipeline writes a scriptlet the library has with the library's name for it
  // (`ScriptletNames`); one it lacks keeps the list's.
  const engineName = engine.name ?? '';
  const known = canonicalNames.get(engineName);
  const sameName =
    known !== undefined ? known === canonicalName(call, ref.syntax) : bareName(engineName) === bareName(call.name);
  if (!sameName) {
    note(group, 'changed', 'scriptlet: name differs', rule, `${call.name} -> ${engine.name}`);
    return;
  }
  const args = engine.args ?? [];
  if (JSON.stringify(args) !== JSON.stringify(call.args)) {
    note(
      group,
      'changed',
      `scriptlet: arguments differ (${syntax}, ${argumentShape(call.args, args)})`,
      rule,
      `${JSON.stringify(call.args)} -> ${JSON.stringify(args)}`,
    );
    return;
  }
  compareDomains(group, ref, out, rule);
  if (engine.known === false && !ref.allow) {
    note(group, 'expected', 'scriptlet: name not in AdGuard\'s library, skipped on the page', rule, call.name);
  }
}

function compareDomains(group: string, ref: { domains: string[]; notDomains: string[] }, out: DumpOutput, rule: string) {
  const domains = (out.domains ?? []).map(normalizeDomain);
  const notDomains = (out.notDomains ?? []).map(normalizeDomain);
  if (!sameSet(ref.domains, domains) || !sameSet(ref.notDomains, notDomains)) {
    note(
      group,
      'changed',
      `${'pattern' in out && out.type === 'network' ? 'network' : 'cosmetic'}: domains differ`,
      rule,
      `${JSON.stringify([ref.domains, ref.notDomains])} -> ${JSON.stringify([domains, notDomains])}`,
    );
  }
}

const EXPECTED_MARKER: Record<string, string[]> = {
  hide: ['hide'],
  'hide-extended': ['hide-extended'],
  css: ['css'],
  'css-extended': ['css-extended'],
  script: ['script'],
};

function compareCosmetic(group: string, ref: CosmeticReading, rec: DumpRecord) {
  const rule = rec.t;
  const outs = rec.out ?? [];
  const kept = outs.filter((o) => o.error === undefined && o.comment !== true);
  switch (ref.what) {
    case 'scriptlet':
      compareScriptlet(group, ref, rec);
      return;
    case 'html':
      if (kept.length > 0) note(group, 'changed', 'cosmetic: HTML filter kept as another kind', rule, kept[0]?.c);
      else note(group, 'expected', 'cosmetic: HTML filtering, which Safari cannot do', rule);
      return;
    case 'snippet':
      note(group, 'expected', `cosmetic: Adblock Plus snippet (${kept.length > 0 ? 'converted' : 'dropped'})`, rule);
      return;
    case 'hide-unsupported': {
      const out = kept[0];
      // WebKit and Extended CSS both lack the operator: the rule cannot work. In the JSON it does
      // worse (see checkJSON); in Extended CSS it is logged and skipped on its own.
      const op = `:${ref.operator}()`;
      if (out === undefined) note(group, 'expected', `cosmetic: ${op}, which neither WebKit nor Extended CSS has, dropped`, rule);
      else if (out.dest === 'json') note(group, 'changed', `cosmetic: ${op}, which neither WebKit nor Extended CSS has, sent to WebKit`, rule, out.content);
      else note(group, 'dropped', `cosmetic: ${op}, which neither WebKit nor Extended CSS has, handed to Extended CSS`, rule, out.content);
      return;
    }
    default:
      break;
  }
  const out = kept[0];
  if (out === undefined) {
    const error = outs[0]?.error ?? 'no output';
    note(group, 'dropped', `cosmetic: ${ref.what} rule dropped by the converter`, rule, error);
    return;
  }
  if (out.allow !== ref.allow) note(group, 'changed', 'cosmetic: exception read as a rule or back', rule);
  const markers = EXPECTED_MARKER[ref.what] ?? [];
  if (!markers.includes(out.marker ?? '')) {
    note(group, 'changed', `cosmetic: ${ref.what} read as ${out.marker}`, rule, out.content);
    return;
  }
  if (ref.what === 'script') {
    note(group, 'expected', 'cosmetic: raw JavaScript, kept but never run', rule);
    return;
  }
  const want = ref.what.startsWith('css') ? squash(ref.content) : ref.content;
  const got = ref.what.startsWith('css') ? squash(out.content ?? '') : (out.content ?? '');
  if (want !== got) note(group, 'changed', `cosmetic: ${ref.what} content differs`, rule, `${want} -> ${got}`);
  if (out.dest === 'advanced' && !out.inAdvanced && !ref.allow) {
    note(group, 'dropped', `cosmetic: ${ref.what} rule not in the group's advanced rules`, rule);
  }
  if ((ref.path ?? '') !== (out.path ?? '')) note(group, 'changed', 'cosmetic: $path differs', rule);
  compareDomains(group, ref, out, rule);
  // uBO reads `example.com/path##…` as the site's pages under that path; kept as a hostname with
  // a slash in it, the domain matches no page.
  const pathDomains = (out.domains ?? []).concat(out.notDomains ?? []).filter((d) => !d.startsWith('/') && d.includes('/'));
  if (pathDomains.length > 0) note(group, 'dropped', 'cosmetic: uBO domain with a path kept as a hostname, matches nothing', rule);
}

/** Network rules by kind, for the summary: [kind][group] = { total, kept }. */
const networkKinds = new Map<string, Map<string, { total: number; kept: number }>>();
function countKind(kind: string, group: string, kept: boolean) {
  const byGroup = networkKinds.get(kind) ?? new Map<string, { total: number; kept: number }>();
  networkKinds.set(kind, byGroup);
  const entry = byGroup.get(group) ?? { total: 0, kept: 0 };
  byGroup.set(group, entry);
  entry.total += 1;
  if (kept) entry.kept += 1;
}

function networkKind(ref: NetworkReading): string {
  const names = ref.options.map(optionName);
  const unsupported = names.find((n) => UNSUPPORTED_OPTIONS.has(n));
  if (unsupported !== undefined) return `$${unsupported}`;
  const head = ref.allow ? 'allow' : 'block';
  if (names.some((n) => n in OPTION_BITS && n !== 'popup' && !(n === 'document' && !ref.allow))) {
    return `${head}, page-level ($${names.find((n) => n in OPTION_BITS)})`;
  }
  if (ref.pattern.startsWith('/') && ref.pattern.endsWith('/') && ref.pattern.length > 2) return `${head}, regex`;
  if (names.includes('important')) return `${head}, important`;
  if (names.includes('domain')) return `${head}, with $domain`;
  if (/^\|\|[^/*^$|]+\^?$/.test(ref.pattern) && names.every((n) => n === 'third-party' || n === 'first-party' || n === 'all')) {
    return `${head}, whole host`;
  }
  return head;
}

function compareNetwork(group: string, ref: NetworkReading, rec: DumpRecord) {
  const rule = rec.t;
  const names = ref.options.map(optionName);
  const kind = networkKind(ref);
  if (rec.drop === 'removeparam') {
    // Set aside for the app's own removal of tracking parameters (RemoveParamRules).
    countKind('$removeparam', group, rec.inAdvanced === true);
    if (!names.includes('removeparam')) note(group, 'misread', 'network: read as $removeparam, which the reference does not', rule);
    else if (rec.inAdvanced === true) note(group, 'expected', 'network: $removeparam, applied to page addresses by the app', rule);
    else note(group, 'changed', 'network: $removeparam for pages, missing from the advanced rules', rule);
    return;
  }
  if (rec.drop === 'badfilter') {
    countKind(names.includes('badfilter') ? '$badfilter' : kind, group, false);
    note(group, 'expected', names.includes('badfilter') ? 'network: $badfilter rule, applied' : 'network: cancelled by a $badfilter rule', rule);
    return;
  }
  const outs = rec.out ?? [];
  const kept = outs.filter((o) => o.error === undefined && o.comment !== true && o.type === 'network');
  countKind(kind, group, kept.length > 0);
  const unsupported = names.filter((n) => UNSUPPORTED_OPTIONS.has(n));
  if (unsupported.length > 0) {
    const list = unsupported.map((n) => `$${n}`).join(', ');
    if (kept.length > 0) note(group, 'changed', `network: ${list} ignored, rule kept`, rule, kept[0]?.c);
    else note(group, 'expected', `network: dropped for ${list}`, rule);
    return;
  }
  if (kept.length === 0) {
    const error = outs.find((o) => o.error !== undefined)?.error ?? (outs.some((o) => o.type === 'cosmetic') ? 'read as cosmetic' : 'no output');
    note(group, 'dropped', `network: dropped by the converter (${errorClass(error)})`, rule, error);
    return;
  }
  // $denyallow becomes one rule and exceptions; the first is the rule itself.
  const out = kept[0]!;
  if (out.allow !== ref.allow) note(group, 'changed', 'network: exception read as a block or back', rule);
  if (names.includes('denyallow')) return;
  const pattern = ref.pattern === '' || ref.pattern === '*' ? '' : ref.pattern;
  const got = out.pattern === '*' ? '' : (out.pattern ?? '');
  if (pattern !== got && pattern.toLowerCase() !== got.toLowerCase()) {
    note(group, 'changed', 'network: pattern differs', rule, `${pattern} -> ${got}`);
  }
  if ((names.includes('important') ? true : false) !== (out.important ?? false)) {
    note(group, 'changed', 'network: $important lost or added', rule);
  }
  const domainOption = ref.options.find((o) => optionName(o) === 'domain');
  const lists = { domains: [] as string[], notDomains: [] as string[] };
  for (const entry of (domainOption?.value ?? '').split('|').filter((s) => s !== '')) {
    if (entry.startsWith('~')) lists.notDomains.push(normalizeDomain(entry.slice(1)));
    else lists.domains.push(normalizeDomain(entry));
  }
  compareDomains(group, lists, out, rule);
  let party: boolean | undefined;
  for (const o of ref.options) {
    const n = optionName(o);
    if (n === 'third-party') party = !o.negated;
    if (n === 'first-party') party = o.negated;
  }
  if (party !== out.thirdParty) note(group, 'changed', 'network: third-party condition differs', rule, `${party} -> ${out.thirdParty}`);
  for (const o of ref.options) {
    const n = optionName(o);
    const typeBit = CONTENT_TYPE_BITS[n];
    const optionBit = OPTION_BITS[n];
    if (n === 'document' || n === 'popup') {
      // A content type on a block rule, a page-level switch on an exception.
      const asType = typeBit !== undefined && ((o.negated ? out.notContentTypes : out.contentTypes) ?? 0) & typeBit;
      const asOption = optionBit !== undefined && ((o.negated ? out.notOptions : out.options) ?? 0) & optionBit;
      if (!asType && !asOption) note(group, 'changed', `network: $${n} lost`, rule);
    } else if (typeBit !== undefined) {
      const bits = (o.negated ? out.notContentTypes : out.contentTypes) ?? 0;
      if ((bits & typeBit) === 0) note(group, 'changed', `network: content type $${o.negated ? '~' : ''}${n} lost`, rule);
    } else if (optionBit !== undefined) {
      const bits = (o.negated ? out.notOptions : out.options) ?? 0;
      if ((bits & optionBit) === 0) note(group, 'changed', `network: $${o.negated ? '~' : ''}${n} lost`, rule);
    } else if (
      !['domain', 'third-party', 'first-party', 'important', 'match-case', 'all', 'denyallow', 'method', 'badfilter'].includes(n) &&
      !isInertOption(n)
    ) {
      note(group, 'misread', `network: option $${n} unknown to the reference, rule kept`, rule);
    }
  }
}

/** The converter's error messages without the rule-specific part. */
function errorClass(error: string): string {
  return error
    .replace(/invalidRule\(message: "/, '')
    .replace(/"\)$/, '')
    .replace(/:.*$/, '')
    .replace(/\s+/g, ' ')
    .slice(0, 70);
}

// MARK: - Run

function sha256(text: string | Buffer): string {
  return createHash('sha256').update(text).digest('hex');
}

const dump = buildDump();
const selectorCheck = buildSelectorCheck();
const groups = readdirSync(listsDir)
  .filter((f) => /^group-.+\.txt$/.test(f))
  .map((f) => f.slice('group-'.length, -'.txt'.length))
  .sort();
if (groups.length === 0) {
  console.error(`No group-*.txt in ${listsDir}: run scripts/blocklists/build.sh (mise run blocklists) first.`);
  process.exit(2);
}
const inputs: Record<string, string> = {};
const totals: Record<string, DumpSummary & { lines: number }> = {};
for (const group of groups) {
  const file = join(listsDir, `group-${group}.txt`);
  inputs[group] = sha256(readFileSync(file));
  const jsonl = join(work, `dump-${group}.jsonl`);
  const jsonFile = join(work, `json-${group}.json`);
  execFileSync(dump, ['--group', file, '--library', library, '--out', jsonl, '--json', jsonFile], { stdio: 'inherit' });
  let lines = 0;
  const hidden: { rule: string; content: string }[] = [];
  const calls: { rule: string; allow: boolean; key: string; content?: string }[] = [];
  for (const line of readFileSync(jsonl, 'utf8').split('\n')) {
    if (line === '') continue;
    const parsed = JSON.parse(line) as DumpRecord | { summary: DumpSummary };
    if ('summary' in parsed) {
      totals[group] = { ...parsed.summary, lines: 0 };
      continue;
    }
    lines += 1;
    const ref = read(parsed.t);
    if (ref.kind === 'comment') continue;
    if (parsed.drop === 'converter-input') {
      note(group, 'expected', 'dropped before the converter (ConverterInput: crashes it)', parsed.t);
      continue;
    }
    if (parsed.drop === 'hiding-rule') {
      // ConverterInput.hidingRule drops what neither WebKit nor Extended CSS can apply; the
      // reference must agree that the rule is such a one.
      const agrees = ref.kind === 'cosmetic' && (ref.what === 'hide-unsupported' || ref.what === 'html');
      if (agrees) note(group, 'expected', `cosmetic: dropped before the converter (${ref.what === 'html' ? 'HTML filtering' : `:${ref.operator}()`})`, parsed.t);
      else note(group, 'changed', 'cosmetic: dropped before the converter, though the reference can apply it', parsed.t);
      continue;
    }
    if (ref.kind === 'invalid') {
      const kept = (parsed.out ?? []).some((o) => o.error === undefined && o.comment !== true);
      note(group, kept ? 'misread' : 'expected', `reference: invalid rule (${ref.reason}), pipeline ${kept ? 'kept' : 'dropped'} it`, parsed.t);
      continue;
    }
    if (ref.kind === 'cosmetic') {
      if (parsed.drop === 'badfilter') note(group, 'changed', 'cosmetic: dropped by Badfilter', parsed.t);
      else compareCosmetic(group, ref, parsed);
      for (const out of parsed.out ?? []) {
        if (out.dest === 'json' && out.allow === false && out.content !== undefined) hidden.push({ rule: parsed.t, content: out.content });
      }
      if (ref.scriptlet !== undefined && 'name' in ref.scriptlet && ref.scriptlet.name !== '') {
        const out = parsed.out?.[0];
        calls.push({
          rule: parsed.t,
          allow: ref.allow,
          key: canonical(ref.scriptlet, ref.syntax),
          ...(out?.error === undefined && out?.content !== undefined ? { content: out.content } : {}),
        });
      }
    } else compareNetwork(group, ref, parsed);
  }
  totals[group]!.lines = lines;
  checkJSON(group, jsonFile, hidden);
  checkScriptletExceptions(group, calls);
}

// MARK: - Report

type CauseRow = { severity: Severity; byGroup: Record<string, number>; total: number; rules: Set<string> };
const causes = new Map<string, CauseRow>();
for (const f of findings) {
  const row = causes.get(f.cause) ?? { severity: f.severity, byGroup: {}, total: 0, rules: new Set<string>() };
  causes.set(f.cause, row);
  row.byGroup[f.group] = (row.byGroup[f.group] ?? 0) + 1;
  row.total += 1;
  row.rules.add(sha256(f.rule).slice(0, 16));
}
writeFileSync(join(work, 'findings.jsonl'), findings.map((f) => JSON.stringify(f)).join('\n') + '\n');

const order: Severity[] = ['changed', 'misread', 'dropped', 'expected'];
const rows = [...causes.entries()].sort(
  (a, b) => order.indexOf(a[1].severity) - order.indexOf(b[1].severity) || b[1].total - a[1].total,
);
const header = `| Cause | Kind | ${groups.join(' | ')} | All |`;
const rule = `| --- | --- | ${groups.map(() => '---:').join(' | ')} | ---: |`;
const table = [header, rule];
for (const [cause, row] of rows) {
  table.push(`| ${cause} | ${row.severity} | ${groups.map((g) => row.byGroup[g] ?? 0).join(' | ')} | ${row.total} |`);
}
const kindTable = [`| Network rules by kind (kept/all) | ${groups.join(' | ')} |`, `| --- | ${groups.map(() => '---:').join(' | ')} |`];
for (const [kind, byGroup] of [...networkKinds.entries()].sort((a, b) => a[0].localeCompare(b[0]))) {
  kindTable.push(`| ${kind} | ${groups.map((g) => (byGroup.get(g) ? `${byGroup.get(g)!.kept}/${byGroup.get(g)!.total}` : '')).join(' | ')} |`);
}
const totalsTable = [
  `| Group | Lines | JSON rules | Hiding rules WebKit skips | Advanced rules | Converter errors | Input SHA-256 |`,
  `| --- | ---: | ---: | ---: | ---: | ---: | --- |`,
  ...groups.map((g) => {
    const t = totals[g]!;
    const j = jsonSkipped[g]!;
    return `| ${g} | ${t.lines} | ${t.json} | ${j.skipped} of ${j.entries} | ${t.advanced} | ${t.errors} | ${inputs[g]!.slice(0, 12)} |`;
  }),
];
const summary = [totalsTable.join('\n'), table.join('\n'), kindTable.join('\n')].join('\n\n') + '\n';
writeFileSync(join(work, 'summary.md'), summary);
console.log(summary);
console.log(`Rules behind each cause: ${join(work, 'findings.jsonl')}`);

// MARK: - Baseline

type Baseline = {
  note: string;
  inputs: Record<string, string>;
  causes: Record<string, { severity: Severity; count: number; rules?: string[] }>;
};
const ruleLevel = (s: Severity) => s === 'changed' || s === 'misread';

if (flag('--update')) {
  const baseline: Baseline = {
    note: 'Written by scripts/blocklists/compare.mts --update; docs/testing.md. Rules are SHA-256 prefixes of the rule text.',
    inputs,
    causes: Object.fromEntries(
      rows.map(([cause, row]) => [
        cause,
        ruleLevel(row.severity)
          ? { severity: row.severity, count: row.total, rules: [...row.rules].sort() }
          : { severity: row.severity, count: row.total },
      ]),
    ),
  };
  writeFileSync(baselinePath, JSON.stringify(baseline, null, 2) + '\n');
  console.log(`Baseline written: ${baselinePath}`);
  process.exit(0);
}

if (!existsSync(baselinePath)) {
  console.error(`No baseline at ${baselinePath}; run with --update to write one.`);
  process.exit(1);
}
const baseline = JSON.parse(readFileSync(baselinePath, 'utf8')) as Baseline;
const failures: string[] = [];
const notes: string[] = [];
for (const [cause, row] of rows) {
  const known = baseline.causes[cause];
  if (known === undefined) {
    failures.push(`new cause: ${cause} (${row.severity}, ${row.total} rules)`);
    continue;
  }
  if (ruleLevel(row.severity)) {
    const accepted = new Set(known.rules ?? []);
    const fresh = [...row.rules].filter((h) => !accepted.has(h));
    if (fresh.length > 0) failures.push(`${cause}: ${fresh.length} rules not in the baseline`);
  }
  if (row.total !== known.count) notes.push(`${cause}: ${known.count} -> ${row.total}`);
}
for (const cause of Object.keys(baseline.causes)) {
  if (!causes.has(cause)) notes.push(`${cause}: gone (${baseline.causes[cause]!.count} in the baseline)`);
}
const sameInputs = groups.every((g) => baseline.inputs[g] === inputs[g]);
if (!sameInputs) notes.unshift('The lists differ from the baseline\'s, so counts move with them.');
if (notes.length > 0) console.log(`\nAgainst the baseline:\n  ${notes.join('\n  ')}`);
if (failures.length > 0) {
  console.error(
    `\nFAIL: the pipeline now reads rules differently from the reference in ways the baseline does not accept:\n  ${failures.join('\n  ')}\n` +
      `Read the rules in ${join(work, 'findings.jsonl')}; fix the pipeline, or accept with --update and say why in the commit.`,
  );
  process.exit(1);
}
console.log('\nOK: no difference the baseline does not accept.');
