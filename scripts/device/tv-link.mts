// The Apple TV as tv-check.mts drives it: launches with agent access and a profile of the check's own,
// what the app says over the phone remote's channel (docs/remote.md#agent-access), the remote's real
// buttons through pyatv (scripts/touch/atv.py), and what devicectl reads off the TV. Every launch is
// silent (`-WBMuteMedia YES`), and nothing here installs, opens the TV's Settings or sends a volume key.

import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { createSocket } from 'node:dgram';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { bundleID } from '../bundle-id.mts';
import { b64url, Channel, enrol, findPort, pairingKeys, sleep, type Message, type State } from '../remote/channel.mts';
import { testLaunchArgs } from '../test-launch.mts';
import { focusOf, linesOf, sinceLastLaunch, type Defaults, type Element } from './tv-check-logic.mts';

const repo = join(dirname(new URL(import.meta.url).pathname), '..', '..');

/** What a command printed. Rejects with the command's own message when it fails or takes too long. Its
 *  process group is its own, so a Ctrl-C at the terminal ends this script's step and not the cleanup's. */
export function run(command: string, args: string[], ms = 60_000): Promise<string> {
  return new Promise((resolve, reject) => {
    const child = spawn(command, args, { cwd: repo, detached: true, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    let err = '';
    child.stdout.on('data', (chunk) => { out += chunk; });
    child.stderr.on('data', (chunk) => { err += chunk; });
    const timer = setTimeout(() => {
      err += `no end after ${ms / 1000} s`;
      try { process.kill(-child.pid!, 'SIGKILL'); } catch {}
    }, ms);
    child.on('error', (error) => { clearTimeout(timer); reject(error); });
    child.on('close', (code) => {
      clearTimeout(timer);
      if (code === 0) {
        // atv.py connects again when the TV drops it: said, so that a TV that does it often is seen.
        for (const note of err.split('\n').filter((line) => line.startsWith('no connection ('))) console.log(`      ${note}`);
        resolve(out);
      } else {
        // mise adds lines of its own after the command's.
        const said = `${out}\n${err}`.split('\n').map((line) => line.trim()).filter((line) => line && !/^\[\w+\] ERROR/.test(line));
        reject(new Error(`${command} ${args.find((arg) => !arg.startsWith('-') && arg !== 'run') ?? ''}: ${said.slice(-2).join(' ').slice(0, 300)}`));
      }
    });
  });
}

/** This Mac's address on the network the TV is on. Nothing is sent: a UDP socket only picks its route. */
export function addressToward(host: string): Promise<string> {
  return new Promise((resolve, reject) => {
    const socket = createSocket('udp4');
    socket.on('error', reject);
    socket.connect(9, host, () => { const { address } = socket.address(); socket.close(); resolve(address); });
  });
}

export class Phone extends Channel {
  state: State | null = null;
  receive(message: Message): void { if (message.t === 'state') this.state = message as State; }
  /** The state the TV sent once `holds` is true of it, or null after `ms`. */
  async until(holds: (state: State) => unknown, ms = 10_000): Promise<State | null> {
    for (const end = Date.now() + ms; Date.now() < end; await sleep(100)) if (this.state && holds(this.state)) return this.state;
    return null;
  }
}

/** The run was stopped (Ctrl-C): every later step throws this, so the check under way ends at its next one. */
export class Stopped extends Error { message = 'the run was stopped'; }

/** The app is in another profile than the check's own: nothing may be pressed, so the run ends. */
export class WrongProfile extends Error {}

/** Something outside the app is missing, so this check says nothing. */
export class Skip extends Error {}

/** One check of a run (tv-check.mts): what it saw, or a throw. `pages` is where the test server answers. */
export interface Check { name: string; run(tv: TV, pages: string): Promise<string> }

export class TV {
  private phone: Phone | null = null;
  /** Set to end the run at the next step; the cleanup uses a TV of its own. */
  stopped = false;
  /** The profile the last launch opened; the app may leave it by itself (one deleted on another TV). */
  private profile: string | null = null;
  constructor(readonly udid: string, readonly host: string) {}

  /** Before every step: the run was not stopped, and the app is still in the profile it was launched in. */
  private check(): void {
    if (this.stopped) throw new Stopped();
    const open = this.state?.profile?.id;
    if (this.profile && open && open !== this.profile) throw new WrongProfile('the app went to another profile');
  }

  protected async step(command: string, args: string[], ms?: number): Promise<string> {
    this.check();
    return run(command, args, ms);
  }
  private devicectl(args: string[], ms?: number): Promise<string> {
    return this.step('xcrun', ['devicectl', ...args, '--device', this.udid], ms);
  }

  /** Starts the app anew in `profile`, silent. With agent access it is connected when this returns, and
   *  has said that `profile` is the one open. */
  async launch(profile: string, args: string[] = [], { agent = true } = {}): Promise<void> {
    this.profile = null;
    // tvOS opens its Home Screen a second or two after an app died, over a copy that is launched by
    // then (scripts/sim/relaunch.mts); `--terminate-existing` loses that race now and then.
    if (await this.terminate()) await sleep(2500);
    const secret = new Uint8Array(randomBytes(32));
    const access = ['-WBPhoneRemoteSecret', b64url(secret), '-WBAgentAccess', 'YES', '-WBPhoneRemoteSessionUnlocked', 'YES',
      '-WBLogPresses', 'YES'];
    await this.start([...testLaunchArgs, '-WBMuteMedia', 'YES', '-settings.showHints', 'NO', '-WBProfile', profile,
      ...(agent ? access : []), ...args]);
    if (!agent) return;
    const { key, token } = pairingKeys(secret);
    const port = await findPort(this.host, 20_000, token);
    if (!port) throw new Error('the app did not answer 20 s after its launch');
    this.phone = new Phone({ host: this.host, port, key, token });
    await this.phone.open();
    const state = await this.until((s) => s.profile, 10_000);
    if (!state) throw new Error('the app did not say which profile is open');
    if (state.profile!.id !== profile) throw new WrongProfile('the app did not open the profile it was launched with');
    this.profile = profile;
  }

  protected async start(args: string[]): Promise<void> {
    await this.step('xcrun', ['devicectl', 'device', 'process', 'launch', '--device', this.udid, bundleID, '--', ...args]);
  }

  /** Brings the running copy to the front, as opening it from the Home Screen does. */
  async activate(): Promise<void> {
    await this.step('xcrun', ['devicectl', 'device', 'process', 'launch', '--device', this.udid, bundleID]);
  }

  /** Pairs a second phone with the one-time code whose secret the app was launched with
   *  (`-WBPhoneRemoteCode`), as scanning it does: the phone, connected with its own credential. */
  async pair(code: Uint8Array): Promise<Phone> {
    if (!this.phone) throw new Error('the app is not connected');
    const { host, port } = this.phone;
    const own = await enrol(host, port, code, 'tv-check');
    if (!own) throw new Error('the code did not pair a phone');
    const phone = new Phone({ host, port, ...pairingKeys(own) });
    await phone.open();
    return phone;
  }

  disconnect(): void { this.phone?.close(); this.phone = null; }

  // ---- the app, over the channel ---------------------------------------------------------------

  get state(): State | null { return this.phone?.state ?? null; }

  /** Sends one of the phone remote's commands (docs/remote.md). */
  send(message: Record<string, unknown>): void {
    if (!this.phone) throw new Error('the app is not connected');
    this.check();
    this.phone.send(message);
  }

  /** The app's state once `holds` is true of it, or null after `ms`. */
  async until(holds: (state: State) => unknown, ms = 10_000): Promise<State | null> {
    for (const end = Date.now() + ms; Date.now() < end; await sleep(100)) {
      this.check();
      if (this.state && holds(this.state)) return this.state;
    }
    return null;
  }

  /** Sends a command and returns the app's answer to it: the first message that `answers` is true of. */
  async ask(message: Record<string, unknown>, ms = 15_000, answers = (m: Message): boolean => m.t === 'ui'): Promise<Message> {
    this.check();
    if (!this.phone) throw new Error('the app is not connected');
    const answer = this.phone.next(answers, ms);
    this.phone.send(message);
    const reply = await answer;
    if (!reply) throw new Error(`the app did not answer "${message.t}" in ${ms / 1000} s`);
    return reply;
  }

  /** Every element on screen, plain text included. */
  async screen(): Promise<Element[]> { return linesOf((await this.ask({ t: 'ui', all: true })).text); }
  async focus(): Promise<Element | undefined> { return focusOf((await this.ask({ t: 'ui', all: true })).text); }

  /** The screen text's line for the page: its title, address and `(private)`, which the state leaves out. */
  async pageLine(): Promise<string> { return /^page: .*$/m.exec((await this.ask({ t: 'ui' })).text)?.[0] ?? ''; }

  /** The elements on screen once `holds` is true of them, or the last ones after `ms`. */
  async screenWhen(holds: (elements: Element[]) => unknown, ms = 8000): Promise<Element[]> {
    for (const end = Date.now() + ms; ; await sleep(300)) {
      const elements = await this.screen();
      if (holds(elements) || Date.now() > end) return elements;
    }
  }

  /** Activates the element with this identifier, or this label, which appears within 8 s. */
  async press(id: string, by: 'id' | 'label' = 'id'): Promise<void> {
    for (const end = Date.now() + 8000; ; await sleep(300)) {
      const reply = await this.ask({ t: 'press', [by]: id, settle: 0 });
      if (!reply.error) return;
      if (Date.now() > end) throw new Error(`could not press ${id}: ${reply.error}`);
    }
  }

  /** Closes the panel on top. */
  async closePanel(): Promise<void> { await this.ask({ t: 'key', key: 'menu', settle: 1 }); }

  /** The page's text as Vision reads it on the TV, each line with its box in screen points. */
  async pageText(): Promise<string> {
    const reply = await this.ask({ t: 'vision', level: 'accurate' }, 60_000);
    if (reply.error) throw new Error(`vision: ${reply.error}`);
    return String(reply.result);
  }

  /** Puts the page's pointer at a point of the screen. */
  async point(x: number, y: number): Promise<void> {
    for (let step = 0; step < 12; step++) {
      const at = /pointer (-?\d+),(-?\d+)/.exec((await this.ask({ t: 'ui' })).text);
      if (!at) throw new Error('no pointer on this screen');
      const [dx, dy] = [x - Number(at[1]), y - Number(at[2])];
      if (Math.abs(dx) <= 3 && Math.abs(dy) <= 3) break;
      this.send({ t: 'm', dx: Math.max(-500, Math.min(500, dx)), dy: Math.max(-500, Math.min(500, dy)) });
      await sleep(150);
    }
  }

  /** Puts the page's pointer at a point of the screen and clicks. */
  async click(x: number, y: number): Promise<void> {
    await this.point(x, y);
    this.send({ t: 'c' });
  }

  // ---- the remote ------------------------------------------------------------------------------

  /** Presses the remote's buttons or types (scripts/touch/atv.py), and returns what the step printed. */
  remote(steps: string): Promise<string> {
    return this.step('mise', ['run', '-q', 'atv', '--', 'steps', steps]);
  }

  /** Moves the focus through a column of rows with the remote's arrows until it is on the one that
   *  `match` names. A row not on screen yet is looked for in the direction `away`. */
  async focusOn(match: (element: Element) => boolean, away: 'up' | 'down' = 'down'): Promise<Element> {
    for (let tries = 0; tries < 12; tries++) {
      const rows = (await this.screen()).filter((e) => / ?(button|field)/.test(e.line.replace(/"[^"]*"/g, '')) && !e.line.includes('disabled'));
      const [from, to] = [rows.findIndex((e) => e.focused), rows.findIndex(match)];
      if (to >= 0 && to === from) return rows[to]!;
      const steps = to >= 0 && from >= 0 ? to - from : away === 'down' ? 8 : -8;
      await this.remote(Array(Math.abs(steps)).fill(steps > 0 ? 'key:down' : 'key:up').join(','));
      await sleep(500);
    }
    throw new Error(`the focus did not get there; it is on ${(await this.focus())?.line ?? 'nothing'}`);
  }

  /** Presses an arrow until Smart Focus's highlight is on the page's link, button or field with this name. */
  async highlight(name: string, key = 'down'): Promise<void> {
    let on: string | undefined;
    for (let tries = 0; tries < 8; tries++) {
      on = (await this.screen()).find((e) => e.id === 'browser.linkRing')?.label;
      if (on === name) return;
      await this.remote(`key:${key}`);
      await sleep(500);
    }
    throw new Error(`the highlight did not reach "${name}"; it is on ${on ? `"${on}"` : 'nothing'}`);
  }

  /** Awake, Screensaver or Asleep, as the TV itself says. */
  async attention(): Promise<string> { return (await this.remote('state')).trim().split(' ').at(-1)!; }

  /** Wakes the TV. One that has just gone to sleep takes a while to hear it (2027-01-01). */
  async wake(): Promise<void> {
    for (let tries = 1; ; tries++) {
      try { await this.remote('wake'); return; } catch (error) { if (this.stopped || tries === 4) throw error; }
      await sleep(5000);
    }
  }

  // ---- devicectl -------------------------------------------------------------------------------

  /** The process ids of the app's running copies. */
  async copies(): Promise<number[]> { return this.running((path) => path.endsWith('/Browser.app/Browser')); }
  private async running(named: (path: string) => boolean): Promise<number[]> {
    const json = await this.devicectl(['device', 'info', 'processes', '--json-output', '-']);
    const all = JSON.parse(json).result.runningProcesses as { executable?: string; processIdentifier: number }[];
    return all.filter((p) => named(p.executable ?? '')).map((p) => p.processIdentifier);
  }

  /** Ends the process that holds the page, as tvOS does to one that uses too much memory. Only one that
   *  started after the app, which is in front: another app's page is not touched. */
  async endPage(): Promise<void> {
    const [app] = await this.copies();
    const pages = (await this.running((path) => path.includes('com.apple.WebKit.WebContent'))).filter((pid) => app && pid > app);
    if (pages.length === 0) throw new Error('no process holds the page');
    // WebKit lets SIGTERM pass.
    for (const pid of pages) await this.devicectl(['device', 'process', 'terminate', '--pid', String(pid), '--kill']);
  }

  /** Ends the app; whether a copy ran. */
  async terminate(): Promise<boolean> {
    this.disconnect();
    const copies = await this.copies();
    for (const pid of copies) await this.devicectl(['device', 'process', 'terminate', '--pid', String(pid)]);
    return copies.length > 0;
  }

  /** The names of the app's crash reports on the TV. */
  async crashFiles(): Promise<string[]> {
    const list = await this.devicectl(['device', 'info', 'files', '--domain-type', 'systemCrashLogs']);
    return [...list.matchAll(/\bBrowser-[\w.-]+\.ips\b/g)].map((match) => match[0]);
  }

  /** A file of the app's container, as `read` takes it from a copy that is deleted at once. */
  protected async copied<T>(source: string, read: (path: string) => T | Promise<T>): Promise<T> {
    const dir = mkdtempSync(join(tmpdir(), 'tv-check-'));
    try {
      const path = join(dir, 'copy');
      await this.devicectl(['device', 'copy', 'from', '--domain-type', 'appDataContainer', '--domain-identifier', bundleID,
        '--source', source, '--destination', path]);
      return await read(path);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  }

  /** The diagnostics log from the last launch on. */
  log(): Promise<string[]> {
    return this.copied('Library/Caches/Diagnostics/wb.log', (path) => sinceLastLaunch(readFileSync(path, 'utf8')));
  }

  /** Which profiles there are, the one used last and App Language's choice, from the app's own file. */
  defaults(): Promise<Defaults> {
    return this.copied(`Library/Preferences/${bundleID}.device.plist`, async (path) =>
      JSON.parse(await run('/usr/bin/python3', ['-I', join(repo, 'scripts/device/app_defaults.py'), path])) as Defaults);
  }

  protected async picture(path: string): Promise<void> {
    await this.devicectl(['device', 'capture', 'screenshot', '--destination', path]);
  }

  /** The text in a picture of the screen, column by column, read on this Mac with Vision (read-text.swift),
   *  and how far down the picture goes in screen points: on a 3440 x 1440 TV it ends at 720 of 1080, and
   *  lacks the right too. */
  async screenText(language: string): Promise<{ text: string; bottom: number }> {
    const dir = mkdtempSync(join(tmpdir(), 'tv-check-'));
    try {
      const path = join(dir, 'screen.png');
      await this.picture(path);
      const [height, ...lines] = (await this.step('xcrun',
        ['swift', join(repo, 'scripts/device/read-text.swift'), path, language], 120_000)).split('\n');
      // The Apple TV 4K draws two pixels to a point.
      return { text: lines.join(' '), bottom: Number(height) / 2 };
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  }
}
