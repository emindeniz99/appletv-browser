// Media mode's subtitles: Add Subtitles… sends a file from Files to the TV's player, which shows it
// at once as its own track. Then the file's name and cue count, a switch for it, the player's
// Subtitle Delay (the TV menu's Earlier, Later and Reset) and Remove, all read from the TV's state.

import { Button, FileTrigger, Switch } from 'react-aria-components';
import { Captions, Minus, Plus, Trash2 } from 'lucide-react';
import { useStore } from './store';
import { known, lang, t } from './strings';
import {
  closeSubtitling, removeSubtitles, sendSubtitles, showSubtitles, subtitleDelay, useSubtitling,
} from './subtitleStore';

/** "+1.5 s", "-2.0 s", "0.0 s"; "+1,5 sn" in Turkish, as the TV's menu writes it. */
export function delayText(seconds: number): string {
  const number = new Intl.NumberFormat(lang, { minimumFractionDigits: 1, maximumFractionDigits: 1, signDisplay: 'exceptZero' });
  return t('subSeconds', number.format(seconds));
}

export function SubtitlesCard() {
  const { state } = useStore();
  const media = state?.media;
  const file = media?.subtitle;
  const sending = useSubtitling();
  if (!media) return null;
  const busy = sending?.phase === 'sending';
  return (
    <div className="card glass stack" id="subtitles">
      <div className="row"><Captions aria-hidden /><b className="grow">{t('subTitle')}</b></div>
      {file && (
        <>
          <div className="row between">
            <span className="ellipsis" id="subName">{file.name || t('subTitle')}</span>
            <span className="small muted nowrap" id="subCues">{t('subCues', String(file.cues))}</span>
          </div>
          <Switch className="setting switch" id="subShow" isSelected={file.on} onChange={showSubtitles}>
            <span className="grow main">{t('subShow')}</span>
            <span className="track" aria-hidden="true"><span className="thumb" /></span>
          </Switch>
          <div className="row between">
            <span className="small">{t('subDelay')}</span>
            <div className="btns">
              <Button className="btn" id="subEarlier" aria-label={t('subEarlier')} onPress={() => subtitleDelay('earlier')}>
                <Minus aria-hidden />
              </Button>
              <Button className="btn tabular" id="subDelay" aria-label={t('subReset', delayText(file.delay))}
                onPress={() => subtitleDelay('reset')}>{delayText(file.delay)}</Button>
              <Button className="btn" id="subLater" aria-label={t('subLater')} onPress={() => subtitleDelay('later')}>
                <Plus aria-hidden />
              </Button>
            </div>
          </div>
          <p className="tiny muted">{t('subDelayHint')}</p>
        </>
      )}
      <div className="btns">
        <FileTrigger acceptedFileTypes={['.srt', '.vtt', '.ass', '.ssa', 'text/plain', 'text/vtt']}
          onSelect={(files) => { const picked = files?.[0]; if (picked) void sendSubtitles(picked); }}>
          <Button className="btn primary" id="subAdd" isDisabled={busy}><Plus aria-hidden />{t('subAdd')}</Button>
        </FileTrigger>
        {file && (
          <Button className="btn" id="subRemove" onPress={removeSubtitles}><Trash2 aria-hidden />{t('subRemove')}</Button>
        )}
      </div>
      {!media.native && <p className="tiny muted" id="subPageNote">{t('subPageNote')}</p>}
      {sending && (
        <div className={`small${sending.phase === 'failed' ? ' warn-text' : ''}`} id="subStatus" data-phase={sending.phase}
          data-code={sending.phase === 'failed' ? sending.code : undefined} role="status">
          {sending.phase === 'sending' && (
            <>
              <span>{t('subSending', sending.name)}</span>
              <progress max={sending.total || 1} value={sending.sent} />
            </>
          )}
          {sending.phase === 'added' && <span>{t('subAdded', sending.name)} · {t('subCues', String(sending.cues))}</span>}
          {sending.phase === 'failed' && <span>{known(sending.code) ? t(sending.code) : sending.code}</span>}
          {sending.phase !== 'sending' && (
            <Button className="btn plain small" id="subStatusClose" onPress={closeSubtitling}>{t('close')}</Button>
          )}
        </div>
      )}
    </div>
  );
}
