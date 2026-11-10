// A file from the TV, ready to save on the phone: a link that saves it (a `download` link on a
// `blob:` address) and Share where the browser can share files. The bookmark export and Back Up
// both hand their file over this way.

import { useEffect, useMemo, type ReactNode } from 'react';
import { Button } from 'react-aria-components';
import { Download, Share } from 'lucide-react';
import { t } from './strings';

export function FileReady({ name, data, type, id, saveId, title, children, onClose }: {
  name: string; data: string; type: string; id: string; saveId: string; title: string; children?: ReactNode;
  onClose: () => void;
}) {
  const url = useMemo(() => URL.createObjectURL(new Blob([data], { type })), [data, type]);
  useEffect(() => () => URL.revokeObjectURL(url), [url]);
  const shared = useMemo(() => new File([data], name, { type }), [data, name, type]);
  const canShare = typeof navigator.canShare === 'function' && navigator.canShare({ files: [shared] });
  return (
    <div className="card glass" id={id} data-ready="true">
      <b className="small">{title}</b>
      <span className="small muted ellipsis">{name}</span>
      {children}
      <div className="btns">
        <a className="btn primary" id={saveId} href={url} download={name}><Download aria-hidden />{t('exportSave')}</a>
        {canShare && (
          <Button className="btn" onPress={() => { navigator.share({ files: [shared] }).catch(() => {}); }}>
            <Share aria-hidden />{t('share')}
          </Button>
        )}
        <Button className="btn" onPress={onClose}>{t('close')}</Button>
      </div>
    </div>
  );
}
