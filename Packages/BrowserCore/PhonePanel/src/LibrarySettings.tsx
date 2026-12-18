// Settings in the Library (docs/remote.md, Settings on the phone): every setting the TV lets a
// phone change, drawn from the description the TV sends (settingsData.ts), with search over the
// titles and the lines under them. A change is sent at once and the TV applies it as its own
// Settings screen does; the row shows what the TV then says. Search Engines is a page of its own:
// add, edit and delete engines, set the default, change keywords.

import { useEffect, useMemo, useState } from 'react';
import {
  Button, Form, Heading, Input, Label, ListBox, ListBoxItem, Modal, ModalOverlay, Popover, Select, SelectValue, Switch,
  Text, TextField, Dialog,
} from 'react-aria-components';
import { Check, ChevronDown, ChevronRight, Minus, Plus } from 'lucide-react';
import { fold, RowMenu, Search, type PageProps } from './LibraryParts';
import { changed } from './edits';
import { editEngine, setValue, useSettings, useSettingsList, type Engine, type Engines, type SettingItem } from './settingsData';
import { send } from './store';
import { t } from './strings';
import { Confirm } from './ui';

/** The detail that is the Search Engines page. */
const ENGINES = 'engines';

function SwitchRow({ item }: { item: SettingItem }) {
  return (
    <Switch className="setting switch" isSelected={item.value === true} isDisabled={item.enabled === false}
      data-setting={item.id} onChange={(on) => setValue(item.id, on, item.locked)}>
      <span className="grow set-title">
        <span>{item.title}</span>
        {item.about && <span className="tiny muted">{item.about}</span>}
      </span>
      <span className="track" aria-hidden="true"><span className="thumb" /></span>
    </Switch>
  );
}

function ChoiceRow({ item }: { item: SettingItem }) {
  const choices = item.choices ?? [];
  return (
    <Select className="setting" selectedKey={String(item.value)} isDisabled={item.enabled === false} aria-label={item.title}
      data-setting={item.id} onSelectionChange={(key) => key != null && String(key) !== item.value && setValue(item.id, String(key))}>
      <Label className="grow set-title">
        <span>{item.title}</span>
        {item.about && <span className="tiny muted">{item.about}</span>}
      </Label>
      <Button className="pick" data-action="pick"><SelectValue className="pick-value" /><ChevronDown aria-hidden /></Button>
      <Popover className="popover glass-strong" placement="bottom end">
        <ListBox className="options" items={choices.map((choice) => ({ id: choice.v, name: choice.name }))}>
          {(choice) => <ListBoxItem className="option" id={choice.id} data-value={choice.id}>{choice.name}</ListBoxItem>}
        </ListBox>
      </Popover>
    </Select>
  );
}

/** A number steps through the TV's values in order: Less and More, the value's name between. */
function NumberRow({ item }: { item: SettingItem }) {
  const choices = item.choices ?? [];
  const at = choices.findIndex((choice) => choice.v === item.value);
  const disabled = item.enabled === false;
  const step = (by: number) => {
    const next = choices[at + by];
    if (next) setValue(item.id, next.v);
  };
  return (
    <div className="setting" data-setting={item.id} data-disabled={disabled || undefined}>
      <span className="grow set-title">
        <span>{item.title}</span>
        {item.about && <span className="tiny muted">{item.about}</span>}
      </span>
      <span className="set-stepper" role="group" aria-label={item.title}>
        <Button className="btn plain icon-only" aria-label={`${t('setLess')}, ${item.title}`} data-step="down"
          isDisabled={disabled || at <= 0} onPress={() => step(-1)}><Minus aria-hidden /></Button>
        <span className="set-number" aria-live="polite">{choices[at]?.name ?? String(item.value)}</span>
        <Button className="btn plain icon-only" aria-label={`${t('setMore')}, ${item.title}`} data-step="up"
          isDisabled={disabled || at < 0 || at >= choices.length - 1} onPress={() => step(1)}><Plus aria-hidden /></Button>
      </span>
    </div>
  );
}

/** One line of text, sent when it is saved (Return or Save). */
function TextRow({ item }: { item: SettingItem }) {
  const [text, setText] = useState(String(item.value));
  useEffect(() => setText(String(item.value)), [item.value]);
  const changed = text !== item.value;
  return (
    <Form className="setting set-text" data-setting={item.id} onSubmit={(event) => {
      event.preventDefault();
      if (changed) setValue(item.id, text, item.locked);
    }}>
      <TextField className="lib-field grow" value={text} onChange={setText} maxLength={2048} isDisabled={item.enabled === false}>
        <Label className="small">{item.title}</Label>
        <Input className="field" id={`set-${item.id}`} type="url" inputMode="url" autoComplete="off" autoCapitalize="off"
          spellCheck={false} />
        {item.about && <Text slot="description" className="tiny muted">{item.about}</Text>}
      </TextField>
      <Button className="btn plain small-btn accent" type="submit" data-action="save" isDisabled={!changed}>{t('nameSave')}</Button>
    </Form>
  );
}

function Row({ item }: { item: SettingItem }) {
  switch (item.kind) {
    case 'switch': return <SwitchRow item={item} />;
    case 'choice': return <ChoiceRow item={item} />;
    case 'number': return <NumberRow item={item} />;
    default: return <TextRow item={item} />;
  }
}

function EnginesRow({ engines, openDetail }: { engines: Engines; openDetail: (detail: string) => void }) {
  const current = engines.list.find((engine) => engine.id === engines.default);
  return (
    <Button className="item glass lib-root set-engines" id="setEngines" onPress={() => openDetail(ENGINES)}>
      <span className="main">
        <span className="ellipsis">{t('setEngines')}</span>
        <span className="small muted ellipsis">{[current?.name, t('setEngineCount', engines.list.length)].filter(Boolean).join(' · ')}</span>
      </span>
      <ChevronRight aria-hidden className="faint" />
    </Button>
  );
}

// ---- Search Engines ---------------------------------------------------------------------------

type Editing = { engine: Engine | null; preset?: { name: string; url: string; keyword: string } };

function EngineDialog({ editing, onClose }: { editing: Editing | null; onClose: () => void }) {
  const engine = editing?.engine ?? null;
  const builtIn = !!engine?.builtIn;
  const [name, setName] = useState('');
  const [url, setUrl] = useState('');
  const [keyword, setKeyword] = useState('');
  useEffect(() => {
    if (!editing) return;
    setName(engine?.name ?? editing.preset?.name ?? '');
    setUrl(engine?.url ?? editing.preset?.url ?? 'https://');
    setKeyword(engine?.keyword ?? editing.preset?.keyword ?? '');
  }, [editing]);
  const heading = builtIn ? t('setChangeKeyword') : engine ? t('setEditEngine') : t('setAddEngineTitle');
  return (
    <ModalOverlay className="scrim center" isOpen={!!editing} onOpenChange={(open) => !open && onClose()} isDismissable>
      <Modal className="alert glass-strong">
        <Dialog className="alert-dialog" id="setEngineDialog">
          <Heading slot="title">{heading}</Heading>
          {builtIn && <p className="small">{engine?.name}</p>}
          <Form className="lib-form" validationBehavior="aria" onSubmit={(event) => {
            event.preventDefault();
            // Only what changed since the dialog opened: its fields come from the phone's copy,
            // which can be older than the TV's (edits.ts). A built-in engine has its keyword only.
            if (engine) {
              const base = { keyword: engine.keyword ?? '', ...(builtIn ? {} : { name: engine.name, url: engine.url ?? '' }) };
              editEngine(engine, changed(base, { keyword: keyword.trim(), ...(builtIn ? {} : { name: name.trim(), url: url.trim() }) }));
            } else send({ t: 'engine', op: 'add', name: name.trim(), url: url.trim(), keyword: keyword.trim() });
            onClose();
          }}>
            {!builtIn && (
              <>
                <TextField className="lib-field" value={name} onChange={setName} maxLength={40} autoFocus isRequired>
                  <Label className="small muted">{t('setEngineName')}</Label>
                  <Input className="field" id="setEngineName" autoComplete="off" />
                </TextField>
                <TextField className="lib-field" value={url} onChange={setUrl} maxLength={300} isRequired>
                  <Label className="small muted">{t('setEngineAddress')}</Label>
                  <Input className="field" id="setEngineURL" type="url" inputMode="url" autoComplete="off" autoCapitalize="off"
                    spellCheck={false} />
                  <Text slot="description" className="tiny muted">{t('setEngineAddressHint')}</Text>
                </TextField>
              </>
            )}
            <TextField className="lib-field" value={keyword} onChange={setKeyword} maxLength={24} autoFocus={builtIn}>
              <Label className="small muted">{t('setKeyword')}</Label>
              <Input className="field" id="setEngineKeyword" autoComplete="off" autoCapitalize="off" spellCheck={false} />
              <Text slot="description" className="tiny muted">{t('setKeywordHint')}</Text>
            </TextField>
            <div className="btns">
              <Button className="btn" onPress={onClose}>{t('cancel')}</Button>
              <Button className="btn primary" type="submit" id="setEngineSave" isDisabled={!builtIn && (!name.trim() || !url.trim())}>
                {t('nameSave')}
              </Button>
            </div>
          </Form>
        </Dialog>
      </Modal>
    </ModalOverlay>
  );
}

function EnginesPage({ engines }: { engines: Engines }) {
  const [editing, setEditing] = useState<Editing | null>(null);
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  const custom = engines.list.filter((engine) => !engine.builtIn).length;
  return (
    <>
      {!engines.editable && <p className="muted small" id="setGuestEngines">{t('setGuestEngines')}</p>}
      <ul className="list" id="setEngineList">
        {engines.list.map((engine) => {
          const isDefault = engine.id === engines.default;
          const items = [
            ...(isDefault ? [] : [{ id: 'default', label: t('setMakeDefault'), run: () => setValue('searchEngine', engine.id) }]),
            ...(engines.editable ? [{ id: 'edit', label: engine.builtIn ? t('setChangeKeyword') : t('libEdit'), run: () => setEditing({ engine }) }] : []),
            ...(engines.editable && !engine.builtIn ? [{
              id: 'delete', label: t('libDelete'), danger: true,
              run: () => setAsk({ title: t('setDeleteEngine', engine.name), text: t('setDeleteEngineText'),
                run: () => send({ t: 'engine', op: 'delete', id: engine.id }) }),
            }] : []),
          ];
          return (
            <li key={engine.id} className="item glass lib-row" data-engine={engine.id} data-default={isDefault || undefined}>
              <span className="set-check" aria-hidden="true">{isDefault && <Check />}</span>
              <span className="main">
                <span className="ellipsis">{engine.name}{isDefault && <span className="sr-only">, {t('setDefault')}</span>}</span>
                <span className="small muted ellipsis">
                  {engine.keyword ? t('setKeywordLine', engine.keyword) : t('setNoKeyword')}
                  {engine.url ? ` · ${engine.url}` : ''}
                </span>
              </span>
              {items.length > 0 && <RowMenu label={engine.name} items={items} />}
            </li>
          );
        })}
      </ul>
      {engines.editable && (
        <>
          <div className="btns">
            <Button className="btn" id="setAddEngine" isDisabled={custom >= engines.max} onPress={() => setEditing({ engine: null })}>
              <Plus aria-hidden />{t('setAddEngine')}
            </Button>
          </div>
          {engines.presets.length > 0 && (
            <>
              <h3 className="section-h">{t('setPresets')}</h3>
              <div className="btns wrap-btns" id="setPresets">
                {engines.presets.map((preset) => (
                  <Button key={preset.url} className="btn" data-preset={preset.keyword} isDisabled={custom >= engines.max}
                    onPress={() => send({ t: 'engine', op: 'add', name: preset.name, url: preset.url, keyword: preset.keyword })}>
                    <Plus aria-hidden />{preset.name}
                  </Button>
                ))}
              </div>
            </>
          )}
        </>
      )}
      <EngineDialog editing={editing} onClose={() => setEditing(null)} />
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}

// ---- The page ---------------------------------------------------------------------------------

export function SettingsPage({ detail, openDetail }: PageProps) {
  const description = useSettings();
  useSettingsList();
  const [query, setQuery] = useState('');
  const words = fold(query.trim());
  const sections = useMemo(() => (description?.sections ?? []).map((section) => ({
    ...section,
    items: section.items.filter((item) => !item.hidden
      && (!words || fold(item.title).includes(words) || fold(item.about ?? '').includes(words))),
  })).filter((section) => section.items.length > 0), [description, words]);
  if (!description) return <p className="muted small">{t('libLoading')}</p>;
  if (detail === ENGINES) return <EnginesPage engines={description.engines} />;
  const engines = description.engines;
  const enginesMatch = !words || fold(t('setEngines')).includes(words)
    || engines.list.some((engine) => fold(engine.name).includes(words) || (engine.keyword ?? '') === words);
  return (
    <>
      <Search value={query} onChange={setQuery} label={t('setSearch')} id="setSearch" />
      {!sections.length && !enginesMatch && <p className="muted small" id="setNoMatches">{t('libNoMatches')}</p>}
      {sections.map((section) => (
        <div key={section.id} className="card glass settings" data-section={section.id}>
          <h3 className="section-h">{section.title}</h3>
          {section.items.map((item) => <Row key={item.id} item={item} />)}
          {section.id === 'search' && enginesMatch && <EnginesRow engines={engines} openDetail={openDetail} />}
        </div>
      ))}
      {!sections.some((section) => section.id === 'search') && enginesMatch && (
        <EnginesRow engines={engines} openDetail={openDetail} />
      )}
      {!words && <p className="tiny muted" id="setTVOnly">{t('setTVOnly')}</p>}
    </>
  );
}

/** The sheet's title for a detail page of this one. */
export const settingsDetailTitle = (detail: string) => (detail === ENGINES ? t('setEngines') : detail);
