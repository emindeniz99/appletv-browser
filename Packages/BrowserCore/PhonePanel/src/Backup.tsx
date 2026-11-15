// Back Up and Restore, from Profiles (docs/remote.md, Backup and Restore). Back Up: a switch per
// section with what it holds now (the TV counts), the privacy lines, and the file to save. Restore:
// pick a file, read the TV's preview of what it holds and what each mode would do, choose sections
// and Merge or Replace, confirm once, and read what the TV did. Guest has neither.

import { useEffect, useState } from 'react';
import { Button, FileTrigger, Radio, RadioGroup, Switch } from 'react-aria-components';
import { Archive, ShieldAlert, Upload } from 'lucide-react';
import {
  applyRestore, closeBackup, closeRestore, makeBackup, requestInfo, restoreFile, SECTIONS, useBackup, type Counts,
  type SectionId,
} from './backupStore';
import { FileReady } from './Files';
import { Avatar } from './Profiles';
import { useStore } from './store';
import { known, t, type Key } from './strings';
import { Confirm, Sheet } from './ui';

export const SECTION_NAMES: Record<SectionId, Key> = {
  settings: 'sectionSettings', bookmarks: 'sectionBookmarks', website: 'sectionWebsite', blockLists: 'sectionBlockLists',
  addOns: 'sectionAddOns', tabs: 'sectionTabs', history: 'sectionHistory', video: 'sectionVideo',
};
const PART_NAMES: Record<string, Key> = {
  settings: 'partSettings', favorites: 'partFavorites', bookmarks: 'partBookmarks', savedPages: 'partSaved',
  zooms: 'partZooms',
  preferences: 'partPreferences', blockingOff: 'partBlockingOff', cookieBannersOff: 'partCookieBannersOff',
  trackingKept: 'partTrackingKept', on: 'partOn', off: 'partOff', userscripts: 'partUserscripts',
  extensions: 'partExtensions', siteRules: 'partSiteRules', tabs: 'partTabs', pages: 'partPages',
  positions: 'partPositions', subtitleDelays: 'partSubtitleDelays', rules: 'partRules', customLists: 'partCustomLists',
};

/** "Favorites 12 · Other bookmarks 40", the parts above 0 in the TV's words; "Nothing yet" for none. */
export function partsLine(parts: Counts): string {
  const shown = Object.entries(parts).filter(([key, count]) => count > 0 && PART_NAMES[key]);
  return shown.length ? shown.map(([key, count]) => `${t(PART_NAMES[key])} ${count}`).join(' · ') : t('backupNothing');
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Math.ceil(bytes / 1024)} KB`;
  return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
}

const failure = (code: string) => (known(code) ? t(code) : code);

// ---- Back Up ----------------------------------------------------------------------------------

export function BackupSheet({ isOpen, onClose }: { isOpen: boolean; onClose: () => void }) {
  const { state } = useStore();
  const { info, making } = useBackup();
  const [chosen, setChosen] = useState<Set<SectionId> | null>(null);
  useEffect(() => {
    if (!isOpen) return;
    setChosen(null);
    closeBackup();
    requestInfo();
  }, [isOpen]);
  const sections = Array.isArray(info) ? info : [];
  const on = chosen ?? new Set(sections.filter((section) => section.on).map((section) => section.id));
  const toggle = (id: SectionId, value: boolean) => {
    const next = new Set(on);
    if (value) next.add(id); else next.delete(id);
    setChosen(next);
  };
  const name = state?.profile?.name ?? '';
  return (
    <Sheet title={t('backupTitle', name)} isOpen={isOpen} onClose={onClose} id="backupSheet">
      <p className="small muted">{t('backupText')}</p>
      <div className="banner" id="backupPrivacy">
        <ShieldAlert aria-hidden />
        <span className="grow small">
          {t('backupNotEncrypted')}
          {on.has('history') && <><br /><b id="backupHistoryWarning">{t('backupHoldsHistory')}</b></>}
        </span>
      </div>
      {info === 'waiting' && <p className="small muted">{t('backupReading')}</p>}
      {sections.length > 0 && (
        <div className="card glass settings" id="backupSections">
          {SECTIONS.map((id) => sections.find((section) => section.id === id)).filter((section) => !!section).map((section) => (
            <Switch key={section.id} className="setting switch backup-row" data-section={section.id}
              isSelected={on.has(section.id)} isDisabled={making?.phase === 'making'}
              onChange={(value) => toggle(section.id, value)}>
              <span className="grow main">
                <span>{t(SECTION_NAMES[section.id])}</span>
                <span className="tiny muted" data-detail>
                  {partsLine(section.parts)}{section.count > 0 ? ` · ${formatBytes(section.bytes)}` : ''}
                </span>
              </span>
              <span className="track" aria-hidden="true"><span className="thumb" /></span>
            </Switch>
          ))}
        </div>
      )}
      <p className="tiny muted">{t('backupNever')}</p>
      <Button className="btn primary wide" id="backupMake" isDisabled={!sections.length || !on.size || making?.phase === 'making'}
        onPress={() => makeBackup(SECTIONS.filter((id) => on.has(id)))}>
        <Archive aria-hidden />{t('backupButton')}
      </Button>
      {making?.phase === 'making' && (
        <div className="card glass small" id="backupStatus" data-phase="making">
          {t('backupMaking', making.total ? `${making.got} / ${making.total}` : '')}
        </div>
      )}
      {making?.phase === 'failed' && (
        <div className="card glass small warn-text" id="backupStatus" data-phase="failed">{failure(making.code)}</div>
      )}
      {making?.phase === 'ready' && (
        <FileReady name={making.name} data={making.data} type="application/json" id="backupStatus" saveId="backupSave"
          title={`${t('backupReady')} · ${formatBytes(making.bytes)}`} onClose={closeBackup}>
          {making.left.addOns.length > 0 && <span className="small warn-text">{t('backupLeftAddOns', making.left.addOns.join(', '))}</span>}
          {making.left.history > 0 && <span className="small warn-text">{t('backupLeftHistory', String(making.left.history))}</span>}
        </FileReady>
      )}
    </Sheet>
  );
}

// ---- Restore ----------------------------------------------------------------------------------

/** What one mode would do to a section (or, `done`, did), as short lines. */
export function effectLines(report: Counts, done = false): string[] {
  const lines: [string, Key][] = done ? [
    ['added', 'restoreAdded'], ['changed', 'restoreChanged'], ['removed', 'restoreRemoved'], ['kept', 'restoreKept'],
    ['needsReinstall', 'restoreReinstall'], ['invalid', 'restoreSkippedInvalid'], ['full', 'restoreSkippedFull'],
    ['digest', 'restoreSkippedDigest'], ['unknown', 'restoreSkippedUnknown'],
  ] : [
    ['added', 'restoreAdds'], ['changed', 'restoreChanges'], ['removed', 'restoreRemoves'], ['kept', 'restoreKeeps'],
    ['needsReinstall', 'restoreReinstall'], ['invalid', 'restoreSkipsInvalid'], ['full', 'restoreSkipsFull'],
    ['digest', 'restoreSkipsDigest'], ['unknown', 'restoreSkipsUnknown'],
  ];
  const out = lines.filter(([field]) => (report[field] ?? 0) > 0).map(([field, key]) => t(key, String(report[field])));
  return out.length ? out : [t('restoreNoChange')];
}

function formatDate(text: string): string {
  const date = new Date(text);
  return Number.isNaN(date.getTime()) ? text : date.toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' });
}

export function RestoreSheet({ isOpen, onClose }: { isOpen: boolean; onClose: () => void }) {
  const { state } = useStore();
  const { restoring } = useBackup();
  const [mode, setMode] = useState<'merge' | 'replace'>('merge');
  const [chosen, setChosen] = useState<Set<SectionId>>(new Set());
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  useEffect(() => {
    if (isOpen && restoring?.phase !== 'applying') closeRestore();
    setMode('merge');
  }, [isOpen]);
  const previewID = restoring?.phase === 'preview' ? restoring.id : null;
  useEffect(() => {
    if (restoring?.phase === 'preview') setChosen(new Set(restoring.sections.map((section) => section.id)));
  }, [previewID]);
  const name = state?.profile?.name ?? '';
  const busy = restoring?.phase === 'sending' || restoring?.phase === 'applying';
  return (
    <Sheet title={t('restoreTitle', name)} isOpen={isOpen} onClose={onClose} id="restoreSheet">
      <p className="small muted">{t('restoreText')}</p>
      <FileTrigger acceptedFileTypes={['.json', 'application/json']}
        onSelect={(files) => { const file = files?.[0]; if (file) void restoreFile(file); }}>
        <Button className="btn wide" id="restorePick" isDisabled={busy}><Upload aria-hidden />{t('restorePick')}</Button>
      </FileTrigger>
      {restoring?.phase === 'sending' && (
        <div className="card glass small" id="restoreStatus" data-phase="sending">
          <span>{t('restoreSending', restoring.name)}</span>
          <progress max={restoring.total || 1} value={restoring.sent} />
        </div>
      )}
      {restoring?.phase === 'failed' && (
        <div className="card glass small warn-text" id="restoreStatus" data-phase="failed">{failure(restoring.code)}</div>
      )}
      {restoring?.phase === 'applying' && (
        <div className="card glass small" id="restoreStatus" data-phase="applying">{t('restoreApplying')}</div>
      )}
      {restoring?.phase === 'preview' && (
        <>
          <div className="card glass row" id="restoreFile">
            {restoring.file.profile.name && (
              <Avatar profile={{ id: '', name: restoring.file.profile.name, symbol: restoring.file.profile.symbol, color: restoring.file.profile.color }} size={40} />
            )}
            <span className="main grow">
              <b className="ellipsis">{t('restoreFileFrom', restoring.file.profile.name || restoring.name)}</b>
              <span className="tiny muted">{t('restoreFileMade', formatDate(restoring.file.created))}</span>
            </span>
          </div>
          <RadioGroup className="mode-choice" value={mode} aria-label={t('restoreButton')}
            onChange={(value) => setMode(value === 'replace' ? 'replace' : 'merge')}>
            <Radio value="merge" className="card glass choice choice-merge">
              <b>{t('restoreMerge')}</b><span className="tiny muted">{t('restoreMergeText')}</span>
            </Radio>
            <Radio value="replace" className="card glass choice choice-replace">
              <b>{t('restoreReplace')}</b><span className="tiny muted">{t('restoreReplaceText')}</span>
            </Radio>
          </RadioGroup>
          <div className="card glass settings" id="restoreSections">
            {restoring.sections.map((section) => (
              <Switch key={section.id} className="setting switch backup-row" data-section={section.id}
                isSelected={chosen.has(section.id)}
                onChange={(value) => {
                  const next = new Set(chosen);
                  if (value) next.add(section.id); else next.delete(section.id);
                  setChosen(next);
                }}>
                <span className="grow main">
                  <span>{t(SECTION_NAMES[section.id])}</span>
                  <span className="tiny muted">{t('restoreInFile')}: {partsLine(section.file.parts)}</span>
                  <span className="tiny muted">{t('restoreHere')}: {partsLine(section.here.parts)}</span>
                  <span className="tiny" data-effect={mode}>{effectLines(section[mode]).join(' · ')}</span>
                </span>
                <span className="track" aria-hidden="true"><span className="thumb" /></span>
              </Switch>
            ))}
          </div>
          <div className="btns">
            <Button className="btn" onPress={closeRestore}>{t('cancel')}</Button>
            <Button className="btn primary" id="restoreApply" isDisabled={!chosen.size} onPress={() => setAsk({
              title: t('restoreButton'), text: t('restoreConfirmText', name),
              run: () => applyRestore(SECTIONS.filter((id) => chosen.has(id)), mode),
            })}>{t('restoreButton')}</Button>
          </div>
        </>
      )}
      {restoring?.phase === 'done' && (
        <div className="card glass" id="restoreStatus" data-phase="done">
          <b className="small">{t('restoreDone')}</b>
          <dl className="report small">
            {restoring.sections.map((section) => (
              <div key={section.id} className="row between" data-section={section.id}>
                <dt className="muted">{t(SECTION_NAMES[section.id])}</dt>
                <dd>{effectLines(section.report, true).join(' · ')}</dd>
              </div>
            ))}
          </dl>
          <Button className="btn" id="restoreClose" onPress={closeRestore}>{t('close')}</Button>
        </div>
      )}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </Sheet>
  );
}
