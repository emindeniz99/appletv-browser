// Lossy README images at a measured quality (scripts/screenshots/run.mts, docs/testing.md#readme-screenshots):
// each capture, scaled to 1280 x 720, is encoded as WebP and as AVIF at falling quality, each
// encoding is scored with SSIMULACRA2 against the scaled PNG, and the smallest file that scores at
// least `minScore` is kept. The tools are cwebp/dwebp (libwebp), avifenc/avifdec (libavif) and
// ssimulacra2 (libjxl), found on PATH.

import { execFileSync } from 'node:child_process';
import { readFileSync, rmSync, statSync } from 'node:fs';
import { join } from 'node:path';

/** SSIMULACRA2 85 and up: "very high quality", hard to tell from the original at 1:1. */
export const minScore = 85;

export type Format = 'webp' | 'avif';
export type Trial = { quality: number; bytes: number; score: number };
export type Choice = Trial & { format: Format };

/**
 * Tries `encode` at falling quality: 95, 90, … in steps of 5 until a score falls under `min`, then
 * one by one below the last quality that passed, until one fails. Returns every trial and the one
 * to keep: the fewest bytes among those that passed (a lower quality is not always a smaller file),
 * or, when none passed, the best score.
 */
export function search(encode: (quality: number) => Trial, min = minScore): { trials: Trial[]; kept: Trial } {
  const trials: Trial[] = [];
  let lastPass: number | undefined;
  for (let quality = 95; quality >= 5; quality -= 5) {
    const trial = encode(quality);
    trials.push(trial);
    if (trial.score < min) break;
    lastPass = quality;
  }
  if (lastPass !== undefined) {
    for (let quality = lastPass - 1; quality > lastPass - 5 && quality >= 1; quality -= 1) {
      const trial = encode(quality);
      trials.push(trial);
      if (trial.score < min) break;
    }
  }
  const passed = trials.filter((trial) => trial.score >= min);
  const kept = passed.length
    ? passed.reduce((a, b) => (b.bytes < a.bytes ? b : a))
    : trials.reduce((a, b) => (b.score > a.score ? b : a));
  return { trials, kept };
}

const run = (command: string, args: string[]) => execFileSync(command, args, { stdio: ['ignore', 'pipe', 'pipe'] });

/** Scales a capture to 1280 x 720 RGB, the reference every encoding is scored against. */
export function scale(source: string, target: string): void {
  run('ffmpeg', ['-loglevel', 'error', '-y', '-i', source, '-vf', 'scale=1280:720:flags=lanczos', '-pix_fmt', 'rgb24', target]);
}

function score(reference: string, decoded: string): number {
  const out = run('ssimulacra2', [reference, decoded]).toString().trim();
  const value = Number(out.split(/\s+/).at(-1));
  if (!Number.isFinite(value)) throw new Error(`ssimulacra2 printed ${out}`);
  return value;
}

/** One encoding of `reference` at `quality`, its size and its score; the file stays at `out`. */
export function encodeOnce(format: Format, reference: string, quality: number, out: string): Trial {
  const decoded = `${out}.png`;
  if (format === 'webp') {
    run('cwebp', ['-quiet', '-q', String(quality), '-m', '6', '-sharp_yuv', reference, '-o', out]);
    run('dwebp', ['-quiet', out, '-o', decoded]);
  } else {
    run('avifenc', ['-q', String(quality), '-s', '4', reference, out]);
    run('avifdec', [out, decoded]);
  }
  const trial = { quality, bytes: statSync(out).size, score: score(reference, decoded) };
  rmSync(decoded, { force: true });
  return trial;
}

/** Both formats' searches for one reference PNG, in `work`; returns the smallest passing file's
 *  bytes and what it was. */
export function compress(reference: string, work: string): { choice: Choice; data: Buffer; trials: Record<Format, Trial[]> } {
  const results = (['webp', 'avif'] as Format[]).map((format) => {
    const out = (quality: number) => join(work, `q${quality}.${format}`);
    const { trials, kept } = search((quality) => encodeOnce(format, reference, quality, out(quality)));
    const data = readFileSync(out(kept.quality));
    for (const trial of trials) rmSync(out(trial.quality), { force: true });
    return { format, trials, kept, data };
  });
  const passing = results.filter((result) => result.kept.score >= minScore);
  const best = (passing.length ? passing : results).reduce((a, b) =>
    passing.length ? (b.kept.bytes < a.kept.bytes ? b : a) : b.kept.score > a.kept.score ? b : a);
  return {
    choice: { format: best.format, ...best.kept },
    data: best.data,
    trials: { webp: results[0].trials, avif: results[1].trials },
  };
}

/** The encoders' and the scorer's versions, for the manifest. */
export function toolVersions(): Record<string, string> {
  const first = (command: string, args: string[]) => {
    try {
      return execFileSync(command, args, { stdio: ['ignore', 'pipe', 'pipe'] }).toString().trim().split('\n')[0];
    } catch {
      return '';
    }
  };
  // ssimulacra2 has no version flag; it ships with libjxl, whose cjxl names the version.
  return {
    cwebp: first('cwebp', ['-version']),
    avifenc: first('avifenc', ['--version']),
    ssimulacra2: first('cjxl', ['--version']),
  };
}
