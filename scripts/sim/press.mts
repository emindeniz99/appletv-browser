// The Siri Remote's keys in an Apple TV simulator, for the scripts (press.sh says which key is which).

import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

export const pressTool = fileURLToPath(new URL('./press.sh', import.meta.url));

/** Presses `key` in the simulator `sim`, held `seconds` (0.1 s by default). Throws, with the tool's
 *  reason, when the press could not be sent. */
export const press = (sim: string, key: string, seconds?: number): void => {
  execFileSync(pressTool, [key, '--udid', sim, ...(seconds ? ['--duration', String(seconds)] : [])], { stdio: ['ignore', 'ignore', 'pipe'] });
};
