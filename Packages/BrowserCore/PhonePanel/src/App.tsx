// The phone remote's panel (docs/remote.md, The panel): the owner's mix of the 2026-11-08
// mockup's directions. C's frame (a mode bar at the bottom, one job per screen), A's round keys
// under the thumb, B's page line in the status pill, This Site as a sheet from its "aA". The
// active profile's picture sits at the pill's left and opens Profiles (Profiles.tsx).

import { useEffect, useRef, useState } from 'react';
import { Button, Tab, TabList, TabPanel, Tabs, type Key as TabKey } from 'react-aria-components';
import { ALargeSmall, ChevronRight, ChevronsUpDown, CirclePlay, Keyboard, Layers, MousePointer2, Share, TriangleAlert, X } from 'lucide-react';
import { flush, savedSpeed, saveSpeed } from './motion';
import { MediaMode, ScrollMode, TabsMode, TypeMode } from './Modes';
import { PointerMode } from './Pointer';
import { Avatar, PinSheet, ProfilesSheet } from './Profiles';
import { HomeSheet, NameCard, PhoneSheet, SiteSheet } from './Sheets';
import { send, toast, transport, useStore } from './store';
import { t } from './strings';
import { host, Toast } from './ui';

type Mode = 'pointer' | 'scroll' | 'type' | 'tabs' | 'media';
type SheetName = 'site' | 'phone' | 'home' | 'profiles' | null;

const HOME_DISMISSED = 'tvremote.homeDismissed';
const dismissedHome = (): boolean => {
  try {
    return localStorage.getItem(HOME_DISMISSED) === '1';
  } catch {
    return false;
  }
};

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
  const [askName, setAskName] = useState(transport.phone.justPaired);
  const [homeDismissed, setHomeDismissed] = useState(dismissedHome);
  const [speed, setSpeed] = useState(savedSpeed);

  // A prompt on the TV takes the phone to Type, once per prompt.
  const prompt = state?.prompt;
  const promptKey = prompt ? `${prompt.title ?? ''}|${prompt.secure}` : null;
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
  const showHome = !!transport.home && !transport.phone.standalone && !homeDismissed && !askName;
  const playing = !!state?.media?.playing;

  const modes: [Mode, string, React.ReactNode, boolean][] = [
    ['pointer', t('pointerMode'), <MousePointer2 aria-hidden />, false],
    ['scroll', t('scrollMode'), <ChevronsUpDown aria-hidden />, false],
    ['type', t('typeMode'), <Keyboard aria-hidden />, !!prompt],
    ['tabs', t('tabsMode'), <Layers aria-hidden />, false],
    ['media', t('mediaMode'), <CirclePlay aria-hidden />, playing],
  ];

  return (
    <div className="app">
      <Toast />
      <div className="top">
        <StatusPill onPhone={() => setSheet('phone')} onSite={() => setSheet('site')} onProfiles={() => setSheet('profiles')} />
        {!transport.secure && (
          <Button className="banner" id="unprotected" onPress={() => setSheet('phone')}>
            <TriangleAlert aria-hidden /><span className="grow small">{t('notProtected')}</span><ChevronRight aria-hidden />
          </Button>
        )}
        {askName && <NameCard onDone={() => setAskName(false)} />}
        {showHome && (
          <div className="row homechip" id="home">
            <Button className="btn plain grow start accent" onPress={() => setSheet('home')}><Share aria-hidden /><span className="small strong">{t('homeButton')}</span></Button>
            <Button className="btn plain icon-only" aria-label={t('nameSkip')} onPress={() => {
              setHomeDismissed(true);
              try {
                localStorage.setItem(HOME_DISMISSED, '1');
              } catch {}
            }}><X aria-hidden /></Button>
          </div>
        )}
      </div>
      <Tabs className="modes" selectedKey={mode} onSelectionChange={(key: TabKey) => setMode(key as Mode)}>
        <TabPanel id="pointer" className="mode"><PointerMode speed={speed} onHistory={openHistory} /></TabPanel>
        <TabPanel id="scroll" className="mode"><ScrollMode /></TabPanel>
        <TabPanel id="type" className="mode"><TypeMode /></TabPanel>
        <TabPanel id="tabs" className="mode"><TabsMode onHistory={openHistory} /></TabPanel>
        <TabPanel id="media" className="mode"><MediaMode /></TabPanel>
        <TabList className="tabbar glass" aria-label={t('modes')}>
          {modes.map(([id, label, icon, badge]) => (
            <Tab key={id} id={id} className="modetab">
              {icon}<span>{label}</span>{badge && mode !== id && <span className="badge" aria-hidden="true" />}
            </Tab>
          ))}
        </TabList>
      </Tabs>
      <SiteSheet isOpen={sheet === 'site'} onClose={() => setSheet(null)} />
      <PhoneSheet isOpen={sheet === 'phone'} onClose={() => setSheet(null)} speed={speed}
        setSpeed={(value) => { setSpeed(value); saveSpeed(value); }}
        onRename={() => { setSheet(null); setAskName(true); }}
        onHome={() => setSheet('home')} />
      <HomeSheet isOpen={sheet === 'home'} onClose={() => setSheet(null)} />
      <ProfilesSheet isOpen={sheet === 'profiles'} onClose={() => setSheet(null)} />
      <PinSheet />
    </div>
  );
}
