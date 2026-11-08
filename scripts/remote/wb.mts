#!/usr/bin/env bun
// Agent access (docs/remote.md, docs/testing.md#reading-the-screen-as-text): read what the app
// shows as text, and press an element by its accessibility identifier or label, over the phone
// remote's encrypted channel. The app must run with `-WBPhoneRemoteSecret <secret>
// -WBAgentAccess YES`; `launch` starts it that way and writes the connection file.
//
//   mise run wb -- launch --sim <udid>                   launch in a simulator
//   mise run wb -- launch --device <udid> --host <tv-ip> launch on an Apple TV
//   mise run wb -- launch ... -- -WBTestPrivate YES      with more launch arguments
//   mise run wb -- ui [--all]                            what is on screen
//   mise run wb -- press <identifier|label> [--nth N]    focus and activate it
//   mise run wb -- key playpause|menu                    open the menu / close a panel
//   mise run wb -- move X Y                              put the page's pointer there
//   mise run wb -- click [X Y]                           click the page (at X Y first)
//                        (screen points, 1920 x 1080, as `ui` prints the pointer)
//
// The connection file (host, port, secret) is WB_AGENT_REMOTE, by default
// ~/.config/wb-browser/agent-remote.json, mode 0600. It is never printed and never belongs in a
// repository. Give each agent its own WB_AGENT_REMOTE when several work at once; `launch --sim`
// refuses to run without one, so the default stays the Apple TV's.
// Runs on the Bun in mise.toml (`bun scripts/remote/wb.mts …` works too). Exit status 1 when the
// TV refused or could not do what was asked.

import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { chmodSync, existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';
import { b64url, Channel, findPort, pairingKeys, ports, sleep, type Message } from './channel.mts';

const bundle = 'local.appletvbrowser';
const configPath = process.env.WB_AGENT_REMOTE || join(homedir(), '.config/wb-browser/agent-remote.json');
const [command, ...rest] = process.argv.slice(2);
// Launch arguments for the app after a bare `--` (testing.md's -WBPageProbe and the like).
const separator = rest.indexOf('--');
const extraAppArgs = separator >= 0 ? rest.splice(separator).slice(1) : [];
const flag = (name: string): string | true | undefined => {
  const index = rest.indexOf(`--${name}`);
  if (index < 0) return undefined;
  const value = rest[index + 1];
  rest.splice(index, value && !value.startsWith('--') ? 2 : 1);
  return value && !value.startsWith('--') ? value : true;
};

function fail(message: string, status = 2): never {
  console.error(message);
  process.exit(status);
}

function usage(): never {
  fail('usage: wb.mts launch --sim <udid> | launch --device <udid> --host <tv-ip> | ui [--all] | '
    + 'press <identifier|label> [--nth N] | key playpause|menu | move X Y | click [X Y]');
}

// ---- launch ----------------------------------------------------------------------------------

/** The port the simulator's app listens on, from its diagnostics log: several simulators share
 * the Mac's ports, so the first one that answers may be another agent's. */
async function simulatorPort(udid: string, logBefore: number): Promise<number | null> {
  const container = execFileSync('xcrun', ['simctl', 'get_app_container', udid, bundle, 'data']).toString().trim();
  const log = join(container, 'Library/Caches/Diagnostics/wb.log');
  for (let waited = 0; waited < 20000; waited += 250) {
    if (existsSync(log)) {
      const text = readFileSync(log, 'utf8').slice(logBefore);
      const found = [...text.matchAll(/Server listening on port (\d+)/g)].at(-1);
      // A launch can land in the background, which stops the server at once (testing.md).
      if (found && !text.slice(found.index).includes('Server stopped')) return Number(found[1]);
    }
    await sleep(250);
  }
  return null;
}

async function launch() {
  const simFlag = flag('sim');
  const deviceFlag = flag('device');
  const hostFlag = flag('host');
  const sim = typeof simFlag === 'string' ? simFlag : undefined;
  const device = typeof deviceFlag === 'string' ? deviceFlag : undefined;
  const host = typeof hostFlag === 'string' ? hostFlag : undefined;
  if (!(sim || (device && host))) usage();
  // The default file is the Apple TV's. A simulator launch that wrote it pointed every later
  // `wb` call at that simulator (2026-11-08), so a simulator needs a file of its own.
  if (sim && !process.env.WB_AGENT_REMOTE) {
    fail('Set WB_AGENT_REMOTE to a file of your own for a simulator launch; the default '
      + `(${configPath}) is the Apple TV's.`);
  }
  const secret = b64url(randomBytes(32));
  const appArgs = ['-WBPhoneRemoteSecret', secret, '-WBAgentAccess', 'YES', ...extraAppArgs];
  let port: number | null;
  if (sim) {
    let logBefore = 0;
    try {
      const container = execFileSync('xcrun', ['simctl', 'get_app_container', sim, bundle, 'data']).toString().trim();
      logBefore = statSync(join(container, 'Library/Caches/Diagnostics/wb.log')).size;
    } catch {}
    // `simctl launch --terminate-running-process` left the app in the background (testing.md).
    try { execFileSync('xcrun', ['simctl', 'terminate', sim, bundle], { stdio: 'ignore' }); } catch {}
    execFileSync('xcrun', ['simctl', 'launch', sim, bundle, ...appArgs], { stdio: 'ignore' });
    port = await simulatorPort(sim, logBefore);
  } else {
    execFileSync('xcrun', ['devicectl', 'device', 'process', 'launch', '--terminate-existing', '--device', device!,
      bundle, '--', ...appArgs], { stdio: 'ignore' });
    port = await findPort(host!);
  }
  if (!port) fail('The app did not start its remote server (is it in front?).', 1);
  mkdirSync(dirname(configPath), { recursive: true, mode: 0o700 });
  writeFileSync(configPath, JSON.stringify({ host: sim ? '127.0.0.1' : host, port, secret }) + '\n', { mode: 0o600 });
  chmodSync(configPath, 0o600);
  console.log(`launched with agent access on port ${port}; connection in ${configPath}`);
}

// ---- requests --------------------------------------------------------------------------------

function readConfig() {
  if (!existsSync(configPath)) fail(`No ${configPath}: run "mise run wb -- launch" or scripts/device/install.sh --agent first.`);
  if ((statSync(configPath).mode & 0o077) !== 0) fail(`${configPath} is readable by others; chmod 600 it.`);
  const config = JSON.parse(readFileSync(configPath, 'utf8'));
  const secret = Buffer.from(config.secret || '', 'base64url');
  if (!config.host || secret.length !== 32) fail(`${configPath} needs "host" and a 32-byte "secret".`);
  return { host: config.host, port: config.port, secret: new Uint8Array(secret) };
}

async function connect() {
  const config = readConfig();
  const { key, token } = pairingKeys(config.secret);
  const port = config.port && ports.includes(config.port) ? config.port : await findPort(config.host, 3000);
  if (!port) fail(`Nothing answers on ${config.host}:${ports.join('/')}: is the app in front?`, 1);
  const channel = new Channel({ host: config.host, port, key, token });
  try {
    await channel.open();
  } catch {
    fail('The TV refused the connection: the app was relaunched without this secret, or without agent access. '
      + 'Run "mise run wb -- launch" again.', 1);
  }
  return channel;
}

/** Sends `message` and waits for the TV's `ui` answer. */
async function ask(channel: Channel, message: Record<string, unknown>): Promise<Message> {
  const answer = channel.next((m) => m.t === 'ui', 15000);
  channel.send(message);
  const reply = await answer;
  if (!reply) {
    fail('No answer in 15 s. An app without agent access ignores these requests: run "mise run wb -- launch".', 1);
  }
  return reply;
}

function print(reply: Message): void {
  if (reply.result) console.log(`result: ${reply.result}`);
  if (reply.error) console.log(`error: ${reply.error}`);
  console.log(reply.text);
}

if (command === 'launch') {
  await launch();
} else if (command === 'ui') {
  const channel = await connect();
  const reply = await ask(channel, { t: 'ui', all: flag('all') === true });
  channel.close();
  print(reply);
} else if (command === 'press') {
  const nth = flag('nth');
  const target = rest[0];
  if (!target) usage();
  const index = nth === undefined ? 0 : Number(nth);
  if (!Number.isInteger(index) || index < 0) usage();
  const channel = await connect();
  // An identifier first; when nothing has it, the same text as a label.
  let reply = await ask(channel, { t: 'press', id: target, index });
  if (reply.error && reply.error.startsWith('nothing on screen has identifier')) {
    reply = await ask(channel, { t: 'press', label: target, index });
  }
  channel.close();
  print(reply);
  process.exitCode = reply.error ? 1 : 0;
} else if (command === 'key') {
  if (!['playpause', 'menu'].includes(rest[0])) usage();
  const channel = await connect();
  const reply = await ask(channel, { t: 'key', key: rest[0] });
  channel.close();
  print(reply);
  process.exitCode = reply.error ? 1 : 0;
} else if (command === 'move' || command === 'click') {
  // The page's pointer, in screen points (1920 x 1080). A move message moves it by that many
  // points (at most 500), so step toward the target and read the position back until it is there.
  const target = rest.length >= 2 ? rest.slice(0, 2).map(Number) : null;
  if ((command === 'move' && !target) || (target && !target.every(Number.isFinite))) usage();
  const channel = await connect();
  let reply = await ask(channel, { t: 'ui' });
  for (let step = 0; target && step < 12; step += 1) {
    const at = /pointer (-?\d+),(-?\d+)/.exec(reply.text);
    if (!at) {
      channel.close();
      fail('No pointer on this screen (the menu or a panel is open).', 1);
    }
    const dx = target[0] - Number(at[1]);
    const dy = target[1] - Number(at[2]);
    if (Math.abs(dx) <= 3 && Math.abs(dy) <= 3) break;
    channel.send({ t: 'm', dx: Math.max(-500, Math.min(500, dx)), dy: Math.max(-500, Math.min(500, dy)) });
    await new Promise((done) => setTimeout(done, 150));
    reply = await ask(channel, { t: 'ui' });
  }
  if (command === 'click') {
    channel.send({ t: 'c' });
    await new Promise((done) => setTimeout(done, 1000));
    reply = await ask(channel, { t: 'ui' });
  }
  channel.close();
  print(reply);
} else {
  usage();
}
