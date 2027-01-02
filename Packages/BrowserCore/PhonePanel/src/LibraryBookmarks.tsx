// Favorites and Bookmarks in the Library. The TV keeps no folders: a bookmark is a favourite or it
// is not, and the favourites are the bookmarks marked so, in the bookmarks' order (the start page's
// order). Both pages search, edit name and address, add a typed address, and in Select mode delete
// or (un)favourite many at once, each as one command with the ids. Favorites also reorders, by
// dragging (React Aria's drag and drop, a long press on touch) and by Move to Top, Up and Down in
// each row's menu, sorts A–Z and adds the page on the TV. Bookmarks carries the bookmark files.

import { useEffect, useMemo, useState } from 'react';
import {
  Button, Dialog, Form, GridList, GridListItem, Heading, Input, Label, Modal, ModalOverlay, Switch, Text, TextField,
  useDragAndDrop,
} from 'react-aria-components';
import { ArrowDownAZ, GripVertical, ListChecks, Plus, Star, Trash2 } from 'lucide-react';
import { BookmarkFiles } from './Bookmarks';
import { fold, RowMenu, Search, SelectBar, SelectBox, type PageProps } from './LibraryParts';
import { changed } from './edits';
import { editBookmark, loadBookmarks, sendIds, useLibrary, useList, type LibraryBookmark } from './libraryData';
import { send, toast, useStore } from './store';
import { t } from './strings';
import { Confirm, host } from './ui';

type Ask = { title: string; text: string; run: () => void };

/** Add (no bookmark) or Edit: a name and an address; the TV reads the address as its address bar does. A favourite's
 * Edit also has Open as App (C32): full screen in a tab of its own on the TV, no toolbar. */
function EditDialog({ editing, favorite, onClose }: {
  editing: LibraryBookmark | 'new' | null; favorite: boolean; onClose: () => void;
}) {
  const bookmark = editing && editing !== 'new' ? editing : null;
  const [title, setTitle] = useState('');
  const [url, setUrl] = useState('');
  const [app, setApp] = useState(false);
  useEffect(() => {
    setTitle(bookmark?.title ?? '');
    setUrl(bookmark?.url ?? '');
    setApp(bookmark?.app ?? false);
  }, [editing]);
  const heading = bookmark ? t('libEditBookmark') : favorite ? t('libAddFavorite') : t('libAddBookmark');
  return (
    <ModalOverlay className="scrim center" isOpen={!!editing} onOpenChange={(open) => !open && onClose()} isDismissable>
      <Modal className="alert glass-strong">
        <Dialog className="alert-dialog" id="libEditDialog">
          <Heading slot="title">{heading}</Heading>
          <Form className="lib-form" validationBehavior="aria" onSubmit={(event) => {
            event.preventDefault();
            const address = url.trim();
            if (!address) return;
            // Only what changed since the dialog opened: its fields come from the phone's copy, which
            // can be older than the TV's (edits.ts). `app` only for a favourite.
            if (bookmark) {
              const base = { title: bookmark.title, url: bookmark.url, ...(bookmark.fav ? { app: bookmark.app ?? false } : {}) };
              editBookmark(bookmark, changed(base, { title: title.trim(), url: address, ...(bookmark.fav ? { app } : {}) }));
            } else send({ t: 'bm', op: 'add', url: address, title: title.trim(), fav: favorite });
            onClose();
          }}>
            <TextField className="lib-field" value={url} onChange={setUrl} maxLength={2048} autoFocus isRequired>
              <Label className="small muted">{t('libAddress')}</Label>
              <Input className="field" id="libEditURL" type="url" inputMode="url" autoComplete="off" autoCapitalize="off"
                spellCheck={false} placeholder="example.com" />
            </TextField>
            <TextField className="lib-field" value={title} onChange={setTitle} maxLength={200}>
              <Label className="small muted">{t('libName')}</Label>
              <Input className="field" id="libEditTitle" autoComplete="off" />
              <Text slot="description" className="tiny muted">{t('libNameHint')}</Text>
            </TextField>
            {bookmark?.fav && (
              <Switch className="setting switch" id="libEditApp" isSelected={app} onChange={setApp}>
                <span className="grow set-title">
                  <span>{t('libOpenAsApp')}</span>
                  <span className="tiny muted">{t('libOpenAsAppAbout')}</span>
                </span>
                <span className="track" aria-hidden="true"><span className="thumb" /></span>
              </Switch>
            )}
            <div className="btns">
              <Button className="btn" onPress={onClose}>{t('cancel')}</Button>
              <Button className="btn primary" type="submit" id="libEditSave" isDisabled={!url.trim()}>{t('nameSave')}</Button>
            </div>
          </Form>
        </Dialog>
      </Modal>
    </ModalOverlay>
  );
}

function BookmarkList({ favorites }: { favorites: boolean }) {
  const { state } = useStore();
  const { bookmarks } = useLibrary();
  useList('bookmarks', loadBookmarks);
  const [query, setQuery] = useState('');
  const [selecting, setSelecting] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [editing, setEditing] = useState<LibraryBookmark | 'new' | null>(null);
  const [ask, setAsk] = useState<Ask | null>(null);
  // A drag moves the row at once; the TV's list replaces this when it comes.
  const [moved, setMoved] = useState<LibraryBookmark[] | null>(null);
  useEffect(() => setMoved(null), [bookmarks]);

  const all = useMemo(() => moved ?? (bookmarks ?? []).filter((bookmark) => !favorites || bookmark.fav), [bookmarks, moved, favorites]);
  const shown = useMemo(() => {
    const words = fold(query.trim());
    return words ? all.filter((bookmark) => fold(`${bookmark.title} ${bookmark.url}`).includes(words)) : all;
  }, [all, query]);
  useEffect(() => {
    // A selection holds only rows that are still there.
    setSelected((current) => new Set([...current].filter((id) => all.some((bookmark) => bookmark.id === id))));
  }, [all]);

  const move = (bookmark: LibraryBookmark, to: number) => {
    const order = all.filter((other) => other.id !== bookmark.id);
    const place = Math.max(0, Math.min(order.length, to));
    order.splice(place, 0, bookmark);
    setMoved(order);
    send({ t: 'fav', op: 'move', id: bookmark.id, to: place });
  };
  const canDrag = favorites && !selecting && !query.trim() && all.length > 1;
  // Always given to the list (React Aria's hooks must not come and go), and off when a drag
  // would not mean an order: a search, Select mode, one favourite, or the Bookmarks page.
  const { dragAndDropHooks } = useDragAndDrop({
    isDisabled: !canDrag,
    getItems: (keys) => [...keys].map((key) => ({ 'text/plain': all.find((bookmark) => bookmark.id === key)?.url ?? '' })),
    onReorder: (event) => {
      const id = [...event.keys][0];
      const bookmark = all.find((other) => other.id === id);
      if (!bookmark || event.target.key === id) return;
      const order = all.filter((other) => other.id !== id);
      const target = order.findIndex((other) => other.id === event.target.key);
      if (target >= 0) move(bookmark, event.target.dropPosition === 'after' ? target + 1 : target);
    },
  });

  const open = (bookmark: LibraryBookmark, newTab: boolean) => {
    if (send({ t: 'open', text: bookmark.url, newTab, library: true })) toast(t(newTab ? 'openedNewTab' : 'opened'));
  };
  const remove = (ids: string[]) => setAsk({
    title: t('libDelete'),
    text: t('libDeleteText', ids.length),
    run: () => {
      sendIds({ t: 'bm', op: 'delete' }, ids);
      setSelected(new Set());
    },
  });
  const favorite = (ids: string[], on: boolean) => {
    sendIds({ t: 'bm', op: 'favorite', on }, ids);
    setSelected(new Set());
  };

  const ids = [...selected];
  const picked = all.filter((bookmark) => selected.has(bookmark.id));
  return (
    <>
      {favorites && !selecting && (
        <Button className="btn primary wide" id="favAddPage" isDisabled={!state?.page} onPress={() => send({ t: 'fav', op: 'add' })}>
          <Star aria-hidden />{t('addPageOnTV')}
        </Button>
      )}
      <Search value={query} onChange={setQuery} label={t('libSearchBookmarks')} id="libBookmarkSearch" />
      {selecting ? (
        <SelectBar count={selected.size} total={shown.length} onAll={() => setSelected(new Set(shown.map((bookmark) => bookmark.id)))}
          onNone={() => setSelected(new Set())} onDone={() => { setSelecting(false); setSelected(new Set()); }}>
          <Button className="btn danger" id="libDeleteSelected" isDisabled={!ids.length} onPress={() => remove(ids)}>
            <Trash2 aria-hidden />{t('libDelete')}
          </Button>
          {!favorites && (
            <Button className="btn" id="libFavoriteSelected" isDisabled={!picked.some((bookmark) => !bookmark.fav)}
              onPress={() => favorite(ids, true)}>{t('libMakeFavorite')}</Button>
          )}
          <Button className="btn" id="libUnfavoriteSelected" isDisabled={!picked.some((bookmark) => bookmark.fav)}
            onPress={() => favorite(ids, false)}>{t('libRemoveFavorite')}</Button>
        </SelectBar>
      ) : (
        <div className="btns">
          <Button className="btn" id="libAdd" onPress={() => setEditing('new')}><Plus aria-hidden />{t('libAddAddress')}</Button>
          <Button className="btn" id="libSelect" isDisabled={!all.length} onPress={() => setSelecting(true)}>
            <ListChecks aria-hidden />{t('libSelect')}
          </Button>
          {favorites && (
            <Button className="btn" id="libSort" isDisabled={all.length < 2} onPress={() => send({ t: 'bm', op: 'sort' })}>
              <ArrowDownAZ aria-hidden />{t('libSortAZ')}
            </Button>
          )}
        </div>
      )}
      {bookmarks === null ? <p className="muted small">{t('libLoading')}</p>
        : !all.length ? <p className="muted small" id="libEmpty">{favorites ? t('noFavorites') : t('libNoBookmarks')}</p>
        : !shown.length ? <p className="muted small">{t('libNoMatches')}</p> : null}
      <GridList className="list lib-list" id={favorites ? 'libFavorites' : 'libBookmarks'}
        aria-label={favorites ? t('favorites') : t('libBookmarks')} items={shown}
        selectionMode={selecting ? 'multiple' : 'none'} selectionBehavior="toggle" selectedKeys={selected}
        onSelectionChange={(keys) => setSelected(keys === 'all' ? new Set(shown.map((bookmark) => bookmark.id)) : new Set([...keys].map(String)))}
        onAction={selecting ? undefined : (key) => { const bookmark = all.find((other) => other.id === key); if (bookmark) open(bookmark, false); }}
        dragAndDropHooks={favorites ? dragAndDropHooks : undefined}>
        {(bookmark) => {
          const title = bookmark.title || host(bookmark.url);
          const index = all.findIndex((other) => other.id === bookmark.id);
          const items = [
            { id: 'newTab', label: t('openInNewTab'), run: () => open(bookmark, true) },
            { id: 'edit', label: t('libEdit'), run: () => setEditing(bookmark) },
            ...(favorites && !query.trim() ? [
              ...(index > 0 ? [{ id: 'top', label: t('libMoveTop'), run: () => move(bookmark, 0) },
                { id: 'up', label: t('libMoveUp'), run: () => move(bookmark, index - 1) }] : []),
              ...(index < all.length - 1 ? [{ id: 'down', label: t('libMoveDown'), run: () => move(bookmark, index + 1) }] : []),
            ] : []),
            bookmark.fav
              ? { id: 'unfavorite', label: t('libRemoveFavorite'), run: () => favorite([bookmark.id], false) }
              : { id: 'favorite', label: t('libMakeFavorite'), run: () => favorite([bookmark.id], true) },
            { id: 'delete', label: t('libDelete'), danger: true, run: () => remove([bookmark.id]) },
          ];
          return (
            <GridListItem id={bookmark.id} textValue={title} className="item glass lib-row" data-bm={bookmark.id}>
              {({ selectionMode, allowsDragging }) => (
                <>
                  {selectionMode === 'multiple' && <SelectBox />}
                  {allowsDragging && (
                    <Button slot="drag" className="btn plain icon-only lib-grip" aria-label={t('libDrag', title)}><GripVertical aria-hidden /></Button>
                  )}
                  <span className="main">
                    <span className="ellipsis">{title}</span>
                    <span className="small muted ellipsis">{host(bookmark.url)}</span>
                  </span>
                  {!favorites && bookmark.fav && <Star aria-label={t('libIsFavorite')} className="lib-star" />}
                  {selectionMode !== 'multiple' && <RowMenu label={title} items={items} />}
                </>
              )}
            </GridListItem>
          );
        }}
      </GridList>
      {!selecting && all.length > 0 && (
        <Button className="btn danger wide" id="libDeleteAll" onPress={() => setAsk({
          title: t('libDeleteAll'), text: favorites ? t('libDeleteAllFavoritesText') : t('libDeleteAllText'),
          run: () => send({ t: 'bm', op: 'deleteAll', scope: favorites ? 'favorites' : 'all' }),
        })}><Trash2 aria-hidden />{t('libDeleteAll')}</Button>
      )}
      <EditDialog editing={editing} favorite={favorites} onClose={() => setEditing(null)} />
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}

export function FavoritesPage(_: PageProps) {
  return <BookmarkList favorites />;
}

export function BookmarksPage(_: PageProps) {
  return (
    <>
      <BookmarkList favorites={false} />
      <BookmarkFiles />
    </>
  );
}
