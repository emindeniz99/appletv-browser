#!/usr/bin/env bun
// Whether a film site's player plays in the page on the Apple TV
// (docs/bugs/2026-11-08-source-a-stuck-at-zero.md), by the frame probe's lines, in a private tab. No media
// is opened in the native player.
//
//   WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip> FILM_PAGE=<address> bun film-source.mts [<app flag>...]
//
// FILM_PAGE stays out of this repository, and every host in what this prints is replaced by "host N". It
// clicks where the player is on the page (the page probe says where), up to three times: the site's cover
// first, then the player's own Play.

import { sleep } from '../../../scripts/remote/channel.mts';
import { say, session } from './session.mts';

const page = process.env.FILM_PAGE;
if (!page) throw new Error('set FILM_PAGE');
// The biggest frame, video or cover that looks like the player, scrolled to the middle of the screen, in screen points.
const probe = `(function(){var all=[].slice.call(document.querySelectorAll("iframe,video,[class*=player],[class*=video]"))
.map(function(e){return {e:e,r:e.getBoundingClientRect()}}).filter(function(x){return x.r.width>400&&x.r.height>200&&x.r.height<1400});
all.sort(function(a,b){return b.r.width*b.r.height-a.r.width*a.r.height});if(!all.length)return "no player; the page is "+document.documentElement.innerText.replace(/\\s+/g," ").slice(0,120);
all[0].e.scrollIntoView({block:"center"});var r=all[0].e.getBoundingClientRect(),s=1920/innerWidth;
return "player at "+Math.round((r.left+r.width/2)*s)+","+Math.round((r.top+r.height/2)*s)+" "+Math.round(r.width*s)+"x"+Math.round(r.height*s)})()`
  .replaceAll('\n', '');

const hosts = new Map<string, string>();
/** A log line with each host but the Mac's own replaced. */
const scrub = (line: string) => line.replace(/\b(?:[\w-]+\.)+[a-z]{2,}\b/gi, (host) => {
  if (/\.(js|css|mjs)$/i.test(host)) return 'a script';
  if (!hosts.has(host)) hosts.set(host, `host ${hosts.size + 1}`);
  return hosts.get(host)!;
});

await session('b0950001', async (tv) => {
  await tv.launch('b0950001', ['-settings.restoreTabs', 'NO', '-WBTestPrivate', 'YES', '-WBFrameProbe', 'YES',
    '-WBPageProbe', probe, '-WBPageProbeDelay', '6', '-WBOpenURL', page, ...process.argv.slice(2)]);
  let at: RegExpExecArray | null = null;
  for (let tries = 0; tries < 20 && !at; tries++) {
    await sleep(3000);
    const line = (await tv.log()).findLast((l) => l.includes('Probe on'));
    if (line) at = /player at (-?\d+),(-?\d+)/.exec(line);
    // A page that checks the browser first loads again by itself when it is done. Nothing here answers such a check.
    if (line && (at || tries === 19)) say(scrub(line));
  }
  const shown = (await tv.log()).filter((l) => /Frame (main|sub) .*: (frame|iframe|dom) /.test(l)).slice(-12);
  for (const line of shown) say(scrub(line).slice(0, 260));
  if (!at) { say('no player found on the page'); return; }
  const media = async () => (await tv.log()).filter((l) => /: (video|audio) ev=|Page media|Audio session|Player|click click/.test(l));
  for (let click = 1; click <= 3; click++) {
    await tv.click(Number(at[1]), Number(at[2]));
    await sleep(12_000);
    const lines = await media();
    say(`after click ${click}: ${lines.length} media lines`);
    if (lines.some((l) => / ev=playing/.test(l))) break;
  }
  // A playing element logs nothing more, and a click on the picture does not pause this player, so its place is
  // read from the pause that the remote's Play/Pause makes.
  await sleep(20_000);
  await tv.remote('key:play_pause');
  await sleep(3000);
  for (const line of await media()) say(scrub(line).slice(0, 240));
});
