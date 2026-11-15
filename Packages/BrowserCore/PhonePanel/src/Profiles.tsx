// Profiles on the phone (docs/remote.md, The panel; docs/design/profiles.md, From the phone): the
// active profile's picture in the status pill, the Profiles sheet to switch, and the PIN sheet,
// which opens by itself while the TV shows its PIN pad. The phone never knows which profiles have
// a PIN: a switch is sent the same way for every profile, and the TV answers one with a PIN by
// showing its pad, which the state then carries as a digit count. Digits go one per message.
// Each profile's "…" and Add Profile… open the sheets of ProfileManage.tsx.

import { useState } from 'react';
import { Button } from 'react-aria-components';
import {
  Archive, ArchiveRestore, ArrowDown, ArrowLeft, ArrowRight, ArrowUp, Book, Check, CircleQuestionMark, Delete, EighthNote, Flame, Gamepad2, Heart, Leaf, Moon, PawPrint, Plus, Star, Sun, User, Zap,
  type LucideIcon,
} from 'lucide-react';
import { RowMenu } from './LibraryParts';
import { act } from './profilesData';
import { send, useStore } from './store';
import { t } from './strings';
import type { PinPad, Profile } from './types';
import { Confirm, Sheet } from './ui';

/** The TV's avatar symbols (SF Symbols names, `ProfileAvatar.symbols`, in its order) drawn with
 *  Lucide's. PanelStringsTests holds this list and COLORS to the TV's. */
export const SYMBOLS: Record<string, LucideIcon> = {
  'person.fill': User, 'star.fill': Star, 'heart.fill': Heart, 'leaf.fill': Leaf, 'flame.fill': Flame, 'bolt.fill': Zap,
  'moon.fill': Moon, 'sun.max.fill': Sun, 'pawprint.fill': PawPrint, 'gamecontroller.fill': Gamepad2,
  'music.note': EighthNote, 'book.fill': Book,
};

/** The TV's eight colours (`ProfileAvatar.colors`), in its order. */
export const COLORS = ['#1F5FBF', '#B3261E', '#1B7A3A', '#7E3BB0', '#A04F00', '#00707A', '#A3195B', '#4A4F57'];

/** The TV keeps the default profile and four others (`ProfileList.maxOthers`). */
export const MAX_PROFILES = 5;

/** The TV sends `#rrggbb`; anything else gets Guest's grey rather than reaching the style. */
const colour = (value: string | null | undefined): string => (value && /^#[0-9a-f]{6}$/i.test(value) ? value : '#525252');

/** A profile's picture: its symbol on its colour, round; Guest is a question mark on grey. */
export function Avatar({ profile, size = 28 }: { profile: Profile; size?: number }) {
  const Icon = profile.guest ? CircleQuestionMark : SYMBOLS[profile.symbol ?? ''] ?? User;
  return (
    <span className="avatar" aria-hidden="true"
      style={{ width: size, height: size, background: profile.guest ? '#525252' : colour(profile.color) }}>
      <Icon />
    </span>
  );
}

// ---- Profiles -------------------------------------------------------------------------------

export function ProfilesSheet({ isOpen, onClose, onBackup, onRestore, onEdit, onCopy }: {
  isOpen: boolean; onClose: () => void; onBackup?: () => void; onRestore?: () => void;
  /** Edit a profile, or (null) add one (ProfileManage.tsx). */
  onEdit?: (id: string | null) => void;
  onCopy?: (id: string) => void;
}) {
  const { state } = useStore();
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  const active = state?.profile?.id;
  const profiles = state?.profiles ?? [];
  // Guest manages nothing (the TV hides Settings > Profiles there too), and nothing manages Guest.
  const manages = !!onEdit && !!onCopy && !state?.profile?.guest;
  const real = profiles.filter((profile) => !profile.guest);
  return (
    <Sheet title={t('profiles')} isOpen={isOpen} onClose={onClose} id="profilesSheet">
      {profiles.length === 0 ? <p className="muted">{t('noProfiles')}</p> : (
        <ul className="list" aria-label={t('profiles')}>
          {profiles.map((profile) => {
            const current = profile.id === active;
            return (
              <li key={profile.id} className={manages && !profile.guest ? 'profile-row' : undefined}>
                <Button className={`item glass profile${current ? ' active' : ''}`} data-profile={profile.id}
                  aria-label={current ? t('profileInUse', profile.name) : t('switchTo', profile.name)}
                  onPress={() => {
                    if (!current) send({ t: 'profile', id: profile.id });
                    onClose();
                  }}>
                  <Avatar profile={profile} size={40} />
                  <span className="main">
                    <span className="ellipsis">{profile.name}</span>
                    {profile.guest && <span className="small muted">{t('guestPrivate')}</span>}
                  </span>
                  {current && <Check className="check" aria-hidden />}
                </Button>
                {manages && !profile.guest && (
                  <span data-manage={profile.id}>
                    <RowMenu label={profile.name} items={[
                      { id: 'edit', label: t('profileEditItem'), run: () => onEdit?.(profile.id) },
                      ...(real.length > 1 ? [{ id: 'copy', label: t('profileCopyItem'), run: () => onCopy?.(profile.id) }] : []),
                      ...(profile.id === 'default' ? [] : [{
                        id: 'delete', label: t('profileDeleteItem'), danger: true,
                        run: () => setAsk({
                          title: t('profileDeleteTitle', profile.name),
                          text: `${t('profileDeleteText')}${current ? ` ${t('profileDeleteActive')}` : ''}`,
                          run: () => act({ t: 'prof', op: 'delete', id: profile.id }),
                        }),
                      }]),
                    ]} />
                  </span>
                )}
                {/* Back Up and Restore, under the active profile; Guest keeps nothing (Backup.tsx). */}
                {current && !profile.guest && onBackup && onRestore && (
                  <div className="btns" id="profileBackup">
                    <Button className="btn" id="backupButton" onPress={onBackup}><Archive aria-hidden />{t('backupProfile')}</Button>
                    <Button className="btn" id="restoreButton" onPress={onRestore}><ArchiveRestore aria-hidden />{t('restoreProfile')}</Button>
                  </div>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {manages && (
        <>
          <Button className="btn wide" id="profileAdd" isDisabled={real.length >= MAX_PROFILES} onPress={() => onEdit?.(null)}>
            <Plus aria-hidden />{t('profileAdd')}
          </Button>
          {real.length >= MAX_PROFILES && <p className="tiny muted">{t('profileFull')}</p>}
        </>
      )}
      <p className="small muted">{t('profilesHint')}</p>
      {manages && <p className="tiny muted">{t('profileTVOnly')}</p>}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </Sheet>
  );
}

// ---- The PIN pad ----------------------------------------------------------------------------

/** A PIN's length (`PINVerifier.length` on the TV). */
const LENGTH = 4;

function prompt(pin: PinPad): string {
  const pattern = pin.kind === 'pattern';
  switch (pin.step) {
    case 'new': return t(pattern ? 'patternNew' : 'pinNew');
    case 'confirm': return t(pattern ? 'patternAgain' : 'pinAgain');
    default: return t(pattern ? 'patternEnter' : 'pinEnter', pin.profile);
  }
}

function message(pin: PinPad): string {
  const pattern = pin.kind === 'pattern';
  switch (pin.msg) {
    case 'wrong': return t(pattern ? 'patternWrong' : 'pinWrong');
    case 'mismatch': return t(pattern ? 'patternMismatch' : 'pinMismatch');
    case 'wait': return t('pinWait');
    default: return '';
  }
}

/** A pattern's step, as the TV writes it. */
export type Direction = 'U' | 'D' | 'L' | 'R';

/** What the pad's keys do: by default each sends one `pin` message to the TV's pad. */
export interface PadKeys {
  digit: (digit: number) => void;
  step: (direction: Direction) => void;
  remove: () => void;
  cancel: () => void;
}
const tvPad: PadKeys = {
  digit: (digit) => send({ t: 'pin', digit }),
  step: (dir) => send({ t: 'pin', dir }),
  remove: () => send({ t: 'pin', delete: true }),
  cancel: () => send({ t: 'pin', cancel: true }),
};

/** The dots and keys. `cancel` is the button under the keys. */
export function PinPadBody({ pin, cancel, hint, keys = tvPad }: { pin: PinPad; cancel: string; hint: string; keys?: PadKeys }) {
  const waiting = pin.msg === 'wait';
  const key = (digit: number) => (
    <Button key={digit} className="btn round key pin-key" aria-label={String(digit)} isDisabled={waiting}
      onPress={() => keys.digit(digit)}>{digit}</Button>
  );
  const pattern = pin.kind === 'pattern';
  const length = pattern ? Math.min(Math.max(pin.of ?? 4, 4), 6) : LENGTH;
  const progress = t(pattern ? 'patternProgress' : 'pinProgress', String(pin.digits));
  // A pattern's arrows in a cross, Up on top; nothing on screen says which were pressed.
  const arrow = (dir: Direction, label: string, Icon: LucideIcon, area: string) => (
    <Button key={dir} className="btn round key pin-key" style={{ gridArea: area }} aria-label={label} data-dir={dir}
      isDisabled={waiting} onPress={() => keys.step(dir)}><Icon aria-hidden /></Button>
  );
  return (
    <div className="pin">
      <p className="centered">{prompt(pin)}</p>
      <div className="pin-dots" role="img" aria-label={progress} aria-live="polite">
        {Array.from({ length }, (_, index) => (
          <span key={index} className={`pin-dot${index < pin.digits ? ' on' : ''}`} />
        ))}
      </div>
      <p className="pin-message small" role="status">{message(pin)}</p>
      {pattern ? (
        <div className="pattern-keys" id="patternKeys">
          {arrow('U', t('patternUp'), ArrowUp, 'up')}
          {arrow('L', t('patternLeft'), ArrowLeft, 'left')}
          {arrow('R', t('patternRight'), ArrowRight, 'right')}
          {arrow('D', t('patternDown'), ArrowDown, 'down')}
          <Button className="btn round key pin-key" style={{ gridArea: 'del' }} aria-label={t('patternDelete')}
            isDisabled={!pin.digits} onPress={keys.remove}><Delete aria-hidden /></Button>
        </div>
      ) : (
        <div className="pin-keys">
          {[1, 2, 3, 4, 5, 6, 7, 8, 9].map(key)}
          <span aria-hidden="true" />
          {key(0)}
          <Button className="btn round key pin-key" aria-label={t('pinDelete')} isDisabled={!pin.digits}
            onPress={keys.remove}><Delete aria-hidden /></Button>
        </div>
      )}
      <Button className="btn wide" onPress={keys.cancel}>{cancel}</Button>
      <p className="tiny muted centered">{hint}</p>
    </div>
  );
}

/** Open while the TV shows its PIN pad. Closing it cancels the pad on the TV, as Menu does there. */
export function PinSheet() {
  const { state } = useStore();
  // A locked phone types on its own pad, on the lock screen.
  const pin = state?.phoneLocked ? null : state?.pin;
  return (
    <Sheet title={pin?.profile ?? ''} isOpen={!!pin} onClose={() => send({ t: 'pin', cancel: true })} id="pinSheet">
      {pin && <PinPadBody pin={pin} cancel={t('cancel')} hint={t(pin.kind === 'pattern' ? 'patternHint' : 'pinHint')} />}
    </Sheet>
  );
}

/** This phone's session waits for the profile's PIN (docs/remote.md, Profiles): the TV sends
 *  nothing of the profile until it is typed here, and every other command answers `locked`. */
export function LockScreen() {
  const { state } = useStore();
  const pin = state?.pin;
  const profile = state?.profile;
  return (
    <div className="lock" id="lockScreen">
      {profile && <Avatar profile={profile} size={64} />}
      <h1 className="lock-title">{t('phoneLocked')}</h1>
      <p className="small muted centered">{t('phoneLockedText', profile?.name ?? '')}</p>
      {pin && (
        <PinPadBody pin={pin} cancel={t('pinClear')}
          hint={t(pin.kind === 'pattern' ? 'phoneLockedPatternHint' : 'phoneLockedHint')} />
      )}
    </div>
  );
}
