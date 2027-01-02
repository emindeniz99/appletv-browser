#!/usr/bin/env bun
// What the phone remote's half-second tick costs while a phone is connected
// (docs/bugs/2027-01-02-phone-tick-rebuilds-settings.md). Needs a Release build with tick-cost.patch
// applied, which logs each part's time. Opens a page that counts its animation frames, 20 s with a phone
// and 20 s without, and prints the log's lines and the page's count. Silent, in a profile of its own.
//   bun measure.mts <simulator udid>      or, with WB_ATV_UDID and WB_ATV_IP set:  bun measure.mts tv
// On a TV: hold the appletv lock, and only while nobody uses it.

import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { sleep } from '../../../scripts/remote/channel.mts';
import { leftovers, plan } from '../../../scripts/device/tv-check-logic.mts';
import { addressToward, TV } from '../../../scripts/device/tv-link.mts';
import { SimTV } from '../../../scripts/device/tv-sim.mts';

const OWN = '7ec4ec00';
const where = process.argv[2]!;
const onTV = where === 'tv';
const connect = () => (onTV ? new TV(process.env.WB_ATV_UDID!, process.env.WB_ATV_IP!) : new SimTV(where));
const tv = connect();

// A box that moves each frame. `gaps` holds the time between frames from 5 s after the load on.
const page = `<!doctype html><title>Animation</title><body style="margin:0;background:#123">
<div id=b style="width:300px;height:300px;background:#fc0;position:absolute;top:300px"></div><script>
var gaps=[],last=0,from=performance.now()+5000;requestAnimationFrame(function f(t){b.style.transform='translateX('+(t/2%1500)+'px)';
if(last&&t>from)gaps.push(t-last);last=t;requestAnimationFrame(f)})</script>`;
const port = await new Promise<number>((done) => {
  const free = createServer().listen(0, () => { const { port } = free.address() as { port: number }; free.close(() => done(port)); });
});
// macOS lets its own Python take the TV's connections; another program would wait for a click on Allow.
const folder = mkdtempSync(join(tmpdir(), 'tick-'));
writeFileSync(join(folder, 'index.html'), page);
const server = spawn('/usr/bin/python3', ['-I', '-m', 'http.server', String(port), '--directory', folder], { stdio: 'ignore' });
const address = `http://${await addressToward(tv.host)}:${port}/`;
const probe = `(function(){var s=gaps.slice().sort(function(a,b){return b-a});return JSON.stringify({frames:gaps.length,`
  + `seconds:Math.round(gaps.reduce(function(a,b){return a+b},0)/1000),longest:s.slice(0,8).map(Math.round),`
  + `over25:s.filter(function(g){return g>25}).length,over50:s.filter(function(g){return g>50}).length})})()`;
const args = ['-settings.restoreTabs', 'NO', '-WBOpenURL', address, '-WBPageProbe', probe, '-WBPageProbeDelay', '25'];

const attention = await tv.attention();
if (attention !== 'Asleep' && attention !== 'Screensaver') { console.error(`the TV says ${attention}: somebody may use it`); process.exit(2); }
const before = await tv.defaults();
const start = plan(before, OWN);
if ('refused' in start) { console.error(start.refused); process.exit(2); }
try {
  if (attention === 'Asleep') await tv.wake();
  for (const agent of [true, false, true, false]) {
    await tv.launch(OWN, args, { agent });
    for (let waited = 0; waited < 32; waited += 8) {
      await sleep(8000);
      if (agent) tv.send({ t: 'k' });
    }
    const log = await tv.log();
    const frames = log.find((line) => line.includes(' Probe on '))?.replace(/^.*? Probe on [^ ]* /, '');
    console.log(`${agent ? 'a phone is connected' : 'no phone'}: ${frames ?? 'the page did not answer'}`);
    for (const line of log.filter((each) => each.includes(' TICK '))) console.log(`  ${line.replace(/^\S+ remote (\[[^\]]*\] )?/, '')}`);
  }
} finally {
  server.kill();
  rmSync(folder, { recursive: true, force: true });
  // As tv-check.mts puts the TV back.
  const last = connect();
  await last.launch(start.owner, ['-WBTestICloudDelete', OWN], { agent: false });
  await sleep(3000);
  await last.remote('key:home');
  await sleep(1500);
  await last.activate();
  let wrong = ['not read'];
  for (let tries = 0; tries < 10 && wrong.length > 0; tries++) {
    await sleep(1500);
    wrong = leftovers(before, await last.defaults(), start.owner, OWN);
  }
  await last.remote('key:home');
  await last.terminate();
  if (attention === 'Asleep') await last.remote('sleep');
  console.log(wrong.length ? `NOT PUT BACK: ${wrong.join('; ')}; run tv-check, which cleans up` : 'put back as it was');
}
console.log(`load ${spawnSync('sysctl', ['-n', 'vm.loadavg'], { encoding: 'utf8' }).stdout.trim()}`);
process.exit(0);
