// pdf-layout.js
// Browser
//
// The PDF reader's sums, kept apart from the page so scripts/pdfjs/layout.test.mts can run them:
// how a page fits the screen and zooms, how many pixels its picture gets, and where Find on Page
// finds its words (docs/engine.md, PDFs).

/** The zoom Select gives. */
export const ZOOM = 2;

/**
 * The longest side of a page's picture, in pixels. A fitted landscape page at 4K is 3,840 pixels
 * wide (about 33 MB of canvas); zoomed at full detail it would be 7,680 (about 130 MB), more than
 * the TV's web content process should hold for one page, so the zoomed picture keeps the fitted
 * one's pixels and is shown larger.
 */
export const MAXIMUM_PIXELS = 4096;

/**
 * The page's size in CSS pixels to fill `bounds` without cropping, zoomed by `zoom`. `page` is
 * its size as shown, already turned by its /Rotate (PDF.js's viewport does that).
 */
export function fitted(page, bounds, zoom = 1) {
  if (!(page.width > 0 && page.height > 0 && bounds.width > 0 && bounds.height > 0)) {
    return { width: 0, height: 0 };
  }
  const scale = Math.min(bounds.width / page.width, bounds.height / page.height) * zoom;
  return { width: page.width * scale, height: page.height * scale };
}

/**
 * Pixels per CSS pixel for the picture of a page `size` large: the screen's, unless the picture
 * would pass MAXIMUM_PIXELS on its longest side.
 */
export function pictureScale(size, screenScale) {
  const longest = Math.max(size.width, size.height);
  if (!(longest > 0)) return screenScale;
  return Math.min(screenScale, MAXIMUM_PIXELS / longest);
}

/**
 * A letter as Find on Page compares it: lower case when that keeps it one letter (so the offsets
 * into the page's text stay right), with the Turkish capitals İ and I both as i.
 */
function fold(letter) {
  if (letter === 'İ' || letter === 'I') return 'i';
  const lower = letter.toLowerCase();
  return lower.length === letter.length ? lower : letter;
}

/** `text` with every letter folded, the same length as `text`. */
export function folded(text) {
  let out = '';
  for (const letter of text) out += fold(letter);
  return out;
}

/**
 * A page's text as one string, with each text item's place in it: items on separate lines are
 * joined with a space, so a word at a line's end does not run into the next line's first one.
 */
export function pageText(items) {
  let text = '';
  const spans = [];
  for (const item of items) {
    if (typeof item.str !== 'string') continue;
    spans.push({ item, start: text.length, end: text.length + item.str.length });
    text += item.str;
    if (item.hasEOL) text += ' ';
  }
  return { text, spans };
}

/** Where `query` starts in `text`, case folded, matches not overlapping. Nothing for blanks. */
export function findAll(text, query) {
  const needle = folded(query.trim());
  if (needle.length === 0) return [];
  const haystack = folded(text);
  const found = [];
  for (let at = haystack.indexOf(needle); at !== -1; at = haystack.indexOf(needle, at + needle.length)) {
    found.push(at);
  }
  return found;
}

/**
 * The parts of a match from `start`, `length` long, in each text item it covers: the item and the
 * share of its width the match takes (0 to 1 from its start), for a highlight drawn over it.
 */
export function matchParts(spans, start, length) {
  const end = start + length;
  const parts = [];
  for (const span of spans) {
    const from = Math.max(start, span.start);
    const to = Math.min(end, span.end);
    if (from >= to) continue;
    const size = span.end - span.start;
    parts.push({ item: span.item, from: (from - span.start) / size, to: (to - span.start) / size });
  }
  return parts;
}

/** The match after `current` (or before, for a negative `delta`), going round at either end. */
export function stepMatch(current, total, delta) {
  if (total <= 0) return -1;
  return (((current + delta) % total) + total) % total;
}
