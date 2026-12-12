export const STORAGE_KEY = 'mkthot.mobile-handoff.v1';
const OPERATION_PREFIX = `${STORAGE_KEY}.operation.`;
const LEGACY_KEY = 'mkthot.research-drafts.v1';
const EMPTY = Object.freeze({ version: 1, records: [] });
const KINDS = new Set(['note', 'deep-dive', 'both']);
const ITEM_FIELDS = new Set(['itemId', 'caseId', 'asset', 'figureNumber', 'kind', 'note', 'updatedAt', 'withdrawn']);

function isIso8601(value) {
  if (typeof value !== 'string') return false;
  const match = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,9})?(?:Z|([+-])(\d{2}):(\d{2}))$/.exec(value);
  if (!match) return false;
  const [, yearText, monthText, dayText, hourText, minuteText, secondText, , offsetHourText, offsetMinuteText] = match;
  const year = Number(yearText);
  const month = Number(monthText);
  const day = Number(dayText);
  const hour = Number(hourText);
  const minute = Number(minuteText);
  const second = Number(secondText);
  const offsetHour = offsetHourText == null ? 0 : Number(offsetHourText);
  const offsetMinute = offsetMinuteText == null ? 0 : Number(offsetMinuteText);
  const leapYear = year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
  const daysInMonth = [31, leapYear ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  const maxDay = daysInMonth[month - 1] ?? 0;
  return year >= 1 && day >= 1 && day <= maxDay && hour <= 23 && minute <= 59 && second <= 59
    && offsetHour <= 23 && offsetMinute <= 59 && !Number.isNaN(Date.parse(value));
}

function validFigureNumber(value) {
  return value == null || (Number.isSafeInteger(value) && value >= 1);
}

function validRecord(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  if (Object.keys(value).some((key) => !ITEM_FIELDS.has(key))) return false;
  if (typeof value.itemId !== 'string' || !value.itemId.trim()) return false;
  if (typeof value.caseId !== 'string' || !value.caseId.trim()) return false;
  if (value.asset !== null || !validFigureNumber(value.figureNumber)) return false;
  if (!KINDS.has(value.kind) || !isIso8601(value.updatedAt) || typeof value.withdrawn !== 'boolean') return false;
  return value.note == null || typeof value.note === 'string';
}

function validState(value) {
  return Boolean(value && typeof value === 'object' && value.version === 1
    && Array.isArray(value.records) && value.records.every(validRecord));
}

function defaultItemId() {
  if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID();
  if (globalThis.crypto?.getRandomValues) {
    const bytes = globalThis.crypto.getRandomValues(new Uint8Array(16));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    const hex = [...bytes].map((byte) => byte.toString(16).padStart(2, '0')).join('');
    return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
  }
  return `mobile-web-${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}`;
}

function normalizeFigureNumber(value) {
  if (!validFigureNumber(value)) throw new TypeError('figureNumber 必须是从 1 开始的整数，或省略。');
  return value ?? null;
}

function nowFrom(clock) {
  const value = clock();
  if (!isIso8601(value)) throw new TypeError('clock 必须返回 ISO 8601 时间。');
  return value;
}

function nextUpdatedAt(clock, previous) {
  const candidate = nowFrom(clock);
  if (!previous || Date.parse(candidate) > Date.parse(previous)) return candidate;
  return new Date(Date.parse(previous) + 1).toISOString();
}

function publicItem(record) {
  if (!validRecord(record)) throw new TypeError(`无效的手机交接条目 ${record?.itemId || ''}`.trim());
  const item = {
    itemId: record.itemId,
    caseId: record.caseId,
    asset: null,
    ...(record.figureNumber == null ? {} : { figureNumber: record.figureNumber }),
    kind: record.kind,
    note: record.note?.trim() ? (record.itemId.startsWith('legacy:') ? record.note : record.note.trim()) : null,
    updatedAt: record.updatedAt,
    withdrawn: record.withdrawn,
  };
  if (!validRecord(item)) throw new TypeError(`无效的手机交接条目 ${record.itemId || ''}`.trim());
  return item;
}

function legacyItem(draft) {
  const { articleId, articleRevision, contentHash, comment = '', question = '', intent, updatedAt, lastExportedAt } = draft ?? {};
  if (![articleId, articleRevision].every(value => typeof value === 'string' && value.trim())
    || typeof comment !== 'string' || typeof question !== 'string' || !isIso8601(updatedAt)
    || !['deepen', 'read-only'].includes(intent) || (lastExportedAt != null && !isIso8601(lastExportedAt))) {
    throw new TypeError('旧版记录格式不完整');
  }
  const deepen = intent === 'deepen';
  const empty = !comment.trim() && !question.trim();
  if (empty && !deepen && !lastExportedAt) return null; // An empty, never-exported draft has no Mac counterpart.
  // V1 keyed a version by all three fields. Escape delimiters and keep revisions with distinct hashes separate.
  const identity = [articleId, articleRevision];
  if (typeof contentHash === 'string' && contentHash) identity.push(contentHash);
  const parts = [comment, question].filter(Boolean);
  if (comment.trim() && typeof draft.materialUrl === 'string' && /^https?:\/\//i.test(draft.materialUrl)) {
    parts.push([draft.materialLabel, draft.materialUrl].filter(Boolean).join(' · '));
  }
  return {
    itemId: 'legacy:' + identity.map(encodeURIComponent).join(':'),
    caseId: articleId,
    asset: null,
    kind: deepen ? (comment.trim() ? 'both' : 'deep-dive') : 'note',
    note: empty ? null : parts.join('\n\n'),
    updatedAt,
    withdrawn: empty && !deepen && Boolean(lastExportedAt),
  };
}

function readLegacy(storage) {
  const items = new Map();
  let skipped = 0;
  try {
    const raw = storage?.getItem(LEGACY_KEY);
    if (raw == null) return { items: [], skipped };
    const parsed = JSON.parse(raw);
    if (parsed?.version !== 1 || !Array.isArray(parsed.records)) throw new TypeError();
    for (const draft of parsed.records) {
      try {
        const item = legacyItem(draft);
        if (!item) continue;
        const previous = items.get(item.itemId);
        if (!previous || Date.parse(item.updatedAt) > Date.parse(previous.updatedAt)) items.set(item.itemId, item);
      } catch { skipped += 1; }
    }
  } catch { return { items: [], skipped: 1 }; }
  return { items: [...items.values()], skipped };
}

export function createResearchDraftStore(storage, clock = () => new Date().toISOString(), idFactory = defaultItemId) {
  const writerID = defaultItemId();
  let persistent = Boolean(storage);
  let recovery = null;
  const initial = inspectPersistedState();
  let state = initial.state;
  recovery = initial.recovery;
  const legacy = readLegacy(storage);
  const listeners = new Set();

  function inspectPersistedState() {
    try {
      if (!storage) return { state: { ...EMPTY, records: [] }, recovery: null };
      const raw = storage.getItem(STORAGE_KEY);
      const operations = readOperations();
      if (raw == null) return { state: { version: 1, records: mergeRecords([], operations) }, recovery: null };
      const parsed = JSON.parse(raw);
      if (validState(parsed)) return { state: { version: 1, records: mergeRecords(parsed.records, operations) }, recovery: null };
      const candidates = parsed && typeof parsed === 'object' && parsed.version === 1 && Array.isArray(parsed.records)
        ? parsed.records : [];
      const records = candidates.filter(validRecord).map(publicItem);
      return {
        state: { version: 1, records: mergeRecords(records, operations) },
        recovery: { raw, salvaged: records.length, skipped: Math.max(1, candidates.length - records.length) },
      };
    } catch {
      let raw = null;
      try { raw = storage?.getItem(STORAGE_KEY) ?? null; } catch { persistent = false; }
      return {
        state: { version: 1, records: mergeRecords([], readOperations()) },
        recovery: raw == null ? null : { raw, salvaged: 0, skipped: 1 },
      };
    }
  }

  function readOperations() {
    if (!storage || typeof storage.key !== 'function' || !Number.isSafeInteger(storage.length)) return [];
    const records = [];
    for (let index = 0; index < storage.length; index += 1) {
      const key = storage.key(index);
      if (typeof key !== 'string' || !key.startsWith(OPERATION_PREFIX)) continue;
      try {
        const record = JSON.parse(storage.getItem(key));
        if (validRecord(record)) records.push(publicItem(record));
      } catch { /* An incomplete operation cannot invalidate the readable main state. */ }
    }
    return records;
  }

  function preferredRecord(first, second) {
    const time = Date.parse(first.updatedAt) - Date.parse(second.updatedAt);
    if (time !== 0) return time > 0 ? first : second;
    if (first.withdrawn !== second.withdrawn) return first.withdrawn ? first : second;
    return JSON.stringify(first) >= JSON.stringify(second) ? first : second;
  }

  function mergeRecords(localRecords, persistedRecords) {
    const merged = new Map();
    for (const record of [...persistedRecords, ...localRecords]) {
      const other = merged.get(record.itemId);
      merged.set(record.itemId, other ? preferredRecord(record, other) : record);
    }
    return [...merged.values()];
  }

  function replaceState(records) {
    const next = { version: 1, records };
    if (JSON.stringify(next) === JSON.stringify(state)) return false;
    state = next;
    return true;
  }

  function sync() {
    const localBeforeSync = state.records;
    const recoveryBeforeSync = recovery;
    const latest = inspectPersistedState();
    const recoveryChanged = JSON.stringify(recovery) !== JSON.stringify(latest.recovery);
    const changed = replaceState(mergeRecords(state.records, latest.state.records));
    recovery = latest.recovery;
    if (recoveryChanged && !changed) state = { ...state, records: [...state.records] };
    // Another tab may confirm recovery while this tab still has edits that were deliberately
    // kept in memory. Persist this writer's records before reporting that storage is healthy.
    if (recoveryBeforeSync && !recovery) persist(localBeforeSync);
    if (changed || recoveryChanged) for (const listener of listeners) listener();
    return state;
  }

  function operationKey(record) {
    return `${OPERATION_PREFIX}${encodeURIComponent(writerID)}.${encodeURIComponent(record.itemId)}`;
  }

  function persist(records = []) {
    try {
      if (persistent && !recovery) {
        for (const record of records) storage.setItem(operationKey(record), JSON.stringify(record));
        storage.setItem(STORAGE_KEY, JSON.stringify(state));
      }
    } catch {
      persistent = false;
    }
    for (const listener of listeners) listener();
  }

  function recordFor(article, figureNumber = null, itemId) {
    const targetFigure = normalizeFigureNumber(figureNumber);
    return state.records.find((record) => record.caseId === article.id
      && (record.figureNumber ?? null) === targetFigure && (itemId == null || record.itemId === itemId)) ?? null;
  }

  function recordsFor(article) {
    return state.records.filter((record) => record.caseId === article.id);
  }

  function legacyDrafts(article) {
    const current = new Map(state.records.map(record => [record.itemId, record]));
    const originals = legacy.items.filter(item => !article || item.caseId === article.id);
    return {
      records: originals.map(item => current.get(item.itemId) ?? item),
      pending: originals.filter(item => !current.has(item.itemId)),
      skipped: article ? 0 : legacy.skipped,
    };
  }

  function importLegacy(article) {
    // Never replace a later V2 edit or withdrawal, even when another tab imported first.
    if (persistent) sync();
    const { pending } = legacyDrafts(article);
    if (pending.length) {
      state = { ...state, records: [...state.records, ...pending] };
      persist(pending);
    } else if (persistent) {
      for (const listener of listeners) listener();
    }
    return pending.length;
  }

  function update(article, figureNumber, changes, itemId) {
    const targetFigure = normalizeFigureNumber(figureNumber);
    if (changes.kind !== undefined && !KINDS.has(changes.kind)) throw new TypeError('kind 必须是 note、deep-dive 或 both。');
    if (changes.note !== undefined && changes.note !== null && typeof changes.note !== 'string') throw new TypeError('note 必须是字符串或 null。');
    if (persistent) sync();
    const current = recordFor(article, targetFigure, itemId);
    if (itemId != null && !current) throw new Error('找不到这条记录，请刷新后再试。');
    let targetId = current?.itemId;
    for (let attempt = 0; targetId == null && attempt < 8; attempt += 1) {
      const candidate = idFactory();
      if (typeof candidate === 'string' && candidate.trim()
        && !state.records.some((record) => record.itemId === candidate)) targetId = candidate;
    }
    if (typeof targetId !== 'string' || !targetId.trim()) throw new TypeError('itemId 生成器必须返回非空字符串。');
    const next = publicItem({
      itemId: targetId,
      caseId: article.id,
      asset: null,
      ...(targetFigure == null ? {} : { figureNumber: targetFigure }),
      kind: changes.kind ?? current?.kind ?? 'note',
      note: changes.note !== undefined ? changes.note : (current?.note ?? null),
      updatedAt: nextUpdatedAt(clock, current?.updatedAt),
      withdrawn: changes.withdrawn ?? false,
    });
    // Multiple historical versions can share the same case target. Keep the editable record in place.
    state = { ...state, records: current
      ? state.records.map(record => record.itemId === targetId ? next : record)
      : [...state.records, next] };
    persist([next]);
    return next;
  }

  return {
    subscribe(listener) { listeners.add(listener); return () => listeners.delete(listener); },
    snapshot() { return state; },
    isPersistent() { return persistent && !recovery; },
    recoveryStatus() { return recovery ? { pending: true, salvaged: recovery.salvaged, skipped: recovery.skipped } : null; },
    confirmRecovery() {
      if (!recovery) return false;
      if (!storage || !persistent) throw new Error('浏览器存储不可用，无法确认恢复。请先导出。');
      const reviewed = recovery.raw;
      sync();
      if (!recovery) return false; // Finished in another tab, including this writer's pending edits.
      if (recovery.raw !== reviewed) throw new Error('原始存储在核对期间发生了变化。请核对最新抢救结果，再确认恢复。');
      const backupKey = `${STORAGE_KEY}.corrupt-backup.${defaultItemId()}`;
      try {
        storage.setItem(backupKey, recovery.raw);
        for (const record of state.records) storage.setItem(operationKey(record), JSON.stringify(record));
        storage.setItem(STORAGE_KEY, JSON.stringify(state));
        recovery = null;
        state = { ...state, records: [...state.records] };
        for (const listener of listeners) listener();
        return true;
      } catch {
        persistent = false;
        throw new Error('损坏原件未能备份，存储未被覆盖。请先导出。');
      }
    },
    sync,
    legacyDrafts,
    importLegacy,
    recordFor,
    recordsFor,
    update,
    withdraw(article, figureNumber = null, itemId) {
      if (persistent) sync();
      const current = recordFor(article, figureNumber, itemId);
      if (!current) return null;
      return update(article, figureNumber, { withdrawn: true }, current.itemId);
    },
  };
}

export function makeMobileHandoff(records, exportedAt = new Date().toISOString()) {
  if (!isIso8601(exportedAt)) throw new TypeError('exportedAt 必须是 ISO 8601 时间。');
  if (!Array.isArray(records)) throw new TypeError('items 必须是数组。');
  const seen = new Set();
  const items = records.map((record) => {
    const item = publicItem(record);
    if (seen.has(item.itemId)) throw new TypeError(`items 包含重复 itemId：${item.itemId}`);
    seen.add(item.itemId);
    return item;
  });
  return {
    schemaVersion: 'mkthot-mobile-handoff-1',
    exportedAt,
    deviceLabel: 'mobile-web',
    items,
  };
}

export { isIso8601 };
