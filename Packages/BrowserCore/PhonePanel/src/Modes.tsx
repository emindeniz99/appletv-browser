// Scroll, Type, Tabs and Media: one job per screen (the mockup's direction C).

import { useEffect, useRef, useState } from 'react';
import { Button, Form, Input, Label, TextField } from 'react-aria-components';
import { ArrowDown, ArrowUp, ChevronsUpDown, Globe, History, House, Lock, Minus, Pause, Play, Plus, RotateCcw, RotateCw, LibraryBig, Scan, Tv, X } from 'lucide-react';
import { queue } from './motion';
import { send, toast, useStore } from './store';
import { t } from './strings';
import { SubtitlesCard } from './Subtitles';
import type { Favorite, Tab } from './types';
import { formatTime, HoldButton, host } from './ui';

/** The page zoom row: Zoom Out, the level (a tap is 100%), Zoom In, and optionally Fit to Width. */
export function ZoomRow({ fit }: { fit?: boolean }) {
  const { state } = useStore();
  const site = state?.site;
  const level = site ? `${Math.round(site.zoom * 100)}%` : '100%';
  return (
    <div className="btns">
      <Button className="btn" aria-label={t('zoomOut')} isDisabled={!site} onPress={() => send({ t: 'zoom', op: 'out' })}><Minus aria-hidden /></Button>
      <Button className="btn" id="zoomReset" aria-label={t('zoomReset', level)} isDisabled={!site} onPress={() => send({ t: 'zoom', op: 'reset' })}>{level}</Button>
      <Button className="btn" aria-label={t('zoomIn')} isDisabled={!site} onPress={() => send({ t: 'zoom', op: 'in' })}><Plus aria-hidden /></Button>
      {fit && (
        // A label as well as the icon: the icon alone did not say what it does (owner, 2026-11-08).
        <Button className="btn wrap fitbtn" isDisabled={!site?.actions.fit} onPress={() => send({ t: 'site', op: 'fit' })}>
          <Scan aria-hidden /><span>{t('fit')}</span>
        </Button>
      )}
    </div>
  );
}

// ---- Scroll ---------------------------------------------------------------------------------

/** How far Page Up and Page Down scroll: the largest one scroll command carries (the TV clamps to
 *  ±500 points and multiplies by its Scroll Speed). The protocol has no page step of its own. */
const PAGE = 500;

export function ScrollMode() {
  const surface = useRef<HTMLDivElement>(null);
  const [active, setActive] = useState(false);
  useEffect(() => {
    const el = surface.current;
    if (!el) return;
    let last: number | null = null;
    const start = (event: TouchEvent) => {
      event.preventDefault();
      last = event.touches[0]?.clientY ?? null;
      setActive(true);
    };
    const move = (event: TouchEvent) => {
      event.preventDefault();
      const y = event.touches[0]?.clientY;
      if (last == null || y == null) return;
      queue('s', 0, (last - y) * 2);
      last = y;
    };
    const end = (event: TouchEvent) => {
      event.preventDefault();
      if (event.touches.length) return;
      last = null;
      setActive(false);
    };
    const mouseDown = (event: MouseEvent) => {
      last = event.clientY;
      setActive(true);
    };
    const mouseMove = (event: MouseEvent) => {
      if (last == null || !event.buttons) return;
      queue('s', 0, (last - event.clientY) * 2);
      last = event.clientY;
    };
    const mouseUp = () => {
      last = null;
      setActive(false);
    };
    const wheel = (event: WheelEvent) => {
      event.preventDefault();
      queue('s', event.deltaX, event.deltaY);
    };
    const options = { passive: false };
    el.addEventListener('touchstart', start, options);
    el.addEventListener('touchmove', move, options);
    el.addEventListener('touchend', end, options);
    el.addEventListener('touchcancel', end, options);
    el.addEventListener('mousedown', mouseDown);
    addEventListener('mousemove', mouseMove);
    addEventListener('mouseup', mouseUp);
    el.addEventListener('wheel', wheel, options);
    return () => {
      el.removeEventListener('touchstart', start);
      el.removeEventListener('touchmove', move);
      el.removeEventListener('touchend', end);
      el.removeEventListener('touchcancel', end);
      el.removeEventListener('mousedown', mouseDown);
      removeEventListener('mousemove', mouseMove);
      removeEventListener('mouseup', mouseUp);
      el.removeEventListener('wheel', wheel);
    };
  }, []);
  const key = (event: React.KeyboardEvent) => {
    if (event.key === 'ArrowDown') queue('s', 0, 60);
    if (event.key === 'ArrowUp') queue('s', 0, -60);
  };
  return (
    <>
      <div ref={surface} id="scrollSurface" className={`scrollpad${active ? ' active' : ''}`} role="application"
        aria-label={t('scrollSurface')} tabIndex={0} onKeyDown={key}>
        <ChevronsUpDown aria-hidden />
        <span className="small">{t('scrollHint')}</span>
      </div>
      <div className="btns">
        <Button className="btn" onPress={() => send({ t: 's', dx: 0, dy: -PAGE })}><ArrowUp aria-hidden />{t('pageUp')}</Button>
        <Button className="btn" onPress={() => send({ t: 's', dx: 0, dy: PAGE })}><ArrowDown aria-hidden />{t('pageDown')}</Button>
      </div>
      <ZoomRow fit />
    </>
  );
}

// ---- Type -----------------------------------------------------------------------------------

function PromptCard() {
  const { state } = useStore();
  const prompt = state?.prompt;
  const [text, setText] = useState('');
  const field = useRef<HTMLInputElement>(null);
  const promptKey = prompt ? `${prompt.title ?? ''}|${prompt.secure}|${!!prompt.search}` : null;
  // A new prompt starts empty and takes the keyboard.
  useEffect(() => {
    setText('');
    if (promptKey) field.current?.focus();
  }, [promptKey]);
  if (!prompt) return null;
  const fill = (submit: boolean) => {
    if (send({ t: 'type', text, submit })) {
      setText('');
      toast(t('sent'));
    }
  };
  return (
    <Form className="card glass asking" id="prompt" validationBehavior="aria" onSubmit={(event) => { event.preventDefault(); fill(true); }}>
      <div className="row"><Tv aria-hidden /><span className="grow">
        {prompt.search ? t('tvAsksSearch') : <>{t('tvAsks')} <b>{prompt.title || t('text')}</b></>}
      </span></div>
      <TextField aria-label={prompt.search ? t('tvAsksSearch') : prompt.title || t('text')} value={text} onChange={setText}
        type={prompt.secure ? 'password' : 'text'}>
        <Input ref={field} id="promptText" className="field" autoComplete={prompt.secure ? 'current-password' : 'off'}
          autoCapitalize="off" autoCorrect="off" spellCheck={false} />
      </TextField>
      <div className="btns">
        <Button className="btn" onPress={() => fill(false)}>{t('fill')}</Button>
        <Button className="btn primary" type="submit">{t('go')}</Button>
      </div>
    </Form>
  );
}

/** The address field, as Safari's on the iPhone: it names the TV's site while it waits, and a tap
 *  puts the page's whole address in it, selected, so typing replaces it and a tap in it edits it.
 *  The address is `state.page`, which the TV leaves out over a private tab and while the profile is
 *  locked (RemoteState.swift): the field then starts empty, as before. */
function OpenCard() {
  const { state } = useStore();
  const address = state?.page?.url ?? '';
  const [text, setText] = useState('');
  const field = useRef<HTMLInputElement>(null);
  // The address the field was filled with, while nothing in it has changed since.
  const filled = useRef<string | null>(null);
  const fill = () => {
    if (text || !address) return;
    filled.current = address;
    // The value goes in by hand first, so the selection is made in the focus event itself; React
    // then finds the same value and leaves it, and the selection, alone.
    if (field.current) {
      field.current.value = address;
      field.current.select();
    }
    setText(address);
  };
  // A new page on the TV makes an untouched fill stale: the field follows it, or empties.
  useEffect(() => {
    if (filled.current === null || text !== filled.current) return;
    const focused = document.activeElement === field.current;
    filled.current = focused && address ? address : null;
    setText(filled.current ?? '');
  }, [address]);
  const edit = (value: string) => {
    if (value !== filled.current) filled.current = null;
    setText(value);
  };
  // Focus goes back to the field for typing; its onFocus is still this render's, which sees the
  // text being cleared, so it does not fill the address in again.
  const clear = () => {
    filled.current = null;
    setText('');
    field.current?.focus();
  };
  const open = (newTab: boolean) => {
    const value = text.trim();
    if (!value) return;
    if (send({ t: 'open', text: value, newTab })) {
      filled.current = null;
      setText('');
      toast(newTab ? t('openedNewTab') : t('opened'));
    }
  };
  return (
    // Not type="url": the field takes a search or an address without a scheme too, and the form's
    // native validation would refuse those before Open sent them (the URL keyboard comes from
    // inputMode).
    <Form className="card glass" validationBehavior="aria" onSubmit={(event) => { event.preventDefault(); open(false); }}>
      <TextField className="open-field" aria-label={t('openPlaceholder')} value={text} onChange={edit} onFocus={fill}>
        <Input ref={field} id="openText" className="field" placeholder={host(address) || t('openPlaceholder')} inputMode="url"
          autoComplete="off" autoCapitalize="off" autoCorrect="off" spellCheck={false} />
        {text && <Button id="openClear" className="btn plain icon-only" aria-label={t('clearText')} onPress={clear}><X aria-hidden /></Button>}
      </TextField>
      <div className="btns">
        <Button className="btn primary" type="submit">{t('open')}</Button>
        <Button className="btn" onPress={() => open(true)}>{t('openInNewTab')}</Button>
      </div>
    </Form>
  );
}

/** A tab's tile as the TV draws its site, the same tile its favourite has: the TV sends the letter,
 *  colour and ink. A tab on the start page has none and gets the TV's house. */
function TabTile({ tab }: { tab: Tab }) {
  if (!tab.color) return <span className="tile home" aria-hidden="true"><House /></span>;
  return <span className={tab.darkInk ? 'tile dark-ink' : 'tile'} aria-hidden="true" style={{ background: tab.color }}>
    {tab.letter ?? <Globe />}</span>;
}

/** A favourite's tile as the TV's start page draws it without an icon: the TV sends the letter, colour
 *  and ink, so a site looks the same on both. */
function FavoriteTile({ favorite }: { favorite: Favorite }) {
  return <span className={favorite.darkInk ? 'tile big dark-ink' : 'tile big'} aria-hidden="true" style={{ background: favorite.color }}>
    {favorite.letter ?? <Globe />}</span>;
}

function Favorites() {
  const { state } = useStore();
  const favorites = state?.favorites ?? [];
  if (!favorites.length) return <p className="muted small">{t('noFavorites')}</p>;
  return (
    <div className="favs" id="favList">
      {favorites.map((favorite) => (
        <Button key={favorite.id} className="fav" onPress={() => { if (send({ t: 'fav', id: favorite.id })) toast(t('opened')); }}>
          <FavoriteTile favorite={favorite} />
          <span className="ellipsis">{favorite.title}</span>
        </Button>
      ))}
    </div>
  );
}

export function TypeMode() {
  return (
    <div className="scroll stack">
      <PromptCard />
      <OpenCard />
      <h3 className="section-h">{t('favorites')}</h3>
      <Favorites />
    </div>
  );
}

// ---- Tabs -----------------------------------------------------------------------------------

export function TabsMode({ onHistory, onLibrary }: { onHistory: () => void; onLibrary: () => void }) {
  const { state } = useStore();
  const tabs = state?.tabs ?? [];
  const privateOnTV = !state?.page && !!state?.site?.isPrivate;
  return (
    <div className="scroll stack">
      {privateOnTV && <p className="note small"><Lock aria-hidden />{t('privateTabOnTV')}</p>}
      <ul className="list" id="tabList">
        {tabs.map((tab) => {
          const title = tab.title || host(tab.url) || t('newTab');
          return (
            <li key={tab.id} className={`item glass${tab.active ? ' active' : ''}`}>
              <TabTile tab={tab} />
              <Button className="main" aria-current={tab.active ? 'page' : undefined}
                onPress={() => { if (!tab.active) send({ t: 'tab', op: 'select', id: tab.id }); }}>
                <span className="ellipsis">{title}</span>
                <span className="small muted ellipsis">{host(tab.url)}</span>
              </Button>
              <Button className="btn plain icon-only" aria-label={t('closeTab', title)}
                onPress={() => send({ t: 'tab', op: 'close', id: tab.id })}><X aria-hidden /></Button>
            </li>
          );
        })}
        {!tabs.length && <li className="muted small">{t('noTabs')}</li>}
      </ul>
      <div className="btns">
        <Button className="btn" id="newTab" onPress={() => send({ t: 'tab', op: 'new' })}><Plus aria-hidden />{t('newTab')}</Button>
        <Button className="btn" isDisabled={!state?.site} onPress={onHistory}><History aria-hidden />{t('tabHistory')}</Button>
        <Button className="btn" id="libraryButton" onPress={onLibrary}><LibraryBig aria-hidden />{t('library')}</Button>
      </div>
      <p className="tiny muted">{t('tabHistoryHint')}</p>
    </div>
  );
}

// ---- Media ----------------------------------------------------------------------------------

/** The playhead moves on between states at the media's rate: the TV sends it only when it would be
 *  off by more than a second. */
function usePlayhead(): number | null {
  const { state, stateAt } = useStore();
  const media = state?.media;
  const [, tick] = useState(0);
  useEffect(() => {
    if (!media?.playing) return;
    const id = setInterval(() => tick((n) => n + 1), 250);
    return () => clearInterval(id);
  }, [media?.playing]);
  if (!media) return null;
  const time = media.time + (media.playing ? ((performance.now() - stateAt) / 1000) * media.rate : 0);
  return media.duration != null ? Math.min(time, media.duration) : time;
}

export function MediaMode() {
  const { state } = useStore();
  const media = state?.media;
  const playhead = usePlayhead();
  // While a finger is on the slider it shows where it is, not the playhead. A seek goes out when
  // the finger lifts; a change without a finger down (a tap that lands after its pointerup, the
  // keyboard, VoiceOver) goes out at once. Either way the slider follows the playhead again.
  const [seeking, setSeeking] = useState<number | null>(null);
  const dragging = useRef(false);
  const seekTo = (to: number | null) => {
    if (to != null) send({ t: 'media', op: 'seek', to });
    setSeeking(null);
  };
  if (!media || playhead == null) {
    return (
      <div className="media-wrap">
        <div className="card glass center-card" id="media"><Play aria-hidden /><span className="muted">{t('nothingPlaying')}</span></div>
        <StreamCard />
      </div>
    );
  }
  const live = media.duration == null;
  const shown = seeking ?? playhead;
  return (
    <div className="media-wrap">
      <div className="card glass media" id="media">
        <div className="row between">
          <b className="title">{media.title || t('video')}</b>
          <span className="small muted nowrap">{media.native ? t('player') : t('inPage')}</span>
        </div>
        {live ? <span className="live">● {t('live')}</span> : (
          <div>
            <input type="range" min={0} max={media.duration ?? 0} step={1} value={shown} aria-label={t('position')}
              aria-valuetext={formatTime(shown)}
              onPointerDown={() => { dragging.current = true; }}
              onChange={(event) => {
                const to = Number(event.target.value);
                if (dragging.current) setSeeking(to);
                else seekTo(to);
              }}
              onPointerUp={() => { dragging.current = false; seekTo(seeking); }}
              onPointerCancel={() => { dragging.current = false; setSeeking(null); }} />
            <div className="row between small muted tabular">
              <span>{formatTime(shown)}</span><span>-{formatTime((media.duration ?? 0) - shown)}</span>
            </div>
          </div>
        )}
        <div className="row media-keys">
          <Button className="btn round key" aria-label={t('back10')} isDisabled={live}
            onPress={() => send({ t: 'media', op: 'skip', by: -10 })}><RotateCcw aria-hidden /></Button>
          <HoldButton className="round primary big-play" holdMs={600} aria-label={t('playPause')} holdHint={t('holdForMenu')}
            onTap={() => send({ t: 'media', op: 'toggle' })} onHold={() => send({ t: 'btn', b: 'menuhold' })}>
            {media.playing ? <Pause aria-hidden /> : <Play aria-hidden />}
          </HoldButton>
          <Button className="btn round key" aria-label={t('forward10')} isDisabled={live}
            onPress={() => send({ t: 'media', op: 'skip', by: 10 })}><RotateCw aria-hidden /></Button>
        </div>
        <p className="tiny muted centered">{t('holdMenuHint')}</p>
      </div>
      <SubtitlesCard />
      <StreamCard />
    </div>
  );
}

/** Play Stream Address (C22): an address pasted here plays in the TV's player, with the Referer
 *  and cookies the page on the TV would send for it. The TV checks it again; this only keeps the
 *  button off until the field holds a web address. */
function StreamCard() {
  const [text, setText] = useState('');
  const address = text.trim();
  const valid = /^https?:\/\/[^\s/]+\S*$/i.test(address);
  const play = () => {
    if (!valid) return;
    if (send({ t: 'media', op: 'play', url: address })) {
      setText('');
      toast(t('streamSent'));
    }
  };
  return (
    // Not type="url" for the same reason as Open's field: the URL keyboard comes from inputMode.
    <Form className="card glass stack" id="stream" validationBehavior="aria" onSubmit={(event) => { event.preventDefault(); play(); }}>
      <b>{t('streamTitle')}</b>
      <TextField aria-label={t('streamField')} value={text} onChange={setText}>
        <Input id="streamText" className="field" placeholder="https://" inputMode="url"
          autoComplete="off" autoCapitalize="off" autoCorrect="off" spellCheck={false} />
      </TextField>
      <Button className="btn primary" id="streamPlay" type="submit" isDisabled={!valid}>{t('streamPlay')}</Button>
      <p className="tiny muted">{t('streamHint')}</p>
    </Form>
  );
}
