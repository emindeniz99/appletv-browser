// The panel on a computer (C39), run by e2e-secure.mts. The page is a WKWebView on the Mac, so it
// is a computer: its main pointer hovers and is precise, as a Mac's Safari reports. The checks count what the panel sends by wrapping tvRemote.send, and read
// the TV's state from the watcher. Elements are found by ids and icons, never by their words.
//
// The page's window is hidden (wk-page.swift) and may run no animation frames, so the checks do not
// wait for one: a click sends what waits first. The budget that
// holds moves and scrolls to 100 a second is checked under Bun (motion.test.mts). Pointer Lock
// needs a real person's press, so the captured state is played: `document.pointerLockElement`
// answers the pad and a `pointerlockchange` follows, which is all the panel reads.

import type { LibraryPage, LibraryWatcher } from './e2e-library.mts';

type Check = (name: string, ok: boolean, detail?: string | number) => void;

/** Wraps tvRemote.send for the length of `body` (page script) and returns what went out, but for the
 *  keep-alive (`k`), which the panel's own timer can send at any moment. */
const counting = (body: string) => `
  const sent = []; const original = tvRemote.send;
  tvRemote.send = (m) => { sent.push(m); return original.call(tvRemote, m); };
  try {
    const el = document.getElementById('surface'); const r = el.getBoundingClientRect();
    const x = r.left + 40, y = r.top + r.height / 2;
    const at = (type, dx, init = {}) => el.dispatchEvent(new MouseEvent(type,
      { bubbles: true, clientX: x + dx, clientY: y, ...init }));
    const wait = (ms) => new Promise((done) => setTimeout(done, ms));
    ${body}
    await wait(300);
  } finally {
    tvRemote.send = original;
  }
  return sent.filter((m) => m.t !== 'k').map((m) => ({ t: m.t, dx: m.dx, dy: m.dy }));`;

const total = (sent: { t: string; dx?: number; dy?: number }[], t: string) =>
  sent.filter((m) => m.t === t).reduce((sum, m) => ({ dx: sum.dx + (m.dx ?? 0), dy: sum.dy + (m.dy ?? 0) }), { dx: 0, dy: 0 });

export async function checkMouseMode({ page, watcher, check, origin }: {
  page: LibraryPage; watcher: LibraryWatcher; check: Check; origin: string;
}): Promise<void> {
  // A page on the TV puts the trackpad up; the start page shows the screen list instead.
  watcher.send({ t: 'open', text: `${origin}/?mouse-${Date.now()}` });
  // Pointer is the mode bar's first tab.
  await page.run("document.querySelector('[role=tab]').click(); return true;");
  const pad = await page.until("document.getElementById('surface') && document.getElementById('captureMouse')", 10000);
  const facts = await page.run(`return { mouse: matchMedia('(hover: hover) and (pointer: fine)').matches,
    pad: !!document.getElementById('surface'), capture: !!document.getElementById('captureMouse') };`);
  check('on a computer, the trackpad offers Capture Mouse', pad !== null, JSON.stringify(facts));
  if (pad === null) return;
  const speed = Number(await page.run("return Number(localStorage.getItem('tvremote.speed')) || 2.5;"));

  // Hover, no button: five moves of 20 px, then a click, whose flush sends what the hover queued.
  const hover = await page.run(counting(`
    for (let i = 0; i <= 5; i++) { at('mousemove', i * 20); await wait(30); }
    at('mousedown', 100, { buttons: 1 }); at('mouseup', 100);`));
  const moved = total(hover, 'm');
  const firstClick = hover.findIndex((m: { t: string }) => m.t === 'c');
  check('hover over the pad moves the TV\'s pointer by the mouse\'s travel, before the click that follows',
    Math.abs(moved.dx - 100 * speed) <= 1 && moved.dy === 0 && firstClick > 0
      && hover.slice(0, firstClick).every((m: { t: string }) => m.t === 'm'),
    JSON.stringify(hover));

  // A press held 400 ms without moving: a click on a computer (a finger's must be under 200 ms).
  const held = await page.run(counting(`at('mousedown', 0, { buttons: 1 }); await wait(400); at('mouseup', 0);`));
  check('a mouse press held 400 ms without moving clicks once', held.filter((m: { t: string }) => m.t === 'c').length === 1,
    JSON.stringify(held));

  // Hover over the scroll strip moves nothing.
  const onStrip = await page.run(`
    const sent = []; const original = tvRemote.send;
    tvRemote.send = (m) => { sent.push(m.t); return original.call(tvRemote, m); };
    const strip = document.getElementById('scrollStrip'); const r = strip.getBoundingClientRect();
    for (let i = 0; i <= 5; i++) {
      strip.dispatchEvent(new MouseEvent('mousemove', { bubbles: true, clientX: r.left + 20, clientY: r.top + 20 + i * 20 }));
    }
    window.dispatchEvent(new MouseEvent('mouseup', { bubbles: true }));
    await new Promise((done) => setTimeout(done, 300));
    tvRemote.send = original; return sent;`);
  check('hover over the scroll strip never moves the pointer', !onStrip.includes('m'), JSON.stringify(onStrip));

  // The wheel scrolls, in points; a wheel counting lines (Firefox's) scrolls as far.
  const wheel = await page.run(counting(`
    el.dispatchEvent(new WheelEvent('wheel', { bubbles: true, cancelable: true, deltaY: 120, clientX: x, clientY: y }));
    el.dispatchEvent(new WheelEvent('wheel', { bubbles: true, cancelable: true, deltaY: 3, deltaMode: 1, clientX: x, clientY: y }));
    at('mousedown', 0, { buttons: 1 }); at('mouseup', 0);`));
  check('the wheel scrolls the page: 120 points, then 3 lines as 48', total(wheel, 's').dy === 168, JSON.stringify(wheel));

  // Captured: the movement of each event moves the pointer, the page's own pointer stays put, and
  // the pad says how to let go; Capture Mouse is gone until Esc.
  const captured = await page.run(`
    const el = document.getElementById('surface');
    const hintBefore = document.getElementById('padHint').textContent;
    Object.defineProperty(document, 'pointerLockElement', { configurable: true, get: () => el });
    document.dispatchEvent(new Event('pointerlockchange'));
    await new Promise((done) => setTimeout(done, 200));
    const sent = []; const original = tvRemote.send;
    tvRemote.send = (m) => { sent.push({ t: m.t, dx: m.dx, dy: m.dy }); return original.call(tvRemote, m); };
    const r = el.getBoundingClientRect();
    for (let i = 0; i < 3; i++) {
      el.dispatchEvent(new MouseEvent('mousemove', { bubbles: true, clientX: r.left + 5, clientY: r.top + 5, movementX: 30, movementY: -10 }));
    }
    el.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, clientX: r.left + 5, clientY: r.top + 5, buttons: 1 }));
    el.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, clientX: r.left + 5, clientY: r.top + 5 }));
    await new Promise((done) => setTimeout(done, 300));
    tvRemote.send = original;
    const state = { sent, button: !!document.getElementById('captureMouse'),
      captured: el.classList.contains('captured'), hintBefore,
      hint: document.getElementById('padHint').textContent };
    delete document.pointerLockElement;
    document.dispatchEvent(new Event('pointerlockchange'));
    await new Promise((done) => setTimeout(done, 200));
    state.after = !!document.getElementById('captureMouse');
    return state;`);
  const lockMoved = total(captured.sent, 'm');
  check('captured, each move\'s own movement moves the pointer, and a press still clicks',
    Math.abs(lockMoved.dx - 90 * speed) <= 1 && Math.abs(lockMoved.dy + 30 * speed) <= 1
      && captured.sent.some((m: { t: string }) => m.t === 'c'),
    JSON.stringify(captured.sent));
  check('captured, the pad says how to let go and hides Capture Mouse; released, it comes back',
    captured.captured && !captured.button && !!captured.hint && captured.hint !== captured.hintBefore && captured.after, JSON.stringify(captured));
}
