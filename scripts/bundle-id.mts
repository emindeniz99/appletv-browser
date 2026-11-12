// The app's bundle id as this checkout builds it, for the scripts that launch, install or read the
// app (scripts/bundle-id.sh; README.md, Names).
import { execFileSync } from 'node:child_process';
import { dirname, join } from 'node:path';

export const bundleID = execFileSync(join(dirname(new URL(import.meta.url).pathname), 'bundle-id.sh')).toString().trim();
