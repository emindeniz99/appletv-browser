// How long the JSON viewer's Find takes on answers just under its 10-million-character cap
// (docs/roadmap/done/2026-12-22-json-viewer-leftovers.md). Bun runs JavaScriptCore, WebKit's engine;
// the TV's web content has no JIT, so run it without one:
//   BUN_JSC_useJIT=0 mise exec -- bun docs/research/2026-12-22-json-find-speed/measure.mjs
import { readFileSync } from 'node:fs';

const source = readFileSync(new URL('../../../Browser/Resources/TextViewer/text-viewer.js', import.meta.url), 'utf8');
const model = new Function(source + '\nreturn wbTextViewer.model;')();

const items = [];
for (let length = 0; length < 9_900_000; ) {
  const i = items.length;
  const item = { id: i, name: `Item ${i}`, tags: ['a', 'b'], price: 1.5, ok: true, note: 'some words of text here, İ' };
  items.push(item);
  length += JSON.stringify(item).length + 1;
}
const objects = { items };
const numbers = Array.from({ length: 5_000_000 }, (_, i) => i % 10);
numbers.push(123456789);
const keyed = Object.fromEntries(Array.from({ length: 700_000 }, (_, i) => [`key${i}`, i % 10]));

const cases = [
  ['objects', objects, ['zzzz', `item ${items.length - 1}`, '"zz', 'zz:', '9999999', '[77777]', '{77}']],
  ['numbers', numbers, ['zz', '77', '123456789', '4999999', '"zz', '[77]', '77}']],
  ['one object of many keys', keyed, ['zz', 'key699999', 'key699999: ', '"zz', '{77}']],
];
for (const [name, value, queries] of cases) {
  let start = performance.now();
  const deep = model.isDeep(value);
  console.log(`${name}: is it deep, once: ${Math.round(performance.now() - start)} ms`);
  for (const query of queries) {
    start = performance.now();
    const found = model.find(value, query, 500, deep).length;
    console.log(`  ${JSON.stringify(query)}: ${found} found, ${Math.round(performance.now() - start)} ms`);
  }
}
