// Add-ons in the Library (docs/remote.md, Add-ons on the phone): the TV's userscripts and extensions
// with their switches, Check for Update and Delete; installing from a pasted address or a file from
// Files; a userscript editor; and each site's CSS and hidden elements. What installs goes through the
// TV's install sheet: the page says the TV is waiting and lists the sheet's buttons (the screen list),
// so the owner confirms there or here. A detail opens inside the page: `script:<id>`, `ext:<id>`,
// `edit:<id>` or `edit:new`, and `site:<site>`.

import { useEffect, useMemo, useState } from 'react';
import { Button, FileTrigger, Input, Label, Switch, TextField } from 'react-aria-components';
import { ChevronRight, ExternalLink, FilePlus, Pencil, Plus, RefreshCw, Trash2, Upload } from 'lucide-react';
import type { PageProps } from './LibraryParts';
import { useList } from './libraryData';
import {
  checkUpdate, closeRequest, installAddress, installFile, loadAddOns, loadCode, openPage, removeAddOn, saveCode, saveCSS,
  setSwitch, unhide, useAddOns, type AddOnOrigin, type ExtensionItem, type Request, type ScriptItem,
} from './addonsData';
import { ScreenList } from './Pointer';
import { useStore } from './store';
import { known, t, type Key } from './strings';
import { Confirm, host } from './ui';

type Ask = { title: string; text: string; run: () => void };

/** The sheet's header for a detail: the add-on's name, the site, or the editor's title. */
export function addOnTitle(detail: string): string {
  const [kind, ...rest] = detail.split(':');
  const id = rest.join(':');
  if (kind === 'site') return id;
  if (kind === 'edit') return id === 'new' ? t('addOnNewScript') : t('addOnEditCode');
  return kind === 'ext' ? t('addOnExtension') : t('addOnScript');
}

function bytes(count: number): string {
  return count < 1024 ? `${count} B` : count < 1024 * 1024 ? `${Math.round(count / 1024)} KB` : `${(count / 1048576).toFixed(1)} MB`;
}

function fromText(from: AddOnOrigin): string {
  switch (from.k) {
    case 'builtin': return t('addOnBuiltIn');
    case 'file': return t('addOnFromFile', from.v ?? '');
    case 'address': return from.v ?? '';
    default: return t('addOnWritten');
  }
}

/** The TV's own site for the page on screen: its host without "www.", as the site rules keep it. */
function siteOf(url: string | undefined): string | null {
  const name = host(url).toLowerCase().replace(/:\d+$/, '');
  return name ? name.replace(/^www\./, '') : null;
}

const message = (code: string) => (known(code) ? t(code) : code);

/** What the TV does with what this phone sent: sending, waiting for its sheet, and how it went. On
 *  screen while the sheet is up, the TV's buttons (the screen list) to confirm it from here. */
function RequestStatus({ request }: { request: Request }) {
  const { state } = useStore();
  const screen = state?.screen;
  return (
    <div className="card glass" id="addOnStatus" data-phase={request.phase} data-kind={request.kind}>
      {request.phase === 'sending' && (
        <>
          <span className="small">{t('addOnSending', request.name)}</span>
          <progress max={request.total || 1} value={request.sent} />
        </>
      )}
      {request.phase === 'waiting' && <span className="small">{t('addOnAsking')}</span>}
      {request.phase === 'open' && (
        <>
          <b className="small">{t('addOnTVWaiting')}</b>
          <span className="small muted">{t('addOnTVWaitingText')}</span>
          {screen && <div className="addon-screen"><ScreenList screen={screen} id="addOnScreen" /></div>}
        </>
      )}
      {request.phase === 'closed' && (
        <span className="small">{request.installed ? t('addOnInstalled', request.installed) : t('addOnNothingInstalled')}</span>
      )}
      {request.phase === 'saved' && <span className="small">{t('addon-saved')}</span>}
      {request.phase === 'failed' && <span className="small warn-text">{message(request.code)}</span>}
      {request.phase !== 'sending' && request.phase !== 'waiting' && request.phase !== 'open' && (
        <Button className="btn" id="addOnStatusClose" onPress={closeRequest}>{t('close')}</Button>
      )}
    </div>
  );
}

function Toggle({ id, label, value, onChange, disabled }: {
  id: string; label: string; value: boolean; onChange: (value: boolean) => void; disabled?: boolean;
}) {
  return (
    <Switch className="setting switch" id={id} isSelected={value} isDisabled={disabled} onChange={onChange}>
      <span className="grow">{label}</span>
      <span className="track" aria-hidden="true"><span className="thumb" /></span>
    </Switch>
  );
}

function ScriptPage({ script, openDetail, back }: { script: ScriptItem; openDetail: (detail: string) => void; back: () => void }) {
  const [ask, setAsk] = useState<Ask | null>(null);
  const update = () => checkUpdate('script', script.id, script.name);
  return (
    <>
      <div className="card glass settings" id="addOnDetail" data-script={script.id}>
        <b>{script.name}</b>
        <span className="small muted">{[script.version, fromText(script.from), bytes(script.bytes)].filter(Boolean).join(' · ')}</span>
        {script.edited && <span className="small" id="addOnEdited">{t('addOnEditedText')}</span>}
        {script.broken && <span className="small warn-text">{t('addOnBroken')}</span>}
        <Toggle id="addOnOn" label={t('on')} value={script.on} onChange={(value) => setSwitch('script', script.id, 'on', value)} />
        <Toggle id="addOnPrivate" label={t('addOnInPrivate')} value={script.priv}
          onChange={(value) => setSwitch('script', script.id, 'priv', value)} />
        {script.builtin && <span className="tiny muted">{t('addOnBuiltInText')}</span>}
      </div>
      {!script.builtin && (
        <div className="btns wrap-btns">
          <Button className="btn" id="addOnEdit" onPress={() => openDetail(`edit:${script.id}`)}><Pencil aria-hidden />{t('addOnEditCode')}</Button>
          <Button className="btn" id="addOnUpdate" onPress={() => script.edited ? setAsk({
            title: t('addOnReplaceEdits'), text: t('addOnReplaceEditsText', script.name), run: update,
          }) : update()}><RefreshCw aria-hidden />{script.update ? t('addOnUpdateTo', script.update) : t('addOnCheckUpdate')}</Button>
          <Button className="btn danger" id="addOnDelete" onPress={() => setAsk({
            title: t('libDelete'), text: t('addOnDeleteText', script.name), run: () => { removeAddOn('script', script.id); back(); },
          })}><Trash2 aria-hidden />{t('libDelete')}</Button>
        </div>
      )}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}

function ExtensionPage({ item, back }: { item: ExtensionItem; back: () => void }) {
  const [ask, setAsk] = useState<Ask | null>(null);
  return (
    <>
      <div className="card glass settings" id="addOnDetail" data-ext={item.id}>
        <b>{item.name}</b>
        <span className="small muted">{[item.version, fromText(item.from), bytes(item.bytes)].filter(Boolean).join(' · ')}</span>
        {item.broken && <span className="small warn-text">{t('addOnBroken')}</span>}
        <Toggle id="addOnOn" label={t('on')} value={item.on} onChange={(value) => setSwitch('ext', item.id, 'on', value)} />
        <Toggle id="addOnPrivate" label={t('addOnInPrivate')} value={item.priv} onChange={(value) => setSwitch('ext', item.id, 'priv', value)} />
      </div>
      {(item.options || item.popup) && (
        <div className="btns">
          {item.options && <Button className="btn" id="addOnOptions" onPress={() => openPage(item.id, 'options')}><ExternalLink aria-hidden />{t('addOnOpenOptions')}</Button>}
          {item.popup && <Button className="btn" id="addOnPopup" onPress={() => openPage(item.id, 'popup')}><ExternalLink aria-hidden />{t('addOnOpenPopup')}</Button>}
        </div>
      )}
      <div className="btns">
        {item.from.k === 'address' && (
          <Button className="btn" id="addOnUpdate" onPress={() => checkUpdate('ext', item.id, item.name)}><RefreshCw aria-hidden />{t('addOnCheckUpdate')}</Button>
        )}
        <Button className="btn danger" id="addOnDelete" onPress={() => setAsk({
          title: t('libDelete'), text: t('addOnDeleteText', item.name), run: () => { removeAddOn('ext', item.id); back(); },
        })}><Trash2 aria-hidden />{t('libDelete')}</Button>
      </div>
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}

/** The userscript editor: a plain textarea, monospace, with nothing that changes what is typed. */
function Editor({ id }: { id: string | null }) {
  const { code, request } = useAddOns();
  const [text, setText] = useState<string | null>(null);
  useEffect(() => {
    setText(null);
    loadCode(id);
  }, [id]);
  useEffect(() => {
    if (code && code.id === id && text === null) setText(code.text);
  }, [code]);
  const lines = text === null ? 0 : text.split('\n').length;
  const busy = request?.phase === 'sending' || request?.phase === 'waiting' || request?.phase === 'open';
  const name = /@name\s+(.+)/.exec(text ?? '')?.[1]?.trim() ?? '';
  if (text === null) return <p className="muted small">{t('libLoading')}</p>;
  return (
    <>
      <p className="small muted">{id ? t('addOnEditText') : t('addOnNewText')}</p>
      <textarea className="field code-area" id="addOnCode" aria-label={t('addOnCode')} value={text}
        onChange={(event) => setText(event.target.value)} autoCorrect="off" autoCapitalize="off" autoComplete="off"
        spellCheck={false} wrap="off" rows={18} />
      <div className="row between">
        <span className="tiny muted" id="addOnLines">{lines === 1 ? t('addOnOneLine') : t('addOnLines', String(lines))}</span>
        <Button className="btn primary" id="addOnSave" isDisabled={busy || !text.trim()}
          onPress={() => void saveCode(id, name || t('addOnNewScript'), text)}>{t('nameSave')}</Button>
      </div>
    </>
  );
}

function SitePage({ site }: { site: string }) {
  const { list } = useAddOns();
  const entry = list?.sites.find((item) => item.site === site);
  const [css, setCSS] = useState<string | null>(null);
  const [ask, setAsk] = useState<Ask | null>(null);
  useEffect(() => setCSS(null), [site]);
  useEffect(() => {
    if (css === null && list) setCSS(entry?.css ?? '');
  }, [list]);
  const size = new TextEncoder().encode(css ?? '').length;
  return (
    <>
      <p className="small muted">{t('addOnCSSText', site)}</p>
      <textarea className="field code-area" id="addOnCSS" aria-label={t('addOnCSS')} value={css ?? ''}
        onChange={(event) => setCSS(event.target.value)} autoCorrect="off" autoCapitalize="off" autoComplete="off"
        spellCheck={false} rows={8} placeholder=".banner { display: none }" />
      <div className="row between">
        <span className="tiny muted">{t('addOnCSSSize', String(size))}</span>
        <Button className="btn primary" id="addOnCSSSave" isDisabled={css === null || css === (entry?.css ?? '')}
          onPress={() => saveCSS(site, css ?? '')}>{t('nameSave')}</Button>
      </div>
      <h3 className="section-h">{t('addOnHidden')}</h3>
      {!entry?.hidden.length ? <p className="small muted" id="addOnNoHidden">{t('addOnNoHidden')}</p> : (
        <>
          <ul className="list" id="addOnHiddenList">
            {entry.hidden.map((item) => (
              <li key={item.id} className="item glass lib-row" data-hidden={item.id}>
                <span className="main"><code className="small ellipsis">{item.sel}</code></span>
                <Button className="btn plain small-btn accent" data-action="unhide" aria-label={t('addOnUnhideLabel', item.sel)}
                  onPress={() => unhide(site, [item.id])}>{t('addOnUnhide')}</Button>
              </li>
            ))}
          </ul>
          <Button className="btn danger wide" id="addOnUnhideAll" onPress={() => setAsk({
            title: t('addOnUnhideAll'), text: t('addOnUnhideAllText', site), run: () => unhide(site, 'all'),
          })}>{t('addOnUnhideAll')}</Button>
        </>
      )}
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}

function row(label: string, detail: string, badges: { key: Key; arg?: string; warn?: boolean }[], onPress: () => void, data: Record<string, string>) {
  return (
    <li key={Object.values(data).join()}>
      <Button className="item glass lib-root" onPress={onPress} {...data}>
        <span className="main">
          <span className="ellipsis">{label}</span>
          <span className="small muted ellipsis">{detail}</span>
          {badges.length > 0 && (
            <span className="tiny">{badges.map((badge) => (
              <span key={badge.key} className={badge.warn ? 'warn-text' : 'addon-badge'}>{t(badge.key, badge.arg)} </span>
            ))}</span>
          )}
        </span>
        <ChevronRight aria-hidden className="faint" />
      </Button>
    </li>
  );
}

export function AddOnsPage({ detail, openDetail }: PageProps) {
  const { state } = useStore();
  const { list, request } = useAddOns();
  useList('addOns', loadAddOns);
  const [address, setAddress] = useState('');
  const back = () => openDetail('');
  const site = useMemo(() => siteOf(state?.page?.url), [state?.page?.url]);
  const busy = request?.phase === 'sending' || request?.phase === 'waiting' || request?.phase === 'open';
  const status = request && <RequestStatus request={request} />;

  if (detail) {
    const [kind, ...rest] = detail.split(':');
    const id = rest.join(':');
    const script = list?.scripts.find((item) => item.id === id);
    const item = list?.extensions.find((entry) => entry.id === id);
    return (
      <>
        {status}
        {kind === 'edit' ? <Editor id={id === 'new' ? null : id} />
          : kind === 'site' ? <SitePage site={id} />
          : kind === 'script' && script ? <ScriptPage script={script} openDetail={openDetail} back={back} />
          : kind === 'ext' && item ? <ExtensionPage item={item} back={back} />
          : list ? <p className="muted small" id="libEmpty">{t('addon-gone')}</p> : <p className="muted small">{t('libLoading')}</p>}
      </>
    );
  }
  const scripts = list?.scripts ?? [];
  const extensions = list?.extensions ?? [];
  const sites = list?.sites ?? [];
  return (
    <>
      {status}
      <form className="lib-form" onSubmit={(event) => {
        event.preventDefault();
        if (address.trim()) installAddress(address.trim());
      }}>
        <TextField className="lib-field" value={address} onChange={setAddress} maxLength={2048}>
          <Label className="small muted">{t('addOnAddress')}</Label>
          <Input className="field" id="addOnAddress" type="url" inputMode="url" autoComplete="off" autoCapitalize="off"
            autoCorrect="off" spellCheck={false} placeholder="https://example.com/script.user.js" />
        </TextField>
        <div className="btns">
          <Button className="btn primary" type="submit" id="addOnInstall" isDisabled={busy || !address.trim()}>
            <Plus aria-hidden />{t('addOnInstall')}
          </Button>
          <FileTrigger onSelect={(files) => { const file = files?.[0]; if (file) void installFile(file); }}>
            <Button className="btn" id="addOnPick" isDisabled={busy}><Upload aria-hidden />{t('addOnChooseFile')}</Button>
          </FileTrigger>
        </div>
        <p className="tiny muted">{t('addOnInstallText')}</p>
      </form>
      {list === null && <p className="muted small">{t('libLoading')}</p>}
      <h3 className="section-h">{t('addOnScripts')}</h3>
      <ul className="list" id="addOnScripts">
        {scripts.map((script) => row(script.name, [script.version, fromText(script.from)].filter(Boolean).join(' · '), [
          ...(script.on ? [] : [{ key: 'off' as Key }]),
          ...(script.builtin ? [{ key: 'addOnBuiltIn' as Key }] : []),
          ...(script.edited ? [{ key: 'addOnEdited' as Key }] : []),
          ...(script.broken ? [{ key: 'addOnNeedsReinstall' as Key, warn: true }] : []),
          ...(script.update ? [{ key: 'addOnUpdateTo' as Key, arg: script.update }] : []),
        ], () => openDetail(`script:${script.id}`), { 'data-script': script.id }))}
      </ul>
      <Button className="btn wide" id="addOnNew" onPress={() => openDetail('edit:new')}><FilePlus aria-hidden />{t('addOnNewScript')}</Button>
      <h3 className="section-h">{t('addOnExtensions')}</h3>
      {list && !extensions.length && <p className="small muted">{t('addOnNoExtensions')}</p>}
      <ul className="list" id="addOnExtensions">
        {extensions.map((item) => row(item.name, [item.version, fromText(item.from)].filter(Boolean).join(' · '), [
          ...(item.on ? [] : [{ key: 'off' as Key }]),
          ...(item.broken ? [{ key: 'addOnNeedsReinstall' as Key, warn: true }] : []),
        ], () => openDetail(`ext:${item.id}`), { 'data-ext': item.id }))}
      </ul>
      <h3 className="section-h">{t('addOnSites')}</h3>
      {list && !sites.length && <p className="small muted">{t('addOnNoSites')}</p>}
      <ul className="list" id="addOnSites">
        {sites.map((entry) => row(entry.site, [
          entry.css ? t('addOnHasCSS') : '',
          entry.hidden.length === 1 ? t('addOnOneHidden') : entry.hidden.length ? t('addOnHiddenCount', String(entry.hidden.length)) : '',
        ].filter(Boolean).join(' · '), [], () => openDetail(`site:${entry.site}`), { 'data-site': entry.site }))}
      </ul>
      <Button className="btn wide" id="addOnSiteCSS" isDisabled={!site} onPress={() => site && openDetail(`site:${site}`)}>
        <Pencil aria-hidden />{site ? t('addOnCSSFor', site) : t('addOnCSSNoSite')}
      </Button>
    </>
  );
}
