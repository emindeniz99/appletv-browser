import { expect, test } from 'bun:test';
import { ownedProfile, unlockLaunches } from './e2e-secure-cleanup.mts';

// The cleanup deletes profiles on a TV that may be the owner's or another test's. Only what a run
// of e2e-secure makes may go: a wrong match here costs someone their profile.
test('the profiles a run of e2e-secure makes are owned, and the one it locks is known', () => {
  expect(ownedProfile({ id: 'e2e5ec00', name: 'Test e2e5ec00' })).toEqual({ locked: true });
  expect(ownedProfile({ id: 'e2eb4c00', name: 'Test e2eb4c00' })).toEqual({ locked: false });
  expect(ownedProfile({ id: 'e2ede1e0', name: 'Test e2ede1e0' })).toEqual({ locked: false });
  expect(ownedProfile({ id: '0a1b2c3d', name: 'E2E 503834 b' })).toEqual({ locked: false });
});

test('the owner\'s and the UI tests\' profiles are never owned, whatever they are called', () => {
  expect(ownedProfile({ id: 'default', name: 'Me' })).toBeUndefined();
  expect(ownedProfile({ id: '0a1b2c3d', name: 'Work' })).toBeUndefined();
  // A UI test's profile (`Test <id>` with another id).
  expect(ownedProfile({ id: '12345678', name: 'Test 12345678' })).toBeUndefined();
  // The id of a test profile, renamed by someone else: not ours any more.
  expect(ownedProfile({ id: 'e2e5ec00', name: 'Holiday' })).toBeUndefined();
});

// The run locks Test e2e5ec00 with the PIN 1234 and then the pattern U L D R U: the cleanup typed
// 1234 and was refused (docs/bugs/2026-11-15-e2e-cleanup-profile-pin-refused.md). It now types
// nothing: a launch into the profile with `-WBProfilePIN none` takes off whichever lock is there.
test('a locked test profile is opened with its lock removed, then the default profile, before deleting', () => {
  const left = [
    { id: 'default', name: 'Me' }, { id: 'e2e5ec00', name: 'Test e2e5ec00' }, { id: 'e2eb4c00', name: 'Test e2eb4c00' },
  ];
  expect(unlockLaunches(left)).toEqual([
    ['-WBProfile', 'e2e5ec00', '-WBProfilePIN', 'none'],
    ['-WBProfile', 'default', '-WBProfilePIN', 'none'],
  ]);
  // Nothing locked, nothing extra to launch.
  expect(unlockLaunches([{ id: 'default', name: 'Me' }, { id: 'e2eb4c00', name: 'Test e2eb4c00' }])).toEqual([]);
  // Someone else's profile with the test id's number but another name is never opened.
  expect(unlockLaunches([{ id: 'e2e5ec00', name: 'Holiday' }])).toEqual([]);
});
