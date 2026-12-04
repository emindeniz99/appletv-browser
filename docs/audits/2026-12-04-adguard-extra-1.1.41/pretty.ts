// Print a JavaScript file again with line breaks, for reading.
//
// Usage: bun pretty.ts <in.js> <out.js>
//
// Bun's transpiler parses the text and prints it back; nothing in the file
// runs. The userscript's metadata comment is dropped by the printer, which is
// fine: meta.py reads it from the original.
const [input, output] = process.argv.slice(2);
if (!input || !output) throw new Error('usage: bun pretty.ts <in.js> <out.js>');
const text = await Bun.file(input).text();
const transpiler = new Bun.Transpiler({ loader: 'js', minifyWhitespace: false, deadCodeElimination: false });
await Bun.write(output, transpiler.transformSync(text));
