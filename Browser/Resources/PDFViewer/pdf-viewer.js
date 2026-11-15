// pdf-viewer.js
// Browser
//
// The PDF reader's page (docs/engine.md, PDFs): Mozilla's PDF.js draws one page of the document
// at a time, fitted to the screen, inside WebKit's web content process, so a malformed file is an
// error this page catches rather than a crash in the app's own process. The app serves this page,
// PDF.js and the document from its own `wbpdf:` scheme (PDFViewerSchemeHandler); the page fetches
// nothing else, and its Content-Security-Policy and a content rule list allow nothing else.
//
// The app keeps the remote: it calls `viewer.show(page, zoomed)`, `viewer.scrollBy(dx, dy)`,
// `viewer.find(id, query)` and `viewer.findStep(id, delta)`, and hears back through the `pdf`
// message handler (`PDFViewer.Message` in BrowserCore): `opened`, `failed`, `shown`, `moved` and
// `reply`.
//
// PDF scripting stays off: the core API runs none, and the app bundles neither PDF.js's scripting
// sandbox nor its QuickJS build (scripts/pdfjs/bundle.mts). CVE-2026-16633 needed it on.

import { AnnotationMode, GlobalWorkerOptions, Util, getDocument } from './pdfjs/build/pdf.min.mjs';
import { ZOOM, fitted, findAll, folded, matchParts, pageText, pictureScale, stepMatch } from './pdf-layout.js';

const here = (path) => new URL(path, location.href).href;
GlobalWorkerOptions.workerSrc = here('pdfjs/build/pdf.worker.min.mjs');

const post = (message) => window.webkit?.messageHandlers?.pdf?.postMessage(message);
const sheet = document.getElementById('sheet');

let pdf = null;
/** What is on screen: the page from 0, whether zoomed, its viewport and its frame. */
let shown = null;
/** Each render takes a ticket; one that a newer render overtook stops and draws nothing. */
let ticket = 0;
let task = null;
/** Each page's text, read once for Find on Page. */
const texts = new Map();
let search = { query: '', length: 0, matches: [], current: -1, ticket: 0 };

async function open() {
  let data;
  try {
    const response = await fetch('document.pdf');
    if (!response.ok) throw new Error(`status ${response.status}`);
    data = new Uint8Array(await response.arrayBuffer());
  } catch (error) {
    post({ type: 'failed', reason: 'invalid', detail: `reading the file: ${error}` });
    return;
  }
  const loading = getDocument({
    data,
    cMapUrl: here('pdfjs/cmaps/'),
    cMapPacked: true,
    standardFontDataUrl: here('pdfjs/standard_fonts/'),
    wasmUrl: here('pdfjs/wasm/'),
    iccUrl: here('pdfjs/iccs/'),
    enableXfa: false,
    // Gone from PDF.js since 4.2.67, which left no eval to turn off; kept off for any build that
    // still reads it.
    isEvalSupported: false,
  });
  // A file that needs a password to open: the TV has no way to type one here.
  loading.onPassword = () => {
    post({ type: 'failed', reason: 'locked', detail: 'password' });
    loading.destroy();
  };
  try {
    pdf = await loading.promise;
  } catch (error) {
    const reason = error?.name === 'PasswordException' ? 'locked' : 'invalid';
    post({ type: 'failed', reason, detail: `${error?.name ?? 'Error'}: ${error?.message ?? error}` });
    return;
  }
  if (pdf.numPages < 1) {
    post({ type: 'failed', reason: 'invalid', detail: 'no pages' });
    return;
  }
  let title = null;
  try {
    const metadata = await pdf.getMetadata();
    title = typeof metadata?.info?.Title === 'string' ? metadata.info.Title : null;
  } catch {
    // No information dictionary: the app names the document by its file or address.
  }
  post({ type: 'opened', pages: pdf.numPages, title });
}

/** Draws page `index` (from 0), fitted, or zoomed with its top in view. */
async function show(index, zoomed) {
  if (!pdf || index < 0 || index >= pdf.numPages) return;
  const mine = ++ticket;
  task?.cancel();
  task = null;
  let page;
  try {
    page = await pdf.getPage(index + 1);
  } catch (error) {
    if (mine === ticket) post({ type: 'shown', page: index, failed: `${error?.name ?? 'Error'}` });
    return;
  }
  if (mine !== ticket) return;
  // PDF.js's viewport is the page as shown: its crop box turned by its /Rotate.
  const natural = page.getViewport({ scale: 1 });
  const size = fitted(natural, { width: innerWidth, height: innerHeight }, zoomed ? ZOOM : 1);
  if (size.width <= 0) return;
  const pixels = pictureScale(size, devicePixelRatio);
  const viewport = page.getViewport({ scale: (size.width / natural.width) * pixels });
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(viewport.width));
  canvas.height = Math.max(1, Math.round(viewport.height));
  canvas.style.width = `${size.width}px`;
  canvas.style.height = `${size.height}px`;
  // A page is paper: white under whatever it draws, as other readers show it.
  task = page.render({ canvas, viewport, background: 'white', annotationMode: AnnotationMode.ENABLE });
  try {
    await task.promise;
  } catch (error) {
    if (error?.name === 'RenderingCancelledException' || mine !== ticket) return;
    post({ type: 'shown', page: index, failed: `${error?.name ?? 'Error'}` });
    return;
  }
  if (mine !== ticket) return;
  task = null;
  const frame = document.createElement('div');
  frame.className = 'page';
  frame.style.width = canvas.style.width;
  frame.style.height = canvas.style.height;
  frame.append(canvas);
  // The page being replaced gives its canvas memory back at once rather than at collection.
  for (const old of sheet.querySelectorAll('canvas')) old.width = old.height = 0;
  sheet.replaceChildren(frame);
  shown = { index, zoomed, page, viewport: page.getViewport({ scale: size.width / natural.width }), frame };
  const match = search.matches[search.current];
  await highlight(match?.page === index ? match : null);
  if (zoomed) {
    scrollTo((document.documentElement.scrollWidth - innerWidth) / 2, 0);
  } else {
    scrollTo(0, 0);
  }
  post({ type: 'shown', page: index });
}

/** A press of the touch surface moves the zoomed page as a finger moves paper. */
function scrollBy(dx, dy) {
  window.scrollBy(dx, dy);
}

// MARK: Find on Page

async function textOf(index) {
  if (!texts.has(index)) {
    const page = await pdf.getPage(index + 1);
    const content = await page.getTextContent();
    texts.set(index, pageText(content.items));
  }
  return texts.get(index);
}

/** Counts the matches in the whole document; the next `findStep(1)` goes to the first one at or
 * after the page on screen. */
async function find(query) {
  const mine = ++search.ticket;
  search = { query, length: folded(query.trim()).length, matches: [], current: -1, ticket: mine };
  if (!pdf || search.length === 0) {
    await highlight(null);
    return 0;
  }
  const matches = [];
  for (let index = 0; index < pdf.numPages; index++) {
    let text;
    try {
      text = await textOf(index);
    } catch {
      continue;
    }
    if (search.ticket !== mine) return 0;
    for (const start of findAll(text.text, query)) matches.push({ page: index, start });
  }
  search.matches = matches;
  const from = matches.findIndex((match) => match.page >= (shown?.index ?? 0));
  search.current = (from === -1 ? 0 : from) - 1;
  if (matches.length === 0) await highlight(null);
  return matches.length;
}

/** Goes to the next match (1) or the previous one (-1), on its page; answers "current/total". */
async function findStep(delta) {
  const total = search.matches.length;
  if (total === 0) return '0/0';
  search.current = stepMatch(search.current, total, delta);
  const match = search.matches[search.current];
  if (shown?.index === match.page) {
    await highlight(match);
  } else {
    // The app keeps the page number; it hears of this move, and of no page its own presses chose.
    post({ type: 'moved', page: match.page });
    await show(match.page, shown?.zoomed ?? false);
  }
  return `${search.current + 1}/${total}`;
}

/** Marks the matches on the page on screen; `current` gets the stronger mark and is scrolled to. */
async function highlight(current) {
  if (!shown) return;
  shown.frame.querySelectorAll('.match').forEach((mark) => mark.remove());
  if (search.length === 0 || !search.matches.some((match) => match.page === shown.index)) return;
  const { spans } = await textOf(shown.index);
  let currentMark = null;
  for (const match of search.matches) {
    if (match.page !== shown.index) continue;
    for (const part of matchParts(spans, match.start, search.length)) {
      const box = Util.transform(shown.viewport.transform, part.item.transform);
      const height = Math.hypot(box[2], box[3]);
      const width = part.item.width * shown.viewport.scale;
      const mark = document.createElement('div');
      mark.className = match === current ? 'match current' : 'match';
      mark.style.left = `${box[4] + width * part.from}px`;
      mark.style.top = `${box[5] - height}px`;
      mark.style.width = `${Math.max(2, width * (part.to - part.from))}px`;
      mark.style.height = `${height * 1.2}px`;
      shown.frame.append(mark);
      if (match === current) currentMark ??= mark;
    }
  }
  currentMark?.scrollIntoView({ block: 'center', inline: 'center' });
}

/** Runs one of the app's calls and sends its answer back under `id`, as text (the app reads a
 * reply's value as a string). */
function answer(id, work) {
  Promise.resolve(work).then(
    (value) => post({ type: 'reply', id, value: value == null ? null : String(value) }),
    () => post({ type: 'reply', id, value: null }),
  );
}

window.viewer = {
  show: (index, zoomed) => void show(index, zoomed),
  scrollBy,
  find: (id, query) => answer(id, find(String(query))),
  findStep: (id, delta) => answer(id, findStep(delta)),
};

open();
