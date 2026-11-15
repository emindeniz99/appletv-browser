import { expect, test } from 'bun:test';
import { click, group, typeInto, type PanelPage } from './e2e-panel.mts';

// A panel page whose answers the test sets: `found` says whether $live finds the element and
// `enabledAfter` after how many looks it is enabled. It records the scripts that would click.
function fakePage({ found, enabledAfter = 0 }: { found: boolean; enabledAfter?: number }) {
  let looks = 0;
  const clicked: string[] = [];
  const page: PanelPage = {
    async run(js: string) {
      if (js.includes('.click()')) {
        if (!found) throw new Error("TypeError: null is not an object (evaluating '$live(...).click')");
        clicked.push(js);
        return true;
      }
      if (js.includes('dispatchEvent')) return found;
      return found;
    },
    async until(js: string) {
      if (!found) return null;
      if (js.includes('.disabled')) return looks++ >= enabledAfter ? 1 : null;
      return 1;
    },
  };
  return { page, clicked };
}

// The 2026-11-15 failure: `#addOnStatusClose` was missing and the click threw, ending e2e-secure.
// A missing element must answer false, so only the check that needed it fails.
test('a click on a missing element answers false instead of throwing', async () => {
  const { page, clicked } = fakePage({ found: false });
  expect(await click(page, '#addOnStatusClose', 10)).toBe(false);
  expect(clicked).toEqual([]);
  expect(await typeInto(page, '#addOnAddress', 'x', 10)).toBe(false);
});

// Install is disabled until the panel has rendered the typed address: a click sent before that
// does nothing, so the click waits for the enabled button instead of a fixed time.
test('a click waits for a disabled button to be enabled, and is not sent while it stays disabled', async () => {
  const later = fakePage({ found: true, enabledAfter: 0 });
  expect(await click(later.page, '#addOnInstall', 10)).toBe(true);
  expect(later.clicked.length).toBe(1);
  const never = fakePage({ found: true, enabledAfter: Number.POSITIVE_INFINITY });
  expect(await click(never.page, '#addOnInstall', 10)).toBe(false);
  expect(never.clicked).toEqual([]);
});

// An error out of one group of checks fails one check and the next group still runs.
test('an error in a group becomes one failed check, and the suite goes on', async () => {
  const results: { name: string; ok: boolean }[] = [];
  const check = (name: string, ok: boolean) => { results.push({ name, ok }); };
  await group(check, 'Add-ons on the phone', async () => {
    check('first', true);
    throw new Error('lookup threw');
  });
  await group(check, 'My Filters on the phone', async () => check('next group', true));
  expect(results).toEqual([
    { name: 'first', ok: true },
    { name: 'Add-ons on the phone: stopped by an error; its later checks did not run', ok: false },
    { name: 'next group', ok: true },
  ]);
});
