// Pieces the Library's pages share: search, a row's menu, Select mode's tick and bar, counts.

import type { ReactNode } from 'react';
import { Button, Checkbox, Input, Menu, MenuItem, MenuTrigger, Popover, SearchField } from 'react-aria-components';
import { Check, Ellipsis, Search as SearchIcon, X } from 'lucide-react';
import { t, type Key } from './strings';

/** What a page gets: the detail it shows inside itself (a site of Websites), and a way to open one. */
export interface PageProps {
  detail: string | null;
  openDetail: (detail: string) => void;
}

/** A search field with its magnifier and a clear button. */
export function Search({ value, onChange, label, id }: { value: string; onChange: (value: string) => void; label: string; id: string }) {
  return (
    <SearchField className="lib-search" aria-label={label} value={value} onChange={onChange}>
      <SearchIcon aria-hidden className="faint" />
      <Input className="field" id={id} placeholder={label} autoComplete="off" autoCapitalize="off" autoCorrect="off" spellCheck={false} />
      {value && <Button className="btn plain icon-only" aria-label={t('libClearSearch')}><X aria-hidden /></Button>}
    </SearchField>
  );
}

/** Runs a menu's choice once the tap that chose it is over. iOS sends the tap's click after the
 *  menu closed, to whatever is under the finger then: a dialog the choice opened at once took it
 *  (focus jumped into the edit dialog's field, or the dialog closed again, in the iPhone
 *  simulator, 2026-11-10). */
export function afterTap(run: () => void): void {
  setTimeout(run, 250);
}

/** A row's own actions, behind its "…" button. */
export function RowMenu({ label, items }: { label: string; items: { id: string; label: string; danger?: boolean; run: () => void }[] }) {
  return (
    <MenuTrigger>
      <Button className="btn plain icon-only" aria-label={t('libMore', label)} data-action="menu"><Ellipsis aria-hidden /></Button>
      <Popover className="popover glass-strong" placement="bottom end">
        <Menu className="options" onAction={(key) => { const item = items.find((entry) => entry.id === key); if (item) afterTap(item.run); }}>
          {items.map((item) => (
            <MenuItem key={item.id} id={item.id} className={`option${item.danger ? ' danger-text' : ''}`} data-item={item.id}>
              {item.label}
            </MenuItem>
          ))}
        </Menu>
      </Popover>
    </MenuTrigger>
  );
}

/** The tick a row shows in Select mode (React Aria's selection checkbox of a GridList row). */
export function SelectBox() {
  return (
    <Checkbox slot="selection" className="lib-check">
      {({ isSelected }) => <span className="box" aria-hidden="true">{isSelected && <Check />}</span>}
    </Checkbox>
  );
}

/** Select mode's bar: how many are chosen, all or none, Done, and the page's actions for them. */
export function SelectBar({ count, total, onAll, onNone, onDone, children }: {
  count: number; total: number; onAll: () => void; onNone: () => void; onDone: () => void; children: ReactNode;
}) {
  return (
    <div className="card glass lib-selectbar" id="libSelectBar" data-count={count}>
      <div className="row between">
        <b className="small">{t('libSelected', String(count))}</b>
        <div className="row">
          {count < total
            ? <Button className="btn plain small-btn" id="libSelectAll" onPress={onAll}>{t('libSelectAll')}</Button>
            : <Button className="btn plain small-btn" onPress={onNone}>{t('libSelectNone')}</Button>}
          <Button className="btn plain small-btn accent" id="libSelectDone" onPress={onDone}>{t('done')}</Button>
        </div>
      </div>
      <div className="btns wrap-btns">{children}</div>
    </div>
  );
}

/** "1 page", "3 pages": the counted noun in the phone's language. */
export function counted(count: number, one: Key, many: Key): string {
  return count === 1 ? t(one) : t(many, String(count));
}

/** Folds case and accents, so a search finds "Café" by "cafe". */
export function fold(text: string): string {
  return text.normalize('NFD').replace(/[̀-ͯ]/g, '').toLocaleLowerCase();
}
