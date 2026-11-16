// The README images' quality search (compress.mts): it must keep the smallest file that still
// scores at least the bar, never one under it, so a README image is never visibly worse than the
// capture, and never larger than it needs to be.

import { expect, test } from 'bun:test';
import { search, type Trial } from './compress.mts';

/** A made-up encoder: the score falls with quality, the size mostly does too. */
function encoder(score: (q: number) => number, bytes: (q: number) => number) {
  const asked: number[] = [];
  const encode = (quality: number): Trial => {
    asked.push(quality);
    return { quality, bytes: bytes(quality), score: score(quality) };
  };
  return { encode, asked };
}

test('keeps the lowest quality that passes, found one by one below the last passing step', () => {
  // Passes down to 72: 95…75 in steps of 5, 70 fails, then 74, 73, 72 pass and 71 fails.
  const { encode, asked } = encoder((q) => (q >= 72 ? 90 : 80), (q) => q * 100);
  const { kept } = search(encode, 85);
  expect(kept.quality).toBe(72);
  expect(asked).toEqual([95, 90, 85, 80, 75, 70, 74, 73, 72, 71]);
});

test('keeps the smallest passing file even when a lower quality is larger', () => {
  // An encoder whose file grows again at 85 (it happens with AVIF's tiling at some sizes).
  const sizes: Record<number, number> = { 95: 900, 90: 500, 85: 700, 84: 650 };
  const { encode } = encoder((q) => (q >= 84 ? 88 : 70), (q) => sizes[q] ?? 1000);
  const { kept } = search(encode, 85);
  expect(kept.quality).toBe(90);
  expect(kept.bytes).toBe(500);
});

test('never keeps a file under the bar when one above it exists', () => {
  const { encode } = encoder((q) => (q >= 90 ? 86 : 84.9), (q) => q);
  const { kept } = search(encode, 85);
  expect(kept.score).toBeGreaterThanOrEqual(85);
});

test('with nothing passing, keeps the best score so the run can say which image fell short', () => {
  const { encode, asked } = encoder((q) => q / 2, (q) => q);
  const { kept } = search(encode, 85);
  expect(asked).toEqual([95]);
  expect(kept.quality).toBe(95);
});
