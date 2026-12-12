import { useRef, useState } from 'react';
import type { Article } from '../lib/content';
import { RecordCount, targetName } from './ResearchRecords';

type Visual = NonNullable<Article['visualReferences']>[number];
type Props = { article: Article; compact?: boolean; priority?: boolean; mode?: 'all' | 'representative' | 'remaining'; onNote?: (figure: number) => void };

function Artwork({ visual, compact, number, priority }: { visual: Visual; compact: boolean; priority: boolean; number: number }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [failed, setFailed] = useState(false);
  const [zoom, setZoom] = useState(false);
  const basePrefix = ((import.meta as { env?: { BASE_URL?: string } }).env?.BASE_URL ?? '/').replace(/\/$/, '');
  const src = visual.publicImageUrl ? `${basePrefix}${visual.publicImageUrl}` : undefined;
  if (!src || failed) {
    const card = <>
      <span className="image-no">{targetName(number)}</span>
      <strong>{compact ? visual.label : failed ? '图片暂时无法显示' : '原图仅限本机研读'}</strong>
      {!compact && <p>点击查看公开出处 ↗</p>}
    </>;
    return compact ? <div className="source-card">{card}</div>
      : <a className="source-card" href={visual.sourcePageUrl || visual.url} target="_blank" rel="noreferrer">{card}</a>;
  }
  const image = <img src={src} alt={compact ? '' : visual.label} loading={compact && !priority ? 'lazy' : 'eager'} fetchPriority={priority ? 'high' : undefined} onError={() => setFailed(true)} />;
  if (compact) return <div className="official-image">{image}</div>;
  return <>
    <button type="button" className="official-image" aria-label={`放大查看${targetName(number)} · ${visual.label}`}
      onClick={() => dialog.current?.showModal()}>{image}</button>
    <dialog className="lightbox" ref={dialog} aria-label={visual.label} onClose={() => setZoom(false)}>
      <header>
        <span>{targetName(number)} · {visual.label}</span>
        <button type="button" aria-pressed={zoom} onClick={() => setZoom(!zoom)}>{zoom ? '适合窗口' : '放大原图'}</button>
        <button type="button" onClick={() => dialog.current?.close()}>关闭</button>
      </header>
      <div className={zoom ? 'zoomed' : ''}>
        <img src={src} alt={visual.label} onError={() => setFailed(true)} />
      </div>
    </dialog>
  </>;
}

export function MaterialGallery({ article, compact = false, priority = false, mode = 'all', onNote }: Props) {
  const visuals = article.visualReferences ?? [];
  const selected = article.webEdition?.representativeVisualIndex;
  const representative = typeof selected === 'number' ? visuals[selected] : undefined;
  const ordered = compact ? (representative ? [representative] : visuals.slice(0, 1))
    : mode === 'representative' ? (representative ? [representative] : [])
      : mode === 'remaining' ? visuals.filter(item => item !== representative) : visuals;

  if (!ordered.length && (mode === 'remaining' || visuals.length > 0)) return null;
  if (!ordered.length) return <figure className={`material-gallery material-pending${compact ? ' compact' : ''}`}>
    <div><span className="image-no">NO IMAGE</span><strong>待补获准实拍图</strong>
      {!compact && <p>案例正文已经可以独立阅读，图片将在取得公开展示许可后补入。</p>}</div>
  </figure>;

  return <div className={compact ? 'material-gallery compact' : `material-gallery ${mode}`} aria-label="案例画面">
    {ordered.map(visual => {
      const number = visuals.indexOf(visual) + 1;
      return <figure id={compact ? undefined : `figure-${number}`} key={number} data-figure-number={number}>
        <Artwork visual={visual} compact={compact} priority={priority} number={number} />
        {!compact && <figcaption>
          <span className="image-no">{targetName(number)}</span>
          <div><strong>{visual.label}</strong><p>{visual.observation}</p>
            <div className="figure-actions">
              {onNote && <button type="button" onClick={() => onNote(number)}>针对{targetName(number)} 记一句</button>}
              <RecordCount article={article} figure={number} />
              {visual.publicImageUrl && <a href={visual.sourcePageUrl || visual.url} target="_blank" rel="noreferrer">查看官方出处 ↗</a>}
            </div>
          </div>
        </figcaption>}
      </figure>;
    })}
  </div>;
}
