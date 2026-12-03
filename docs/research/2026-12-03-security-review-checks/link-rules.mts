// What the loader keeps for a link (Packages/BrowserCore/Loader/src/pairing.ts), for
// docs/audits/2026-12-03-review-since-1116.md, findings M2 and L1. Run: run.sh.
import { fromLink, isAnotherTV, FRESH_CERTS, type Pairing } from '../../../Packages/BrowserCore/Loader/src/pairing.ts';

const now = Date.now();
// Stand-ins for base64url SHA-256 hashes: A in use, B next, X the attacker's.
const A = 'A'.repeat(43), B = 'B'.repeat(43), X = 'X'.repeat(43);
const held: Pairing = {
  host: 'tv.local', web: 47801, port: 47801, certs: [A, B], certsAt: now - 1000, secret: 'credential', enrolled: true, used: now,
};
const link = (certs: string[], extra: Partial<Pairing> = {}): Pairing =>
  ({ host: 'tv.local', web: 47801, port: 47801, certs, secret: 'code', used: now, ...extra });

const narrowed = fromLink(link([B]), held, now);
console.log('1. fresh record, link names only the next hash: pinned', narrowed.certs.length === 1 && narrowed.certs[0] === B ? 'next only' : narrowed.certs);
console.log('2. the real code scanned after that: pinned', fromLink(link([A, B]), narrowed, now).certs.length === 1 ? 'next only, still' : 'both again');
const stale = { ...held, certsAt: now - FRESH_CERTS - 1 };
console.log('3. stale record takes the link\'s hash:', fromLink(link([X]), stale, now).certs[0] === X);
console.log('4. stale record takes five hashes from a link:', fromLink(link([A, X, X, X, X]), stale, now).certs.length === 5);
const confirmedByFake = { ...held, certs: [X], certsAt: now };
console.log('5. record a fake TV\'s hello filled, then the real code: pinned', fromLink(link([A, B]), confirmedByFake, now).certs[0] === X ? 'the fake\'s hash, still' : 'the TV\'s');
console.log('6. same host on another web port asks first:', isAnotherTV(link([X], { web: 47802 }), [held]));
