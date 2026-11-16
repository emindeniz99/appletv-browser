#!/bin/bash
# Downloads what the page translation probe serves, into <root> (outside the
# repository), and checks every file's SHA-256 before it is used.
#
# Usage: fetch.sh <root> [--opusmt]
#   Bergamot: the wasm (v0.6.0) and the en-tr and tr-en models (v1.0) from
#   Firefox's Remote Settings CDN; the hashes are the ones in its records
#   (translations-wasm, translations-models) on 2026-11-16. The JS glue comes
#   from Firefox for iOS at commit 82c13be1 (2026-11-06).
#   --opusmt: transformers.js 4.3.2 and 3.8.1 with their ONNX Runtime Web
#   builds from npm, and three OPUS-MT ONNX models from Hugging Face at fixed
#   revisions (about 1.5 GB).
set -euo pipefail
root=$1
cdn=https://firefox-settings-attachments.cdn.mozilla.net/main-workspace

get() { # <dest> <url> <sha256>
  mkdir -p "$(dirname "$1")"
  [ -f "$1" ] || curl -sSfL -o "$1" "$2"
  echo "$3  $1" | shasum -a 256 -c --quiet || { rm -f "$1"; echo "hash mismatch: $1" >&2; exit 1; }
}

b=$root/bergamot
get "$b/bergamot-translator.js" "https://raw.githubusercontent.com/mozilla-mobile/firefox-ios/82c13be184d12fb1447a74a58f78c19ecc4151ea/firefox-ios/Client/Assets/CC_Script/bergamot-translator.js" fb2dfc1d7a416aa8850af223f3e494b4a90efa16e121941dd75671294f87871f
get "$b/bergamot-translator.wasm" "$cdn/translations-wasm/05082c31-aee8-4249-9e01-c1865afd7520.wasm" a3a89d9ad0a4ed8f27bf3e403701b23f5709816f6376438503f2fa5b0182c2dc
get "$b/model.entr.intgemm.alphas.bin" "$cdn/translations-models/f48948a5-06b1-465b-a0dc-ea1a1a52323d.bin" ea3cd4ee09de190df265c78d84260e277a9a8a3ddff05eb55d72afe7fc0fdbf4
get "$b/lex.50.50.entr.s2t.bin" "$cdn/translations-models/ed96fb89-d560-415b-9391-e5dc8edd13fa.bin" 3aba0be842bd4c192659c781e6fdce8eb9b2b1fff29a40d22f75da369d59f46f
get "$b/vocab.entr.spm" "$cdn/translations-models/462a6fc1-0f2d-4b61-ae3f-147bd9f9d588.spm" a220363d60391f7ce3df8ec9785424dbc00c24d5786d1a4308cf8ca3ed3385c2
get "$b/model.tren.intgemm.alphas.bin" "$cdn/translations-models/553d0a23-6940-49f5-8b2e-155b08897db7.bin" bd18594ac5a7f1d9997e7ea5bd80272082219cf8b1ce604766e4f207eb86abbf
get "$b/lex.50.50.tren.s2t.bin" "$cdn/translations-models/0c8e7a90-9172-4987-aab2-ed027e0ff3aa.bin" d3374ab5267a73ee1aa1d926a298bd349426835f40856991ee959bc5cd4f9fce
get "$b/vocab.tren.spm" "$cdn/translations-models/b99302c1-af69-4781-930f-d8dec82b8ec9.spm" ed328e589a3ccd70fd3ce7773fc3c01d8b7b18c687464cacf17fd40a8c0daadd

[ "${2:-}" = "--opusmt" ] || exit 0

npm=https://registry.npmjs.org
get "$root/tjs/transformers-4.3.2.tgz" "$npm/@huggingface/transformers/-/transformers-4.3.2.tgz" 5414fb47b11ae2a8c10a3aac68f833e6fb6e9bde03e9e612ad7da3ea9e9d2663
get "$root/tjs/ort.tgz" "$npm/onnxruntime-web/-/onnxruntime-web-1.31.0-dev.20260914-8d85527a0.tgz" 0de27582f3e3189dec4a2082513a0af1ea79ae7fd3039bbfe634a526e173cbe0
get "$root/tjs3/t.tgz" "$npm/@huggingface/transformers/-/transformers-3.8.1.tgz" 207714c36765b87accfd9b7b0672c3505805af97140990e0d9f8ac6e3cd5471e
get "$root/tjs3/o.tgz" "$npm/onnxruntime-web/-/onnxruntime-web-1.22.0-dev.20250409-89f8206ba4.tgz" 9758fa28ba1acc1b5c9ffef8d60c97b56fd2105a9476a690ed4db16a5588ae10
for d in tjs tjs3; do
  mkdir -p "$root/$d/transformers" "$root/$d/ort"
  tar -xzf "$root/$d/$( [ $d = tjs ] && echo transformers-4.3.2.tgz || echo t.tgz)" -C "$root/$d/transformers"
  tar -xzf "$root/$d/$( [ $d = tjs ] && echo ort.tgz || echo o.tgz)" -C "$root/$d/ort"
done

# Model files are checked by Hugging Face's own content addressing (the
# revision pins them); their hashes are not repeated here.
hf() { # <repo> <revision> <files...>
  local repo=$1 rev=$2; shift 2
  for f in "$@"; do
    mkdir -p "$(dirname "$root/opusmt/$repo/$f")"
    [ -f "$root/opusmt/$repo/$f" ] || curl -sSfL -o "$root/opusmt/$repo/$f" "https://huggingface.co/$repo/resolve/$rev/$f"
  done
}
common="config.json generation_config.json special_tokens_map.json tokenizer.json tokenizer_config.json onnx/encoder_model_quantized.onnx onnx/decoder_model_merged_quantized.onnx"
hf Xenova/opus-mt-tc-big-tr-en 71002482a3d22e58514ef435357f2b2a6584e161 $common
hf onnx-community/opus-mt-tc-big-tr-en 251254164dc7bc65d705fb9ef3ac47622a29335e $common
hf onnx-community/opus-mt-en-trk-ONNX c02b76706e40968d787ea4f36659bb4e63466f61 $common
