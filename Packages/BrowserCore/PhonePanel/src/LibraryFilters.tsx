// My Filters in the Library (docs/remote.md, My Filters on the phone): the profile's own rules in
// a text box, typed or pasted where typing is easy, saved to the TV, which converts them with the
// lists' converter; and the lists added by address, with their switches and when the TV fetched
// them. What the TV says about the last save (converting, a line it could not read) is shown
// under the box.

import { useEffect, useRef, useState } from 'react';
import { Button, Form, Heading, Input, Label, Modal, ModalOverlay, Switch, TextField, Dialog } from 'react-aria-components';
import { Plus } from 'lucide-react';
import { RowMenu } from './LibraryParts';
import {
  addList, removeList, saveFilters, setFiltersOn, setList, takePendingRule, useFilters, useFiltersList, type Filters,
} from './filtersData';
import { lang, t } from './strings';
import { Confirm } from './ui';

/** The text as the TV keeps it (`MyFilters.normalized`). */
function normalized(text: string): string {
  return text.split(/\r\n|\r|\n/).map((line) => line.replace(/[ \t]+$/, '')).join('\n');
}

function statusLine(filters: Filters): string {
  const failure = filters.failure;
  if (failure?.code === 'filters-bad-rule' && failure.line) {
    return t(failure.more ? 'filtersBadLineMore' : 'filtersBadLine', String(failure.line))
      + (failure.reason ? ` (${failure.reason})` : '');
  }
  if (failure) return t(failure.code === 'filters-too-large' ? 'filters-too-large' : 'filters-not-converted');
  switch (filters.status) {
    case 'converting': return t('filtersConverting');
    case 'empty': return t('filtersEmpty');
    case 'waiting': return t('filtersWaiting');
    default: return filters.rules === 1 ? t('filtersInUseOne') : t('filtersInUse', String(filters.rules));
  }
}

function fetchedLine(seconds?: number): string {
  if (!seconds) return t('filtersNotFetched');
  return t('filtersFetched', new Date(seconds * 1000).toLocaleString(lang, { dateStyle: 'medium', timeStyle: 'short' }));
}

function AddListDialog({ isOpen, onClose }: { isOpen: boolean; onClose: () => void }) {
  const [url, setUrl] = useState('https://');
  const [name, setName] = useState('');
  useEffect(() => {
    if (isOpen) {
      setUrl('https://');
      setName('');
    }
  }, [isOpen]);
  return (
    <ModalOverlay className="scrim center" isOpen={isOpen} onOpenChange={(open) => !open && onClose()} isDismissable>
      <Modal className="alert glass-strong">
        <Dialog className="alert-dialog" id="filtersAddDialog">
          <Heading slot="title">{t('filtersAddList')}</Heading>
          <Form className="lib-form" validationBehavior="aria" onSubmit={(event) => {
            event.preventDefault();
            addList(url.trim(), name.trim());
            onClose();
          }}>
            <TextField className="lib-field" value={url} onChange={setUrl} maxLength={512} autoFocus isRequired>
              <Label className="small muted">{t('filtersListAddress')}</Label>
              <Input className="field" id="filtersListURL" type="url" inputMode="url" autoComplete="off" autoCapitalize="off"
                autoCorrect="off" spellCheck={false} />
            </TextField>
            <TextField className="lib-field" value={name} onChange={setName} maxLength={60}>
              <Label className="small muted">{t('filtersListName')}</Label>
              <Input className="field" id="filtersListName" autoComplete="off" />
            </TextField>
            <div className="btns">
              <Button className="btn" onPress={onClose}>{t('cancel')}</Button>
              <Button className="btn primary" type="submit" id="filtersListSave" isDisabled={!/^https?:\/\/.+/i.test(url.trim())}>
                {t('filtersAdd')}
              </Button>
            </div>
          </Form>
        </Dialog>
      </Modal>
    </ModalOverlay>
  );
}

export function FiltersPage() {
  useFiltersList();
  const filters = useFilters();
  const [text, setText] = useState<string | null>(null);
  const [adding, setAdding] = useState(false);
  const [saving, setSaving] = useState(false);
  const [ask, setAsk] = useState<{ title: string; text: string; run: () => void } | null>(null);
  const box = useRef<HTMLTextAreaElement>(null);
  // The box starts from the TV's text, and a rule the This Site sheet asked for goes on a new line.
  useEffect(() => {
    if (!filters || text !== null) return;
    const rule = takePendingRule();
    if (rule === null) {
      setText(filters.text);
      return;
    }
    const start = filters.text && !filters.text.endsWith('\n') ? `${filters.text}\n` : filters.text;
    setText(start + rule);
    setTimeout(() => {
      const area = box.current;
      if (!area) return;
      area.focus();
      area.setSelectionRange(area.value.length, area.value.length);
    }, 100);
  }, [filters, text]);
  // Once the TV has the saved text (it trims line ends and turns \r\n into \n), the box follows it.
  useEffect(() => {
    if (filters && text !== null && text !== filters.text && normalized(text) === filters.text) setText(filters.text);
  }, [filters?.text]);
  if (!filters) return <p className="muted">{t('libLoading')}</p>;
  const current = text ?? filters.text;
  const lines = current === '' ? 0 : current.split(/\r\n|\r|\n/).length;
  const bytes = new TextEncoder().encode(current).length;
  const changed = current !== filters.text;
  const tooLong = bytes > filters.max;
  const save = async () => {
    setSaving(true);
    await saveFilters(current);
    setSaving(false);
  };
  return (
    <>
      <div className="card glass">
        <Switch className="setting switch" isSelected={filters.on} isDisabled={!filters.blocking} id="filtersOn"
          onChange={setFiltersOn}>
          <span className="grow set-title">
            <span>{t('filtersTitle')}</span>
            <span className="tiny muted">{filters.blocking ? t('filtersAbout') : t('filtersBlockingOff')}</span>
          </span>
          <span className="track" aria-hidden="true"><span className="thumb" /></span>
        </Switch>
      </div>
      <div className="card glass">
        <textarea ref={box} className="field mono filters-box" id="filtersText" aria-label={t('filtersTitle')}
          value={current} onChange={(event) => setText(event.target.value)} rows={12} wrap="off"
          autoCapitalize="off" autoCorrect="off" autoComplete="off" spellCheck={false}
          placeholder={'||ads.example^\nexample.com##.banner\n@@||cdn.example/lib.js'} />
        <div className="row between">
          <span className={`small${tooLong ? ' danger-text' : ' muted'}`} id="filtersCount" data-lines={lines}>
            {t('filtersLines', String(lines))} · {Math.ceil(bytes / 1024)} / {Math.floor(filters.max / 1024)} KB
          </span>
          <Button className="btn primary small-btn" id="filtersSave" isDisabled={!changed || tooLong || saving} onPress={save}>
            {t('nameSave')}
          </Button>
        </div>
        <p className={`small${filters.failure ? ' danger-text' : ' muted'}`} id="filtersStatus" data-status={filters.status}
          data-line={filters.failure?.line}>
          {statusLine(filters)}
        </p>
        {filters.failure?.rule && <code className="small mono filters-rule" id="filtersBadRule">{filters.failure.rule}</code>}
      </div>
      <h3 className="section-h">{t('filtersLists')}</h3>
      <p className="tiny muted">{t('filtersListsAbout')}</p>
      <ul className="list" id="filtersLists">
        {filters.lists.map((list) => (
          <li key={list.id} className="item glass lib-row" data-list={list.id}>
            <Switch className="setting switch grow" isSelected={list.on} isDisabled={!filters.blocking}
              onChange={(on) => setList(list.id, on)} aria-label={list.name}>
              <span className="grow set-title">
                <span className="ellipsis">{list.name}</span>
                <span className="tiny muted ellipsis">{list.problem ?? fetchedLine(list.fetched)} · {list.url}</span>
              </span>
              <span className="track" aria-hidden="true"><span className="thumb" /></span>
            </Switch>
            <RowMenu label={list.name} items={[{
              id: 'remove', label: t('filtersRemove'), danger: true,
              run: () => setAsk({ title: t('filtersRemoveList', list.name), text: t('filtersRemoveText'), run: () => removeList(list.id) }),
            }]} />
          </li>
        ))}
      </ul>
      <Button className="btn" id="filtersAddList" isDisabled={filters.lists.length >= filters.maxLists}
        onPress={() => setAdding(true)}>
        <Plus aria-hidden /><span>{t('filtersAddList')}</span>
      </Button>
      <AddListDialog isOpen={adding} onClose={() => setAdding(false)} />
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}
