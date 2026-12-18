// How the phone's editors send and show an edit (Packages/BrowserCore/PhonePanel/src/edits.ts). An
// Edit opened from the phone's copy of the bookmarks, before the TV's list came back, sent the old
// name and address with the new switch, and the TV wrote them over the edit just made
// (docs/bugs/2026-12-18-phone-edit-sends-stale-bookmark.md).

import { expect, test } from 'bun:test';
import { changed, OWN_EDIT_LIFETIME, OwnEdits } from '../../Packages/BrowserCore/PhonePanel/src/edits.ts';

interface Mark { id: string; title: string; url: string; app: boolean }

const a: Mark = { id: 'a', title: 'Lib A', url: 'https://a.example/', app: false };
const b: Mark = { id: 'b', title: 'Lib B', url: 'https://b.example/', app: false };

function edits() {
  let now = 0;
  const own = new OwnEdits<Mark>((mark) => mark.id, () => now);
  return { own, later: (ms: number) => { now += ms; } };
}

test('an edit names only the fields that differ from what the editor opened with', () => {
  expect(changed({ title: 'Lib A', url: 'https://a.example/', app: false }, { title: 'Lib A', url: 'https://a.example/', app: true }))
    .toEqual({ app: true });
  expect(changed({ title: 'Lib A', url: 'x' }, { title: 'Lib A', url: 'x' })).toEqual({});
  // An empty title is a change: the TV then names the bookmark after its site.
  expect(changed({ title: 'Lib A' }, { title: '' })).toEqual({ title: '' });
});

test('own edit shows at once, and over an answer the TV sent before it read the edit', () => {
  const { own } = edits();
  own.put(a, { title: 'Lib C', url: 'https://c.example/' });
  expect(own.over([a, b])).toEqual([{ ...a, title: 'Lib C', url: 'https://c.example/' }, b]);
  // The TV's next answer can still be the old list: the edit stays on top of it.
  expect(own.over([a, b])[0].title).toBe('Lib C');
});

test('once the TV shows the edit, the TV\'s copy wins, tidied as the TV keeps it', () => {
  const { own } = edits();
  own.put(a, { url: 'c.example' });
  expect(own.over([{ ...a, url: 'https://c.example/' }])[0].url).toBe('https://c.example/');
  // A later list from before the edit no longer brings the typed address back: the edit is done.
  expect(own.over([a])[0].url).toBe('https://a.example/');
});

test('another phone\'s change to the field wins over an own edit the TV never showed', () => {
  const { own } = edits();
  own.put(a, { title: 'Mine' });
  expect(own.over([{ ...a, title: 'Theirs' }])[0].title).toBe('Theirs');
});

test('two edits of one field in a row: the first one\'s answer does not show its value over the second', () => {
  const { own } = edits();
  own.put(a, { app: true });
  own.put({ ...a, app: true }, { app: false });
  // The TV applied the first edit and not yet the second: the phone still shows the second.
  expect(own.over([{ ...a, app: true }])[0].app).toBe(false);
  expect(own.over([a])[0].app).toBe(false);
});

test('an edit of one field leaves the others to the TV', () => {
  const { own } = edits();
  own.put(a, { app: true });
  expect(own.over([{ ...a, title: 'Renamed on the TV' }])[0]).toEqual({ ...a, title: 'Renamed on the TV', app: true });
});

test('an edit the TV never shows ends: refused (clear), lost on the way (lifetime), or its record gone', () => {
  const refused = edits();
  refused.own.put(a, { url: 'https://b.example/' });
  refused.own.clear();
  expect(refused.own.over([a, b])[0]).toEqual(a);

  const lost = edits();
  lost.own.put(a, { title: 'Lost' });
  lost.later(OWN_EDIT_LIFETIME + 1);
  expect(lost.own.over([a])[0]).toEqual(a);

  const gone = edits();
  gone.own.put(a, { title: 'Gone' });
  expect(gone.own.over([b])).toEqual([b]);
  // The same id back again later is a new record: the old edit does not return with it.
  expect(gone.own.over([a])[0]).toEqual(a);
});
