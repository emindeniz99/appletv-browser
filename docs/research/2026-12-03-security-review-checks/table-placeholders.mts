// A second look at the phone panel's and the loader's language tables, apart from
// scripts/l10n/l10n.py: every language holds the same keys, each text has as many placeholders
// ({0} in the panel, %s in the loader) as its English line, and none holds markup.
// For docs/audits/2026-12-03-review-since-1116.md. Run: run.sh.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import panel from '../../../Packages/BrowserCore/PhonePanel/src/languages/index.ts';
import loader from '../../../Packages/BrowserCore/Loader/src/languages/index.ts';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const count = (text: string, re: RegExp) => (text.match(re) || []).length;
const texts = (value: unknown): string[] => (typeof value === 'string' ? [value] : Object.values(value as Record<string, string>));

function check(name: string, tables: Record<string, Record<string, unknown>>, source: string, marker: RegExp): void {
  const english = readFileSync(join(root, source), 'utf8').split('\n');
  const langs = Object.keys(tables);
  const first = tables[langs[0]];
  let problems = 0, values = 0;
  for (const lang of langs) {
    const table = tables[lang];
    const missing = Object.keys(first).filter((key) => !(key in table));
    const extra = Object.keys(table).filter((key) => !(key in first));
    if (missing.length || extra.length) { problems++; console.log(name, lang, 'keys differ', missing, extra); }
    for (const [key, value] of Object.entries(table)) {
      const line = english.find((l) => new RegExp(`^\\s+['"]?${key.replace(/[$]/g, '\\$')}['"]?:\\s`).test(l));
      if (!line) { problems++; console.log(name, lang, key, 'has no English line'); continue; }
      const forms = count(line, /\b[a-z]+:\s*['"]/g) || 1;
      for (const text of texts(value)) {
        values++;
        if (/<[a-zA-Z/!]|&[a-z]+;|javascript:/i.test(text)) { problems++; console.log(name, lang, key, 'holds markup'); }
        if (count(text, marker) !== count(line, marker) / forms) { problems++; console.log(name, lang, key, 'placeholders differ'); }
      }
    }
  }
  console.log(`${name}: ${langs.length} languages, ${values} texts, ${problems} problems`);
}

check('panel', panel as never, 'Packages/BrowserCore/PhonePanel/src/strings.ts', /\{0\}/g);
check('loader', loader as never, 'Packages/BrowserCore/Loader/src/loader.ts', /%s/g);
