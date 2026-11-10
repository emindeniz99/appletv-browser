// Small shared pieces: a sheet, a button a hold changes, the toast.

import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Button, Dialog, Heading, Modal, ModalOverlay, type ButtonProps } from 'react-aria-components';
import { ChevronLeft, X } from 'lucide-react';
import { t } from './strings';
import { useStore } from './store';

/** A sheet from the bottom with a title and a close button (React Aria's modal dialog: focus is
 *  kept inside, Escape and a tap outside close it). `back` adds a Back button for a sheet with pages. */
export function Sheet({ title, isOpen, onClose, children, id, back }: {
  title: string; isOpen: boolean; onClose: () => void; children: ReactNode; id?: string;
  back?: { label: string; onPress: () => void } | null;
}) {
  return (
    <ModalOverlay className="scrim" isOpen={isOpen} onOpenChange={(open) => !open && onClose()} isDismissable>
      <Modal className="sheet glass-strong">
        <Dialog className="sheet-dialog" id={id}>
          <div className="grab" aria-hidden="true" />
          <header className="sheet-head">
            {back && (
              <Button className="btn plain sheet-back" id={id ? `${id}Back` : undefined} onPress={back.onPress}>
                <ChevronLeft aria-hidden /><span className="ellipsis">{back.label}</span>
              </Button>
            )}
            <Heading slot="title">{title}</Heading>
            <Button className="btn plain icon-only" aria-label={t('close')} onPress={onClose}><X aria-hidden /></Button>
          </header>
          <div className="sheet-body">{children}</div>
        </Dialog>
      </Modal>
    </ModalOverlay>
  );
}

/** A question before something that cannot be undone (Clear Site Data, Reset This Site). */
export function Confirm({ ask, onClose }: { ask: { title: string; text: string; run: () => void } | null; onClose: () => void }) {
  return (
    <ModalOverlay className="scrim center" isOpen={!!ask} onOpenChange={(open) => !open && onClose()} isDismissable>
      <Modal className="alert glass-strong">
        <Dialog role="alertdialog" className="alert-dialog">
          <Heading slot="title">{ask?.title}</Heading>
          <p className="small">{ask?.text}</p>
          <div className="btns">
            <Button className="btn" onPress={onClose}>{t('cancel')}</Button>
            <Button className="btn danger" autoFocus onPress={() => { ask?.run(); onClose(); }}>{ask?.title}</Button>
          </div>
        </Dialog>
      </Modal>
    </ModalOverlay>
  );
}

/** A tap does one thing, a hold another; a ring fills while held. A keyboard or VoiceOver
 *  activation is a tap, and each hold action is also reachable without holding. */
export function HoldButton({ onTap, onHold, holdMs = 550, holdHint, className = '', children, ...rest }: {
  onTap: () => void; onHold: () => void; holdMs?: number; holdHint: string; className?: string; children: ReactNode;
} & Omit<ButtonProps, 'onPress' | 'children' | 'className'>) {
  const [holding, setHolding] = useState(false);
  const timer = useRef(0);
  const held = useRef(false);
  useEffect(() => () => clearTimeout(timer.current), []);
  return (
    <Button
      {...rest}
      className={`btn hold ${className}${holding ? ' holding' : ''}`}
      style={{ '--hold': `${holdMs}ms` } as React.CSSProperties}
      aria-description={holdHint}
      onPressStart={(event) => {
        if (event.pointerType === 'keyboard' || event.pointerType === 'virtual') return;
        held.current = false;
        setHolding(true);
        timer.current = setTimeout(() => {
          held.current = true;
          setHolding(false);
          onHold();
        }, holdMs);
      }}
      onPressEnd={() => {
        clearTimeout(timer.current);
        setHolding(false);
      }}
      onPress={() => {
        if (!held.current) onTap();
        held.current = false;
      }}
    >
      {children}
      <svg className="hold-ring" viewBox="0 0 100 100" aria-hidden="true" preserveAspectRatio="none">
        <circle cx="50" cy="50" r="47" pathLength="100" transform="rotate(-90 50 50)" />
      </svg>
    </Button>
  );
}

export function Toast() {
  const { notice } = useStore();
  if (!notice) return <div className="toast-slot" role="status" aria-live="polite" />;
  return (
    <div className="toast-slot" role="status" aria-live="polite">
      <div key={notice.id} className={`toast glass-strong${notice.warn ? ' warn' : ''}`}>{notice.text}</div>
    </div>
  );
}

/** "1:02:03" or "2:03". */
export function formatTime(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor(s / 60) % 60;
  return `${h ? `${h}:${String(m).padStart(2, '0')}` : m}:${String(s % 60).padStart(2, '0')}`;
}

/** The host of an address, or the address itself. */
export function host(url: string | undefined | null): string {
  if (!url) return '';
  try {
    return new URL(url).host || url;
  } catch {
    return url;
  }
}
