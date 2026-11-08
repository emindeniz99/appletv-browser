// Pointer mode: the trackpad (or the TV's screen list when the TV shows its menu or a panel) and
// the Siri Remote's four buttons under the thumb.

import { useEffect, useRef, useState } from 'react';
import { Button } from 'react-aria-components';
import { Check, ChevronLeft, Circle, House, Menu, MousePointer2 } from 'lucide-react';
import { flush, queue } from './motion';
import { send, useStore } from './store';
import { t } from './strings';
import type { Screen } from './types';
import { HoldButton } from './ui';

/** One finger moves; a tap (under 200 ms and 10 px) clicks; a second tap within 300 ms is the
 *  second click of a double click; two fingers scroll. A Mac's mouse drags, clicks and wheels. */
function Trackpad({ speed, offline }: { speed: number; offline: boolean }) {
  const surface = useRef<HTMLDivElement>(null);
  const layer = useRef<HTMLDivElement>(null);
  const [used, setUsed] = useState(false);
  const [scrolling, setScrolling] = useState(false);
  const speedRef = useRef(speed);
  speedRef.current = speed;

  useEffect(() => {
    const el = surface.current;
    if (!el) return;
    type Point = { x: number; y: number };
    let gesture: { start: number; origin: Point; last: Point; fingers: number; current: number; moved: boolean } | null = null;
    let lastTap = 0;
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
    const begin = (point: Point, fingers: number) => {
      gesture = { start: Date.now(), origin: point, last: point, fingers, current: fingers, moved: false };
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
      if (!g || g.moved || g.fingers !== 1 || Date.now() - g.start >= 200) return;
      flush();
      const now = Date.now();
      const double = now - lastTap < 300;
      lastTap = double ? 0 : now;
      send({ t: double ? 'd' : 'c' });
      ripple(g.origin, double);
    };
    const touchStart = (event: TouchEvent) => {
      event.preventDefault();
      if (!gesture) begin(center(event.touches), event.touches.length);
      else track(center(event.touches), event.touches.length);
    };
    const touchMove = (event: TouchEvent) => {
      event.preventDefault();
      track(center(event.touches), event.touches.length);
    };
    const touchEnd = (event: TouchEvent) => {
      event.preventDefault();
      if (event.touches.length === 0) end();
      else track(center(event.touches), event.touches.length);
    };
    const touchCancel = () => {
      gesture = null;
      setScrolling(false);
    };
    const mouseDown = (event: MouseEvent) => begin({ x: event.clientX, y: event.clientY }, 1);
    const mouseMove = (event: MouseEvent) => {
      if (gesture && event.buttons) track({ x: event.clientX, y: event.clientY }, 1);
    };
    const mouseUp = () => {
      if (gesture) end();
    };
    const wheel = (event: WheelEvent) => {
      event.preventDefault();
      queue('s', event.deltaX, event.deltaY);
    };
    const options = { passive: false };
    el.addEventListener('touchstart', touchStart, options);
    el.addEventListener('touchmove', touchMove, options);
    el.addEventListener('touchend', touchEnd, options);
    el.addEventListener('touchcancel', touchCancel);
    el.addEventListener('mousedown', mouseDown);
    addEventListener('mousemove', mouseMove);
    addEventListener('mouseup', mouseUp);
    el.addEventListener('wheel', wheel, options);
    return () => {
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
      className={`pad${used ? ' used' : ''}${scrolling ? ' scrolling' : ''}${offline ? ' offline' : ''}`}
      role="application"
      aria-roledescription={t('trackpad')}
      aria-label={t('trackpad')}
      aria-describedby="padHint"
      data-offline={t('reconnecting')}
      onContextMenu={(event) => event.preventDefault()}
    >
      <div className="hint" id="padHint"><MousePointer2 aria-hidden /><span>{t('padHint')}</span></div>
      <div className="layer" ref={layer} />
    </div>
  );
}

/** The TV's controls on a screen without the pointer; a tap presses one, named by the list's id
 *  and its place in it, so a tap on a list the TV has since replaced presses nothing. */
function ScreenList({ screen }: { screen: Screen }) {
  let place = 0;
  return (
    <div className="screenlist scroll" id="screen">
      <p className="small muted hint-line">{t('screenHint')}</p>
      {screen.sections.map((section, s) => (
        <div key={s} className="section">
          {section.title && <h3 className="section-h">{section.title}</h3>}
          <div className="list">
            {section.controls.map((control) => {
              const index = place++;
              const value = control.k === 'toggle' ? (control.v === '1' ? t('on') : control.v === '0' ? t('off') : control.v)
                : control.v;
              return (
                <Button
                  key={index}
                  className={`btn ctl${control.f ? ' focused' : ''}`}
                  isDisabled={!!control.d}
                  aria-current={control.f ? 'true' : undefined}
                  onPress={() => send({ t: 'ctl', id: screen.id, i: index })}
                >
                  <span className={`label${control.k === 'field' && !control.l ? ' faint' : ''}`}>
                    {control.l || (control.k === 'field' ? t('field') : '')}
                  </span>
                  {value ? <span className="value small muted">{value}</span> : control.s ? <Check aria-hidden /> : null}
                </Button>
              );
            })}
          </div>
        </div>
      ))}
      {place === 0 && <p className="muted">{t('screenEmpty')}</p>}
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
      <Button id={id} className="btn round" aria-label={label} onPress={() => press(b)}>{icon}</Button>
      <span className="lbl" aria-hidden="true">{label}</span>
    </div>
  );
  return (
    <div className="keys">
      <div className="k">
        <HoldButton id="keyBack" className="round" aria-label={t('back')} holdHint={t('holdForHistory')}
          onTap={() => press('back')} onHold={onHistory}><ChevronLeft aria-hidden /><span className="hold-dot" aria-hidden="true" /></HoldButton>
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
