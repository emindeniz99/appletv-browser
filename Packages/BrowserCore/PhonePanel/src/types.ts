// What the loader hands the panel (`window.tvRemote`) and what the TV sends (docs/remote.md,
// Protocol). The TV's side is RemoteState.swift and RemoteScreen.swift.

import type { Text } from './plural';

export type Message = { t?: string; [field: string]: unknown };
export type Status = 'connecting' | 'open' | 'offline' | 'forgotten';

/** The Home Screen offer: the loader keeps a fresh one-time transfer address ready (it asks the TV
 *  again before the secret runs out) and calls `onchange` when it has a new one. */
export interface HomeOffer {
  address: string;
  onchange: (() => void) | null;
}

/** Open on TV (docs/design/open-on-tv.md): the link the loader is sending for the Shortcut, and how
 *  it went. The refusals (`notSetUp`, `notYours`, `old`, `bad`) sent nothing. */
export type ShareStatus = 'idle' | 'waiting' | 'locked' | 'sending' | 'opened' | 'rejected' | 'timeout' | 'invalid'
  | 'busy' | 'expired' | 'notSetUp' | 'notYours' | 'old' | 'bad';

export interface ShareOffer {
  host: string;
  status: ShareStatus;
  onchange: (() => void) | null;
}

/** This phone's Add Open on TV Shortcut: the keys live in the loader's storage, which checks them. */
export interface ShortcutSetup {
  /** The Shortcut's iCloud link from the TV's build; null when it names none. */
  link: string | null;
  readonly keys: number;
  /** Shared links open in a new tab, or in the tab on screen. */
  readonly target: 'new' | 'tab';
  /** Makes a key and returns the setup text for the Shortcut (it holds the key: never shown unasked). */
  add(): string;
  forget(): void;
  setTarget(target: 'new' | 'tab'): void;
}

/** The connection the loader keeps (it reconnects, drops it while the page is hidden, and forgets
 *  the pairing when the TV refuses it). */
export interface TVRemote {
  send(message: Message): boolean;
  onmessage: ((message: Message) => void) | null;
  onstatus: ((status: Status) => void) | null;
  status: Status;
  close(): void;
  /** WebTransport pinned to the TV's certificate, rather than the TV's own WebSocket. */
  secure: boolean;
  /** This phone: the name the loader proposes, whether it paired in this page load (the panel
   *  then asks for a name once), and whether it runs from the Home Screen. */
  phone: { name: string; justPaired: boolean; standalone: boolean };
  /** Null from the Home Screen (it is the copy already). */
  home: HomeOffer | null;
  share: ShareOffer;
  shortcut: ShortcutSetup | null;
  /** The phone's language and its table, from the bundle: on the secure transport only the table
   *  pinned for that language (strings.ts reads it). */
  strings: { lang: string; table: Record<string, Text> };
}

export interface Page {
  title: string;
  url: string;
}

/** A tab, with the tile the TV draws for its site, as for a favourite (SiteMonogram.phoneTile). */
export interface Tab {
  id: string;
  title: string;
  url: string;
  active: boolean;
  /** The tile's letter; absent for the globe (an address, localhost) and the start page. */
  letter?: string;
  /** The tile's colour, `#RRGGBB`; absent for a tab on the start page, which the TV draws as a house. */
  color?: string;
  /** The letter is black on a light colour, as on the TV. */
  darkInk: boolean;
}

/** A favourite as the TV's start page shows it, with the tile the TV draws (SiteMonogram.phoneTile). */
export interface Favorite {
  id: string;
  title: string;
  url: string;
  /** The tile's letter; absent for the globe (an address, localhost). */
  letter?: string;
  /** The tile's colour, `#RRGGBB`. */
  color: string;
  /** The letter is black on a light colour, as on the TV. */
  darkInk: boolean;
}

export interface Prompt {
  title?: string | null;
  secure: boolean;
  /** The TV's search screen: what is filled in goes into its field, and Fill and Go searches or opens it. */
  search?: boolean;
}

export interface Media {
  title?: string | null;
  playing: boolean;
  time: number;
  duration?: number | null;
  rate: number;
  native: boolean;
  /** The subtitle file from the phone in the TV's player: its name (none over a private tab), cue
   *  count, whether it shows, and the player's Subtitle Delay in seconds. */
  subtitle?: { name?: string | null; cues: number; on: boolean; delay: number } | null;
}

export interface Setting {
  key: string;
  value?: string | null;
  fallback?: string | null;
  enabled: boolean;
  choices?: string[] | null;
}

export interface Site {
  name?: string | null;
  isPrivate: boolean;
  zoom: number;
  settings: Setting[];
  actions: Record<string, boolean>;
}

export interface Control {
  /** Label, value, kind (button, toggle, field, link, adjustable), focused, disabled, selected. */
  l: string;
  v?: string;
  /** The line under the row's title on the TV (its accessibility hint). */
  h?: string;
  k: string;
  f?: boolean;
  d?: boolean;
  s?: boolean;
  /** The TV marks the button destructive (it deletes something or turns the remote off). */
  x?: boolean;
}

export interface Screen {
  id: number;
  sections: { title?: string; controls: Control[] }[];
}

/** A profile as the phone sees it: never whether it has a PIN (docs/design/profiles.md). */
export interface Profile {
  id: string;
  name: string;
  /** An SF Symbols name from the TV's twelve; absent for Guest. */
  symbol?: string | null;
  /** `#rrggbb`; absent for Guest. */
  color?: string | null;
  guest?: boolean;
}

/** The TV's PIN pad while it is up: whose PIN and how many digits are typed, never which. */
export interface PinPad {
  profile: string;
  /** Digits or pattern steps entered, never which. */
  digits: number;
  step: 'current' | 'new' | 'confirm';
  msg?: 'wrong' | 'mismatch' | 'wait' | null;
  /** `pattern` for a direction pattern, whose pad has arrows; absent for a PIN. */
  kind?: 'pattern';
  /** A pattern's length, its dots (4 to 6); absent for a PIN, which has 4. */
  of?: number;
}

export interface State {
  page?: Page | null;
  tabs?: Tab[];
  favorites?: Favorite[];
  prompt?: Prompt | null;
  media?: Media | null;
  site?: Site | null;
  screen?: Screen | null;
  profile?: Profile | null;
  profiles?: Profile[];
  pin?: PinPad | null;
  /** This Network on the TV: `home` or `shared`. */
  network?: string;
  /** This phone's session waits for the active profile's PIN; nothing of the profile is sent. */
  phoneLocked?: boolean;
  /** When the Library's lists last changed on the TV (libraryData.ts); absent in Guest and while locked. */
  library?: { bookmarks: number; history: number; websites: number; addOns?: number; saved?: number } | null;
  /** Changes with the TV's description of its settings (settingsData.ts); absent while locked. */
  settings?: number | null;
  /** Changes with My Filters and the lists added by address (filtersData.ts); absent while locked. */
  filters?: number | null;
}
