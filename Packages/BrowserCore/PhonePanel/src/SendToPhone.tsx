// Send to Phone (docs/remote.md, Send to Phone): the TV's page opened, copied or shared on the
// phone. Three places:
// - This Site (the aA sheet) has the TV's page with Open on This Phone, Copy and Share; a private
//   tab's address is never in the state, so there the sheet says to send it from the TV's menu;
// - "Sent from the TV" at the top of the panel, when the TV's menu sends a page or a link;
// - This phone lists the last 10 sent here, in this page's own storage, without private tabs.
//
// The panel reaches the phone over plain HTTP at Home, where `navigator.share` and the async
// clipboard are missing: Copy then selects the address and runs execCommand('copy') (Share.tsx's
// `copy`), and when even that fails it shows the address selected for a manual copy. Share shows
// only where the browser has it (the public loader's HTTPS page). Open is a plain link to a new
// tab, which works on either.

import { useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { Button } from 'react-aria-components';
import { Copy, ExternalLink, Share as ShareIcon, Trash2, X } from 'lucide-react';
import { copy } from './Share';
import { listen, toast, useStore } from './store';
import { t } from './strings';
import { host } from './ui';

export interface SentItem {
  url: string;
  title: string;
  /** From a private tab: shown once, never kept. */
  private: boolean;
  at: number;
}

const LIST = 'tvremote.sentToPhone';
const MAX = 10;
/** Only addresses a phone opens as a page; anything else is never made a link. */
export const isWeb = (url: unknown): url is string => typeof url === 'string' && /^https?:\/\/[^\s]+$/i.test(url);

function readList(): SentItem[] {
  try {
    const items = JSON.parse(localStorage.getItem(LIST) || '[]');
    return Array.isArray(items) ? items.filter((item) => isWeb(item?.url) && !item.private).slice(0, MAX) : [];
  } catch {
    return [];
  }
}

let snapshot: { latest: SentItem | null; list: SentItem[] } = { latest: null, list: readList() };
const listeners = new Set<() => void>();
function update(fields: Partial<typeof snapshot>): void {
  snapshot = { ...snapshot, ...fields };
  for (const listener of listeners) listener();
}
function useSent() {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => snapshot);
}
function saveList(list: SentItem[]): void {
  try {
    if (list.length) localStorage.setItem(LIST, JSON.stringify(list));
    else localStorage.removeItem(LIST);
  } catch {}
  update({ list });
}

// `{"t":"sent","url","title","private"}` from the TV's Send to Phone.
listen((message) => {
  if (message.t !== 'sent' || !isWeb(message.url)) return;
  const item: SentItem = { url: message.url, title: String(message.title || host(message.url)),
    private: message.private === true, at: Date.now() };
  update({ latest: item });
  if (!item.private) saveList([item, ...snapshot.list.filter((other) => other.url !== item.url)].slice(0, MAX));
});

/** Open, Copy and Share for one address. Copy that could not reach the clipboard shows the address
 *  selected, for the phone's own Copy. */
function LinkActions({ url, title, id }: { url: string; title: string; id: string }) {
  const [manual, setManual] = useState(false);
  const field = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (manual) field.current?.select();
  }, [manual]);
  const canShare = typeof navigator.share === 'function';
  return (
    <>
      <div className="btns wrap-btns">
        <a className="btn primary" id={`${id}Open`} href={url} target="_blank" rel="noopener noreferrer">
          <ExternalLink aria-hidden />{t('sendOpen')}
        </a>
        <Button className="btn" id={`${id}Copy`} onPress={() => {
          if (copy(url)) {
            setManual(false);
            toast(t('sendCopied'));
          } else {
            setManual(true);
          }
        }}><Copy aria-hidden />{t('sendCopy')}</Button>
        {canShare && (
          <Button className="btn" id={`${id}Share`} onPress={() => { navigator.share({ url, title }).catch(() => {}); }}>
            <ShareIcon aria-hidden />{t('share')}
          </Button>
        )}
      </div>
      {manual && (
        <>
          <input ref={field} className="field tiny" id={`${id}Address`} readOnly value={url}
            onFocus={(event) => event.currentTarget.select()} />
          <span className="tiny muted">{t('sendCopyManual')}</span>
        </>
      )}
    </>
  );
}

/** "Sent from the TV": the last page the TV's menu sent, at the top of the panel until closed. */
export function SentCard() {
  const { latest } = useSent();
  if (!latest) return null;
  return (
    <div className="card glass" id="sentCard" data-url={latest.url} data-private={latest.private || undefined}>
      <div className="row between">
        <b className="small">{t('sendFromTV')}</b>
        <Button className="btn plain icon-only" id="sentClose" aria-label={t('close')} onPress={() => update({ latest: null })}>
          <X aria-hidden />
        </Button>
      </div>
      <span className="ellipsis">{latest.title}</span>
      <span className="small muted ellipsis">{host(latest.url)}</span>
      <LinkActions url={latest.url} title={latest.title} id="sent" />
      {latest.private && <span className="tiny muted">{t('sendPrivateKept')}</span>}
    </div>
  );
}

/** This Site's card for the page on the TV: Open on This Phone, Copy, Share. */
export function PageOnPhone() {
  const { state } = useStore();
  const page = state?.page;
  if (!page) {
    return state?.site?.isPrivate ? <p className="small muted" id="pagePrivate">{t('sendPrivatePage')}</p> : null;
  }
  if (!isWeb(page.url)) return null;
  return (
    <div className="card glass" id="pageOnPhone" data-url={page.url}>
      <b className="small">{t('sendThisPage')}</b>
      <span className="small muted ellipsis">{host(page.url)}</span>
      <LinkActions url={page.url} title={page.title} id="page" />
    </div>
  );
}

/** This phone's list of what the TV sent here, newest first. */
export function SentList() {
  const { list } = useSent();
  return (
    <div className="card glass" id="sentList">
      <b>{t('sendList')}</b>
      {list.length === 0 ? <span className="small muted">{t('sendListEmpty')}</span> : (
        <ul className="list">
          {list.map((item) => (
            <li key={item.url} className="row between" data-url={item.url}>
              <a className="main ellipsis link" href={item.url} target="_blank" rel="noopener noreferrer">
                <span className="ellipsis">{item.title}</span><br />
                <span className="tiny muted ellipsis">{host(item.url)}</span>
              </a>
              <Button className="btn plain icon-only" aria-label={`${item.title}: ${t('sendCopy')}`}
                onPress={() => {
                  const copied = copy(item.url);
                  toast(copied ? t('sendCopied') : t('sendCopyFailed'), !copied);
                }}>
                <Copy aria-hidden />
              </Button>
            </li>
          ))}
        </ul>
      )}
      {list.length > 0 && (
        <Button className="btn" id="sentListClear" onPress={() => saveList([])}><Trash2 aria-hidden />{t('sendListClear')}</Button>
      )}
    </div>
  );
}
