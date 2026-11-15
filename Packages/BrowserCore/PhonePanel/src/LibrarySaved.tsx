// Save for Later in the Library: the profile's saved pages, newest saved first, as the TV's own
// list shows them (docs/remote.md, The Library on the phone). A tap opens the page on the TV and
// marks it read, as opening it from the TV's list does; each row's menu opens it in a new tab,
// marks it read or unread, or deletes it. Show Unread hides the read ones, and Select deletes or
// marks many at once.

import { useEffect, useMemo, useState } from 'react';
import { Button, GridList, GridListItem } from 'react-aria-components';
import { CheckCheck, ListChecks, ListFilter, Trash2 } from 'lucide-react';
import { counted, RowMenu, Search, SelectBar, SelectBox, type PageProps } from './LibraryParts';
import { loadSaved, sendIds, useLibrary, useList, type SavedPage as Saved } from './libraryData';
import { send, toast } from './store';
import { t } from './strings';
import { Confirm, host } from './ui';

type Ask = { title: string; text: string; run: () => void };

const fold = (text: string) => text.normalize('NFD').replace(/\p{Diacritic}/gu, '').toLowerCase();

export function SavedPage(_: PageProps) {
  const { saved } = useLibrary();
  const [query, setQuery] = useState('');
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [selecting, setSelecting] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [ask, setAsk] = useState<Ask | null>(null);
  useList('saved', loadSaved);

  const all = saved ?? [];
  const shown = useMemo(() => {
    const words = fold(query.trim());
    return all.filter((page) => (!unreadOnly || !page.read)
      && (!words || fold(page.title).includes(words) || fold(page.url).includes(words)));
  }, [all, query, unreadOnly]);
  useEffect(() => {
    setSelected((current) => new Set([...current].filter((id) => all.some((page) => page.id === id))));
  }, [saved]);

  const open = (page: Saved, newTab: boolean) => {
    if (!send({ t: 'open', text: page.url, newTab })) return;
    toast(t(newTab ? 'openedNewTab' : 'opened'));
    if (!page.read) send({ t: 'saved', op: 'read', ids: [page.id], on: true });
  };
  const mark = (ids: string[], read: boolean) => {
    sendIds({ t: 'saved', op: 'read', on: read }, ids);
    setSelected(new Set());
  };
  const remove = (ids: string[]) => setAsk({
    title: t('libDelete'), text: t('libDeleteSavedText', counted(ids.length, 'libOnePage', 'libPageCount')),
    run: () => {
      sendIds({ t: 'saved', op: 'delete' }, ids);
      setSelected(new Set());
    },
  });

  return (
    <>
      <Search value={query} onChange={setQuery} label={t('libSearchSaved')} id="libSavedSearch" />
      {selecting ? (
        <SelectBar count={selected.size} total={shown.length} onAll={() => setSelected(new Set(shown.map((page) => page.id)))}
          onNone={() => setSelected(new Set())} onDone={() => { setSelecting(false); setSelected(new Set()); }}>
          <Button className="btn" id="libSavedMarkRead" isDisabled={!selected.size} onPress={() => mark([...selected], true)}>
            <CheckCheck aria-hidden />{t('libMarkRead')}
          </Button>
          <Button className="btn danger" id="libDeleteSelected" isDisabled={!selected.size} onPress={() => remove([...selected])}>
            <Trash2 aria-hidden />{t('libDelete')}
          </Button>
        </SelectBar>
      ) : (
        <div className="btns">
          <Button className="btn" id="libSelect" isDisabled={!shown.length} onPress={() => setSelecting(true)}>
            <ListChecks aria-hidden />{t('libSelect')}
          </Button>
          <Button className="btn" id="libSavedFilter" isDisabled={!all.length} onPress={() => setUnreadOnly(!unreadOnly)}>
            <ListFilter aria-hidden />{t(unreadOnly ? 'libShowAll' : 'libShowUnread')}
          </Button>
        </div>
      )}
      {!shown.length && (
        <p className="muted small" id="libEmpty">
          {saved === null ? t('libLoading') : !all.length ? t('libNoSaved') : query.trim() ? t('libNoMatches') : t('libAllRead')}
        </p>
      )}
      <GridList className="list lib-list" id="libSaved" aria-label={t('libSaved')}
        selectionMode={selecting ? 'multiple' : 'none'} selectionBehavior="toggle" selectedKeys={selected}
        onSelectionChange={(keys) => setSelected(keys === 'all' ? new Set(shown.map((page) => page.id)) : new Set([...keys].map(String)))}
        onAction={selecting ? undefined : (key) => { const page = shown.find((other) => other.id === key); if (page) open(page, false); }}>
        {shown.map((page) => {
          const title = page.title || host(page.url);
          const site = host(page.url).replace(/^www\./, '');
          return (
            <GridListItem key={page.id} id={page.id} textValue={title} className="item glass lib-row" data-saved={page.id}>
              {({ selectionMode }) => (
                <>
                  {selectionMode === 'multiple' && <SelectBox />}
                  <span className="main">
                    <span className="ellipsis">{title}</span>
                    <span className="small muted ellipsis">{site}{page.read ? '' : ` · ${t('libUnread')}`}</span>
                  </span>
                  {selectionMode !== 'multiple' && (
                    <RowMenu label={title} items={[
                      { id: 'newTab', label: t('openInNewTab'), run: () => open(page, true) },
                      { id: 'read', label: t(page.read ? 'libMarkUnread' : 'libMarkRead'), run: () => mark([page.id], !page.read) },
                      { id: 'delete', label: t('libDelete'), danger: true, run: () => remove([page.id]) },
                    ]} />
                  )}
                </>
              )}
            </GridListItem>
          );
        })}
      </GridList>
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}
