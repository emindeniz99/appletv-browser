// The address field's end-to-end check (docs/remote.md, The panel: Type), run by e2e-secure.mts over
// the secure transport. The page is the phone; the watcher opens a page on the TV and reads back
// what the phone's Open loaded. As Safari's address bar on the iPhone: the field names the TV's
// site while it waits, a tap puts the page's whole address in it, selected, and an edited address
// sent with Open loads in the tab on screen. Over a private tab the TV sends no address, and the
// field starts empty. Elements are found by ids and icons, never by their words.

import type { LibraryPage, LibraryWatcher } from './e2e-library.mts';

export async function checkEditAddress({ page, watcher, check, origin }: {
  page: LibraryPage; watcher: LibraryWatcher; origin: string;
  check: (name: string, ok: boolean, detail?: string | number) => void;
}): Promise<void> {
  const stamp = Date.now();
  const onTV = `${origin}/?address-${stamp}`;
  const edited = `${origin}/?address-${stamp}-edited`;
  watcher.send({ t: 'open', text: onTV, newTab: true });
  const opened = await watcher.until((s) => s.page?.url === onTV);
  const tvTab = opened?.tabs?.find((tab) => tab.active)?.id;

  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-keyboard')).click(); return true;");
  const field = "document.getElementById('openText')";
  await page.until(field, 5000);
  const waits = await page.until(`${field}.placeholder === ${JSON.stringify(new URL(onTV).host)} && !${field}.value`, 8000);
  check('Type: the empty address field names the site on the TV, as Safari\'s bar does', waits !== null,
    await page.run(`return ${field}.placeholder + ' | ' + ${field}.value;`));

  await page.run(`${field}.focus(); return true;`);
  const filled = await page.until(`${field}.value === ${JSON.stringify(onTV)}`, 3000);
  const selection = await page.run(`const f = ${field}; return [f.selectionStart, f.selectionEnd, f.value.length];`);
  check('a tap in the field puts the page\'s whole address in it, selected, so typing replaces it',
    filled !== null && selection[0] === 0 && selection[1] === selection[2], JSON.stringify(selection));

  await page.run(`const input = ${field};
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, ${JSON.stringify(edited)});
    input.dispatchEvent(new Event('input', { bubbles: true }));
    await new Promise((done) => setTimeout(done, 100));
    input.form.querySelector('button[type=submit]').click(); return true;`);
  const loaded = await watcher.until((s) => s.page?.url === edited, 10000);
  check('the edited address, sent with Open, loads in the tab on screen on the TV',
    !!loaded && loaded.tabs?.find((tab) => tab.active)?.id === tvTab,
    `${watcher.state?.page?.url} · tab ${watcher.state?.tabs?.find((tab) => tab.active)?.id === tvTab ? 'same' : 'other'}`);
  check('after sending, the field is empty again', (await page.until(`!${field}.value`, 3000)) !== null);

  // Over a private tab the TV sends no page (RemoteState.make), and the field has nothing to fill.
  // The panel is handed that state as the TV would send it, then the real one again. The TV is
  // still sending states for the load Open just made (its title, its icon), and one of those
  // replaced the handed one before the focus once, which filled the field with the edited address
  // (docs/bugs/2026-11-16-e2e-address-private-state-replaced.md). So until the check is over, every
  // state the TV sends reaches the panel as a private tab's, and the last real one is kept.
  const real = watcher.state;
  const asPrivate = `(m) => ({ ...m, page: null, site: m.site ? { ...m.site, isPrivate: true, name: null } : null })`;
  await page.run(`${field}.blur();
    const panel = tvRemote.onmessage, asPrivate = ${asPrivate};
    window.wbAddressCheck = { panel, last: null };
    tvRemote.onmessage = (m) => {
      if (m.t !== 'state') return panel(m);
      window.wbAddressCheck.last = m;
      panel(asPrivate(m));
    };
    panel(asPrivate(${JSON.stringify({ ...real, t: 'state' })}));
    return true;`);
  const host = JSON.stringify(new URL(onTV).host);
  const hidden = await page.until(`!${field}.placeholder.includes(${host})`, 3000);
  await page.run(`${field}.focus(); await new Promise((done) => setTimeout(done, 100)); return true;`);
  const value = await page.run(`return ${field}.value;`);
  check('over a private tab the field starts empty: the phone never gets its address',
    hidden !== null && value === '', `${await page.run(`return ${field}.placeholder;`)} | ${value}`);
  await page.run(`${field}.blur();
    const { panel, last } = window.wbAddressCheck;
    tvRemote.onmessage = panel;
    panel(last ?? ${JSON.stringify({ ...real, t: 'state' })});
    delete window.wbAddressCheck;
    return true;`);

  if (tvTab) watcher.send({ t: 'tab', op: 'close', id: tvTab });
  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
}
