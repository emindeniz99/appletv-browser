import { expect, test } from 'bun:test';
import { leftBehind } from './e2e-tabs.mts';

// The cleanup closes what this returns on a TV that may be the owner's: a tab that was open when
// the run started must never be in it, whatever the run did to it.
test('only the tabs that were not open at the start are left behind', () => {
  const start = ['a', 'b', 'c'];
  expect(leftBehind(start, [{ id: 'a' }, { id: 'x' }, { id: 'b' }, { id: 'c' }, { id: 'y' }])).toEqual(['x', 'y']);
  // A start tab the run closed is not brought back, and is not listed either.
  expect(leftBehind(start, [{ id: 'a' }, { id: 'x' }])).toEqual(['x']);
  expect(leftBehind(start, [{ id: 'c' }, { id: 'b' }, { id: 'a' }])).toEqual([]);
});
