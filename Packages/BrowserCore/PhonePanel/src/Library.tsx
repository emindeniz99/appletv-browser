// The Library (Tabs > Library; docs/remote.md, The Library on the phone): a sheet that opens on a
// root list and pushes one page per row, with Back. What is slow or impossible with a Siri Remote
// happens here: many items at once, typed addresses, search. The TV keeps everything; the pages
// read it a list at a time (libraryData.ts) and send each edit, a many-item one as one command.

import { useEffect, useState, type ReactNode } from 'react';
import { Button } from 'react-aria-components';
import { Bookmark, ChevronRight, Globe, History, Puzzle, Star } from 'lucide-react';
import { useStore } from './store';
import { t, type Key } from './strings';
import { Sheet } from './ui';
import { BookmarksPage, FavoritesPage } from './LibraryBookmarks';
import { HistoryPage } from './LibraryHistory';
import { WebsitesPage } from './LibraryWebsites';
import { AddOnsPage, addOnTitle } from './AddOns';
import type { PageProps } from './LibraryParts';


/** The root's rows, in this order. A new row is one more entry here. `detailTitle` names a detail
 *  the page opens inside itself in the sheet's header; without it the detail is its own title. */
const PAGES: {
  id: string; title: Key; hint: Key; icon: ReactNode; Page: (props: PageProps) => ReactNode;
  detailTitle?: (detail: string) => string;
}[] = [
  { id: 'favorites', title: 'favorites', hint: 'libFavoritesHint', icon: <Star aria-hidden />, Page: FavoritesPage },
  { id: 'bookmarks', title: 'libBookmarks', hint: 'libBookmarksHint', icon: <Bookmark aria-hidden />, Page: BookmarksPage },
  { id: 'history', title: 'libHistory', hint: 'libHistoryHint', icon: <History aria-hidden />, Page: HistoryPage },
  { id: 'websites', title: 'libWebsites', hint: 'libWebsitesHint', icon: <Globe aria-hidden />, Page: WebsitesPage },
  { id: 'addons', title: 'addOns', hint: 'addOnsHint', icon: <Puzzle aria-hidden />, Page: AddOnsPage, detailTitle: addOnTitle },
];

export function LibrarySheet({ isOpen, onClose }: { isOpen: boolean; onClose: () => void }) {
  const { state } = useStore();
  const [page, setPage] = useState<string | null>(null);
  const [detail, setDetail] = useState<string | null>(null);
  // Each opening starts at the root; another profile has other lists.
  useEffect(() => {
    if (isOpen) {
      setPage(null);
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
    <Sheet title={detail ? (current?.detailTitle?.(detail) ?? detail) : current ? t(current.title) : t('library')}
      isOpen={isOpen} onClose={onClose} id="librarySheet"
      back={back}>
      {guest ? <p className="muted small" id="libGuest">{t('libGuest')}</p> : current ? (
        <current.Page detail={detail} openDetail={setDetail} />
      ) : (
        <ul className="list" id="libraryRoot">
          {PAGES.map((entry) => (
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
      )}
    </Sheet>
  );
}
