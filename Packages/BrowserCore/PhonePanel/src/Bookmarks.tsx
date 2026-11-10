// Bookmark files in and out (docs/remote.md, Bookmarks on the phone), on the Library's Bookmarks
// page: a file the phone picks goes to the TV in parts and is added after its preview; Export saves
// the profile's bookmarks as a file any browser imports.

import { useEffect, useMemo } from 'react';
import { Button, FileTrigger } from 'react-aria-components';
import { Download, Share, Upload } from 'lucide-react';
import { addImport, closeExport, closeImport, importFile, requestExport, useStore, type ImportReport } from './store';
import { known, t } from './strings';

function ReportRows({ report }: { report: ImportReport }) {
  const rows: [keyof ImportReport, string][] = [
    ['favorites', t('importToFavorites')], ['bookmarks', t('importToBookmarks')], ['duplicates', t('importDuplicates')],
    ['skipped', t('importSkipped')], ['full', t('importFull')],
  ];
  return (
    <dl className="report small">
      {rows.filter(([key]) => report[key] > 0).map(([key, label]) => (
        <div key={key} className="row between" data-count={key}><dt className="muted">{label}</dt><dd className="tabular">{report[key]}</dd></div>
      ))}
    </dl>
  );
}

function ImportStatus() {
  const { importing } = useStore();
  if (!importing) return null;
  const { phase, name } = importing;
  return (
    <div className="card glass" id="importStatus" data-phase={phase}>
      {phase === 'sending' && <span className="small">{t('importSending', name)}</span>}
      {phase === 'adding' && <span className="small">{t('importAdding')}</span>}
      {phase === 'failed' && <span className="small warn-text">{known(importing.code) ? t(importing.code) : importing.code}</span>}
      {(phase === 'preview' || phase === 'done') && (
        <>
          <b className="small">{phase === 'preview' ? t('importReady', name) : t('importDone')}</b>
          <ReportRows report={importing.report} />
        </>
      )}
      {phase === 'preview' && importing.report.favorites + importing.report.bookmarks === 0 && (
        <span className="small muted">{t('importNothing')}</span>
      )}
      <div className="btns">
        {phase === 'preview' && importing.report.favorites + importing.report.bookmarks > 0 && (
          <Button className="btn primary" id="importAdd" onPress={addImport}>
            {t('importAdd', String(importing.report.favorites + importing.report.bookmarks))}
          </Button>
        )}
        {phase !== 'adding' && (
          <Button className="btn" id="importClose" onPress={closeImport}>{phase === 'preview' ? t('cancel') : t('close')}</Button>
        )}
      </div>
    </div>
  );
}

/** The exported file: a link that saves it, and Share where the browser can share files. */
function ExportReady() {
  const { exported } = useStore();
  const file = exported && exported !== 'waiting' ? exported : null;
  const url = useMemo(() => (file ? URL.createObjectURL(new Blob([file.data], { type: 'text/html' })) : null), [file]);
  useEffect(() => () => { if (url) URL.revokeObjectURL(url); }, [url]);
  if (exported === 'waiting') return <div className="card glass small" id="exportStatus">{t('exportWaiting')}</div>;
  if (!file || !url) return null;
  const shared = new File([file.data], file.name, { type: 'text/html' });
  const canShare = typeof navigator.canShare === 'function' && navigator.canShare({ files: [shared] });
  return (
    <div className="card glass" id="exportStatus" data-ready="true">
      <b className="small">{t('exportReady', String(file.count))}</b>
      <span className="small muted ellipsis">{file.name}</span>
      <div className="btns">
        <a className="btn primary" id="exportSave" href={url} download={file.name}><Download aria-hidden />{t('exportSave')}</a>
        {canShare && (
          <Button className="btn" onPress={() => { navigator.share({ files: [shared] }).catch(() => {}); }}>
            <Share aria-hidden />{t('share')}
          </Button>
        )}
        <Button className="btn" onPress={closeExport}>{t('close')}</Button>
      </div>
    </div>
  );
}

export function BookmarkFiles() {
  const { importing, exported } = useStore();
  const sending = importing?.phase === 'sending' || importing?.phase === 'adding';
  return (
    <div className="files" id="bookmarkFiles">
      <h3 className="section-h">{t('bookmarkFiles')}</h3>
      <p className="tiny muted">{t('bookmarkFilesText')}</p>
      <div className="btns">
        <FileTrigger acceptedFileTypes={['.html', '.htm', '.txt', 'text/html', 'text/plain']}
          onSelect={(files) => { const file = files?.[0]; if (file) void importFile(file); }}>
          <Button className="btn" id="importButton" isDisabled={sending}><Upload aria-hidden />{t('importBookmarks')}</Button>
        </FileTrigger>
        <Button className="btn" id="exportButton" isDisabled={exported === 'waiting'} onPress={requestExport}>
          <Download aria-hidden />{t('exportBookmarks')}
        </Button>
      </div>
      <ImportStatus />
      <ExportReady />
    </div>
  );
}
