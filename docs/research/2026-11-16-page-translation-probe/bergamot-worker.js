// Page translation probe: runs Bergamot (Firefox's translation engine,
// MPL-2.0) in a dedicated worker and times each step. The engine's glue
// (`bergamot-translator.js`), its wasm and the model files are not in the
// repository; `fetch.sh` downloads them and `serve.py` serves them under /b/.
// The model settings are the ones Firefox passes (translations-engine.worker.js).

importScripts("/probe/texts.js", "/b/bergamot-translator.js");

const now = () => performance.now();
const ALIGN = { model: 256, lex: 64, vocab: 64 };

async function get(url) {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status}`);
  return r.arrayBuffer();
}

function init(wasmBinary) {
  return new Promise((resolve, reject) => {
    const m = loadBergamot({
      INITIAL_MEMORY: 41_943_040,
      wasmBinary,
      print: (s) => postMessage({ log: String(s) }),
      printErr: (s) => postMessage({ log: "err: " + String(s) }),
      onAbort: () => reject(new Error("bergamot abort")),
      onRuntimeInitialized: () => Promise.resolve().then(() => resolve(m)),
    });
  });
}

function makeModel(B, from, to, files) {
  const aligned = {};
  for (const [type, buf] of Object.entries(files)) {
    const mem = new B.AlignedMemory(buf.byteLength, ALIGN[type]);
    mem.getByteArrayView().set(new Uint8Array(buf));
    aligned[type] = mem;
  }
  const vocabs = new B.AlignedMemoryList();
  vocabs.push_back(aligned.vocab);
  const settings = {
    "beam-size": "1", normalize: "1.0", "word-penalty": "0",
    "max-length-break": "128", "mini-batch-words": "1024", workspace: "128",
    "max-length-factor": "2.0", "skip-cost": "true", "cpu-threads": "0",
    quiet: "true", "quiet-translation": "true",
    "gemm-precision": "int8shiftAlphaAll", alignment: "soft",
  };
  const pad = "            ";
  let config = "\n";
  for (const [k, v] of Object.entries(settings)) config += `${pad}${k}: ${v}\n`;
  return new B.TranslationModel(from, to, config + pad, aligned.model,
    aligned.lex, vocabs, null);
}

function translate(B, service, model, texts, html) {
  const msgs = new B.VectorString();
  const opts = new B.VectorResponseOptions();
  for (const t of texts) {
    msgs.push_back(t);
    opts.push_back({ qualityScores: false, alignment: true, html });
  }
  const res = service.translate(model, msgs, opts);
  const out = [];
  for (let i = 0; i < res.size(); i++) out.push(res.get(i).getTranslatedText());
  msgs.delete(); opts.delete(); res.delete();
  return out;
}

onmessage = async ({ data: { pair, pause = 0 } }) => {
  const r = { engine: "bergamot", pair, marks: {} };
  // Each mark is followed by a pause (not timed) so the memory sampler sees
  // every phase settle.
  const mark = async (k) => {
    r.marks[k] = Date.now();
    postMessage({ mark: k, at: r.marks[k] });
    await new Promise((done) => setTimeout(done, pause));
  };
  try {
    const [from, to] = [pair.slice(0, 2), pair.slice(2)];
    await mark("start");
    let t = now();
    const wasm = await get("/b/bergamot-translator.wasm");
    const files = {
      model: await get(`/b/model.${pair}.intgemm.alphas.bin`),
      lex: await get(`/b/lex.50.50.${pair}.s2t.bin`),
      vocab: await get(`/b/vocab.${pair}.spm`),
    };
    r.fetchMs = now() - t;
    r.bytes = wasm.byteLength + Object.values(files).reduce((a, b) => a + b.byteLength, 0);
    await mark("fetched");
    t = now();
    const B = await init(wasm);
    r.wasmInitMs = now() - t;
    await mark("wasm");
    t = now();
    const model = makeModel(B, from, to, files);
    const service = new B.BlockingService({ cacheSize: 0 });
    r.modelLoadMs = now() - t;
    await mark("model");
    const paras = self.PROBE_TEXTS[from];
    const firstSentence = paras[0];
    t = now();
    r.firstSentence = translate(B, service, model, [firstSentence], false)[0];
    r.firstSentenceMs = now() - t;
    await mark("first");
    t = now();
    r.secondSentenceMs = (translate(B, service, model, [paras[3]], false), now() - t);
    t = now();
    r.htmlOut = translate(B, service, model, [self.PROBE_HTML[from]], true)[0];
    r.htmlMs = now() - t;
    // The whole article one paragraph at a time, as a page walker sends it.
    t = now();
    const out = [];
    const per = [];
    for (const p of paras) {
      const s = now();
      out.push(translate(B, service, model, [p], false)[0]);
      per.push(Math.round(now() - s));
    }
    r.articleMs = now() - t;
    r.articleParagraphMs = per;
    r.articleWords = paras.join(" ").split(/\s+/).length;
    r.wordsPerSecond = r.articleWords / (r.articleMs / 1000);
    await mark("article");
    // The same article as one batch.
    t = now();
    translate(B, service, model, paras, false);
    r.articleBatchMs = now() - t;
    await mark("batch");
    r.article = out;
    r.ok = true;
  } catch (e) {
    r.ok = false;
    r.error = String(e && e.stack || e);
  }
  postMessage({ result: r });
};
