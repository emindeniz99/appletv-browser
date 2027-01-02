#!/usr/bin/env bun
// What the review of 2027-01-02 (docs/audits/2027-01-02-review-since-1223.md) saw running in an Apple TV
// simulator. Drives the app as `tv-check --sim` does, and prints what happened; it judges nothing.
//
//   bun docs/research/2027-01-02-review-checks/checks.mts <sim udid> <test server's port> [pin|stream|leave|away ...]
//
// The simulator is claimed, has the app installed and no data of anybody's. The server is
// `python3 scripts/test-server.py --port <port> --https-port 0`.

import { bundleID } from '../../../scripts/bundle-id.mts';
import { SimTV } from '../../../scripts/device/tv-sim.mts';
import { run } from '../../../scripts/device/tv-link.mts';
import { sleep } from '../../../scripts/remote/channel.mts';

const [udid, port, ...names] = process.argv.slice(2);
if (!udid || !port) { console.error('usage: checks.mts <sim udid> <test server port> [names]'); process.exit(2); }
const pages = `http://127.0.0.1:${port}`;
const other = `http://localhost:${port}`;
const say = (text: string) => console.log(text);
const show = (lines: string[], pattern: RegExp) => { for (const line of lines.filter((l) => pattern.test(l))) say(`    ${line}`); };

/** The app's page processes: id and resident size. */
async function pageProcesses(tv: SimTV): Promise<{ pid: number; kb: number }[]> {
  const [app] = await tv.copies();
  const rows = (await run('ps', ['-axo', 'pid=,ppid=,rss=,command='])).split('\n').map((line) => {
    const [pid, parent, kb] = line.trim().split(/\s+/).map(Number);
    return { pid: pid!, parent: parent!, kb: kb!, line };
  });
  const parent = rows.find((row) => row.pid === app)?.parent;
  return rows.filter((row) => row.parent === parent && row.pid > app! && row.line.includes('com.apple.WebKit.WebContent'));
}

const checks: Record<string, (tv: SimTV) => Promise<void>> = {
  /** M1: a launch that names a profile with a PIN, as tv-check's last one does, then one that names none. */
  async pin(tv) {
    // The first launch after an install clears the Keychain of old PINs, this one's too.
    await tv.launch('aaaa1111');
    await tv.launch('aaaa1111', ['-WBProfilePIN', '1234']);
    await tv.launch('aaaa1111', [], { agent: false });
    await sleep(3000);
    await tv.terminate();
    await sleep(2500);
    await run('xcrun', ['simctl', 'launch', udid!, bundleID]);
    await sleep(5000);
    say('  a plain launch after it:');
    show(await tv.log(), /PIN|picker/);
    // The PIN goes again, for the next check.
    await tv.launch('aaaa1111', ['-WBProfilePIN', 'none']);
  },
  /** M2: an address the server does not have, sent from the phone over a page with a film of its own. */
  async stream(tv) {
    await tv.launch('aaaa1111');
    tv.send({ t: 'open', text: `${pages}/video` });
    await tv.until((s) => s.page?.title === 'Video with subtitles', 20_000);
    await sleep(2000);
    tv.send({ t: 'media', op: 'play', url: `${pages}/evening-film.mp4` });
    await sleep(10_000);
    tv.send({ t: 'media', op: 'toggle' });
    await sleep(1500);
    say(`  the player: ${JSON.stringify(tv.state?.media)}`);
    show(await tv.log(), / video | navigation /);
  },
  /** L1: the page's process ends while the page the viewer chose is on its way. */
  async leave(tv) {
    await tv.launch('aaaa1111');
    tv.send({ t: 'open', text: `${pages}/fixed-bar` });
    await tv.until((s) => s.page?.title === 'Fixed bar', 20_000);
    await sleep(1000);
    await tv.endPage();
    await sleep(4000);
    // Only the process that holds the page on screen: the largest of those there before the next page.
    const before = (await pageProcesses(tv)).sort((a, b) => b.kb - a.kb);
    tv.send({ t: 'open', text: `${other}/hang?s=8` });
    await sleep(3000);
    const after = await pageProcesses(tv);
    process.kill(before[0]!.pid, 'SIGKILL');
    say(`  ended 1 of ${after.length} page processes, ${before.length} of them older than the load`);
    await sleep(12_000);
    say(`  the page on screen: ${JSON.stringify(tv.state?.page)}`);
    show(await tv.log(), /process ended/);
  },
  /** L2: the page's process ends while the app is away, as tvOS does to make room for another app. */
  async away(tv) {
    await tv.launch('aaaa1111');
    tv.send({ t: 'open', text: `${pages}/small-targets` });
    await tv.until((s) => s.page?.title === 'Small targets', 20_000);
    await sleep(1000);
    await tv.remote('key:home');
    await sleep(4000);
    await tv.endPage();
    await sleep(2000);
    await tv.activate();
    await sleep(5000);
    show(await tv.log(), /process ended/);
  },
};

for (const name of names.length ? names : Object.keys(checks)) {
  say(name);
  const tv = new SimTV(udid);
  try { await checks[name]!(tv); } catch (error) { say(`  stopped: ${error instanceof Error ? error.message : error}`); }
  tv.disconnect();
}
process.exit(0);
