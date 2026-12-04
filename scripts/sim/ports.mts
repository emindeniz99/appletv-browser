#!/usr/bin/env bun
// The phone-remote ports of a simulator (docs/testing.md#the-simulator-pool): a pool simulator's
// fixed range (`portBases` in pool.mts), any other simulator one derived from its UDID, so two
// simulators running the app at once never share the Mac's loopback ports. The app takes the base
// as `-WBRemotePortBase <n>` and listens on n, n + 1 and n + 2 (`RemotePorts` in BrowserRemote).
//
//   bun scripts/sim/ports.mts <udid>     prints the base (scripts/ui/only.sh)

import { execFileSync } from 'node:child_process';
import { portBases } from './pool.mts';

/** Bases for simulators outside the pool: 48000 to 48990 in steps of 10, by an FNV-1a hash of the
 *  UDID, clear of the pool's 47811 to 47833 and the default 47801 to 47803. */
export function derivedBase(udid: string): number {
  let hash = 0x811c9dc5;
  for (const byte of Buffer.from(udid.toUpperCase(), 'utf8')) hash = Math.imul(hash ^ byte, 0x01000193) >>> 0;
  return 48000 + (hash % 100) * 10;
}

/** The simulator's name, from simctl's device list; undefined for an unknown UDID, and on a Mac
 *  whose simulator service does not answer (a fresh CI runner), which then gets the derived base. */
function simulatorName(udid: string): string | undefined {
  let list: { devices: Record<string, { name: string; udid: string }[]> };
  try {
    list = JSON.parse(execFileSync('xcrun', ['simctl', 'list', 'devices', '-j']).toString());
  } catch {
    return undefined;
  }
  return Object.values(list.devices).flat().find((sim) => sim.udid.toUpperCase() === udid.toUpperCase())?.name;
}

/** The first of the simulator's three ports. */
export function simulatorPortBase(udid: string, name = simulatorName(udid)): number {
  return (name && portBases[name]) || derivedBase(udid);
}

/** The launch arguments that put the app in that simulator on its own ports. */
export function portArgs(udid: string, name = simulatorName(udid)): string[] {
  return ['-WBRemotePortBase', String(simulatorPortBase(udid, name))];
}

if (import.meta.main) {
  const udid = process.argv[2];
  if (!udid) {
    console.error('usage: bun scripts/sim/ports.mts <udid>');
    process.exit(2);
  }
  console.log(simulatorPortBase(udid));
}
