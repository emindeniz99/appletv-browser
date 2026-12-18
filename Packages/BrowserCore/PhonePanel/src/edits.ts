// The phone's editors of the TV's records (docs/remote.md, Protocol): a bookmark, a search engine, a
// profile, a site's CSS. An editor starts from the phone's copy of the record, and that copy can be
// older than the TV's: the TV sends a list again only a moment after it changed, and another phone
// or the TV itself may change the record while the editor is open. So an edit names only the fields
// the user changed (`changed`), and the TV keeps every field a message leaves out. This phone's own
// edit shows in its copy at once (`OwnEdits`), so an editor opened again right after a save starts
// from what was saved (docs/bugs/2026-12-18-phone-edit-sends-stale-bookmark.md).

/** The fields of `now` whose values differ from `base`'s: what an edit sends. */
export function changed<T extends object>(base: T, now: T): Partial<T> {
  const fields: Partial<T> = {};
  for (const name of Object.keys(now) as (keyof T)[]) {
    if (now[name] !== base[name]) fields[name] = now[name];
  }
  return fields;
}

/** How long an own edit waits for the TV's copy to show it, in ms: past this the TV's copy wins, as
 *  when a message never arrived. A refusal ends it at once (`clear`). */
export const OWN_EDIT_LIFETIME = 5000;

interface OwnField {
  /** The values the TV may still show while the edit is on its way: the one before this phone's
   *  first edit of the field, and those of its earlier edits since. */
  before: unknown[];
  value: unknown;
  at: number;
}

/** This phone's edits of a list's records, laid over the TV's copy until that copy shows the TV took
 *  them. An answer the TV sent before it read the edit can still arrive after the edit went, so the
 *  next list alone does not say the edit is in: a field is the TV's again once its value there is
 *  none of the values from before the edit (the TV applied it, perhaps tidied, or someone else's
 *  edit came first), once the record is gone, or after `OWN_EDIT_LIFETIME`. */
export class OwnEdits<T extends object> {
  private readonly edits = new Map<string, Map<keyof T, OwnField>>();

  constructor(private readonly keyOf: (item: T) => string, private readonly clock = () => performance.now()) {}

  /** The edit just sent of `item`, as the phone showed it: `fields` show from now on. */
  put(item: T, fields: Partial<T>): void {
    const key = this.keyOf(item);
    const own = this.edits.get(key) ?? new Map<keyof T, OwnField>();
    for (const name of Object.keys(fields) as (keyof T)[]) {
      const earlier = own.get(name);
      const before = earlier ? [...earlier.before, earlier.value] : [item[name]];
      own.set(name, { before, value: fields[name], at: this.clock() });
    }
    if (own.size) this.edits.set(key, own);
  }

  /** `list` as the TV sent it, with the edits it does not show yet laid over it. */
  over(list: T[]): T[] {
    const now = this.clock();
    const present = new Set(list.map(this.keyOf));
    for (const key of this.edits.keys()) if (!present.has(key)) this.edits.delete(key);
    return list.map((item) => {
      const key = this.keyOf(item);
      const own = this.edits.get(key);
      if (!own) return item;
      const shown = { ...item };
      for (const [name, field] of own) {
        if (!field.before.includes(item[name]) || now - field.at > OWN_EDIT_LIFETIME) own.delete(name);
        else shown[name] = field.value as T[keyof T];
      }
      if (!own.size) this.edits.delete(key);
      return shown;
    });
  }

  /** The keys of the records with an edit the TV does not show yet. */
  keys(): string[] {
    return [...this.edits.keys()];
  }

  /** The TV refused something: its copy is right again. */
  clear(): void {
    this.edits.clear();
  }
}
