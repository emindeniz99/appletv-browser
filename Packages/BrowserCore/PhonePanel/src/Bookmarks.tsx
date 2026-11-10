// Bookmark files in and out (docs/remote.md, Bookmarks on the phone), on the Library's Bookmarks
// page: a file the phone picks goes to the TV in parts and is added after its preview; Export saves
// the profile's bookmarks as a file any browser imports.

import { Button, FileTrigger } from 'react-aria-components';
import { Download, Upload } from 'lucide-react';
import { FileReady } from './Files';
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
  if (exported === 'waiting') return <div className="card glass small" id="exportStatus">{t('exportWaiting')}</div>;
  if (!exported) return null;
  return <FileReady name={exported.name} data={exported.data} type="text/html" id="exportStatus" saveId="exportSave"
    title={t('exportReady', String(exported.count))} onClose={closeExport} />;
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
