import { expect, test } from 'bun:test';
import { ownedProfilePIN } from './e2e-secure-cleanup.mts';

// The cleanup deletes profiles on a TV that may be the owner's or another test's. Only what a run
// of e2e-secure makes may go: a wrong match here costs someone their profile.
test('the profiles a run of e2e-secure makes are owned, with the PIN it gave them', () => {
  expect(ownedProfilePIN({ id: 'e2e5ec00', name: 'Test e2e5ec00' })).toBe('1234');
  expect(ownedProfilePIN({ id: 'e2eb4c00', name: 'Test e2eb4c00' })).toBeNull();
  expect(ownedProfilePIN({ id: 'e2ede1e0', name: 'Test e2ede1e0' })).toBeNull();
  expect(ownedProfilePIN({ id: '0a1b2c3d', name: 'E2E 503834 b' })).toBeNull();
});

test('the owner\'s and the UI tests\' profiles are never owned, whatever they are called', () => {
  expect(ownedProfilePIN({ id: 'default', name: 'Me' })).toBeUndefined();
  expect(ownedProfilePIN({ id: '0a1b2c3d', name: 'Work' })).toBeUndefined();
  // A UI test's profile (`Test <id>` with another id).
  expect(ownedProfilePIN({ id: '12345678', name: 'Test 12345678' })).toBeUndefined();
  // The id of a test profile, renamed by someone else: not ours any more.
  expect(ownedProfilePIN({ id: 'e2e5ec00', name: 'Holiday' })).toBeUndefined();
});
