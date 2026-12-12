import { useId, useState } from 'react';
import type { Article } from '../lib/content';
import {
  exportRecords,
  importLegacyDrafts,
  legacyDrafts,
  recordStatus,
  researchDraftIsPersistent,
  researchRecordsFor,
  updateResearchDraft,
  useResearchDrafts,
  withdrawResearchDraft,
  type HandoffKind,
} from '../lib/research-transfer';
import { ExportActions } from './ResearchRecords';

type Props = { article: Article; selectedFigure: number | null; onSelect: (figure: number | null) => void };
type Edit = { kind: HandoffKind; note: string };

const KIND_OPTIONS: { value: HandoffKind; label: string; hint: string }[] = [
  { value: 'note', label: '记一句', hint: '留下一句观察' },
  { value: 'deep-dive', label: '想深入', hint: '带回 Mac 继续研究' },
  { value: 'both', label: '两者', hint: '保留观察并继续研究' },
];

export function LegacyDrafts({ article, editing = false }: { article?: Article; editing?: boolean }) {
  useResearchDrafts();
  const { records, pending, skipped } = legacyDrafts(article);
  const [message, setMessage] = useState('');
  if (!records.length && !skipped) return null;
  const withdrawn = records.filter(item => item.withdrawn).length;
  return <aside className="legacy-drafts" aria-label="旧版记录">
    <div aria-live="polite">
      {records.length > 0 && <>
        <strong>{article ? '本案' : '本机'}有 {records.length} 条旧版记录{withdrawn > 0 && `，含 ${withdrawn} 条已撤回`}</strong>
        <p>{message || (pending.length ? '可直接导出给 Mac，也可导入新版。原记录会保留。' : '已导入新版，原记录仍保留。')}</p>
        {editing && pending.length > 0 && <p>请先保存正在编辑的内容，再导入旧版记录。</p>}
      </>}
      {skipped > 0 && <p>部分旧版数据无法读取，原记录已保留。</p>}
    </div>
    {records.length > 0 && <div className="handoff-actions">
      {pending.length > 0 && <button type="button" disabled={editing} onClick={() => {
        const count = importLegacyDrafts(article);
        setMessage(researchDraftIsPersistent() ? `已导入 ${count} 条，原记录仍保留。` : '浏览器无法保存，请立即导出。原记录仍保留。');
      }}>导入旧版记录</button>}
      <button type="button" className="handoff-export" onClick={() => {
        void exportRecords(records, article ? `legacy-${article.id}` : 'legacy', 'download').then(result => setMessage(result.message));
      }}>导出旧版记录</button>
    </div>}
  </aside>;
}

export function ResearchPrompt({ article, selectedFigure, onSelect }: Props) {
  useResearchDrafts();
  const headingId = useId();
  const visuals = article.visualReferences ?? [];
  const records = researchRecordsFor(article);
  const matches = records.filter(item => (item.figureNumber ?? null) === selectedFigure);
  const [selection, setSelection] = useState<Record<string, string>>({});
  const [edits, setEdits] = useState<Record<string, Edit>>({});
  const [committedId, setCommittedId] = useState<string>();
  const [error, setError] = useState<{ key: string; message: string }>();
  const target = String(selectedFigure ?? 'case');
  const stored = matches.find(item => item.itemId === selection[target]) ?? matches[0];
  const key = stored ? `item:${stored.itemId}` : `new:${target}`;
  const { kind, note } = edits[key] ?? { kind: stored?.kind ?? 'note', note: stored?.note ?? '' };
  const canSave = kind === 'deep-dive' || Boolean(note.trim());
  const noteLimit = Math.max(800, stored?.note?.length ?? 0);
  const status = error?.key === key ? error.message : recordStatus(stored, Boolean(edits[key]), committedId);

  function edit(change: Partial<Edit>) {
    setEdits({ ...edits, [key]: { kind, note, ...change } });
    setError(undefined);
  }

  function commit(withdraw = false) {
    if (withdraw ? !stored : !canSave) return;
    try {
      const item = withdraw
        ? withdrawResearchDraft(article, selectedFigure, stored.itemId)
        : updateResearchDraft(article, selectedFigure, { kind, note: note.trim() || null, withdrawn: false }, stored?.itemId);
      if (!item) throw new Error('找不到这条记录，请刷新后再试。');
      const next = { ...edits };
      delete next[key];
      setEdits(next);
      setSelection({ ...selection, [target]: item.itemId });
      setError(undefined);
      setCommittedId(item.itemId);
    } catch (error) {
      setError({ key, message: error instanceof Error ? error.message : '未能保存，请重试。' });
    }
  }

  return (
    <section
      className="research-prompt handoff-prompt"
      id="research-prompt" tabIndex={-1} aria-labelledby={headingId}
      data-research-prompt={article.id}
      data-figure-number={selectedFigure ?? ''}
    >
      <div className="handoff-heading">
        <div>
          <span className="handoff-kicker">WEB → MAC</span>
          <h2 id={headingId}>带一句判断回工作台</h2>
        </div>
      </div>

      <div className="handoff-body">
        <LegacyDrafts article={article} editing={Boolean(edits['new:case']?.note) || (edits['new:case']?.kind ?? 'note') !== 'note'} />
        <div className="handoff-target-row">
          <label>
            <span>记录位置</span>
            <select
              value={selectedFigure ?? ''}
              onChange={(event) => onSelect(event.target.value ? Number(event.target.value) : null)}
              data-action="target"
            >
              <option value="">整篇案例</option>
              {visuals.map((visual, index) => <option key={`${visual.label}-${index}`} value={index + 1}>
                图 {String(index + 1).padStart(2, '0')} · {visual.label}
              </option>)}
            </select>
          </label>
          {matches.length > 1 && <label>
            <span>选择记录</span>
            <select value={stored.itemId} onChange={event => setSelection({ ...selection, [target]: event.target.value })}>
              {matches.map((item, index) => <option key={item.itemId} value={item.itemId}>
                {index + 1} · {item.withdrawn ? '已撤回' : item.itemId.startsWith('legacy:') ? '旧版' : '已保存'} · {item.note || '想深入'}
              </option>)}
            </select>
          </label>}
        </div>

        <fieldset className="handoff-kinds">
          <legend>这次带回什么</legend>
          {KIND_OPTIONS.map((option) => <label key={option.value} data-kind={option.value}>
            <input type="radio" name={`${headingId}-kind`} value={option.value} checked={kind === option.value} onChange={() => edit({ kind: option.value })} />
            <strong>{option.label}</strong>
            <small>{option.hint}</small>
          </label>)}
        </fieldset>

        <label className="handoff-note">
          <span>{kind === 'deep-dive' ? '补一句研究方向（选填）' : '你的这句话'}</span>
          <textarea
            value={note}
            rows={3}
            maxLength={noteLimit}
            placeholder={kind === 'deep-dive' ? '例如：想比较同赛道如何处理这一步。' : '只记你真正想带走的观察。'}
            onChange={(event) => edit({ note: event.target.value })}
            data-action="edit"
          />
          <small>{note.length}/{noteLimit}</small>
        </label>

        <div className="handoff-actions">
          <button type="button" className="handoff-save" disabled={!canSave} onClick={() => commit()} data-action="save">
            {stored?.withdrawn ? '保存并恢复' : stored ? '保存修改' : '保存记录'}
          </button>
          {stored && !stored.withdrawn ? <button type="button" className="handoff-withdraw" onClick={() => commit(true)} data-action="withdraw">撤回这条</button> : null}
        </div>
        <p className="handoff-status" aria-live="polite">{status}</p>
        {records.length > 0 && <ExportActions records={records} label={article.id} />}
        <p className="handoff-footnote">输入只在本页暂存。请先保存，再手动导出到 Mac 工作台。</p>
      </div>
    </section>
  );
}
