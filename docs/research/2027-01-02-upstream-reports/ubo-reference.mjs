// What uBlock Origin hands a scriptlet for each uBO rule in cases.txt.
//   node ubo-reference.mjs <uBlock checkout>/src/js/arglist-parser.js cases.txt
// It drives uBO's ArglistParser the way static-filtering-parser.js does for `+js(...)`
// (parseExtPatternScriptletArgs, parseExtPatternScriptletArglist, getScriptletArgs):
// nextArg() for each argument, normalizeArg() when it says the argument needs it.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const [parserPath, casesPath] = process.argv.slice(2);
const { ArglistParser } = await import(pathToFileURL(parserPath).href);

function scriptletArgs(s) {
  const parser = new ArglistParser(",");
  const args = [];
  let i = 0;
  for (;;) {
    const details = parser.nextArg(s, i);
    if (i === s.length && args.length !== 0) break;
    const arg = s.slice(details.argBeg, details.argEnd);
    args.push(details.transform ? parser.normalizeArg(arg) : arg);
    if (details.separatorEnd === s.length && details.separatorBeg === details.separatorEnd) break;
    i = details.separatorEnd;
    if (i === s.length) break;
  }
  return args;
}

for (const line of readFileSync(casesPath, "utf8").split("\n")) {
  if (line === "" || line.startsWith("!")) continue;
  const tab = line.indexOf("\t");
  const key = line.slice(0, tab);
  const rule = line.slice(tab + 1).trimEnd();
  const start = rule.indexOf("#+js(");
  if (start === -1 || !rule.endsWith(")")) continue;
  const args = scriptletArgs(rule.slice(start + 5, -1));
  console.log(JSON.stringify({ key, rule, scriptlets: [args] }));
}
