// Library > Diagnostics (docs/remote.md, Diagnostics on the phone): the TV's diagnostics log,
// newest first, with search and a filter by kind; the unexpected ends on their own with time and
// build; the build the TV runs; Save as File (a .txt through the same FileReady as the bookmark
// export and Back Up) and Clear Log after a question, as Settings > About has it. The TV hides the
// addresses this phone may not see before the log leaves it.

import { useEffect, useMemo, useState } from 'react';
import { Button } from 'react-aria-components';
import { Download, RotateCw, Trash2 } from 'lucide-react';
import { clearLog, KINDS, requestLog, useDiagnostics, type DiagEntry, type Kind } from './diagnosticsStore';
import { FileReady } from './Files';
import { fold, Search, type PageProps } from './LibraryParts';
import { useStore } from './store';
import { lang, t, type Key } from './strings';
import { Confirm } from './ui';

const KIND_LABELS: Record<Kind, Key> = {
  launch: 'diagKindLaunch', page: 'diagKindPage', process: 'diagKindProcess', video: 'diagKindVideo',
  blockLists: 'diagKindBlockLists', remote: 'diagKindRemote', memory: 'diagKindMemory', other: 'diagKindOther',
};
/** Lines shown at first, and how many more each Show Older Lines adds. */
const PAGE = 200;

const when = (time: string): string => {
  const date = new Date(time);
  return Number.isNaN(date.getTime()) ? time
    : date.toLocaleString(lang, { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit', second: '2-digit' });
};

function endTitle(entry: DiagEntry): string {
  if (entry.kind === 'process') return t('diagEndProcess');
  if (entry.kind === 'memory') return t('diagEndMemory');
  return t('diagEndCrash');
}

export function DiagnosticsPage(_: PageProps) {
  const diag = useDiagnostics();
  const { state } = useStore();
  const [query, setQuery] = useState('');
  const [kind, setKind] = useState<Kind | null>(null);
  const [shown, setShown] = useState(PAGE);
  const [saving, setSaving] = useState(false);
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  // Read afresh each time the page opens, and after a profile switch (another profile sees other addresses).
  const profile = state?.profile?.id;
  useEffect(() => requestLog(), [profile]);
  useEffect(() => setShown(PAGE), [query, kind]);

  const entries = diag.phase === 'ready' ? diag.entries : [];
  const newest = useMemo(() => [...entries].reverse(), [entries]);
  const ends = useMemo(() => newest.filter((entry) => entry.unexpected), [newest]);
  const counts = useMemo(() => {
    const out: Record<string, number> = {};
    for (const entry of entries) out[entry.kind] = (out[entry.kind] ?? 0) + 1;
    return out;
  }, [entries]);
  const matching = useMemo(() => {
    const words = fold(query.trim());
    return newest.filter((entry) => (!kind || entry.kind === kind) && (!words || fold(entry.line).includes(words)));
  }, [newest, kind, query]);

  if (diag.phase !== 'ready') {
    return (
      <div className="card glass" id="diagStatus" data-phase={diag.phase}>
        <span className="small muted">{diag.phase === 'failed' ? t('diagFailed') : t('diagLoading')}</span>
        {diag.phase === 'failed' && <Button className="btn" onPress={requestLog}><RotateCw aria-hidden />{t('diagReload')}</Button>}
      </div>
    );
  }
  const day = new Date().toISOString().slice(0, 10);
  return (
    <>
      <div className="card glass" id="diagInfo" data-lines={entries.length}>
        <b className="small" id="diagBuild">{t('diagBuild', diag.build)}</b>
        <span className="small muted">{t('diagLines', String(entries.length))} · {t('diagPrivacy')}</span>
        <div className="btns wrap-btns">
          <Button className="btn" id="diagReload" onPress={requestLog}><RotateCw aria-hidden />{t('diagReload')}</Button>
          <Button className="btn" id="diagSaveFile" isDisabled={!entries.length} onPress={() => setSaving(true)}>
            <Download aria-hidden />{t('diagSave')}
          </Button>
          <Button className="btn danger" id="diagClear" isDisabled={!entries.length || !!state?.profile?.guest}
            onPress={() => setAsk({ title: t('diagClear'), text: t('diagClearText'), run: clearLog })}>
            <Trash2 aria-hidden />{t('diagClear')}
          </Button>
        </div>
      </div>
      {saving && (
        <FileReady name={`tv-diagnostics-${day}.txt`} data={entries.map((entry) => entry.line).join('\n') + '\n'}
          type="text/plain" id="diagFile" saveId="diagSave" title={t('diagFileTitle')} onClose={() => setSaving(false)} />
      )}

      <div className="card glass" id="diagEnds" data-count={ends.length}>
        <b>{t('diagEnds')}</b>
        {ends.length === 0 ? <span className="small muted">{t('diagEndsNone')}</span> : (
          <ul className="list">
            {ends.map((entry, index) => (
              <li key={`${entry.time}-${index}`} className="diag-end" data-kind={entry.kind}>
                <span className="small"><b>{endTitle(entry)}</b> · <span className="muted">{when(entry.time)}</span></span>
                {entry.build && <span className="tiny muted">{t('diagEndBuild', entry.build)}</span>}
                <span className="tiny muted diag-text">{entry.message}</span>
              </li>
            ))}
          </ul>
        )}
      </div>

      <Search value={query} onChange={setQuery} label={t('diagSearch')} id="diagSearch" />
      <div className="diag-kinds" role="group" aria-label={t('diagFilter')} id="diagKinds">
        <Button className="btn small-btn" data-kind="all" aria-pressed={kind === null} onPress={() => setKind(null)}>
          {t('diagAll')} <span className="muted">{entries.length}</span>
        </Button>
        {KINDS.filter((each) => counts[each]).map((each) => (
          <Button key={each} className="btn small-btn" data-kind={each} aria-pressed={kind === each}
            onPress={() => setKind(kind === each ? null : each)}>
            {t(KIND_LABELS[each])} <span className="muted">{counts[each]}</span>
          </Button>
        ))}
      </div>
      {matching.length === 0 ? <p className="small muted" id="diagNone">{t('diagNoMatch')}</p> : (
        <ul className="list" id="diagLines" data-count={matching.length}>
          {matching.slice(0, shown).map((entry, index) => (
            <li key={`${entry.time}-${index}`} className="card glass diag-line" data-kind={entry.kind}>
              <span className="tiny muted">{when(entry.time)} · {t(KIND_LABELS[entry.kind])}</span>
              <span className="small diag-text">{entry.message}</span>
            </li>
          ))}
        </ul>
      )}
      {matching.length > shown && (
        <Button className="btn" id="diagMore" onPress={() => setShown(shown + PAGE)}>{t('diagShowMore')}</Button>
      )}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}
