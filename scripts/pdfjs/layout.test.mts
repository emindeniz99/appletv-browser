// The PDF reader's sums (Browser/Resources/PDFViewer/pdf-layout.js, docs/engine.md, PDFs): a page
// must fill the screen without cropping, zoom must stay cheap enough for the TV's memory, and Find
// on Page must find a word where a person sees it, across a line break and in Turkish too.
// Run with `mise run test:scripts`.

import { describe, expect, test } from 'bun:test';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

type Size = { width: number; height: number };
type Item = { str: string; hasEOL: boolean };
type Span = { item: Item; start: number; end: number };
interface Layout {
  ZOOM: number;
  MAXIMUM_PIXELS: number;
  fitted(page: Size, bounds: Size, zoom?: number): Size;
  pictureScale(size: Size, screenScale: number): number;
  folded(text: string): string;
  pageText(items: Item[]): { text: string; spans: Span[] };
  findAll(text: string, query: string): number[];
  matchParts(spans: Span[], start: number, length: number): { item: Item; from: number; to: number }[];
  stepMatch(current: number, total: number, delta: number): number;
}

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const layout: Layout = await import(join(root, 'Browser/Resources/PDFViewer/pdf-layout.js'));
const screen = { width: 1920, height: 1080 };
const item = (str: string, hasEOL = false): Item => ({ str, hasEOL });

describe('fitting a page', () => {
  test('a page fills the screen along its tighter side, and zoom doubles it', () => {
    const landscape = layout.fitted({ width: 792, height: 612 }, screen);
    expect(landscape.height).toBe(1080);
    expect(landscape.width).toBeCloseTo(1397.65, 2);
    expect(layout.fitted({ width: 612, height: 792 }, screen).height).toBe(1080);
    expect(layout.fitted({ width: 1600, height: 400 }, screen)).toEqual({ width: 1920, height: 480 });
    expect(layout.fitted({ width: 612, height: 792 }, screen, layout.ZOOM).height).toBe(2160);
    expect(layout.fitted({ width: 0, height: 0 }, screen)).toEqual({ width: 0, height: 0 });
    expect(layout.fitted({ width: 612, height: 792 }, { width: 0, height: 0 })).toEqual({ width: 0, height: 0 });
  });

  test('a picture keeps the screen\'s detail up to 4,096 pixels, so a zoomed page costs what a fitted one does', () => {
    expect(layout.MAXIMUM_PIXELS).toBe(4096);
    expect(layout.pictureScale({ width: 1920, height: 1080 }, 2)).toBe(2);
    expect(layout.pictureScale({ width: 3840, height: 2160 }, 2)).toBe(4096 / 3840);
    expect(layout.pictureScale({ width: 3840, height: 2160 }, 1)).toBe(1);
    expect(layout.pictureScale({ width: 0, height: 0 }, 2)).toBe(2);
  });
});

describe('Find on Page', () => {
  test('matches ignore case, never overlap, and a blank search finds nothing', () => {
    expect(layout.findAll('Report, report, REPORT', 'report')).toEqual([0, 8, 16]);
    expect(layout.findAll('aaaa', 'aa')).toEqual([0, 2]);
    expect(layout.findAll('anything', '   ')).toEqual([]);
    expect(layout.findAll('nothing here', 'missing')).toEqual([]);
  });

  test('Turkish capitals İ and I match i, and folding keeps every offset', () => {
    expect(layout.findAll('İSTANBUL ve Izmir', 'istanbul')).toEqual([0]);
    expect(layout.findAll('İSTANBUL ve Izmir', 'izmir')).toEqual([12]);
    expect(layout.folded('İstanbul').length).toBe('İstanbul'.length);
  });

  test('a word broken over two lines is found once the lines are joined with a space', () => {
    const { text, spans } = layout.pageText([item('the annual', true), item('report is late')]);
    expect(text).toBe('the annual report is late');
    expect(layout.findAll(text, 'annual report')).toEqual([4]);
    expect(spans.map((span) => [span.start, span.end])).toEqual([[0, 10], [11, 25]]);
  });

  test('a match is marked over each item it covers, by its share of the item', () => {
    const items = [item('the annual', true), item('report is late')];
    const { spans } = layout.pageText(items);
    const parts = layout.matchParts(spans, 4, 'annual report'.length);
    expect(parts.length).toBe(2);
    expect(parts[0].item).toBe(items[0]);
    expect(parts[0].from).toBeCloseTo(0.4);
    expect(parts[0].to).toBe(1);
    expect(parts[1].item).toBe(items[1]);
    expect(parts[1].from).toBe(0);
    expect(parts[1].to).toBeCloseTo(6 / 14);
  });

  test('Next and Previous go round the document at either end', () => {
    expect(layout.stepMatch(-1, 3, 1)).toBe(0);
    expect(layout.stepMatch(2, 3, 1)).toBe(0);
    expect(layout.stepMatch(0, 3, -1)).toBe(2);
    expect(layout.stepMatch(0, 0, 1)).toBe(-1);
  });
});
