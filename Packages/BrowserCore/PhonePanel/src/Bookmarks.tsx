// Favorites (from Tabs): the active profile's favourites, edited on the TV by id (add the page on
// the TV, rename, move up or down, delete after a question), and bookmark files in and out
// (docs/remote.md, Bookmarks on the phone). Guest keeps no bookmarks, so the sheet says so instead.

import { useEffect, useMemo, useState } from 'react';
import { Button, FileTrigger, Form, Input, TextField } from 'react-aria-components';
import { ArrowDown, ArrowUp, Download, Pencil, Share, Star, Trash2, Upload } from 'lucide-react';
import { addImport, closeExport, closeImport, importFile, requestExport, send, useStore, type ImportReport } from './store';
import { known, t } from './strings';
import type { Favorite } from './types';
import { Confirm, host, Sheet } from './ui';

function RenameRow({ favorite, onDone }: { favorite: Favorite; onDone: () => void }) {
  const [title, setTitle] = useState(favorite.title);
  return (
    <li className="item glass fav-edit">
      <Form className="row grow" id="favRename" validationBehavior="aria" onSubmit={(event) => {
        event.preventDefault();
        const value = title.trim();
        if (value && value !== favorite.title) send({ t: 'fav', op: 'rename', id: favorite.id, title: value });
        onDone();
      }}>
        <TextField className="grow" aria-label={t('favoriteTitle')} value={title} onChange={setTitle} maxLength={200} autoFocus>
          <Input className="field" id="favRenameText" autoComplete="off" />
        </TextField>
        <Button className="btn primary" type="submit" id="favRenameSave">{t('nameSave')}</Button>
      </Form>
      <Button className="btn plain" onPress={onDone}>{t('cancel')}</Button>
    </li>
  );
}

function FavoriteList() {
  const { state } = useStore();
  const favorites = state?.favorites ?? [];
  const [renaming, setRenaming] = useState<string | null>(null);
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  return (
    <>
      <Button className="btn primary wide" id="favAddPage" isDisabled={!state?.page} onPress={() => send({ t: 'fav', op: 'add' })}>
        <Star aria-hidden />{t('addPageOnTV')}
      </Button>
      {!favorites.length && <p className="muted small">{t('noFavorites')}</p>}
      <ul className="list" id="favEdit">
        {favorites.map((favorite, index) => renaming === favorite.id
          ? <RenameRow key={favorite.id} favorite={favorite} onDone={() => setRenaming(null)} />
          : (
            <li key={favorite.id} className="item glass fav-edit" data-fav={favorite.id}>
              <span className="main">
                <span className="ellipsis">{favorite.title}</span>
                <span className="small muted ellipsis">{host(favorite.url)}</span>
              </span>
              <Button className="btn plain icon-only" data-action="up" aria-label={t('moveUp', favorite.title)} isDisabled={index === 0}
                onPress={() => send({ t: 'fav', op: 'move', id: favorite.id, to: index - 1 })}><ArrowUp aria-hidden /></Button>
              <Button className="btn plain icon-only" data-action="down" aria-label={t('moveDown', favorite.title)}
                isDisabled={index === favorites.length - 1}
                onPress={() => send({ t: 'fav', op: 'move', id: favorite.id, to: index + 1 })}><ArrowDown aria-hidden /></Button>
              <Button className="btn plain icon-only" data-action="rename" aria-label={t('renameFavorite', favorite.title)}
                onPress={() => setRenaming(favorite.id)}><Pencil aria-hidden /></Button>
              <Button className="btn plain icon-only danger" data-action="delete" aria-label={t('deleteFavoriteLabel', favorite.title)}
                onPress={() => setAsk({ title: t('deleteFavorite'), text: t('deleteFavoriteText', favorite.title),
                  run: () => send({ t: 'fav', op: 'delete', id: favorite.id }) })}><Trash2 aria-hidden /></Button>
            </li>
          ))}
      </ul>
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}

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

function BookmarkFiles() {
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

export function FavoritesSheet({ isOpen, onClose }: { isOpen: boolean; onClose: () => void }) {
  const { state } = useStore();
  return (
    <Sheet title={t('favorites')} isOpen={isOpen} onClose={onClose} id="favoritesSheet">
      {state?.profile?.guest ? <p className="muted small" id="favGuest">{t('guestNoBookmarks')}</p> : (
        <>
          <FavoriteList />
          <BookmarkFiles />
        </>
      )}
    </Sheet>
  );
}
