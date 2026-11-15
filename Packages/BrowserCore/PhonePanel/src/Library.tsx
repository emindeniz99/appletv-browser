// The Library (Tabs > Library; docs/remote.md, The Library on the phone): a sheet that opens on a
// root list and pushes one page per row, with Back. What is slow or impossible with a Siri Remote
// happens here: many items at once, typed addresses, search. The TV keeps everything; the pages
// read it a list at a time (libraryData.ts) and send each edit, a many-item one as one command.

import { useEffect, useState, type ReactNode } from 'react';
import { Button } from 'react-aria-components';
import { Activity, Bookmark, ChevronRight, Glasses, Globe, History, ListFilter, Puzzle, Settings, Star } from 'lucide-react';
import { useStore } from './store';
import { t, type Key } from './strings';
import { Sheet } from './ui';
import { BookmarksPage, FavoritesPage } from './LibraryBookmarks';
import { HistoryPage } from './LibraryHistory';
import { SavedPage } from './LibrarySaved';
import { WebsitesPage } from './LibraryWebsites';
import { SettingsPage, settingsDetailTitle } from './LibrarySettings';
import { AddOnsPage, addOnTitle } from './AddOns';
import { DiagnosticsPage } from './LibraryDiagnostics';
import type { PageProps } from './LibraryParts';
import { FiltersPage } from './LibraryFilters';
import { hasPendingRule } from './filtersData';


/** The root's rows, in this order. A new row is one more entry here. */
const PAGES: {
  id: string; title: Key; hint: Key; icon: ReactNode; Page: (props: PageProps) => ReactNode;
  /** The sheet's title over one of the page's details; the detail itself when absent (a site). */
  detailTitle?: (detail: string) => string;
  /** Guest has it too (its own session's settings); the other pages are a profile's lists. */
  guest?: boolean;
}[] = [
  { id: 'favorites', title: 'favorites', hint: 'libFavoritesHint', icon: <Star aria-hidden />, Page: FavoritesPage },
  { id: 'bookmarks', title: 'libBookmarks', hint: 'libBookmarksHint', icon: <Bookmark aria-hidden />, Page: BookmarksPage },
  { id: 'saved', title: 'libSaved', hint: 'libSavedHint', icon: <Glasses aria-hidden />, Page: SavedPage },
  { id: 'history', title: 'libHistory', hint: 'libHistoryHint', icon: <History aria-hidden />, Page: HistoryPage },
  { id: 'websites', title: 'libWebsites', hint: 'libWebsitesHint', icon: <Globe aria-hidden />, Page: WebsitesPage },
  { id: 'settings', title: 'libSettings', hint: 'libSettingsHint', icon: <Settings aria-hidden />, Page: SettingsPage,
    detailTitle: settingsDetailTitle, guest: true },
  { id: 'addons', title: 'addOns', hint: 'addOnsHint', icon: <Puzzle aria-hidden />, Page: AddOnsPage, detailTitle: addOnTitle },
  { id: 'filters', title: 'filtersTitle', hint: 'libFiltersHint', icon: <ListFilter aria-hidden />, Page: FiltersPage },
  // The TV's log; Guest reads it too, with no address in it.
  { id: 'diagnostics', title: 'libDiagnostics', hint: 'libDiagnosticsHint', icon: <Activity aria-hidden />,
    Page: DiagnosticsPage, guest: true },
];

export function LibrarySheet({ isOpen, onClose }: { isOpen: boolean; onClose: () => void }) {
  const { state } = useStore();
  const [page, setPage] = useState<string | null>(null);
  const [detail, setDetail] = useState<string | null>(null);
  // Each opening starts at the root; another profile has other lists.
  useEffect(() => {
    if (isOpen) {
      // The This Site sheet's Add Rule opens My Filters with the rule.
      setPage(hasPendingRule() ? 'filters' : null);
      setDetail(null);
    }
  }, [isOpen]);
  const profile = state?.profile?.id;
  useEffect(() => setDetail(null), [profile]);
  const current = PAGES.find((entry) => entry.id === page);
  const guest = !!state?.profile?.guest;
  const back = detail && current ? { label: t(current.title), onPress: () => setDetail(null) }
    : current ? { label: t('library'), onPress: () => setPage(null) } : null;
  return (
    <Sheet title={detail ? (current?.detailTitle?.(detail) ?? detail) : current ? t(current.title) : t('library')} isOpen={isOpen} onClose={onClose} id="librarySheet"
      back={back}>
      {current && (!guest || current.guest) ? (
        <current.Page detail={detail} openDetail={setDetail} />
      ) : (
        <>
        {guest && <p className="muted small" id="libGuest">{t('libGuest')}</p>}
        <ul className="list" id="libraryRoot">
          {PAGES.filter((entry) => !guest || entry.guest).map((entry) => (
            <li key={entry.id}>
              <Button className="item glass lib-root" data-page={entry.id} onPress={() => setPage(entry.id)}>
                <span className="lib-icon">{entry.icon}</span>
                <span className="main">
                  <span className="ellipsis">{t(entry.title)}</span>
                  <span className="small muted ellipsis">{t(entry.hint)}</span>
                </span>
                <ChevronRight aria-hidden className="faint" />
              </Button>
            </li>
          ))}
        </ul>
        </>
      )}
    </Sheet>
  );
}
