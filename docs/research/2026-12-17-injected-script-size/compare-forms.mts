// For one script: its size as written, with stripKeepingLines, and with Bun's whitespace-only
// minifier, and whether both shorter forms parse to the same program as the original (Bun prints
// the same minified text for all three only if their syntax trees match).
// usage: mise exec -- bun compare-forms.mts <in.js> [stripped-out.js] [bun-out.js]
import { readFileSync, writeFileSync } from 'node:fs';
import { stripKeepingLines } from './strip-keeping-lines.mts';
const file = process.argv[2];
const src = readFileSync(file, 'utf8');
const t0 = performance.now();
const stripped = stripKeepingLines(src);
const t1 = performance.now();
const bun = new Bun.Transpiler({ loader: 'js', target: 'browser', minifyWhitespace: true } as any);
const a = bun.transformSync(src), b = bun.transformSync(stripped);
console.log(file.split('/').pop(), 'src', src.length, 'stripped', stripped.length, (100*stripped.length/src.length).toFixed(1)+'%',
  'bunWS', a.length, (100*a.length/src.length).toFixed(1)+'%', 'lines', src.split('\n').length, stripped.split('\n').length,
  'same AST', a === b, (t1-t0).toFixed(1)+'ms');
if (process.argv[3]) writeFileSync(process.argv[3], stripped);
if (process.argv[4]) writeFileSync(process.argv[4], a);
