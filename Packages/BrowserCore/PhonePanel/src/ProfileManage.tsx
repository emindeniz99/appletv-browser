// Profiles on the phone (docs/remote.md, Profiles on the phone): Add Profile and Edit (a name, one
// of the TV's twelve symbols and eight colours, as the TV's editor offers), Delete after a
// question, and Copy Into Another: pick the profile to write into, the sections, and Merge or
// Replace, read what each would do, confirm once. A profile with a PIN asks for it first on the
// phone's own pad (profilesData.ts). A PIN, Ask at Launch and Lock After stay on the TV.

import { useEffect, useState } from 'react';
import { Button, Input, Label, Radio, RadioGroup, Switch, TextField } from 'react-aria-components';
import { Copy } from 'lucide-react';
import { effectLines, partsLine, SECTION_NAMES } from './Backup';
import { SECTIONS, type SectionId } from './backupStore';
import { Avatar, COLORS, PinPadBody, SYMBOLS } from './Profiles';
import { changed } from './edits';
import { act, DONE, padCancel, padDelete, padDigit, padStep, resetManage, useManage } from './profilesData';
import { useStore } from './store';
import { known, t } from './strings';
import type { Profile } from './types';
import { Confirm, Sheet } from './ui';

const said = (code: string) => (known(code) ? t(code) : code);

/** The line under a sheet's button: what the TV said about the last action, a refusal in red. */
function Result({ id }: { id: string }) {
  const { result } = useManage();
  if (!result) return null;
  return (
    <p className={`small${DONE.has(result.code) ? '' : ' warn-text'}`} id={id} data-code={result.code} role="status">
      {said(result.code)}
    </p>
  );
}

// ---- Add and Edit ------------------------------------------------------------------------------

/** `id` null adds a profile. Each field starts from the profile as the TV last sent it. */
export function ProfileEditSheet({ id, isOpen, onClose }: { id: string | null; isOpen: boolean; onClose: () => void }) {
  const { state } = useStore();
  const { result, waiting } = useManage();
  const profiles = (state?.profiles ?? []).filter((profile) => !profile.guest);
  const profile = id ? profiles.find((entry) => entry.id === id) : undefined;
  const [name, setName] = useState('');
  const [symbol, setSymbol] = useState(Object.keys(SYMBOLS)[0]);
  const [color, setColor] = useState(COLORS[0]);
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  // The fields as the sheet opened with them: a save sends what differs from these.
  const [opened, setOpened] = useState({ name: '', symbol: '', color: '' });
  useEffect(() => {
    if (!isOpen) return;
    resetManage();
    const start = {
      name: profile?.name ?? '',
      symbol: profile?.symbol ?? Object.keys(SYMBOLS)[profiles.length % Object.keys(SYMBOLS).length],
      // A new profile gets the first colour no profile has yet, as on the TV.
      color: profile?.color?.toUpperCase() ?? COLORS.find((c) => !profiles.some((p) => p.color?.toUpperCase() === c)) ?? COLORS[0],
    };
    setOpened(start);
    setName(start.name);
    setSymbol(start.symbol);
    setColor(start.color);
  }, [isOpen, id]);
  // Done: the TV's state shows the change at once; the sheet closes.
  useEffect(() => {
    if (isOpen && result && DONE.has(result.code)) onClose();
  }, [result?.n]);
  const preview: Profile = { id: id ?? '', name, symbol, color };
  return (
    <Sheet title={id ? t('profileEditTitle', profile?.name ?? '') : t('profileAddTitle')} isOpen={isOpen} onClose={onClose}
      id="profileEditSheet">
      {/* Which profile the sheet edits, for the e2e script: a sheet opened again can still show the last one's fields. */}
      <div className="centered" data-editing={id ?? 'new'}><Avatar profile={preview} size={72} /></div>
      <TextField className="lib-field" value={name} onChange={setName} maxLength={20} autoFocus={!id}>
        <Label className="small muted">{t('profileName')}</Label>
        <Input className="field" id="profileName" autoComplete="off" />
      </TextField>
      <RadioGroup className="avatar-choice" value={symbol} onChange={setSymbol} aria-label={t('profileSymbol')} orientation="horizontal">
        <Label className="small muted">{t('profileSymbol')}</Label>
        <div className="avatar-grid">
          {Object.entries(SYMBOLS).map(([key, Icon]) => (
            <Radio key={key} value={key} className="avatar-pick" data-symbol={key} aria-label={key.replace(/\.fill$/, '').replace('.', ' ')}>
              <Icon aria-hidden />
            </Radio>
          ))}
        </div>
      </RadioGroup>
      <RadioGroup className="avatar-choice" value={color} onChange={setColor} aria-label={t('profileColor')} orientation="horizontal">
        <Label className="small muted">{t('profileColor')}</Label>
        <div className="avatar-grid">
          {COLORS.map((value, index) => (
            <Radio key={value} value={value} className="avatar-pick swatch" data-color={value} aria-label={`${t('profileColor')} ${index + 1}`}
              style={{ background: value }} />
          ))}
        </div>
      </RadioGroup>
      <Button className="btn primary wide" id="profileSave" isDisabled={!!waiting} onPress={() => {
        if (!id) return act({ t: 'prof', op: 'add', name, symbol, color });
        // Only what changed since the sheet opened: its fields come from the last state, which can
        // be older than the TV's profiles (edits.ts). Nothing changed: nothing to send.
        const fields = changed(opened, { name, symbol, color });
        if (Object.keys(fields).length) act({ t: 'prof', op: 'edit', id, ...fields }); else onClose();
      }}>
        {id ? t('profileSave') : t('profileCreate')}
      </Button>
      <Result id="profileStatus" />
      {id && id !== 'default' && (
        <Button className="btn wide danger" id="profileDelete" onPress={() => setAsk({
          title: t('profileDeleteTitle', profile?.name ?? ''),
          text: `${t('profileDeleteText')}${id === state?.profile?.id ? ` ${t('profileDeleteActive')}` : ''}`,
          run: () => act({ t: 'prof', op: 'delete', id }),
        })}>{t('profileDelete')}</Button>
      )}
      <p className="tiny muted">{t('profileTVOnly')}</p>
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </Sheet>
  );
}

// ---- Copy Into Another -------------------------------------------------------------------------

export function ProfileCopySheet({ from, isOpen, onClose }: { from: string | null; isOpen: boolean; onClose: () => void }) {
  const { state } = useStore();
  const { preview, copied } = useManage();
  const profiles = (state?.profiles ?? []).filter((profile) => !profile.guest);
  const source = profiles.find((profile) => profile.id === from);
  const targets = profiles.filter((profile) => profile.id !== from);
  const [to, setTo] = useState<string | null>(null);
  const [mode, setMode] = useState<'merge' | 'replace'>('merge');
  const [chosen, setChosen] = useState<Set<SectionId>>(new Set());
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  useEffect(() => {
    if (!isOpen) return;
    resetManage();
    setTo(null);
    setMode('merge');
  }, [isOpen, from]);
  // Each target asks the TV what the copy would do; a PIN on either profile is asked for first.
  useEffect(() => {
    if (isOpen && from && to) act({ t: 'prof', op: 'preview', from, to });
  }, [to]);
  const shown = preview && preview !== 'waiting' && preview.from === from && preview.to === to ? preview : null;
  useEffect(() => {
    if (shown) setChosen(new Set(shown.sections.filter((section) => section.on).map((section) => section.id)));
  }, [shown]);
  const target = targets.find((profile) => profile.id === to);
  const name = source?.name ?? '';
  return (
    <Sheet title={t('copyTitle', name)} isOpen={isOpen} onClose={onClose} id="profileCopySheet">
      <p className="small muted">{t('copyText', name)}</p>
      {targets.length === 0 ? <p className="small">{t('copyNoTarget')}</p> : (
        <RadioGroup className="mode-choice" value={to} onChange={setTo} aria-label={t('copyInto')}>
          <Label className="small muted">{t('copyInto')}</Label>
          {targets.map((profile) => (
            <Radio key={profile.id} value={profile.id} className="card glass choice row" data-target={profile.id}>
              <Avatar profile={profile} size={32} /><b className="ellipsis">{profile.name}</b>
            </Radio>
          ))}
        </RadioGroup>
      )}
      {preview === 'waiting' && <p className="small muted">{t('copyReading')}</p>}
      <Result id="copyStatusLine" />
      {shown && !copied && (
        <>
          <RadioGroup className="mode-choice" value={mode} aria-label={t('copyButton')}
            onChange={(value) => setMode(value === 'replace' ? 'replace' : 'merge')}>
            <Radio value="merge" className="card glass choice choice-merge">
              <b>{t('restoreMerge')}</b><span className="tiny muted">{t('restoreMergeText')}</span>
            </Radio>
            <Radio value="replace" className="card glass choice choice-replace">
              <b>{t('restoreReplace')}</b><span className="tiny muted">{t('restoreReplaceText')}</span>
            </Radio>
          </RadioGroup>
          <div className="card glass settings" id="copySections">
            {SECTIONS.map((id) => shown.sections.find((section) => section.id === id)).filter((section) => !!section).map((section) => (
              <Switch key={section.id} className="setting switch backup-row" data-section={section.id}
                isSelected={chosen.has(section.id)}
                onChange={(value) => {
                  const next = new Set(chosen);
                  if (value) next.add(section.id); else next.delete(section.id);
                  setChosen(next);
                }}>
                <span className="grow main">
                  <span>{t(SECTION_NAMES[section.id])}</span>
                  <span className="tiny muted">{t('copyIn', name)}: {partsLine(section.source.parts)}</span>
                  <span className="tiny muted">{t('copyIn', target?.name ?? '')}: {partsLine(section.here.parts)}</span>
                  <span className="tiny" data-effect={mode}>{effectLines(section[mode]).join(' · ')}</span>
                </span>
                <span className="track" aria-hidden="true"><span className="thumb" /></span>
              </Switch>
            ))}
          </div>
          <p className="tiny muted" id="copyLeavesOut">{t('copyLeavesOut')}</p>
          <Button className="btn primary wide" id="copyApply" isDisabled={!chosen.size} onPress={() => setAsk({
            title: t('copyButton'),
            text: `${t('copyConfirmText', name)}${to === state?.profile?.id ? ` ${t('copyConfirmActive')}` : ''}`,
            run: () => act({ t: 'prof', op: 'copy', from, to, sections: SECTIONS.filter((id) => chosen.has(id)), mode }),
          })}><Copy aria-hidden />{t('copyButton')}</Button>
        </>
      )}
      {copied === 'copying' && <div className="card glass small" id="copyStatus" data-phase="copying">{t('copying')}</div>}
      {copied && copied !== 'copying' && (
        <div className="card glass" id="copyStatus" data-phase="done">
          <b className="small">{t('copyDone')}</b>
          <dl className="report small">
            {copied.sections.map((section) => (
              <div key={section.id} className="row between" data-section={section.id}>
                <dt className="muted">{t(SECTION_NAMES[section.id])}</dt>
                <dd>{effectLines(section.report, true).join(' · ')}</dd>
              </div>
            ))}
          </dl>
          <Button className="btn" id="copyClose" onPress={onClose}>{t('close')}</Button>
        </div>
      )}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </Sheet>
  );
}

// ---- The phone's pad ---------------------------------------------------------------------------

/** Open while the TV asks for a profile's PIN before an action on it. The digits stay on this
 *  phone until the fourth, then go to the TV once; closing the pad gives the action up. */
export function ManagePinSheet() {
  const { state } = useStore();
  const { pad } = useManage();
  const name = (state?.profiles ?? []).find((profile) => profile.id === pad?.id)?.name ?? '';
  return (
    <Sheet title={t('profilePinTitle', name)} isOpen={!!pad} onClose={padCancel} id="managePinSheet">
      {pad && (
        <PinPadBody pin={{ profile: name, digits: pad.digits, step: 'current', msg: pad.msg,
          ...(pad.of ? { kind: 'pattern', of: pad.of } : {}) }} cancel={t('cancel')}
          hint={t('profilePinHint')} keys={{ digit: padDigit, step: padStep, remove: padDelete, cancel: padCancel }} />
      )}
    </Sheet>
  );
}
