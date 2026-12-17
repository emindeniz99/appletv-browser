// The phone remote's panel (docs/remote.md, The panel): the owner's mix of the 2026-11-08
// mockup's directions. C's frame (a mode bar at the bottom, one job per screen), A's round keys
// under the thumb, B's page line in the status pill, This Site as a sheet from its "aA". The
// active profile's picture sits at the pill's left and opens Profiles (Profiles.tsx).

import { useEffect, useRef, useState } from 'react';
import { Button, Tab, TabList, TabPanel, Tabs, type Key as TabKey } from 'react-aria-components';
import { ALargeSmall, ChevronRight, ChevronsUpDown, CirclePlay, Keyboard, Layers, MousePointer2, TriangleAlert, X } from 'lucide-react';
import { BackupSheet, RestoreSheet } from './Backup';
import { LibrarySheet } from './Library';
import { flush, savedSpeed, saveSpeed } from './motion';
import { MediaMode, ScrollMode, TabsMode, TypeMode } from './Modes';
import { PointerMode } from './Pointer';
import { ManagePinSheet, ProfileCopySheet, ProfileEditSheet } from './ProfileManage';
import { Avatar, LockScreen, PinSheet, ProfilesSheet } from './Profiles';
import { ShareBanner, ShortcutSheet } from './Share';
import { HomeSheet, NameCard, PhoneSheet, SiteSheet } from './Sheets';
import { SentCard } from './SendToPhone';
import { send, toast, transport, useStore } from './store';
import { startWithRule } from './filtersData';
import { t } from './strings';
import { host, Toast } from './ui';

type Mode = 'pointer' | 'scroll' | 'type' | 'tabs' | 'media';
type SheetName = 'site' | 'phone' | 'home' | 'profiles' | 'shortcut' | 'library' | 'backup' | 'restore' | 'profileEdit'
  | 'profileCopy' | null;

/** "Not protected" was closed on this phone (owner, 2026-11-08: "seeing it once is enough"). It
 *  comes back when it matters again: the phone paired anew (a new pairing, or the TV forgot it), or
 *  the TV went back to Home from Shared. The same facts stay in This phone. Storage is per origin,
 *  so this is per phone and per page (the TV's own page is the only one that shows it). */
const BANNER = 'tvremote.notProtectedClosed';
const NETWORK = 'tvremote.lastNetwork';
const stored = (key: string): string | null => {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
};
const store = (key: string, value: string | null) => {
  try {
    if (value == null) localStorage.removeItem(key);
    else localStorage.setItem(key, value);
  } catch {}
};
if (transport.phone.justPaired) store(BANNER, null);

/** Whether the banner shows, and a way to close it. */
function useBanner(network: string | undefined): [boolean, () => void] {
  const [closed, setClosed] = useState(() => stored(BANNER) === '1');
  useEffect(() => {
    if (!network) return;
    if (network === 'home' && stored(NETWORK) === 'shared') {
      store(BANNER, null);
      setClosed(false);
    }
    store(NETWORK, network);
  }, [network]);
  return [!transport.secure && !closed, () => {
    store(BANNER, '1');
    setClosed(true);
  }];
}

function StatusPill({ onPhone, onSite, onProfiles }: { onPhone: () => void; onSite: () => void; onProfiles: () => void }) {
  const { status, state } = useStore();
  const profile = state?.profile;
  const page = state?.page;
  const privateOnTV = !page && !!state?.site?.isPrivate;
  const title = !state ? t('appleTV') : privateOnTV ? t('privateTab') : page ? page.title || host(page.url) : t('startPage');
  const line = status === 'open' ? (page ? host(page.url) : t('connected'))
    : status === 'connecting' ? t('connecting') : t('offline');
  return (
    <div className="status glass" id="status" data-conn={status}>
      <span className={`dot${status === 'open' ? '' : ' off'}`} aria-hidden="true" />
      {profile && (
        <Button className="chip" id="profile" aria-label={t('profileButton', profile.name)} onPress={onProfiles}>
          <Avatar profile={profile} size={32} />
        </Button>
      )}
      <Button className="who" onPress={onPhone} aria-label={`${title}. ${line}. ${t('thisPhone')}`}>
        <strong className="ellipsis">{title}</strong>
        <span className="small muted ellipsis">{line}</span>
      </Button>
      <Button className="btn plain icon-only aa" id="thisSite" aria-label={t('thisSiteButton')} onPress={onSite}><ALargeSmall aria-hidden /></Button>
    </div>
  );
}

export function App() {
  const { state } = useStore();
  const [mode, setMode] = useState<Mode>('pointer');
  const [sheet, setSheet] = useState<SheetName>(null);
  /** The profile Edit or Copy Into Another acts on; null with Edit adds one. */
  const [managed, setManaged] = useState<string | null>(null);
  const [askName, setAskName] = useState(transport.phone.justPaired);
  const [speed, setSpeed] = useState(savedSpeed);

  // A prompt on the TV takes the phone to Type, once per prompt.
  const prompt = state?.prompt;
  const promptKey = prompt ? `${prompt.title ?? ''}|${prompt.secure}|${!!prompt.search}` : null;
  const lastPrompt = useRef<string | null>(null);
  useEffect(() => {
    if (promptKey && promptKey !== lastPrompt.current) setMode('type');
    lastPrompt.current = promptKey;
  }, [promptKey]);

  // A switch (from here, the TV or another phone) says which profile the TV is on now; the PIN
  // pad replaces whatever sheet was open, so only one asks at a time.
  const profile = state?.profile;
  const lastProfile = useRef<string | null>(null);
  useEffect(() => {
    if (!profile) return;
    if (lastProfile.current && lastProfile.current !== profile.id) toast(t('switched', profile.name));
    lastProfile.current = profile.id;
  }, [profile?.id]);
  const pinUp = !!state?.pin;
  useEffect(() => {
    if (pinUp) setSheet(null);
  }, [pinUp]);

  // Tab History opens on the TV, which then lists its pages; Pointer shows that list.
  const openHistory = () => {
    flush();
    send({ t: 'btn', b: 'history' });
    setMode('pointer');
  };
  const [showBanner, closeBanner] = useBanner(state?.network);
  const playing = !!state?.media?.playing;

  const modes: [Mode, string, React.ReactNode, boolean][] = [
    ['pointer', t('pointerMode'), <MousePointer2 aria-hidden />, false],
    ['scroll', t('scrollMode'), <ChevronsUpDown aria-hidden />, false],
    ['type', t('typeMode'), <Keyboard aria-hidden />, !!prompt],
    ['tabs', t('tabsMode'), <Layers aria-hidden />, false],
    ['media', t('mediaMode'), <CirclePlay aria-hidden />, playing],
  ];

  // A session to a profile with a PIN shows only the lock screen until the PIN is typed here.
  if (state?.phoneLocked) {
    return (
      <div className="app">
        <Toast />
        <div className="top"><ShareBanner /></div>
        <LockScreen />
      </div>
    );
  }

  return (
    <div className="app">
      <Toast />
      <div className="top">
        <StatusPill onPhone={() => setSheet('phone')} onSite={() => setSheet('site')} onProfiles={() => setSheet('profiles')} />
        {showBanner && (
          <div className="banner-row" id="unprotected">
            <Button className="banner" onPress={() => setSheet('phone')}>
              <TriangleAlert aria-hidden /><span className="grow small">{t('notProtected')}</span><ChevronRight aria-hidden />
            </Button>
            <Button className="btn plain icon-only banner-close" id="unprotectedClose" aria-label={t('close')} onPress={closeBanner}>
              <X aria-hidden />
            </Button>
          </div>
        )}
        <ShareBanner />
        <SentCard />
        {askName && <NameCard onDone={() => setAskName(false)} />}
      </div>
      <Tabs className="modes" selectedKey={mode} onSelectionChange={(key: TabKey) => setMode(key as Mode)}>
        <TabPanel id="pointer" className="mode"><PointerMode speed={speed} onHistory={openHistory} /></TabPanel>
        <TabPanel id="scroll" className="mode"><ScrollMode /></TabPanel>
        <TabPanel id="type" className="mode"><TypeMode /></TabPanel>
        <TabPanel id="tabs" className="mode"><TabsMode onHistory={openHistory} onLibrary={() => setSheet('library')} /></TabPanel>
        <TabPanel id="media" className="mode"><MediaMode /></TabPanel>
        <TabList className="tabbar glass" aria-label={t('modes')}>
          {modes.map(([id, label, icon, badge]) => (
            <Tab key={id} id={id} className="modetab">
              {icon}<span>{label}</span>{badge && mode !== id && <span className="badge" aria-hidden="true" />}
            </Tab>
          ))}
        </TabList>
      </Tabs>
      <SiteSheet isOpen={sheet === 'site'} onClose={() => setSheet(null)}
        onAddRule={(site) => { startWithRule(`${site}##`); setSheet('library'); }} />
      <PhoneSheet isOpen={sheet === 'phone'} onClose={() => setSheet(null)} speed={speed}
        setSpeed={(value) => { setSpeed(value); saveSpeed(value); }}
        onRename={() => { setSheet(null); setAskName(true); }}
        onHome={() => setSheet('home')} onShortcut={() => setSheet('shortcut')} />
      <HomeSheet isOpen={sheet === 'home'} onClose={() => setSheet(null)} />
      <ShortcutSheet isOpen={sheet === 'shortcut'} onClose={() => setSheet(null)} />
      <ProfilesSheet isOpen={sheet === 'profiles'} onClose={() => setSheet(null)}
        onBackup={() => setSheet('backup')} onRestore={() => setSheet('restore')}
        onEdit={(id) => { setManaged(id); setSheet('profileEdit'); }} onCopy={(id) => { setManaged(id); setSheet('profileCopy'); }} />
      <ProfileEditSheet id={managed} isOpen={sheet === 'profileEdit'} onClose={() => setSheet('profiles')} />
      <ProfileCopySheet from={managed} isOpen={sheet === 'profileCopy'} onClose={() => setSheet('profiles')} />
      <BackupSheet isOpen={sheet === 'backup'} onClose={() => setSheet(null)} />
      <RestoreSheet isOpen={sheet === 'restore'} onClose={() => setSheet(null)} />
      <LibrarySheet isOpen={sheet === 'library'} onClose={() => setSheet(null)} />
      <ManagePinSheet />
      <PinSheet />
    </div>
  );
}
