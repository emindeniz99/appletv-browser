// What AdGuard's own reader hands a scriptlet for each rule in cases.txt.
//   bun agtree-reference.ts <tsurlfilter checkout>/packages/agtree/src cases.txt
// AdGuard syntax: AGTree's AdgScriptletInjectionBodyParser, then
// QuoteUtils.removeQuotesAndUnescape on each parameter, as tsurlfilter's CosmeticRule does.
// uBO syntax: AGTree's UboScriptletInjectionBodyParser, then the general steps of
// ScriptletRuleConverter.convertToAdg (unescape `\,`, quote with single quotes), then the
// AdGuard reading above. The converter's per-scriptlet rewrites (remove-class, set-constant
// values, the ubo- prefix) are left out: they need AGTree's compatibility tables.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { plugin } from "bun";

// The AdGuard body parser uses sprintf-js only for its error messages.
plugin({
  name: "sprintf-stub",
  setup(build) {
    build.module("sprintf-js", () => ({ exports: { sprintf: (format: string) => format }, loader: "object" }));
  },
});

const [src, casesPath] = process.argv.slice(2);
const load = (file: string) => import(resolve(src, file));
const { QuoteUtils, QuoteType } = await load("utils/quotes.ts");
const { AdgScriptletInjectionBodyParser } = await load(
  "parser/cosmetic/scriptlet-body/adg-scriptlet-injection-body-parser.ts",
);
const { UboScriptletInjectionBodyParser } = await load(
  "parser/cosmetic/scriptlet-body/ubo-scriptlet-injection-body-parser.ts",
);
const { setScriptletQuoteType, transformAllScriptletArguments } = await load("ast-utils/scriptlets.ts");

function readAdg(body: string): string[] {
  const list = AdgScriptletInjectionBodyParser.parse(body).children[0];
  return (list?.children ?? []).map((p: { value: string } | null) =>
    p === null ? "" : QuoteUtils.removeQuotesAndUnescape(p.value),
  );
}

for (const line of readFileSync(casesPath, "utf8").split("\n")) {
  if (line === "" || line.startsWith("!")) continue;
  const tab = line.indexOf("\t");
  const key = line.slice(0, tab);
  const rule = line.slice(tab + 1).trimEnd();
  let scriptlet: string[] | string;
  try {
    const adg = rule.indexOf("#//scriptlet(");
    const ubo = rule.indexOf("#+js(");
    if (adg !== -1) {
      scriptlet = readAdg(rule.slice(adg + 1));
    } else if (ubo !== -1) {
      const list = UboScriptletInjectionBodyParser.parse(rule.slice(ubo + 1)).children[0];
      transformAllScriptletArguments(list, (value: string | null) =>
        value === null ? value : QuoteUtils.unescapeSingleEscapedOccurrences(value, ","),
      );
      setScriptletQuoteType(list, QuoteType.Single);
      const body = `//scriptlet(${list.children.map((p: { value: string }) => p.value).join(", ")})`;
      scriptlet = readAdg(body);
    } else {
      continue;
    }
  } catch (error) {
    scriptlet = `error: ${(error as Error).message}`;
  }
  console.log(JSON.stringify({ key, rule, scriptlets: [scriptlet] }));
}
