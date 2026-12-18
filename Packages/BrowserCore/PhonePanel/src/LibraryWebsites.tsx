// Websites in the Library: every site with a setting of its own, as the TV's Settings > Website
// Settings lists them (the same model on the TV: per-site zoom, This Site's choices, ad blocking
// off, cookie banners not answered, tracking parameters kept, hidden elements and CSS). A site's
// page shows what it has set, each with Reset, and Reset Site; Select mode resets many sites.

import { useMemo, useState } from 'react';
import { Button, GridList, GridListItem } from 'react-aria-components';
import { ChevronRight, ListChecks, RotateCcw } from 'lucide-react';
import { fold, Search, SelectBar, SelectBox, type PageProps } from './LibraryParts';
import { loadWebsites, useLibrary, useList, type WebsiteSetting } from './libraryData';
import { send } from './store';
import { known, t, type Key } from './strings';
import { Confirm } from './ui';

type Ask = { title: string; text: string; run: () => void };

/** A kind's name: This Site's own words where the panel has them, else the Library's. */
const KIND_NAMES: Record<string, Key> = {
  zoom: 'libKindZoom', strict: 'libKindStrict', referrer: 'libKindReferrer', tabSwitch: 'libKindTabSwitch',
  fullScreen: 'libKindFullScreen', videoStart: 'libKindVideoStart', likeIPhone: 'libKindLikeIPhone',
  clickThrough: 'libKindClickThrough', redirects: 'libKindRedirects', reader: 'libKindReader',
  thirdParty: 'libKindThirdParty', blockingOff: 'libKindBlockingOff', bannersOff: 'libKindBannersOff', parametersKept: 'libKindParametersKept',
  siteRules: 'libKindSiteRules',
};
/** Values whose word differs from This Site's. */
const VALUE_NAMES: Record<string, Key> = {
  keepPlaying: 'libValueKeepPlaying', pause: 'libValuePause', native: 'libValueNative', site: 'libValueSitePlayer',
  page: 'libValuePage', origin: 'libValueOrigin', none: 'libValueNone', pointer: 'pointerChoice',
  video: 'libValueVideoSites',
};

export function kindName(kind: string): string {
  const key = KIND_NAMES[kind] ?? kind;
  return known(key) ? t(key) : kind;
}

export function valueName(setting: WebsiteSetting): string | null {
  const value = setting.v;
  if (value == null) return null;
  if (setting.k === 'zoom' || setting.k === 'textSize') return `${value}%`;
  if (setting.k === 'minimumFontSize') return value === '0' ? t('off') : `${value} px`;
  const key = VALUE_NAMES[value] ?? value;
  return known(key) ? t(key) : value;
}

const summary = (set: WebsiteSetting[]) =>
  set.map((setting) => { const value = valueName(setting); return value ? `${kindName(setting.k)} ${value}` : kindName(setting.k); }).join(', ');

function SitePage({ site }: { site: string }) {
  const { websites } = useLibrary();
  const [ask, setAsk] = useState<Ask | null>(null);
  const entry = websites?.find((website) => website.site === site);
  if (!entry) return <p className="muted small" id="libEmpty">{t('libSiteFollowsSettings')}</p>;
  return (
    <>
      <ul className="list" id="libSiteSettings">
        {entry.set.map((setting) => (
          <li key={setting.k} className="item glass lib-row" data-kind={setting.k}>
            <span className="main">
              <span className="ellipsis">{kindName(setting.k)}</span>
              {valueName(setting) && <span className="small muted ellipsis">{valueName(setting)}</span>}
            </span>
            <Button className="btn plain small-btn accent" data-action="reset" aria-label={t('libResetSettingLabel', kindName(setting.k))}
              onPress={() => send({ t: 'web', op: 'reset', site, kind: setting.k })}>
              {t('libResetSetting')}
            </Button>
          </li>
        ))}
      </ul>
      <Button className="btn danger wide" id="libResetSite" onPress={() => setAsk({
        title: t('libResetSite'), text: t('libResetSiteText', site), run: () => send({ t: 'web', op: 'reset', sites: [site] }),
      })}><RotateCcw aria-hidden />{t('libResetSite')}</Button>
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}

export function WebsitesPage({ detail, openDetail }: PageProps) {
  const { websites } = useLibrary();
  useList('websites', loadWebsites);
  const [query, setQuery] = useState('');
  const [selecting, setSelecting] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [ask, setAsk] = useState<Ask | null>(null);
  const all = websites ?? [];
  const shown = useMemo(() => {
    const words = fold(query.trim());
    return words ? all.filter((website) => fold(website.site).includes(words)) : all;
  }, [all, query]);
  if (detail) return <SitePage site={detail} />;
  const sites = [...selected].filter((site) => all.some((website) => website.site === site));
  return (
    <>
      <Search value={query} onChange={setQuery} label={t('libSearchWebsites')} id="libWebsiteSearch" />
      {selecting ? (
        <SelectBar count={sites.length} total={shown.length} onAll={() => setSelected(new Set(shown.map((website) => website.site)))}
          onNone={() => setSelected(new Set())} onDone={() => { setSelecting(false); setSelected(new Set()); }}>
          <Button className="btn danger" id="libResetSelected" isDisabled={!sites.length} onPress={() => setAsk({
            title: t('libResetSites'), text: t('libResetSitesText', sites.length),
            run: () => {
              // At most 200 sites a command, as the TV keeps at most 200 in a list.
              for (let at = 0; at < sites.length; at += 200) send({ t: 'web', op: 'reset', sites: sites.slice(at, at + 200) });
              setSelected(new Set());
            },
          })}><RotateCcw aria-hidden />{t('libResetSites')}</Button>
        </SelectBar>
      ) : (
        <div className="btns">
          <Button className="btn" id="libSelect" isDisabled={!all.length} onPress={() => setSelecting(true)}>
            <ListChecks aria-hidden />{t('libSelect')}
          </Button>
        </div>
      )}
      {websites === null ? <p className="muted small">{t('libLoading')}</p>
        : !all.length ? <p className="muted small" id="libEmpty">{t('libNoWebsites')}</p>
        : !shown.length ? <p className="muted small">{t('libNoMatches')}</p> : null}
      <GridList className="list lib-list" id="libWebsites" aria-label={t('libWebsites')} items={shown.map((website) => ({ id: website.site, ...website }))}
        selectionMode={selecting ? 'multiple' : 'none'} selectionBehavior="toggle" selectedKeys={selected}
        onSelectionChange={(keys) => setSelected(keys === 'all' ? new Set(shown.map((website) => website.site)) : new Set([...keys].map(String)))}
        onAction={selecting ? undefined : (key) => openDetail(String(key))}>
        {(website) => (
          <GridListItem id={website.site} textValue={website.site} className="item glass lib-row" data-site={website.site}>
            {({ selectionMode }) => (
              <>
                {selectionMode === 'multiple' && <SelectBox />}
                <span className="main">
                  <span className="ellipsis">{website.site}</span>
                  <span className="small muted lib-summary">{summary(website.set)}</span>
                </span>
                {selectionMode !== 'multiple' && <ChevronRight aria-hidden className="faint" />}
              </>
            )}
          </GridListItem>
        )}
      </GridList>
      <Confirm ask={ask} onClose={() => setAsk(null)} />
    </>
  );
}
