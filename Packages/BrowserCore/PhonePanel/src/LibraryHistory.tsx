// History in the Library: the profile's whole history, which the TV searches (title and address)
// and sends newest first, 50 entries at a time; the phone groups them by day. A tap opens the page
// on the TV; each row's menu opens it in a new tab, deletes it, or deletes its whole site. Select
// mode deletes many, and Clear takes the last hour, today, today and yesterday, or everything,
// each after a question. Private tabs write nothing, so they never appear.

import { useEffect, useMemo, useState } from 'react';
import { Button, GridList, GridListHeader, GridListItem, GridListSection, Menu, MenuItem, MenuTrigger, Popover } from 'react-aria-components';
import { Eraser, ListChecks, Trash2 } from 'lucide-react';
import { afterTap, counted, RowMenu, Search, SelectBar, SelectBox, type PageProps } from './LibraryParts';
import { loadHistory, moreHistory, sendIds, useLibrary, useList, type HistoryEntry } from './libraryData';
import { send, toast } from './store';
import { lang, t, type Key } from './strings';
import { Confirm, host } from './ui';

type Ask = { title: string; text: string; run: () => void };

/** Clear's choices: the menu's label, then the question's title (its button) and text. */
const RANGES: { range: string; label: Key; title: Key; text: Key }[] = [
  { range: 'hour', label: 'libClearHour', title: 'libClearHourTitle', text: 'libClearHourText' },
  { range: 'today', label: 'libClearToday', title: 'libClearTodayTitle', text: 'libClearTodayText' },
  { range: 'yesterday', label: 'libClearYesterday', title: 'libClearYesterdayTitle', text: 'libClearYesterdayText' },
  { range: 'all', label: 'libClearAll', title: 'libClearAllTitle', text: 'libClearAllText' },
];

const dayKey = (date: Date) => `${date.getFullYear()}-${date.getMonth()}-${date.getDate()}`;

/** Today, Yesterday, or the date in the phone's language. */
function dayTitle(date: Date, now: Date): string {
  if (dayKey(date) === dayKey(now)) return t('libToday');
  const yesterday = new Date(now);
  yesterday.setDate(now.getDate() - 1);
  if (dayKey(date) === dayKey(yesterday)) return t('libYesterday');
  return date.toLocaleDateString(lang, { weekday: 'long', day: 'numeric', month: 'long',
    year: date.getFullYear() === now.getFullYear() ? undefined : 'numeric' });
}

function ClearMenu({ onPick }: { onPick: (range: (typeof RANGES)[number]) => void }) {
  return (
    <MenuTrigger>
      <Button className="btn" id="libClear"><Eraser aria-hidden />{t('libClear')}</Button>
      <Popover className="popover glass-strong" placement="bottom end">
        <Menu className="options" onAction={(key) => { const range = RANGES.find((entry) => entry.range === key); if (range) afterTap(() => onPick(range)); }}>
          {RANGES.map((entry) => (
            <MenuItem key={entry.range} id={entry.range} className="option" data-range={entry.range}>{t(entry.label)}</MenuItem>
          ))}
        </Menu>
      </Popover>
    </MenuTrigger>
  );
}

export function HistoryPage(_: PageProps) {
  const { history } = useLibrary();
  const [query, setQuery] = useState(history.q);
  const [selecting, setSelecting] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [ask, setAsk] = useState<Ask | null>(null);
  // Asked again with as many entries as are shown, when the TV says history changed.
  useList('history', () => loadHistory(query.trim(), history.items.length));
  // The TV searches; a pause in typing sends the words.
  useEffect(() => {
    const words = query.trim();
    if (words === history.q) return;
    const timer = setTimeout(() => loadHistory(words), 300);
    return () => clearTimeout(timer);
  }, [query]);
  useEffect(() => {
    setSelected((current) => new Set([...current].filter((id) => history.items.some((entry) => entry.id === id))));
  }, [history.items]);

  const groups = useMemo(() => {
    const now = new Date();
    const out: { key: string; title: string; items: HistoryEntry[] }[] = [];
    for (const entry of history.items) {
      const date = new Date(entry.at * 1000);
      const key = dayKey(date);
      if (out[out.length - 1]?.key !== key) out.push({ key, title: dayTitle(date, now), items: [] });
      out[out.length - 1].items.push(entry);
    }
    return out;
  }, [history.items]);

  const open = (entry: HistoryEntry, newTab: boolean) => {
    if (send({ t: 'open', text: entry.url, newTab })) toast(t(newTab ? 'openedNewTab' : 'opened'));
  };
  const remove = (ids: string[]) => setAsk({
    title: t('libDelete'), text: t('libDeleteHistoryText', counted(ids.length, 'libOnePage', 'libPageCount')),
    run: () => {
      sendIds({ t: 'hist', op: 'delete' }, ids);
      setSelected(new Set());
    },
  });
  const time = (entry: HistoryEntry) => new Date(entry.at * 1000).toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' });

  return (
    <>
      <Search value={query} onChange={setQuery} label={t('libSearchHistory')} id="libHistorySearch" />
      {selecting ? (
        <SelectBar count={selected.size} total={history.items.length} onAll={() => setSelected(new Set(history.items.map((entry) => entry.id)))}
          onNone={() => setSelected(new Set())} onDone={() => { setSelecting(false); setSelected(new Set()); }}>
          <Button className="btn danger" id="libDeleteSelected" isDisabled={!selected.size} onPress={() => remove([...selected])}>
            <Trash2 aria-hidden />{t('libDelete')}
          </Button>
        </SelectBar>
      ) : (
        <div className="btns">
          <Button className="btn" id="libSelect" isDisabled={!history.items.length} onPress={() => setSelecting(true)}>
            <ListChecks aria-hidden />{t('libSelect')}
          </Button>
          <ClearMenu onPick={(range) => setAsk({
            title: t(range.title), text: t(range.text), run: () => send({ t: 'hist', op: 'clear', range: range.range }),
          })} />
        </div>
      )}
      {!history.items.length && (
        <p className="muted small" id="libEmpty">{history.loading ? t('libLoading') : history.q ? t('libNoMatches') : t('libNoHistory')}</p>
      )}
      <GridList className="list lib-list" id="libHistory" aria-label={t('libHistory')}
        selectionMode={selecting ? 'multiple' : 'none'} selectionBehavior="toggle" selectedKeys={selected}
        onSelectionChange={(keys) => setSelected(keys === 'all' ? new Set(history.items.map((entry) => entry.id)) : new Set([...keys].map(String)))}
        onAction={selecting ? undefined : (key) => { const entry = history.items.find((other) => other.id === key); if (entry) open(entry, false); }}>
        {groups.map((group) => (
          <GridListSection key={group.key} id={group.key} className="lib-day">
            <GridListHeader className="section-h">{group.title}</GridListHeader>
            {group.items.map((entry) => {
              const title = entry.title || host(entry.url);
              const site = host(entry.url).replace(/^www\./, '');
              return (
                <GridListItem key={entry.id} id={entry.id} textValue={title} className="item glass lib-row" data-entry={entry.id}>
                  {({ selectionMode }) => (
                    <>
                      {selectionMode === 'multiple' && <SelectBox />}
                      <span className="main">
                        <span className="ellipsis">{title}</span>
                        <span className="small muted ellipsis">{site} · <span className="tabular">{time(entry)}</span></span>
                      </span>
                      {selectionMode !== 'multiple' && (
                        <RowMenu label={title} items={[
                          { id: 'newTab', label: t('openInNewTab'), run: () => open(entry, true) },
                          { id: 'delete', label: t('libDelete'), danger: true, run: () => remove([entry.id]) },
                          { id: 'site', label: t('libDeleteSite', site), danger: true, run: () => setAsk({
                            title: t('libDeleteSite', site), text: t('libDeleteSiteText', site),
                            run: () => send({ t: 'hist', op: 'site', id: entry.id }),
                          }) },
                        ]} />
                      )}
                    </>
                  )}
                </GridListItem>
              );
            })}
          </GridListSection>
        ))}
      </GridList>
      {history.more && (
        <Button className="btn wide" id="libMore" isDisabled={history.loading} onPress={moreHistory}>{t('libShowMore')}</Button>
      )}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}
