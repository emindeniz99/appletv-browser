// This Site (from "aA" in the status pill), This phone (from the pill itself), Add to Home Screen,
// and the one-time "Name this phone" card.

import { useEffect, useState } from 'react';
import { Button, Form, Input, Label, ListBox, ListBoxItem, Popover, Select, SelectValue, Switch, TextField } from 'react-aria-components';
import { ChevronDown, House, ListFilter, Scan, Share, ShieldCheck, TriangleAlert } from 'lucide-react';
import { measureRoundTrip, send, toast, transport, useStore } from './store';
import { known, t, type Key } from './strings';
import type { Setting } from './types';
import { Confirm, Sheet } from './ui';
import { ZoomRow } from './Modes';
import { ShortcutRows } from './Share';
import { PageOnPhone, SentList } from './SendToPhone';

// ---- This Site ------------------------------------------------------------------------------

/** The values the panel knows; Minimum Font Size and Text Size come with the state. */
const CHOICES: Record<string, string[]> = {
  requestAs: ['appleTV', 'iPhone', 'iPad', 'desktop'], dark: ['off', 'on', 'automatic'], pointer: ['smartFocus', 'pointer', 'clicksOnly', 'keys'],
  autoplay: ['block'], popups: ['block', 'allow'], javaScript: ['off'], boldText: ['on', 'off'], hideStickyBars: ['on', 'off'],
  thirdParty: ['block', 'video'],
};
/** The TV sends the rows in This Site's order; a heading goes before each of its sections. */
const GROUPS: Record<string, Key> = { pointer: 'pageGroup', minimumFontSize: 'readingGroup', cookieBanners: 'privacyGroup' };

const word = (key: string) => (known(key) ? t(key) : key);
/** Values whose word is not under their own name: "pointer" is also the setting's, Pointer Mode. */
const VALUE_WORDS: Record<string, Key> = {
  pointer: 'pointerChoice', video: 'libValueVideoSites',
};

function valueLabel(key: string, value: string): string {
  if (key === 'textSize') return `${value}%`;
  if (key === 'minimumFontSize') return value === '0' ? t('off') : `${value} px`;
  return word(VALUE_WORDS[value] ?? value);
}

function defaultLabel(setting: Setting): string {
  switch (setting.key) {
    case 'autoplay': return t('allow');
    case 'javaScript': return t('on');
    case 'popups': return t('defaultIs', t('afterClick'));
    case 'thirdParty': return t('defaultIs', setting.fallback ? valueLabel(setting.key, setting.fallback) : t('allow'));
    default: return setting.fallback ? t('defaultIs', valueLabel(setting.key, setting.fallback)) : t('default');
  }
}

/** The key the Select uses for Default (null on the wire). */
const DEFAULT = '__default';

function SettingRow({ setting }: { setting: Setting }) {
  const name = word(setting.key);
  const choices = CHOICES[setting.key] ?? setting.choices;
  if (!choices) {
    // A switch with a list of its own (Block Ads and Trackers and the like): on or off, never Default.
    return (
      <Switch className="setting switch" isSelected={setting.value === 'on'} isDisabled={!setting.enabled}
        onChange={(on) => send({ t: 'site', key: setting.key, value: on ? 'on' : 'off' })}>
        <span className="grow">{name}</span>
        <span className="track" aria-hidden="true"><span className="thumb" /></span>
      </Switch>
    );
  }
  const items = [{ id: DEFAULT, label: defaultLabel(setting) }, ...choices.map((value) => ({ id: value, label: valueLabel(setting.key, value) }))];
  return (
    <Select className="setting" value={setting.value ?? DEFAULT} isDisabled={!setting.enabled} aria-label={name}
      onChange={(key) => send({ t: 'site', key: setting.key, value: key === DEFAULT || key == null ? null : String(key) })}>
      <Label className="grow">{name}</Label>
      <Button className="pick"><SelectValue className="pick-value" /><ChevronDown aria-hidden /></Button>
      <Popover className="popover glass-strong" placement="bottom end">
        <ListBox className="options" items={items}>
          {(item) => <ListBoxItem className="option" id={item.id}>{item.label}</ListBoxItem>}
        </ListBox>
      </Popover>
    </Select>
  );
}

export function SiteSheet({ isOpen, onClose, onAddRule }: {
  isOpen: boolean; onClose: () => void; onAddRule: (site: string) => void;
}) {
  const { state } = useStore();
  const site = state?.site;
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  const actions = site?.actions ?? {};
  return (
    <Sheet title={t('thisSiteButton')} isOpen={isOpen} onClose={onClose} id="siteSheet">
      <PageOnPhone />
      {!site ? <p className="muted">{t('noPage')}</p> : (
        <>
          <div className="card glass">
            <b className="ellipsis" id="siteName">{site.name || (site.isPrivate ? t('privateTab') : '')}</b>
            <ZoomRow />
            <div className="btns">
              <Button className="btn wrap" isDisabled={!actions.fit} onPress={() => send({ t: 'site', op: 'fit' })}><Scan aria-hidden /><span>{t('fit')}</span></Button>
              <Button className="btn wrap" isDisabled={!actions.home} onPress={() => send({ t: 'site', op: 'home' })}><House aria-hidden /><span>{t('setHome')}</span></Button>
              <Button className="btn wrap" id="siteAddRule" isDisabled={!site.name || site.isPrivate}
                onPress={() => site.name && onAddRule(site.name)}><ListFilter aria-hidden /><span>{t('filtersAddRule')}</span></Button>
            </div>
          </div>
          {site.isPrivate && <p className="small muted">{t('sitePrivate')}</p>}
          {site.settings.length > 0 && (
            <div className="card glass settings">
              {site.settings.map((setting) => (
                <div key={setting.key}>
                  {GROUPS[setting.key] && <h3 className="section-h">{t(GROUPS[setting.key])}</h3>}
                  <SettingRow setting={setting} />
                </div>
              ))}
            </div>
          )}
          {site.settings.length > 0 && (
            <div className="card glass">
              <Button className="btn" isDisabled={!actions.clear} onPress={() => setAsk({
                title: t('clearData'), text: site.isPrivate ? t('confirmClearPrivate') : t('confirmClear'),
                run: () => send({ t: 'site', op: 'clear' }),
              })}>{t('clearData')}</Button>
              <Button className="btn danger" isDisabled={!actions.reset} onPress={() => setAsk({
                title: t('resetSite'), text: t('confirmReset'), run: () => send({ t: 'site', op: 'reset' }),
              })}>{t('resetSite')}</Button>
            </div>
          )}
        </>
      )}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </Sheet>
  );
}

// ---- This phone -----------------------------------------------------------------------------

export function PhoneSheet({ isOpen, onClose, speed, setSpeed, onRename, onHome, onShortcut }: {
  isOpen: boolean; onClose: () => void; speed: number; setSpeed: (value: number) => void; onRename: () => void; onHome: () => void;
  onShortcut: () => void;
}) {
  const { status, roundTrip } = useStore();
  const home = !transport.secure;
  // A fresh round trip each time the sheet opens, rather than one up to 15 s old.
  useEffect(() => {
    if (isOpen) measureRoundTrip();
  }, [isOpen]);
  const path = home ? t('homeNetwork') : t('protectedConnection');
  return (
    <Sheet title={t('thisPhone')} isOpen={isOpen} onClose={onClose} id="phoneSheet">
      <div className={`banner${home ? '' : ' ok'}`}>
        {home ? <TriangleAlert aria-hidden /> : <ShieldCheck aria-hidden />}
        <span className="grow small"><b>{home ? t('homeNetwork') : t('protectedConnection')}</b><br />{home ? t('homeNetworkText') : t('protectedText')}</span>
      </div>
      <div className="card glass small">
        <b>{t('whichNetwork')}</b>
        <span className="muted">{t('whichNetworkText')}</span>
      </div>
      <div className="card glass">
        <div className="row between"><span className="muted small">{t('status')}</span>
          <span className="small">{status === 'open' ? t('connected') : status === 'connecting' ? t('connecting') : t('offline')}</span></div>
        {status === 'open' && (
          <div className="row between"><span className="muted small">{t('connection')}</span>
            <span className="small tabular" id="roundTrip">{roundTrip === null ? path : `${path} · ${t('roundTripMs', roundTrip)}`}</span></div>
        )}
        <label className="speed">
          <span className="row between"><span>{t('pointerSpeed')}</span><span className="muted small tabular">{speed}×</span></span>
          <input type="range" min={1} max={5} step={0.5} value={speed} onChange={(event) => setSpeed(Number(event.target.value))} />
        </label>
        <Button className="btn" onPress={onRename}>{t('renamePhone')}</Button>
        {transport.home && !transport.phone.standalone && <Button className="btn" id="phoneHome" onPress={onHome}><Share aria-hidden />{t('homeButton')}</Button>}
        <span className="tiny muted">{t('unpairHint')}</span>
      </div>
      <ShortcutRows onAdd={onShortcut} />
      <SentList />
    </Sheet>
  );
}

// ---- Add to Home Screen ---------------------------------------------------------------------
// The loader keeps a one-time transfer address ready (docs/remote.md, Add to Home Screen). On the
// public HTTPS page the button shares it; the TV's own HTTP page has no navigator.share, so it opens
// the address in a new tab, where Share → Add to Home Screen adds it. Both need the tap's user
// activation, which is why the address is ready before the tap.

export function HomeSheet({ isOpen, onClose }: { isOpen: boolean; onClose: () => void }) {
  const { homeAddress } = useStore();
  const canShare = typeof navigator.share === 'function';
  const go = () => {
    if (!homeAddress) return;
    if (canShare) navigator.share({ url: homeAddress }).catch(() => {});
    else window.open(homeAddress, '_blank', 'noopener');
  };
  return (
    <Sheet title={t('homeButton')} isOpen={isOpen} onClose={onClose} id="homeSheet">
      <div className="card glass centered">
        <span className="app-icon" aria-hidden="true"><Share /></span>
        <b>{t('homeTitle')}</b>
        <span className="small muted">{t('homeText')}</span>
      </div>
      <ol className="steps">
        <li>{canShare ? t('homeStep1') : t('homeStep1Tab')}</li>
        <li>{canShare ? t('homeStep2') : t('homeStep2Tab')}</li>
        <li>{t('homeStep3')}</li>
      </ol>
      <Button className="btn primary wide" id="homeShare" isDisabled={!homeAddress} onPress={go}>
        <Share aria-hidden />{homeAddress ? (canShare ? t('share') : t('openNewTab')) : t('homeWaiting')}
      </Button>
      {/* Another way to the same address, kept while it is unsure whether iOS's share sheet offers Add
          to Home Screen for a shared address rather than the page on screen. */}
      {homeAddress && <a className="small link centered" id="homeLink" href={homeAddress} target="_blank" rel="noopener"
        hidden={!canShare}>{t('homeNewTab')}</a>}
    </Sheet>
  );
}

// ---- Name this phone ------------------------------------------------------------------------
// Once, right after pairing: a name for the TV's list, prefilled with "iPhone · Safari".

export function NameCard({ onDone }: { onDone: () => void }) {
  const [name, setName] = useState(transport.phone.name);
  return (
    <Form className="card glass name-card" id="name" onSubmit={(event) => {
      event.preventDefault();
      const value = name.trim();
      if (value && send({ t: 'name', name: value })) toast(t('nameSaved'));
      onDone();
    }}>
      <TextField value={name} onChange={setName} maxLength={40} autoComplete="off">
        <div className="row between">
          <Label><b>{t('nameLabel')}</b> <span className="tiny faint">{name.length}/40</span></Label>
          <Button className="btn plain small-btn" onPress={onDone}>{t('nameSkip')}</Button>
        </div>
        <div className="row">
          <Input className="field grow" aria-describedby="nameHelp" />
          <Button className="btn primary" type="submit">{t('nameSave')}</Button>
        </div>
      </TextField>
      <span id="nameHelp" className="sr">{t('nameHelp')}</span>
    </Form>
  );
}
