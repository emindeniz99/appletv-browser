// What the phone's end-to-end checks do in the panel page, shared by e2e-secure.mts and the check
// modules it runs. A lookup that finds nothing fails the check that needed it and never ends the
// suite: on 2026-11-15 one missing `#addOnStatusClose` threw out of checkAddOns and every check
// after it went unrun (docs/bugs/2026-11-15-e2e-secure-add-ons-stops-suite.md).

/** The panel page as the checks drive it (the WKWebView of wk-page.swift). */
export interface PanelPage {
  run(js: string): Promise<any>;
  until(js: string, ms?: number): Promise<number | null>;
}

export type Check = (name: string, ok: boolean, detail?: string | number) => void;

/** The element `s` outside a closing dialog (a closed dialog stays in the page while its exit
 *  animation waits, marked `data-exiting`), defined in the page when a check has not done it. The
 *  one definition: every group that calls `$live(` runs `defineLive` first, so `--only` can run any
 *  group without the one that used to define it (e2e-live.test.mts holds every script to it). */
export const LIVE = "window.$live = window.$live || ((s) => [...document.querySelectorAll(s)].find((e) => !e.closest('[data-exiting]')) || null);";

/** Defines `$live` in the panel page (see LIVE). */
export async function defineLive(page: PanelPage): Promise<void> {
  await page.run(`${LIVE} return true;`);
}

/** Clicks `selector` once it is in the page and enabled, waiting up to `ms`. A button the panel
 *  enables on a state change (Install once the address field has text) ignores a click that comes
 *  before that render; a click is not sent to it disabled. Returns false, and says so, when the
 *  element never came or stayed disabled: the check that needed the click then fails on its own. */
export async function click(page: PanelPage, selector: string, ms = 5000): Promise<boolean> {
  const live = `$live(${JSON.stringify(selector)})`;
  await page.run(`${LIVE} return true;`);
  if ((await page.until(`${live} && !${live}.disabled && ${live}.dataset.disabled === undefined`, ms)) === null) {
    const there = await page.run(`return !!${live};`).catch(() => false);
    console.log(`MISSING  ${selector} ${there ? 'stayed disabled' : 'is not in the panel'}: not clicked`);
    return false;
  }
  return (await page.run(`const el = ${live}; if (!el) return false; el.click(); return true;`)) === true;
}

/** Types `text` into the input or text area `selector` as React sees typing (the value setter, then
 *  an `input` event). Returns false, and says so, when the field is not there. */
export async function typeInto(page: PanelPage, selector: string, text: string, ms = 5000): Promise<boolean> {
  const live = `$live(${JSON.stringify(selector)})`;
  await page.run(`${LIVE} return true;`);
  if ((await page.until(live, ms)) === null) {
    console.log(`MISSING  ${selector} is not in the panel: nothing typed`);
    return false;
  }
  return (await page.run(`const el = ${live}; if (!el) return false;
    const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, ${JSON.stringify(text)});
    el.dispatchEvent(new Event('input', { bubbles: true })); await new Promise((done) => setTimeout(done, 100)); return true;`)) === true;
}

/** Runs one group of checks. An error out of it (a page script that threw, a lookup the group did
 *  not guard) becomes one failed check naming the group and the error, and the suite goes on with
 *  the next group instead of ending there. */
export async function group(check: Check, name: string, run: () => Promise<void>): Promise<void> {
  try {
    await run();
  } catch (error) {
    check(`${name}: stopped by an error; its later checks did not run`, false,
      error instanceof Error ? error.message : String(error));
  }
}
