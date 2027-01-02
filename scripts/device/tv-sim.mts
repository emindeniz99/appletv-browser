// An Apple TV simulator in the TV's place (`tv-check --sim <udid>`), to write and try a check without
// the TV. The app's side is the same channel; launches, files and pictures go through simctl, and the
// remote's buttons through scripts/sim/press.sh. It proves nothing about the TV.

import { join } from 'node:path';
import { bundleID } from '../bundle-id.mts';
import { sleep, usePortBase } from '../remote/channel.mts';
import { simulatorPortBase } from '../sim/ports.mts';
import { press } from '../sim/press.mts';
import type { Defaults } from './tv-check-logic.mts';
import { run, TV } from './tv-link.mts';

/** The keys of atv.py's `key:` step as HID usages (scripts/sim/press.sh). */
const KEYS: Record<string, number> = { select: 40, menu: 41, play_pause: 44, right: 79, left: 80, down: 81, up: 82 };

export class SimTV extends TV {
  constructor(udid: string) { super(udid, '127.0.0.1'); usePortBase(simulatorPortBase(udid)); }
  private simctl(...args: string[]): Promise<string> { return this.step('xcrun', ['simctl', ...args]); }

  protected async start(args: string[]): Promise<void> {
    await this.simctl('launch', this.udid, bundleID, '-WBRemotePortBase', String(simulatorPortBase(this.udid)), ...args);
  }
  async activate(): Promise<void> { await this.simctl('launch', this.udid, bundleID); }

  /** The steps of atv.py that the checks use, each typed as the simulator's keyboard. */
  async remote(steps: string): Promise<string> {
    for (const step of steps.split(',')) {
      const [name, ...args] = step.split(':');
      if (this.stopped) await this.step('true', []);
      if (name === 'state') return 'the TV is Screensaver';
      else if (name === 'wait') await sleep(Number(args[0]) * 1000);
      else if (name === 'key' && args[0] === 'home') await this.simctl('launch', this.udid, 'com.apple.TVSettings');
      else if (name === 'key' && args[0]! in KEYS) press(this.udid, String(KEYS[args[0]!]), args[1] ? Number(args[2] ?? 1) : undefined);
      else if (name === 'keys') {
        // a to z are 4 to 29, the space 44.
        for (const char of args.join(':').toLowerCase()) press(this.udid, char === ' ' ? '44' : String(char.charCodeAt(0) - 97 + 4));
      } else if (name !== 'wake' && name !== 'sleep') throw new Error(`the simulator has no step ${step}`);
      await sleep(200);
    }
    return '';
  }

  async copies(): Promise<number[]> {
    const all = await run('ps', ['-axo', 'pid=,command=']);
    return all.split('\n').filter((line) => line.includes(this.udid) && line.includes('/Browser.app/Browser')).map((line) => parseInt(line, 10));
  }
  /** The simulator's processes have one parent, and no other simulator's have it. */
  async endPage(): Promise<void> {
    const [app] = await this.copies();
    const rows = (await run('ps', ['-axo', 'pid=,ppid=,command='])).split('\n')
      .map((line) => ({ pid: parseInt(line, 10), parent: Number(line.trim().split(/\s+/)[1]), line }));
    const parent = rows.find((row) => row.pid === app)?.parent;
    const pages = rows.filter((row) => parent && row.parent === parent && row.pid > app! && row.line.includes('com.apple.WebKit.WebContent'));
    if (pages.length === 0) throw new Error('no process holds the page');
    for (const page of pages) process.kill(page.pid, 'SIGKILL');
  }
  async terminate(): Promise<boolean> {
    this.disconnect();
    return this.simctl('terminate', this.udid, bundleID).then(() => true, () => false);
  }
  /** A claimed simulator has never run the app, and its file comes with the first launch. */
  async defaults(): Promise<Defaults> {
    return super.defaults().catch(async () => {
      await this.launch('default', [], { agent: false });
      await sleep(5000);
      return super.defaults();
    });
  }
  async crashFiles(): Promise<string[]> { return []; }
  protected async copied<T>(source: string, read: (path: string) => T | Promise<T>): Promise<T> {
    return read(join((await this.simctl('get_app_container', this.udid, bundleID, 'data')).trim(), source));
  }
  protected async picture(path: string): Promise<void> { await this.simctl('io', this.udid, 'screenshot', path); }
}
