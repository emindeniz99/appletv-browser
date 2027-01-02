// What the Apple TV's Control Center shows, as text. It opens with the TV button held, over whatever is in
// front, and only its top bar is walked through with Right: nothing in it is ever selected.

import { mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { run, type TV } from '../../../scripts/device/tv-link.mts';
import { sleep } from '../../../scripts/remote/channel.mts';

const here = join(new URL(import.meta.url).pathname, '..');

async function read(keep?: string): Promise<string> {
  const dir = mkdtempSync(join(tmpdir(), 'control-center-'));
  const path = keep ?? join(dir, 'screen.png');
  try {
    await run('xcrun', ['devicectl', 'device', 'capture', 'screenshot', '--device', process.env.WB_ATV_UDID!, '--destination', path]);
    const [, ...lines] = (await run('xcrun', ['swift', join(here, '../../../scripts/device/read-text.swift'), path, 'en-US'], 120_000)).split('\n');
    return lines.filter(Boolean).join(' / ');
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

/** The text of Control Center as it opens, and after each of `stops` presses of Right, which tvOS may answer with
 *  its own soft click: none once the text has `found`. `keep` names a folder
 *  for the pictures, which may show the owner's names and must not reach the repository. */
export async function controlCenter(tv: Pick<TV, 'remote'>, { stops = 0, found = undefined as string | undefined, keep = undefined as string | undefined } = {}): Promise<string> {
  if (keep) mkdirSync(keep, { recursive: true });
  await tv.remote('key:home:hold:1.5,wait:2');
  const seen = [await read(keep && join(keep, 'control-center-0.png'))];
  for (let stop = 1; stop <= stops && !(found && seen.join().includes(found)); stop++) {
    await tv.remote('key:right,wait:1');
    seen.push(await read(keep && join(keep, `control-center-${stop}.png`)));
  }
  await tv.remote('key:menu,wait:1');
  return seen.join(' || ');
}
