import { useSyncExternalStore } from 'react';
import { createResearchDraftStore, makeMobileHandoff, STORAGE_KEY } from './research-transfer-core.mjs';

export type HandoffKind = 'note' | 'deep-dive' | 'both';
export type MobileHandoffItem = {
  itemId: string;
  caseId: string;
  asset: null;
  figureNumber?: number;
  kind: HandoffKind;
  note: string | null;
  updatedAt: string;
  withdrawn: boolean;
};
export type ResearchDraftState = { version: 1; records: MobileHandoffItem[] };

function availableStorage() {
  try { return typeof localStorage === 'undefined' ? undefined : localStorage; } catch { return undefined; }
}

const store = createResearchDraftStore(availableStorage());
if (typeof window !== 'undefined') {
  window.addEventListener('storage', event => {
    if (event.key === STORAGE_KEY) store.sync();
  });
}
export const legacyDrafts = store.legacyDrafts;
export const importLegacyDrafts = store.importLegacy;
export const researchRecoveryStatus = store.recoveryStatus;
export const confirmResearchRecovery = store.confirmRecovery;
export const syncResearchDrafts = store.sync;

export function useResearchDrafts() {
  return useSyncExternalStore(store.subscribe, store.snapshot, store.snapshot);
}

export const researchDraftIsPersistent = store.isPersistent;
export const updateResearchDraft = store.update;
export const withdrawResearchDraft = store.withdraw;
export const researchRecordsFor = store.recordsFor;

// Include readable V1 records even before migration. A V2 edit or withdrawal always wins.
export function allResearchRecords() {
  return [...store.snapshot().records, ...legacyDrafts().pending];
}

// A successful save changes both the store snapshot and (on first save) the editor key.
// Keep feedback attached to the committed item instead of resetting it in an effect.
export function recordStatus(stored: MobileHandoffItem | undefined, editing: boolean, committedId?: string) {
  if (editing) return '尚未保存，切换位置会保留输入。';
  if (!stored) return '尚未记录';
  if (!researchDraftIsPersistent()) return '当前浏览器无法持久保存，请立即导出。';
  if (stored.itemId === committedId) {
    return stored.withdrawn ? '已撤回。导出并在 Mac 导入后，工作台也会更新撤回状态。' : '已更新，可继续编辑或导出。';
  }
  return stored.withdrawn ? '这条记录已撤回，可编辑后恢复。' : '已保存在这台设备。';
}

export type ExportAction = 'share' | 'download' | 'copy';
type ExportResult = { message: string; manualCopy?: string };

export async function exportRecords(records: MobileHandoffItem[], label: string, action: ExportAction): Promise<ExportResult> {
  const latest = store.sync().records as MobileHandoffItem[];
  const candidates = label === 'all' ? [...latest, ...legacyDrafts().pending] : [
    ...latest.filter(item => item.caseId === label),
    ...legacyDrafts().pending.filter(item => item.caseId === label),
  ];
  const merged = new Map<string, MobileHandoffItem>();
  for (const item of [...records, ...candidates]) {
    const previous = merged.get(item.itemId);
    if (!previous || Date.parse(item.updatedAt) >= Date.parse(previous.updatedAt)) merged.set(item.itemId, item);
  }
  records = [...merged.values()];
  if (!records.length) return { message: '还没有可导出的记录。' };
  let json: string;
  try {
    json = JSON.stringify(makeMobileHandoff(records), null, 2);
  } catch {
    return { message: '记录格式有误，无法生成交接包。请检查记录后重试。' };
  }
  if (action === 'copy') {
    try {
      await navigator.clipboard.writeText(json);
      return { message: `已复制 ${records.length} 条记录的 JSON。` };
    } catch {
      return { message: '浏览器不允许自动复制，请长按下方文本全选复制。', manualCopy: json };
    }
  }
  const filename = `mkthot-mobile-handoff-${label.replace(/[^a-zA-Z0-9._-]+/g, '-')}.json`;
  if (action === 'share' && navigator.share) {
    try {
      const file = new File([json], filename, { type: 'application/json' });
      const data = { files: [file] };
      if (!navigator.canShare || navigator.canShare(data)) {
        await navigator.share(data);
        return { message: `已分享 ${records.length} 条记录，请在 Mac 工作台导入。` };
      }
    } catch (error) {
      if (error instanceof Error && error.name === 'AbortError') {
        return { message: '已取消分享。仍可下载文件或复制 JSON。' };
      }
      // Some in-app browsers advertise Web Share but reject JSON files.
    }
  }
  try {
    const url = URL.createObjectURL(new Blob([json], { type: 'application/json' }));
    const link = document.createElement('a');
    try {
      link.href = url;
      link.download = filename;
      link.hidden = true;
      document.body.append(link);
      link.click();
    } finally {
      link.remove();
      // Safari needs the URL until the download confirmation has been handled.
      setTimeout(() => URL.revokeObjectURL(url), 60_000);
    }
    const fallback = action === 'share' ? '无法分享文件，已改用下载。' : '';
    return { message: `${fallback}已发起下载，共 ${records.length} 条。若未收到文件，请复制 JSON。` };
  } catch {
    return { message: '浏览器无法下载文件，请改用「复制 JSON」。' };
  }
}
