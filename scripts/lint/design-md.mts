// Runs Google's design.md linter (pinned in scripts/package.json) on
// DESIGN.md and fails on its errors only. Its warnings are expected and
// explained in DESIGN.md's "Tokens in code" section, so they are counted,
// not listed.

interface Finding {
  severity: string;
  path?: string;
  message: string;
}

const linter = new URL("../node_modules/@google/design.md/dist/index.js", import.meta.url).pathname;
const run = Bun.spawnSync([process.execPath, linter, "lint", "--format", "json", "DESIGN.md"]);
const output = run.stdout.toString();

let findings: Finding[];
try {
  findings = (JSON.parse(output) as { findings: Finding[] }).findings;
} catch {
  console.error(`design.md: no report (exit ${run.exitCode})\n${run.stderr.toString() || output}`);
  process.exit(1);
}

const count = (severity: string) => findings.filter((f) => f.severity === severity).length;
for (const f of findings.filter((f) => f.severity === "error")) {
  console.error(`design.md: ${f.path ?? "(file)"}: ${f.message}`);
}
console.log(`design.md: ${count("error")} errors, ${count("warning")} warnings, ${count("info")} info`);
process.exit(count("error") > 0 || run.exitCode !== 0 ? 1 : 0);
