// This phone's path and round trip (C43), run by e2e-secure.mts over both transports: "Home network
// · 7 ms" over the TV's own WebSocket, "Protected connection · 7 ms" over the secure transport. The
// number comes from the keepalive's probe, which the TV sends straight back; the line never shows
// an address of the TV. Elements are found by ids and icons, never by their words.

import type { LibraryPage } from './e2e-library.mts';

type Check = (name: string, ok: boolean, detail?: string | number) => void;

/** This phone shows the path and the round trip, "Home network · 7 ms" or "Protected connection ·
 *  7 ms", timed with the keepalive's probe, and no address of the TV. */
export async function checkRoundTrip({ page, check, secure }: { page: LibraryPage; check: Check; secure: boolean }): Promise<void> {
  await page.run("document.querySelector('#status .who').click(); return true;");
  const shown = await page.until("/\\d+\\s*\\S*$/.test((document.getElementById('roundTrip') || {}).textContent || '')", 8000);
  const text = String(await page.run("return (document.getElementById('roundTrip') || {}).textContent || '';"));
  const path = String(await page.run(`return (document.querySelector('#phoneSheet .banner b') || {}).textContent || '';`));
  const host = String(await page.run('return location.hostname;'));
  check(`This phone shows the path and a round trip (${secure ? 'secure transport' : 'WebSocket'})`,
    shown !== null && !!path && text.startsWith(`${path} · `) && !text.includes(host) && !/\d+\.\d+\.\d+\.\d+/.test(text), text);
  await page.run("[...document.querySelectorAll('#phoneSheet button')].find((b) => b.querySelector('.lucide-x')).click(); return true;");
  await page.until("!document.getElementById('phoneSheet')", 3000);
}
