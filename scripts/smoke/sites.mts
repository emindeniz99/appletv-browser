// A smoke run over mainstream sites in your own simulator: each site opens in a fresh launch of
// the installed app, with blocking on and (with --pass both) off, and a page probe
// (-WBPageProbe) reports whether the page loaded, scrolls, and is left locked, blurred or
// covered. The diagnostics log adds what the advanced rules did: the scriptlets and CSS each
// page got, and every rule the advanced rule guard found and asked about. A rule that breaks a
// page shows up as a difference between the two passes, or against the baseline.
//
//   mise run smoke -- --sim <udid> [--pass on|off|both] [--update] [--only <text>]
//
// Needs the app installed in that simulator (docs/testing.md, Site smoke corpus). Live sites
// change: rerun a site that fails once before calling it a regression. Results go to
// $WB_WORK_ROOT/site-smoke/<time>/results.json; the baseline (sites-baseline.json) keeps, per site
// and pass, the verdicts and the guard's reasons, nothing of the page itself.

import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { bundleID } from '../bundle-id.mts';
import { testLaunchArgs } from '../test-launch.mts';

const here = dirname(new URL(import.meta.url).pathname);
const repo = join(here, '..', '..');
const bundle = bundleID;

const argv = process.argv.slice(2);
const option = (name: string, fallback?: string) => {
  const i = argv.indexOf(name);
  return i !== -1 && argv[i + 1] !== undefined ? argv[i + 1]! : fallback;
};
const flag = (name: string) => argv.includes(name);
const sim = option('--sim');
if (sim === undefined) {
  console.error('usage: sites.mts --sim <udid> [--pass on|off|both] [--update] [--only <text>] [--delay <s>]');
  process.exit(2);
}
const passes = (option('--pass', 'both') === 'both' ? ['on', 'off'] : [option('--pass', 'on')!]) as Pass[];
const delay = Number(option('--delay', '8'));
const only = option('--only');
const baselinePath = join(here, 'sites-baseline.json');
const out = join(
  process.env.WB_WORK_ROOT ?? join(repo, 'build'),
  'site-smoke',
  new Date().toISOString().replace(/[:.]/g, '-'),
);
mkdirSync(out, { recursive: true });

type Pass = 'on' | 'off';

/**
 * Evaluated in the page `-WBPageProbeDelay` seconds after it loads. Its value is logged (400
 * characters at most), so it is short JSON: readyState, text length, whether a scroll of 600
 * points moved the page (or it fits the screen), a scroll lock (overflow hidden or a fixed body
 * on a page taller than the screen), a blur on the page or on a fixed layer, and how much of the
 * screen the largest fixed layer covers. The title is left out: the baseline must not hold page
 * text.
 */
const PROBE = `(function(){try{
var d=document,b=d.body,h=d.documentElement,W=innerWidth,H=innerHeight;
var cs=function(e){return e?getComputedStyle(e):null};var bs=cs(b),hs=cs(h);
var blur=function(s){return !!s&&/blur/.test((s.filter||'')+' '+(s.backdropFilter||s.webkitBackdropFilter||''))};
var tall=h.scrollHeight>H+50;
var locked=!!(bs&&hs)&&tall&&(bs.overflowY=='hidden'||hs.overflowY=='hidden'||bs.position=='fixed');
var blurred=blur(bs)||blur(hs);var cover=0;var els=d.querySelectorAll('body *');
for(var i=0;i<els.length&&i<6000;i++){var e=els[i];var s=getComputedStyle(e);
if(s.position!='fixed')continue;if(s.display=='none'||s.visibility=='hidden'||+s.opacity<0.1)continue;
var r=e.getBoundingClientRect();
var a=Math.max(0,Math.min(r.right,W)-Math.max(r.left,0))*Math.max(0,Math.min(r.bottom,H)-Math.max(r.top,0))/(W*H);
if(a>cover)cover=a;if(a>0.5&&blur(s))blurred=true}
var y0=scrollY;scrollBy(0,600);var moved=scrollY>y0;scrollTo(0,y0);
return JSON.stringify({rs:d.readyState,txt:(b&&b.innerText||'').length,tall:tall,sc:moved||!tall,lk:locked,bl:blurred,cv:Math.round(cover*100),el:els.length})
}catch(x){return 'ERR '+x}})()`.replace(/\n/g, '');

type Probe = { rs: string; txt: number; tall: boolean; sc: boolean; lk: boolean; bl: boolean; cv: number; el: number };
type Result = {
  url: string;
  pass: Pass;
  probe?: Probe;
  probeError?: string;
  advanced: { scriptlets: number; css: number; extended: number; notRun: number };
  guard: string[];
  processEnded: number;
  verdict: Verdict;
};
type Verdict = { loaded: boolean; scrolls: boolean; locked: boolean; blurred: boolean; covered: boolean };

function simctl(args: string[], allowFail = false): string {
  try {
    return execFileSync('xcrun', ['simctl', ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } catch (error) {
    if (allowFail) return '';
    throw error;
  }
}

// Boots the simulator if it is not running, and waits until it is up.
simctl(['bootstatus', sim, '-b']);
const container = simctl(['get_app_container', sim, bundle, 'data']).trim();
const logFile = join(container, 'Library/Caches/Diagnostics/wb.log');
const logSize = () => (existsSync(logFile) ? statSync(logFile).size : 0);
const logSince = (offset: number) => (existsSync(logFile) ? readFileSync(logFile).subarray(offset).toString('utf8') : '');
const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** Launches the app afresh on `url` and waits for the probe (and a little more, for redirects). */
async function visit(url: string, pass: Pass): Promise<Result> {
  simctl(['terminate', sim!, bundle], true);
  await sleep(1000);
  const offset = logSize();
  const args = [...testLaunchArgs, '-settings.showHints', 'NO', '-settings.restoreTabs', 'NO', '-WBOpenURL', url];
  args.push('-WBPageProbe', PROBE, '-WBPageProbeDelay', String(delay));
  if (pass === 'off') args.push('-settings.blockAds', 'NO');
  simctl(['launch', sim!, bundle, ...args]);
  const deadline = Date.now() + (delay + 50) * 1000;
  let probeSeen = 0;
  while (Date.now() < deadline) {
    await sleep(1000);
    const text = logSince(offset);
    if (text.includes(' Probe on ')) {
      if (probeSeen === 0) probeSeen = Date.now();
      if (Date.now() - probeSeen > 4000) break;
    }
  }
  const lines = logSince(offset).split('\n');
  const probes = lines.filter((l) => l.includes(' Probe on '));
  const last = probes.at(-1);
  const result: Result = {
    url,
    pass,
    advanced: { scriptlets: 0, css: 0, extended: 0, notRun: 0 },
    guard: [],
    processEnded: 0,
    verdict: { loaded: false, scrolls: false, locked: false, blurred: false, covered: false },
  };
  if (last !== undefined) {
    const value = last.slice(last.indexOf(': ', last.indexOf(' Probe on ')) + 2);
    try {
      result.probe = JSON.parse(value) as Probe;
    } catch {
      result.probeError = value.slice(0, 120);
    }
  }
  for (const line of lines) {
    const advanced = / Advanced rules for [^:]*: (\d+) scriptlets, (\d+) CSS, (\d+) extended CSS, (\d+) scripts not run/.exec(line);
    if (advanced !== null) {
      result.advanced.scriptlets += Number(advanced[1]);
      result.advanced.css += Number(advanced[2]);
      result.advanced.extended += Number(advanced[3]);
      result.advanced.notRun += Number(advanced[4]);
    }
    const guard = / Advanced rule may break this site: (.*)$/.exec(line);
    // The reason, without the page's address the line may end with.
    if (guard?.[1] !== undefined) result.guard.push(guard[1].replace(/\s+(on|at)\s+https?:\/\/\S+$/, '').replace(/https?:\/\/\S+/g, '<page>'));
    if (line.includes(' Web content process ended ')) result.processEnded += 1;
  }
  const p = result.probe;
  if (p !== undefined) {
    result.verdict = {
      loaded: (p.rs === 'complete' || p.rs === 'interactive') && p.txt > 200,
      scrolls: p.sc,
      locked: p.lk,
      blurred: p.bl,
      covered: p.cv > 50,
    };
  }
  return result;
}

function describe(v: Verdict): string {
  const bad = [
    v.loaded ? '' : 'not loaded',
    v.scrolls ? '' : 'does not scroll',
    v.locked ? 'scroll-locked' : '',
    v.blurred ? 'blurred' : '',
    v.covered ? 'covered' : '',
  ].filter((s) => s !== '');
  return bad.length === 0 ? 'ok' : bad.join(', ');
}

// MARK: - Run

const sites = (JSON.parse(readFileSync(join(here, 'sites.json'), 'utf8')) as { sites: string[] }).sites.filter(
  (s) => only === undefined || s.includes(only),
);
// Warm-up: a first launch compiles the block lists and builds the advanced rules engine; pages
// opened before that are not blocked at all.
{
  simctl(['terminate', sim, bundle], true);
  const offset = logSize();
  simctl(['launch', sim, bundle, ...testLaunchArgs, '-settings.showHints', 'NO', '-settings.restoreTabs', 'NO']);
  const deadline = Date.now() + 180_000;
  while (Date.now() < deadline && !logSince(offset).includes('Block lists ready')) await sleep(1000);
  if (!logSince(offset).includes('Block lists ready')) console.error('warning: no "Block lists ready" within 180 s');
  await sleep(5000);
}

const results: Result[] = [];
for (const url of sites) {
  for (const pass of passes) {
    const result = await visit(url, pass);
    results.push(result);
    const a = result.advanced;
    console.log(
      `${pass.padEnd(3)} ${url.padEnd(44)} ${describe(result.verdict).padEnd(28)} ` +
        `scriptlets ${a.scriptlets}, CSS ${a.css}+${a.extended}` +
        (result.guard.length > 0 ? `, guard: ${result.guard.join('; ')}` : '') +
        (result.processEnded > 0 ? `, content process ended ${result.processEnded}x` : '') +
        (result.probeError !== undefined ? `, probe: ${result.probeError}` : ''),
    );
  }
}
simctl(['terminate', sim, bundle], true);
writeFileSync(join(out, 'results.json'), JSON.stringify(results, null, 2) + '\n');
console.log(`\nResults: ${join(out, 'results.json')}`);

// Blocking-only problems: worse with blocking on than off.
if (passes.length === 2) {
  for (const url of sites) {
    const on = results.find((r) => r.url === url && r.pass === 'on')?.verdict;
    const off = results.find((r) => r.url === url && r.pass === 'off')?.verdict;
    if (on === undefined || off === undefined) continue;
    const worse =
      (off.loaded && !on.loaded) ||
      (off.scrolls && !on.scrolls) ||
      (!off.locked && on.locked) ||
      (!off.blurred && on.blurred) ||
      (!off.covered && on.covered);
    if (worse) console.log(`only with blocking on: ${url}: ${describe(on)} (off: ${describe(off)})`);
  }
}

// MARK: - Baseline

type Entry = { verdict: Verdict; guard: string[] };
type Baseline = { note: string; sites: Record<string, Partial<Record<Pass, Entry>>> };
const entry = (r: Result): Entry => ({ verdict: r.verdict, guard: [...new Set(r.guard)].sort() });

if (flag('--update')) {
  const baseline: Baseline = existsSync(baselinePath)
    ? (JSON.parse(readFileSync(baselinePath, 'utf8')) as Baseline)
    : { note: '', sites: {} };
  baseline.note = 'Written by scripts/smoke/sites.mts --update (docs/testing.md, Site smoke corpus).';
  for (const r of results) baseline.sites[r.url] = { ...baseline.sites[r.url], [r.pass]: entry(r) };
  writeFileSync(baselinePath, JSON.stringify(baseline, null, 2) + '\n');
  console.log(`Baseline written: ${baselinePath}`);
  process.exit(0);
}
if (!existsSync(baselinePath)) {
  console.error('No baseline; run with --update to write one.');
  process.exit(1);
}
const baseline = JSON.parse(readFileSync(baselinePath, 'utf8')) as Baseline;
const failures: string[] = [];
for (const r of results) {
  const known = baseline.sites[r.url]?.[r.pass];
  if (known === undefined) continue;
  const v = r.verdict;
  const k = known.verdict;
  const worse =
    (k.loaded && !v.loaded) || (k.scrolls && !v.scrolls) || (!k.locked && v.locked) || (!k.blurred && v.blurred) || (!k.covered && v.covered);
  if (worse) failures.push(`${r.pass} ${r.url}: ${describe(v)} (baseline: ${describe(k)})`);
  const fresh = r.guard.filter((g) => !known.guard.includes(g));
  if (fresh.length > 0) failures.push(`${r.pass} ${r.url}: the guard asked about ${fresh.join('; ')}`);
}
if (failures.length > 0) {
  console.error(`\nWorse than the baseline (rerun a live site once before calling it a regression):\n  ${failures.join('\n  ')}`);
  process.exit(1);
}
console.log('\nOK: no site worse than the baseline.');
