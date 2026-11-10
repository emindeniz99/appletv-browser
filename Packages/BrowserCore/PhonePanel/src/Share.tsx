// Open on TV (docs/design/open-on-tv.md): the banner for the link the loader is sending for the
// iOS Shortcut, and This phone > Add Open on TV Shortcut. The keys live in the loader's storage,
// which checks them; the panel only asks for a new one and hands it to the Shortcut.

import { useEffect, useState } from 'react';
import { Button, Switch } from 'react-aria-components';
import { Check, Clock, Lock, Send, Tv, TriangleAlert, X } from 'lucide-react';
import { toast, transport, useStore } from './store';
import { t, type Key } from './strings';
import type { ShareStatus } from './types';
import { Confirm, Sheet } from './ui';

const LINES: Record<Exclude<ShareStatus, 'idle'>, Key> = {
  waiting: 'shareSending', sending: 'shareSending', locked: 'shareLocked', opened: 'shareOpened',
  rejected: 'shareRejected', timeout: 'shareTimeout', invalid: 'shareInvalid', busy: 'shareBusy',
  expired: 'shareExpired', notSetUp: 'shareNotSetUp', notYours: 'shareNotYours', old: 'shareOld', bad: 'shareInvalid',
};
const GOOD: ShareStatus[] = ['waiting', 'sending', 'opened'];

/** The link Open on TV is sending, at the top of the panel (on the lock screen too), until closed. */
export function ShareBanner() {
  const { share } = useStore();
  const [closed, setClosed] = useState<string | null>(null);
  // A new link shows again, even to the same site as one closed before.
  useEffect(() => {
    if (share.status === 'waiting') setClosed(null);
  }, [share.status]);
  if (share.status === 'idle' || closed === `${share.status}|${share.host}`) return null;
  const icon = share.status === 'opened' ? <Check aria-hidden /> : share.status === 'locked' ? <Lock aria-hidden />
    : share.status === 'waiting' || share.status === 'sending' ? <Send aria-hidden />
    : share.status === 'timeout' || share.status === 'expired' ? <Clock aria-hidden /> : <TriangleAlert aria-hidden />;
  return (
    <div className="banner-row" id="share" data-status={share.status}>
      <div className={`banner${GOOD.includes(share.status) ? ' ok' : ''}`} role="status">
        {icon}<span className="grow small">{t(LINES[share.status], share.host)}</span>
      </div>
      <Button className="btn plain icon-only banner-close" aria-label={t('close')}
        onPress={() => setClosed(`${share.status}|${share.host}`)}><X aria-hidden /></Button>
    </div>
  );
}

/** Copies `text` within the tap: the clipboard API on a secure page, else a selected field and
 *  execCommand (the TV's own page is plain HTTP, where `navigator.clipboard` is missing). Send to
 *  Phone copies an address with it too. */
export function copy(text: string): boolean {
  if (window.isSecureContext && navigator.clipboard) {
    navigator.clipboard.writeText(text).catch(() => {});
    return true;
  }
  const field = document.createElement('textarea');
  field.value = text;
  field.readOnly = true;
  field.style.position = 'fixed';
  field.style.opacity = '0';
  document.body.append(field);
  field.select();
  field.setSelectionRange(0, text.length);
  let copied = false;
  try {
    copied = document.execCommand('copy');
  } catch {}
  field.remove();
  return copied;
}

/** This phone > Add Open on TV Shortcut: a new key for this browser, the setup text with it on the
 *  clipboard, and the Shortcut's iCloud link, all in one tap. The setup text is shown only when it
 *  could not be copied. */
export function ShortcutSheet({ isOpen, onClose }: { isOpen: boolean; onClose: () => void }) {
  const setup = transport.shortcut;
  const [manual, setManual] = useState<string | null>(null);
  const link = setup?.link ?? null;
  const go = () => {
    if (!setup) return;
    const text = setup.add();
    const copied = copy(text);
    if (link) window.open(link, '_blank', 'noopener');
    if (copied) {
      setManual(null);
      toast(t('shortcutCopied'));
    } else {
      setManual(text);
    }
  };
  return (
    <Sheet title={t('shortcutTitle')} isOpen={isOpen} onClose={() => { setManual(null); onClose(); }} id="shortcutSheet">
      <div className="card glass centered">
        <span className="app-icon" aria-hidden="true"><Tv /></span>
        <span className="small muted">{t('shortcutText')}</span>
      </div>
      <ol className="steps">
        <li>{link ? t('shortcutStep1') : t('shortcutStep1NoLink')}</li>
        <li>{link ? t('shortcutStep2') : t('shortcutRecipe')}</li>
        <li>{t('shortcutStep3')}</li>
      </ol>
      <Button className="btn primary wide" id="shortcutGo" isDisabled={!setup} onPress={go}>
        <Send aria-hidden />{link ? t('shortcutGo') : t('shortcutCopy')}
      </Button>
      {manual && (
        <div className="card glass">
          <span className="small">{t('shortcutManual')}</span>
          <textarea className="field tiny" id="shortcutSetup" readOnly rows={3} value={manual}
            onFocus={(event) => event.currentTarget.select()} />
        </div>
      )}
    </Sheet>
  );
}

/** This phone's part of Open on TV: add the Shortcut, where shared links open, forget the keys. */
export function ShortcutRows({ onAdd }: { onAdd: () => void }) {
  const setup = transport.shortcut;
  const [replace, setReplace] = useState(setup?.target === 'tab');
  const [keys, setKeys] = useState(setup?.keys ?? 0);
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  if (!setup) return null;
  return (
    <div className="card glass">
      <Button className="btn" id="phoneShortcut" onPress={onAdd}><Send aria-hidden />{t('shortcutButton')}</Button>
      <Switch className="setting switch" id="shareReplace" isSelected={replace}
        onChange={(on) => { setup.setTarget(on ? 'tab' : 'new'); setReplace(on); }}>
        <span className="grow">{t('shareReplace')}<br /><span className="tiny muted">{t('shareReplaceText')}</span></span>
        <span className="track" aria-hidden="true"><span className="thumb" /></span>
      </Switch>
      {keys > 0 && (
        <Button className="btn danger" id="shortcutForget" onPress={() => setAsk({
          title: t('shortcutForget'), text: t('shortcutForgetText'),
          run: () => { setup.forget(); setKeys(0); },
        })}>{t('shortcutForget')}</Button>
      )}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </div>
  );
}
