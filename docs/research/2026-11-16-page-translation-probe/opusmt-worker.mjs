// Page translation probe: runs an OPUS-MT model (Helsinki-NLP, CC-BY-4.0)
// through transformers.js and ONNX Runtime Web in a module worker, timed the
// same way as bergamot-worker.js. transformers.js, ONNX Runtime's wasm and
// the model are not in the repository; `fetch.sh` downloads them and
// `serve.py` serves them under /tjs/ and /ort/ (transformers.js 4.3.2),
// /tjs3/ and /ort3/ (3.8.1, `lib=3`) and /models/.

import "/probe/texts.js";

const now = () => performance.now();

// prefix: the target-language token a multi-target model needs (">>tur<< ").
onmessage = async ({ data: { pair, model, threads, pause = 0, prefix = "", dtype = "q8", lib = "4" } }) => {
  const r = { engine: "opusmt", pair, model, dtype, prefix, lib, marks: {} };
  const suffix = lib === "3" ? "3" : "";
  const { env, pipeline } = await import(`/tjs${suffix}/transformers.js`);
  env.allowRemoteModels = false;
  env.allowLocalModels = true;
  env.localModelPath = "/models/";
  env.useBrowserCache = false;
  env.backends.onnx.wasm.wasmPaths = `/ort${suffix}/`;
  // Each mark is followed by a pause (not timed) so the memory sampler sees
  // every phase settle.
  const mark = async (k) => {
    r.marks[k] = Date.now();
    postMessage({ mark: k, at: r.marks[k] });
    await new Promise((done) => setTimeout(done, pause));
  };
  try {
    env.backends.onnx.wasm.numThreads = threads || 1;
    r.threads = env.backends.onnx.wasm.numThreads;
    r.crossOriginIsolated = self.crossOriginIsolated;
    const from = pair.slice(0, 2);
    await mark("start");
    let t = now();
    const translator = await pipeline("translation", model, {
      dtype, device: "wasm",
    });
    r.loadMs = now() - t; // download from the local server + session creation
    await mark("model");
    const run = async (text) =>
      (await translator(prefix + text, { num_beams: 1, max_new_tokens: 256 }))[0].translation_text;
    const paras = self.PROBE_TEXTS[from];
    t = now();
    r.firstSentence = await run(paras[0]);
    r.firstSentenceMs = now() - t;
    await mark("first");
    t = now();
    await run(paras[3]);
    r.secondSentenceMs = now() - t;
    t = now();
    const out = [];
    const per = [];
    for (const p of paras) {
      const s = now();
      out.push(await run(p));
      per.push(Math.round(now() - s));
    }
    r.articleMs = now() - t;
    r.articleParagraphMs = per;
    r.articleWords = paras.join(" ").split(/\s+/).length;
    r.wordsPerSecond = r.articleWords / (r.articleMs / 1000);
    await mark("article");
    r.article = out;
    r.ok = true;
  } catch (e) {
    r.ok = false;
    r.error = String(e && e.stack || e);
  }
  postMessage({ result: r });
};
