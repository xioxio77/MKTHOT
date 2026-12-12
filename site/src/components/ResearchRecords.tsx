import { useRef, useState } from 'react';
import type { Article, SiteData } from '../lib/content';
import {
  allResearchRecords, confirmResearchRecovery, exportRecords, legacyDrafts, researchDraftIsPersistent,
  researchRecoveryStatus, syncResearchDrafts, useResearchDrafts,
  type ExportAction, type MobileHandoffItem, type ResearchDraftState,
} from '../lib/research-transfer';
import './ResearchPrompt.css';

export const targetName = (figure?: number | null) => figure == null ? '整篇案例' : `图 ${String(figure).padStart(2, '0')}`;

export function RecordCount({ article, figure }: { article: Article; figure?: number }) {
  useResearchDrafts();
  const count = allResearchRecords().filter(item => item.caseId === article.id && !item.withdrawn
    && (figure == null || item.figureNumber === figure)).length;
  return count ? <span className="record-count">已记 {count} 条</span> : null;
}

export function ExportActions({ records, label }: { records: MobileHandoffItem[]; label: string }) {
  const snapshot = useResearchDrafts();
  const [lastExport, setLastExport] = useState<{ snapshot: ResearchDraftState; message: string; manualCopy?: string }>();
  const result = lastExport?.snapshot === snapshot ? lastExport : undefined;
  async function run(action: ExportAction) {
    const exported = await exportRecords(records, label, action);
    setLastExport({ snapshot: syncResearchDrafts(), ...exported });
  }
  return <div className="transfer-options">
    <div className="handoff-actions">
      <button type="button" className="handoff-export" onClick={() => run('share')} data-action="export">
        {label === 'all' ? '全部导出给 Mac' : '本案导出给 Mac'}
      </button>
      <button type="button" onClick={() => run('download')}>下载 JSON</button>
      <button type="button" onClick={() => run('copy')}>复制 JSON</button>
    </div>
    <p className="export-status" role="status">{result?.message}</p>
    {result?.manualCopy && <textarea aria-label="手动复制 JSON" readOnly rows={5} value={result.manualCopy} onFocus={event => event.target.select()} />}
  </div>;
}

export function ResearchRecords({ data }: { data: SiteData }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [recoveryMessage, setRecoveryMessage] = useState('');
  useResearchDrafts();
  const records = allResearchRecords();
  const groups = new Map<string, MobileHandoffItem[]>();
  for (const item of records) {
    const group = groups.get(item.caseId) ?? [];
    group.push(item);
    groups.set(item.caseId, group);
  }
  const { pending, skipped } = legacyDrafts();
  const recovery = researchRecoveryStatus();
  return <>
    <button type="button" className="records-open" aria-haspopup="dialog" onClick={() => dialog.current?.showModal()}>
      我的记录 · {records.length}{recovery ? ' · 需恢复' : ''}
    </button>
    <dialog className="records-drawer" ref={dialog} aria-labelledby="records-title">
      <header><h2 id="records-title">我的记录 · {records.length}</h2>
        <button type="button" onClick={() => dialog.current?.close()}>关闭</button>
      </header>
      <div className="records-list">
        {!records.length && <p>还没有记录。读案例时可以对整篇或某张图记一句。</p>}
        {pending.length > 0 && <p>含 {pending.length} 条未迁入的旧版记录，可在首页导入后编辑。</p>}
        {skipped > 0 && <p>有旧版数据无法读取，未计入导出，原记录仍保留。</p>}
        {recovery && <div className="storage-recovery" role="alert">
          <p>检测到手机记录存储含损坏条目。已抢救 {recovery.salvaged} 条，另有 {recovery.skipped} 条无法读取。确认恢复前，原始存储不会被覆盖，请先核对并导出。</p>
          <button type="button" onClick={() => {
            try {
              confirmResearchRecovery();
              setRecoveryMessage('已保留损坏原件副本，并将抢救出的合法记录写回。');
            } catch (error) {
              setRecoveryMessage(error instanceof Error ? error.message : '恢复未完成，请先导出。');
            }
          }}>备份损坏原件并确认恢复</button>
          {recoveryMessage && <p role="status">{recoveryMessage}</p>}
        </div>}
        {!researchDraftIsPersistent() && records.length > 0 && <p>浏览器无法持久保存，请立即导出。</p>}
        {[...groups].map(([caseId, items]) => <section key={caseId}>
          <h3>{data.articleById.get(caseId)?.title ?? caseId}</h3>
          <ol>{items.map(item => <li key={item.itemId}>
            <span>{targetName(item.figureNumber)} · {item.kind === 'note' ? '记一句' : item.kind === 'both' ? '记一句和想深入' : '想深入'} · {item.withdrawn ? '已撤回' : '已保存'}</span>
            {item.note && <p>{item.note}</p>}
          </li>)}</ol>
        </section>)}
      </div>
      {records.length > 0 && <footer>
        <p>一次导出所有案例，含已撤回记录。可用隔空投送发送 JSON，再在 Mac 工作台导入。</p>
        <ExportActions records={records} label="all" />
      </footer>}
    </dialog>
  </>;
}
