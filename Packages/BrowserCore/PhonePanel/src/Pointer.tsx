// Pointer mode: the trackpad (or the TV's screen list when the TV shows its menu or a panel) and
// the Siri Remote's four buttons under the thumb.

import { useEffect, useRef, useState } from 'react';
import { Button } from 'react-aria-components';
import { Check, ChevronDown, ChevronLeft, ChevronsUpDown, ChevronUp, Circle, House, Menu, Mouse, MousePointer2 } from 'lucide-react';
import { flush, queue } from './motion';
import { send, toast, useStore } from './store';
import { t } from './strings';
import type { Control, Screen } from './types';
import { HoldButton } from './ui';

/** The strip on the trackpad's right edge (the mockup's directions A and B): one finger dragged
 *  along it scrolls the page, so the pad works one-handed (owner, 2026-11-08). A drag that starts
 *  on it never moves the pointer: its events stop here, and the pad also ignores a touch that
 *  starts inside it. */
function ScrollStrip({ strip, offline }: { strip: React.RefObject<HTMLDivElement | null>; offline: boolean }) {
  const [active, setActive] = useState(false);
  const offlineRef = useRef(offline);
  offlineRef.current = offline;
  useEffect(() => {
    const el = strip.current;
    if (!el) return;
    let last: number | null = null;
    const start = (y: number) => {
      if (offlineRef.current) return;
      last = y;
      setActive(true);
    };
    const move = (y: number) => {
      if (last == null) return;
      queue('s', 0, (last - y) * 2);
      last = y;
    };
    // The last of the drag goes out as the finger lifts, not a frame later.
    const end = () => {
      if (last != null) flush();
      last = null;
      setActive(false);
    };
    const touchStart = (event: TouchEvent) => {
      event.preventDefault();
      event.stopPropagation();
      start(event.touches[0]?.clientY ?? 0);
    };
    const touchMove = (event: TouchEvent) => {
      event.preventDefault();
      event.stopPropagation();
      const y = event.touches[0]?.clientY;
      if (y != null) move(y);
    };
    const touchEnd = (event: TouchEvent) => {
      event.preventDefault();
      event.stopPropagation();
      if (!event.touches.length) end();
    };
    const mouseDown = (event: MouseEvent) => {
      event.stopPropagation();
      start(event.clientY);
    };
    const mouseMove = (event: MouseEvent) => {
      if (last != null && event.buttons) move(event.clientY);
    };
    const options = { passive: false };
    el.addEventListener('touchstart', touchStart, options);
    el.addEventListener('touchmove', touchMove, options);
    el.addEventListener('touchend', touchEnd, options);
    el.addEventListener('touchcancel', touchEnd, options);
    el.addEventListener('mousedown', mouseDown);
    addEventListener('mousemove', mouseMove);
    addEventListener('mouseup', end);
    return () => {
      el.removeEventListener('touchstart', touchStart);
      el.removeEventListener('touchmove', touchMove);
      el.removeEventListener('touchend', touchEnd);
      el.removeEventListener('touchcancel', touchEnd);
      el.removeEventListener('mousedown', mouseDown);
      removeEventListener('mousemove', mouseMove);
      removeEventListener('mouseup', end);
    };
  }, [strip]);
  return (
    <div ref={strip} id="scrollStrip" className={`strip${active ? ' on' : ''}`} aria-hidden="true">
      <ChevronUp /><ChevronsUpDown /><ChevronDown />
    </div>
  );
}

/** A computer's mouse, not a finger (C39): the page's main pointer hovers and is precise. An iPad
 *  with a trackpad still reports its touch screen as the main pointer, and stays a touch pad. */
const MOUSE = '(hover: hover) and (pointer: fine)';

function useMouse(): boolean {
  const [mouse, setMouse] = useState(() => matchMedia(MOUSE).matches);
  useEffect(() => {
    const query = matchMedia(MOUSE);
    const change = () => setMouse(query.matches);
    query.addEventListener('change', change);
    return () => query.removeEventListener('change', change);
  }, []);
  return mouse;
}

/** One finger moves; a tap (under 200 ms and 10 px) clicks; a second tap within 300 ms is the
 *  second click of a double click; two fingers scroll, and so does one finger on the strip at the
 *  right edge. A mouse drags, clicks and wheels. On a computer (`MOUSE`, C39) the pointer also
 *  follows the mouse over the pad with no button held, a press that does not move clicks however
 *  long it lasts, and Capture Mouse takes the mouse with Pointer Lock: every move goes to the TV,
 *  with no edge, until Esc (docs/remote.md, The panel). */
function Trackpad({ speed, offline }: { speed: number; offline: boolean }) {
  const surface = useRef<HTMLDivElement>(null);
  const layer = useRef<HTMLDivElement>(null);
  const strip = useRef<HTMLDivElement>(null);
  const [used, setUsed] = useState(false);
  const [scrolling, setScrolling] = useState(false);
  const [captured, setCaptured] = useState(false);
  const speedRef = useRef(speed);
  speedRef.current = speed;
  const mouse = useMouse();
  const mouseRef = useRef(mouse);
  mouseRef.current = mouse;

  useEffect(() => {
    const el = surface.current;
    if (!el) return;
    type Point = { x: number; y: number };
    let gesture: { start: number; origin: Point; last: Point; fingers: number; current: number; moved: boolean; mouse: boolean } | null = null;
    let lastTap = 0;
    /** Where the mouse last hovered over the pad, for the next hover move; null once it left. */
    let hovered: Point | null = null;
    const locked = () => document.pointerLockElement === el;
    const local = (p: Point): Point => {
      const box = el.getBoundingClientRect();
      return { x: p.x - box.left, y: p.y - box.top };
    };
    const ripple = (p: Point, double: boolean) => {
      if (!layer.current || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      const dot = document.createElement('span');
      dot.className = double ? 'ripple double' : 'ripple';
      const at = local(p);
      dot.style.left = `${at.x}px`;
      dot.style.top = `${at.y}px`;
      layer.current.append(dot);
      setTimeout(() => dot.remove(), 700);
    };
    const center = (list: TouchList): Point => {
      let x = 0;
      let y = 0;
      for (const touch of Array.from(list)) {
        x += touch.clientX;
        y += touch.clientY;
      }
      return { x: x / list.length, y: y / list.length };
    };
    const begin = (point: Point, fingers: number, mouse = false) => {
      gesture = { start: Date.now(), origin: point, last: point, fingers, current: fingers, moved: false, mouse };
      setUsed(true);
    };
    const track = (point: Point, fingers: number) => {
      const g = gesture;
      if (!g) return;
      const dx = point.x - g.last.x;
      const dy = point.y - g.last.y;
      g.last = point;
      // A finger added or lifted moves the centre; skip that jump.
      if (fingers !== g.current) {
        g.current = fingers;
        g.fingers = Math.max(g.fingers, fingers);
        setScrolling(fingers >= 2);
        return;
      }
      if (Math.abs(point.x - g.origin.x) > 10 || Math.abs(point.y - g.origin.y) > 10) g.moved = true;
      if (fingers >= 2) queue('s', -dx * 2, -dy * 2);
      else queue('m', dx * speedRef.current, dy * speedRef.current);
    };
    const end = () => {
      const g = gesture;
      gesture = null;
      setScrolling(false);
      // The last of a move or scroll goes out as the finger lifts, not a frame later.
      flush();
      if (!g || g.moved || g.fingers !== 1) return;
      // A computer's mouse press is a click however long it is held; a finger's must be a tap.
      if (Date.now() - g.start >= 200 && !(g.mouse && mouseRef.current)) return;
      const now = Date.now();
      const double = now - lastTap < 300;
      lastTap = double ? 0 : now;
      send({ t: double ? 'd' : 'c' });
      ripple(g.origin, double);
    };
    // targetTouches: the fingers that started on the pad itself, so a thumb on the strip is
    // never counted as a second finger here.
    const onStrip = (target: EventTarget | null) => !!strip.current && strip.current.contains(target as Node);
    /** The strip or Capture Mouse: a press there is theirs, never the pad's. */
    const onControl = (target: EventTarget | null) => onStrip(target) || !!(target as Element | null)?.closest?.('#captureMouse');
    const touchStart = (event: TouchEvent) => {
      event.preventDefault();
      if (!gesture && onControl(event.target)) return;
      if (!gesture) begin(center(event.targetTouches), event.targetTouches.length);
      else track(center(event.targetTouches), event.targetTouches.length);
    };
    const touchMove = (event: TouchEvent) => {
      event.preventDefault();
      track(center(event.targetTouches), event.targetTouches.length);
    };
    const touchEnd = (event: TouchEvent) => {
      event.preventDefault();
      if (event.targetTouches.length === 0) end();
      else track(center(event.targetTouches), event.targetTouches.length);
    };
    const touchCancel = () => {
      gesture = null;
      setScrolling(false);
    };
    const mouseDown = (event: MouseEvent) => {
      if (!onControl(event.target)) begin({ x: event.clientX, y: event.clientY }, 1, true);
    };
    const mouseMove = (event: MouseEvent) => {
      // Captured: the page's pointer stays put, so the move is the event's own movement.
      if (locked()) {
        if (gesture && (Math.abs(event.movementX) > 2 || Math.abs(event.movementY) > 2)) gesture.moved = true;
        queue('m', event.movementX * speedRef.current, event.movementY * speedRef.current);
        return;
      }
      if (gesture && event.buttons) {
        track({ x: event.clientX, y: event.clientY }, 1);
        return;
      }
      // Hover on a computer: from where the mouse last was over the pad, not over the strip.
      const over = mouseRef.current && !event.buttons && el.contains(event.target as Node) && !onControl(event.target);
      const point = { x: event.clientX, y: event.clientY };
      if (over && hovered) {
        queue('m', (point.x - hovered.x) * speedRef.current, (point.y - hovered.y) * speedRef.current);
        setUsed(true);
      }
      hovered = over ? point : null;
    };
    const mouseUp = () => {
      if (gesture) end();
    };
    const mouseLeave = () => {
      hovered = null;
    };
    const wheel = (event: WheelEvent) => {
      event.preventDefault();
      // A wheel that counts lines or pages (Firefox's) moves as far as one counting points.
      const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? el.clientHeight : 1;
      queue('s', event.deltaX * unit, event.deltaY * unit);
    };
    const lockChange = () => {
      hovered = null;
      setCaptured(locked());
    };
    const lockError = () => toast(t('captureFailed'));
    const options = { passive: false };
    el.addEventListener('touchstart', touchStart, options);
    el.addEventListener('touchmove', touchMove, options);
    el.addEventListener('touchend', touchEnd, options);
    el.addEventListener('touchcancel', touchCancel);
    el.addEventListener('mousedown', mouseDown);
    addEventListener('mousemove', mouseMove);
    addEventListener('mouseup', mouseUp);
    el.addEventListener('wheel', wheel, options);
    el.addEventListener('mouseleave', mouseLeave);
    document.addEventListener('pointerlockchange', lockChange);
    document.addEventListener('pointerlockerror', lockError);
    return () => {
      el.removeEventListener('mouseleave', mouseLeave);
      document.removeEventListener('pointerlockchange', lockChange);
      document.removeEventListener('pointerlockerror', lockError);
      if (locked()) document.exitPointerLock();
      el.removeEventListener('touchstart', touchStart);
      el.removeEventListener('touchmove', touchMove);
      el.removeEventListener('touchend', touchEnd);
      el.removeEventListener('touchcancel', touchCancel);
      el.removeEventListener('mousedown', mouseDown);
      removeEventListener('mousemove', mouseMove);
      removeEventListener('mouseup', mouseUp);
      el.removeEventListener('wheel', wheel);
    };
  }, []);

  return (
    <div
      ref={surface}
      id="surface"
      className={`pad${used ? ' used' : ''}${scrolling ? ' scrolling' : ''}${offline ? ' offline' : ''}${captured ? ' captured' : ''}`}
      role="application"
      aria-roledescription={t('trackpad')}
      aria-label={t('trackpad')}
      aria-describedby="padHint"
      data-offline={t('reconnecting')}
      onContextMenu={(event) => event.preventDefault()}
    >
      <div className="hint" id="padHint"><MousePointer2 aria-hidden /><span>{captured ? t('captureHint') : mouse ? t('padHintMouse') : t('padHint')}</span></div>
      <div className="layer" ref={layer} />
      <ScrollStrip strip={strip} offline={offline} />
      {mouse && !captured && !offline && (
        <Button id="captureMouse" className="btn small capture" onPress={() => surface.current?.requestPointerLock()}>
          <Mouse aria-hidden />{t('captureMouse')}
        </Button>
      )}
    </div>
  );
}

/** The TV's controls on a screen without the pointer; a tap presses one, named by the list's id
 *  and its place in it, so a tap on a list the TV has since replaced presses nothing. A row shows
 *  its title, the line under it on the TV (`h`) and its value; the TV's focus is a tint, a selected
 *  choice a check. Buttons the TV marks destructive (`x`) come last in their section, in red. */
export function ScreenList({ screen, id = 'screen' }: { screen: Screen; id?: string }) {
  let place = 0;
  const sections = screen.sections.map((section) => ({
    title: section.title,
    controls: section.controls.map((control) => ({ control, index: place++ })),
  }));
  const row = ({ control, index }: { control: Control; index: number }) => {
    const value = control.k === 'toggle' ? (control.v === '1' ? t('on') : control.v === '0' ? t('off') : control.v)
      : control.v;
    const label = control.l || (control.k === 'field' ? t('field') : '');
    return (
      <Button
        key={index}
        className={`ctl${control.f ? ' focused' : ''}${control.x ? ' destructive' : ''}${control.k === 'field' ? ' field-row' : ''}`}
        isDisabled={!!control.d}
        aria-current={control.f ? 'true' : undefined}
        aria-pressed={control.k === 'toggle' ? control.v === '1' : undefined}
        onPress={() => send({ t: 'ctl', id: screen.id, i: index })}
      >
        <span className="text">
          <span className={`label${control.k === 'field' && !control.l ? ' faint' : ''}`}>{label}</span>
          {control.h && <span className="desc small">{control.h}</span>}
        </span>
        {value ? <span className="value small">{value}</span> : control.s ? <Check className="check" aria-label={t('selected')} /> : null}
      </Button>
    );
  };
  return (
    <div className="screenlist" id={id}>
      <p className="small hint-line">{t('screenHint')}</p>
      <div className="screenlist-body scroll">
        {sections.map((section, s) => {
          const plain = section.controls.filter(({ control }) => !control.x);
          const destructive = section.controls.filter(({ control }) => control.x);
          return (
            <div key={s} className="section">
              {section.title && <h3 className="section-h">{section.title}</h3>}
              {plain.length > 0 && <div className="list">{plain.map(row)}</div>}
              {destructive.length > 0 && <div className="list danger-group">{destructive.map(row)}</div>}
            </div>
          );
        })}
        {place === 0 && <p className="muted">{t('screenEmpty')}</p>}
      </div>
    </div>
  );
}

/** Back, Menu, Home and Select: the remote's buttons (docs/remote.md, The remote's buttons). A held
 *  Back opens Tab History on the TV; Tabs has a button for it too. */
export function Keys({ onHistory }: { onHistory: () => void }) {
  const press = (b: string) => {
    flush();
    send({ t: 'btn', b });
  };
  const key = (id: string, label: string, icon: React.ReactNode, b: string) => (
    <div className="k">
      <Button id={id} className="btn round key" aria-label={label} onPress={() => press(b)}>{icon}</Button>
      <span className="lbl" aria-hidden="true">{label}</span>
    </div>
  );
  return (
    <div className="keys">
      <div className="k">
        <HoldButton id="keyBack" className="round key" aria-label={t('back')} holdHint={t('holdForHistory')}
          onTap={() => press('back')} onHold={onHistory}><ChevronLeft aria-hidden /></HoldButton>
        <span className="lbl" aria-hidden="true">{t('back')}</span>
      </div>
      {key('keyMenu', t('menu'), <Menu aria-hidden />, 'menu')}
      {key('keyHome', t('home'), <House aria-hidden />, 'home')}
      {key('keySelect', t('select'), <Circle aria-hidden />, 'select')}
    </div>
  );
}

export function PointerMode({ speed, onHistory }: { speed: number; onHistory: () => void }) {
  const { state, status } = useStore();
  const screen = state?.screen;
  return (
    <>
      {screen ? <ScreenList screen={screen} /> : <Trackpad speed={speed} offline={status !== 'open'} />}
      <Keys onHistory={onHistory} />
    </>
  );
}
