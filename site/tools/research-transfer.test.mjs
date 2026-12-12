import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createResearchDraftStore, isIso8601, makeMobileHandoff } from '../src/lib/research-transfer-core.mjs';

const article = { id: 'case-1' };

function memoryStorage(initial = null, throws = false) {
  let value = initial;
  return {
    getItem: () => { if (throws) throw new Error('blocked'); return value; },
    setItem: (_key, next) => { if (throws) throw new Error('blocked'); value = next; },
    value: () => value,
  };
}

function keyedMemoryStorage(entries = {}) {
  const values = new Map(Object.entries(entries));
  return {
    getItem: (key) => values.get(key) ?? null,
    setItem: (key, value) => values.set(key, value),
    key: (index) => [...values.keys()][index] ?? null,
    get length() { return values.size; },
    value: (key) => values.get(key) ?? null,
    entries: () => [...values.entries()],
  };
}

test('mixed corrupt storage salvages legal records and cannot overwrite the original before confirmation', () => {
  const good = (itemId, figureNumber) => ({
    itemId, caseId: 'case-1', asset: null, figureNumber, kind: 'note', note: itemId,
    updatedAt: `2026-12-04T0${figureNumber}:00:00Z`, withdrawn: false,
  });
  const original = JSON.stringify({ version: 1, records: [good('good-1', 1), { broken: true }, good('good-2', 2)] });
  const storage = keyedMemoryStorage({ 'mkthot.mobile-handoff.v1': original });
  const store = createResearchDraftStore(storage, () => '2026-12-04T08:00:00+08:00', () => 'uuid-case');
  assert.deepEqual(store.snapshot().records.map(item => item.itemId), ['good-1', 'good-2']);
  assert.deepEqual(store.recoveryStatus(), { pending: true, salvaged: 2, skipped: 1 });
  assert.equal(store.isPersistent(), false);
  const saved = store.update(article, null, { kind: 'note', note: '想比较这条做法' });
  assert.deepEqual(saved, {
    itemId: 'uuid-case',
    caseId: 'case-1',
    asset: null,
    kind: 'note',
    note: '想比较这条做法',
    updatedAt: '2026-12-04T08:00:00+08:00',
    withdrawn: false,
  });
  assert.equal(storage.value('mkthot.mobile-handoff.v1'), original);
  assert.equal(store.snapshot().records.length, 3);

  assert.equal(store.confirmRecovery(), true);
  const repaired = JSON.parse(storage.value('mkthot.mobile-handoff.v1'));
  assert.equal(repaired.records.length, 3);
  assert.match(JSON.stringify(repaired), /想比较这条做法/);
  assert.equal(store.recoveryStatus(), null);
  assert.equal(store.isPersistent(), true);
  const backups = storage.entries().filter(([key]) => key.startsWith('mkthot.mobile-handoff.v1.corrupt-backup.'));
  assert.equal(backups.length, 1);
  assert.equal(backups[0][1], original);
});

test('figure records use 1-based figureNumber and keep stable itemId through edits and withdrawal', () => {
  const times = ['2026-12-04T08:00:00Z', '2026-12-04T08:01:00Z', '2026-12-04T08:02:00Z'];
  let tick = 0;
  const store = createResearchDraftStore(memoryStorage(), () => times[tick++], () => 'uuid-figure');
  const created = store.update(article, 2, { kind: 'deep-dive', note: null });
  const edited = store.update(article, 2, { kind: 'both', note: '核对第二张图' });
  const withdrawn = store.withdraw(article, 2);
  assert.equal(created.itemId, 'uuid-figure');
  assert.equal(edited.itemId, created.itemId);
  assert.equal(withdrawn.itemId, created.itemId);
  assert.equal(withdrawn.figureNumber, 2);
  assert.equal(withdrawn.kind, 'both');
  assert.equal(withdrawn.note, '核对第二张图');
  assert.equal(withdrawn.withdrawn, true);
  assert.equal(withdrawn.updatedAt, times[2]);
});

test('rapid edits remain strictly monotonic when the browser clock has not advanced', () => {
  const store = createResearchDraftStore(memoryStorage(), () => '2026-12-04T08:00:00.000Z', () => 'uuid-rapid');
  const created = store.update(article, 1, { kind: 'note', note: '第一版' });
  const edited = store.update(article, 1, { kind: 'note', note: '第二版' });
  const withdrawn = store.withdraw(article, 1);
  assert.equal(created.updatedAt, '2026-12-04T08:00:00.000Z');
  assert.equal(edited.updatedAt, '2026-12-04T08:00:00.001Z');
  assert.equal(withdrawn.updatedAt, '2026-12-04T08:00:00.002Z');
});

test('case and figures coexist and export strict mkthot-mobile-handoff-1 JSON', () => {
  let id = 0;
  const store = createResearchDraftStore(memoryStorage(), () => '2026-12-04T08:00:00.123Z', () => `uuid-${++id}`);
  store.update(article, null, { kind: 'note', note: '整案观察' });
  store.update(article, 1, { kind: 'both', note: '图一观察' });
  const payload = makeMobileHandoff(store.recordsFor(article), '2026-12-04T08:05:00+08:00');
  assert.equal(payload.schemaVersion, 'mkthot-mobile-handoff-1');
  assert.equal(payload.deviceLabel, 'mobile-web');
  assert.equal(payload.exportedAt, '2026-12-04T08:05:00+08:00');
  assert.equal(payload.items.length, 2);
  assert.deepEqual(Object.keys(payload), ['schemaVersion', 'exportedAt', 'deviceLabel', 'items']);
  assert.deepEqual(Object.keys(payload.items[0]), ['itemId', 'caseId', 'asset', 'kind', 'note', 'updatedAt', 'withdrawn']);
  assert.deepEqual(Object.keys(payload.items[1]), ['itemId', 'caseId', 'asset', 'figureNumber', 'kind', 'note', 'updatedAt', 'withdrawn']);
  assert.ok(payload.items.every((item) => item.asset === null));
});

test('export rejects duplicate IDs, extra fields, invalid kinds, figure numbers and timestamps', () => {
  const valid = {
    itemId: 'm1', caseId: 'case-1', asset: null, figureNumber: 1,
    kind: 'both', note: '核对入口', updatedAt: '2026-01-02T00:00:00Z', withdrawn: false,
  };
  assert.throws(() => makeMobileHandoff([valid, valid]), /重复 itemId/);
  assert.throws(() => makeMobileHandoff([{ ...valid, privateAsset: 'figure.webp' }]), /无效/);
  assert.throws(() => makeMobileHandoff([{ ...valid, kind: 'later' }]), /无效/);
  assert.throws(() => makeMobileHandoff([{ ...valid, figureNumber: 0 }]), /无效/);
  assert.throws(() => makeMobileHandoff([{ ...valid, updatedAt: 'today' }]), /无效/);
  assert.throws(() => makeMobileHandoff([valid], '2026-12-04'), /exportedAt/);
});

test('store rejects invalid updates before persistence', () => {
  const store = createResearchDraftStore(memoryStorage(), () => '2026-12-04T08:00:00Z');
  assert.throws(() => store.update(article, 0, { kind: 'note' }), /figureNumber/);
  assert.throws(() => store.update(article, 1.5, { kind: 'note' }), /figureNumber/);
  assert.throws(() => store.update(article, Number.MAX_SAFE_INTEGER + 1, { kind: 'note' }), /figureNumber/);
  assert.throws(() => store.update(article, 1, { kind: 'invalid' }), /kind/);
  assert.throws(() => store.update(article, 1, { note: 123 }), /note/);
  assert.equal(store.snapshot().records.length, 0);
});

test('item ID generation rejects an exhausted collision instead of exporting duplicates', () => {
  const store = createResearchDraftStore(memoryStorage(), () => '2026-12-04T08:00:00Z', () => 'same-id');
  store.update(article, 1, { kind: 'note', note: '图一' });
  assert.throws(() => store.update(article, 2, { kind: 'note', note: '图二' }), /itemId/);
  assert.equal(store.snapshot().records.length, 1);
});

test('independent devices create distinct IDs for the same case and figure', () => {
  const first = createResearchDraftStore(memoryStorage(), () => '2026-12-04T08:00:00Z', () => 'device-a');
  const second = createResearchDraftStore(memoryStorage(), () => '2026-12-04T08:00:00Z', () => 'device-b');
  assert.equal(first.update(article, 1, { kind: 'note', note: 'A' }).itemId, 'device-a');
  assert.equal(second.update(article, 1, { kind: 'note', note: 'B' }).itemId, 'device-b');
  assert.notEqual(first.recordFor(article, 1).itemId, second.recordFor(article, 1).itemId);
});

test('stale same-origin tabs merge newly saved targets and keep the existing target ID', () => {
  const storage = keyedMemoryStorage();
  const tabA = createResearchDraftStore(storage, () => '2026-12-04T08:00:00Z', () => 'tab-a');
  const tabB = createResearchDraftStore(storage, () => '2026-12-04T08:01:00Z', () => 'tab-b');
  tabA.update(article, 1, { kind: 'note', note: '图一' });
  tabB.update(article, 2, { kind: 'deep-dive', note: null });
  tabA.update(article, 1, { kind: 'both', note: '图一更新' });
  const saved = JSON.parse(storage.value('mkthot.mobile-handoff.v1'));
  assert.equal(saved.records.length, 2);
  assert.equal(saved.records.find((item) => item.figureNumber === 1).itemId, 'tab-a');
  assert.equal(saved.records.find((item) => item.figureNumber === 2).itemId, 'tab-b');
});

test('stale tabs synchronize concurrent saves and withdrawals before complete export', () => {
  const storage = keyedMemoryStorage();
  const tabA = createResearchDraftStore(storage, () => '2026-12-04T08:00:00Z', () => 'tab-a');
  const tabB = createResearchDraftStore(storage, () => '2026-12-04T08:01:00Z', () => 'tab-b');
  tabA.update(article, 1, { kind: 'note', note: '标签 A' });
  tabB.update(article, 2, { kind: 'deep-dive', note: '标签 B' });
  tabA.withdraw(article, 1);

  const exportA = makeMobileHandoff(tabA.sync().records, '2026-12-04T09:00:00Z');
  const exportB = makeMobileHandoff(tabB.sync().records, '2026-12-04T09:00:00Z');
  assert.deepEqual(exportA, exportB);
  assert.equal(exportA.items.length, 2);
  assert.equal(exportA.items.find(item => item.itemId === 'tab-a').withdrawn, true);
  assert.equal(exportA.items.find(item => item.itemId === 'tab-b').withdrawn, false);
});

test('independent operation records recover cross-process projection loss', () => {
  const storage = keyedMemoryStorage();
  const tabA = createResearchDraftStore(storage, () => '2026-12-04T08:00:00Z', () => 'tab-a');
  const tabB = createResearchDraftStore(storage, () => '2026-12-04T08:01:00Z', () => 'tab-b');
  tabA.update(article, 1, { kind: 'note', note: '标签 A' });
  const projectionA = storage.value('mkthot.mobile-handoff.v1');
  tabB.update(article, 2, { kind: 'note', note: '标签 B' });
  // Simulate a cross-process last writer replacing the shared projection with its stale view.
  storage.setItem('mkthot.mobile-handoff.v1', projectionA);

  const recoveredA = tabA.sync().records;
  const recoveredB = tabB.sync().records;
  assert.deepEqual(recoveredA, recoveredB);
  assert.deepEqual(new Set(recoveredA.map(item => item.itemId)), new Set(['tab-a', 'tab-b']));
});

test('operation keys contain only writer and item identity and one writer replaces its own latest item log', () => {
  const storage = keyedMemoryStorage();
  const times = ['2026-12-04T08:00:00Z', '2026-12-04T08:01:00Z'];
  let tick = 0;
  const store = createResearchDraftStore(storage, () => times[tick++], () => 'same-item');
  store.update(article, 1, { kind: 'note', note: '第一版中文记录' });
  store.update(article, 1, { kind: 'note', note: '第二版中文记录' }, 'same-item');
  const operationEntries = storage.entries().filter(([key]) => key.startsWith('mkthot.mobile-handoff.v1.operation.'));
  assert.equal(operationEntries.length, 1);
  assert.doesNotMatch(operationEntries[0][0], /第一版|第二版|%E4/i);
  assert.match(operationEntries[0][1], /第二版中文记录/);
});

test('same-ID same-time conflicts resolve identically with withdrawal winning', () => {
  const seed = {
    itemId: 'shared', caseId: 'case-1', asset: null, figureNumber: 1,
    kind: 'note', note: '原值', updatedAt: '2026-12-04T07:00:00Z', withdrawn: false,
  };
  const edited = { ...seed, note: '并发编辑', updatedAt: '2026-12-04T08:00:00Z' };
  const withdrawn = { ...seed, withdrawn: true, updatedAt: '2026-12-04T08:00:00Z' };
  const storage = keyedMemoryStorage({
    'mkthot.mobile-handoff.v1': JSON.stringify({ version: 1, records: [seed] }),
    'mkthot.mobile-handoff.v1.operation.concurrent-a': JSON.stringify(edited),
    'mkthot.mobile-handoff.v1.operation.concurrent-b': JSON.stringify(withdrawn),
  });
  const tabA = createResearchDraftStore(storage);
  const tabB = createResearchDraftStore(storage);

  const first = tabA.sync().records.find(item => item.itemId === 'shared');
  const second = tabB.sync().records.find(item => item.itemId === 'shared');
  assert.deepEqual(first, second);
  assert.equal(first.withdrawn, true);
  assert.equal(first.updatedAt, '2026-12-04T08:00:00Z');
});

test('a stale recovery confirmation re-reads storage and cannot overwrite another tab recovery', () => {
  const good = {
    itemId: 'good', caseId: 'case-1', asset: null, kind: 'note', note: '抢救记录',
    updatedAt: '2026-12-04T07:00:00Z', withdrawn: false,
  };
  const corrupt = JSON.stringify({ version: 1, records: [good, { broken: true }] });
  const storage = keyedMemoryStorage({ 'mkthot.mobile-handoff.v1': corrupt });
  const first = createResearchDraftStore(storage, () => '2026-12-04T08:00:00Z', () => 'first-new');
  const stale = createResearchDraftStore(storage, () => '2026-12-04T08:01:00Z', () => 'stale-new');
  stale.update(article, 2, {kind: 'note', note: '另一页尚未落盘'});
  const before = stale.snapshot();
  let notifications = 0;
  stale.subscribe(() => { notifications += 1; });

  assert.equal(first.confirmRecovery(), true);
  first.update(article, 2, { kind: 'note', note: '恢复后新增' });
  const repaired = storage.value('mkthot.mobile-handoff.v1');
  assert.equal(stale.confirmRecovery(), false);
  const expected = new Set(['good', 'first-new', 'stale-new']);
  assert.deepEqual(new Set(stale.snapshot().records.map(item => item.itemId)), expected);
  assert.deepEqual(new Set(createResearchDraftStore(storage).snapshot().records.map(item => item.itemId)), expected);
  assert.notEqual(stale.snapshot(), before);
  assert.ok(notifications > 0, 'recovery-only changes must publish a new external-store snapshot');
  assert.equal(stale.recoveryStatus(), null);
});

test('a tab with recovery-period edits persists them when another tab confirms recovery', () => {
  const good = {
    itemId: 'good', caseId: 'case-1', asset: null, kind: 'note', note: '原有合法记录',
    updatedAt: '2026-12-04T07:00:00Z', withdrawn: false,
  };
  const corrupt = JSON.stringify({ version: 1, records: [good, { broken: true }] });
  const storage = keyedMemoryStorage({ 'mkthot.mobile-handoff.v1': corrupt });
  const tabA = createResearchDraftStore(storage, () => '2026-12-04T08:00:00Z', () => 'tab-a-new');
  const tabB = createResearchDraftStore(storage, () => '2026-12-04T08:01:00Z', () => 'tab-b-new');

  tabB.update(article, 2, { kind: 'note', note: 'B 在损坏期新增' });
  assert.equal(tabB.isPersistent(), false);
  assert.equal(storage.value('mkthot.mobile-handoff.v1'), corrupt);
  assert.equal(tabA.confirmRecovery(), true);

  tabB.sync(); // Equivalent to B receiving A's localStorage event.
  assert.equal(tabB.isPersistent(), true);
  const repaired = JSON.parse(storage.value('mkthot.mobile-handoff.v1'));
  assert.deepEqual(new Set(repaired.records.map(item => item.itemId)), new Set(['good', 'tab-b-new']));
  const reopened = createResearchDraftStore(storage);
  assert.equal(reopened.snapshot().records.find(item => item.itemId === 'tab-b-new')?.note, 'B 在损坏期新增');
});

test('the retired localStorage key is read-only and never overwritten', () => {
  const oldValue = JSON.stringify({ version: 1, records: [{ legacy: true }] });
  const storage = keyedMemoryStorage({ 'mkthot.research-drafts.v1': oldValue });
  const store = createResearchDraftStore(storage, () => '2026-12-04T08:00:00Z', () => 'new-item');
  store.update(article, null, { kind: 'note', note: '新合同记录' });
  assert.equal(storage.value('mkthot.research-drafts.v1'), oldValue);
  assert.match(storage.value('mkthot.mobile-handoff.v1'), /新合同记录/);
});

test('unavailable storage keeps an in-memory record and malformed persisted records are discarded', () => {
  const store = createResearchDraftStore(memoryStorage(null, true), () => '2026-12-04T08:00:00Z');
  store.update(article, null, { kind: 'deep-dive', note: null });
  assert.equal(store.recordFor(article).kind, 'deep-dive');
  assert.equal(store.isPersistent(), false);

  const invalid = JSON.stringify({ version: 1, records: [{ itemId: 'm1', caseId: 'case-1', asset: 'local.webp' }] });
  assert.deepEqual(createResearchDraftStore(memoryStorage(invalid)).snapshot().records, []);
});

test('a failed main projection keeps the local record and the independent operation remains recoverable', () => {
  const storage = keyedMemoryStorage();
  const setItem = storage.setItem;
  storage.setItem = (key, value) => {
    if (key === 'mkthot.mobile-handoff.v1') throw new Error('projection write failed');
    setItem(key, value);
  };
  const store = createResearchDraftStore(storage, () => '2026-12-04T08:00:00Z', () => 'durable-operation');
  store.update(article, 1, { kind: 'note', note: '仍需导出' });
  assert.equal(store.isPersistent(), false);
  assert.equal(store.snapshot().records[0].note, '仍需导出');

  const reopened = createResearchDraftStore(storage);
  assert.equal(reopened.snapshot().records[0].itemId, 'durable-operation');
  assert.equal(reopened.snapshot().records[0].note, '仍需导出');
});

const oldKey = 'mkthot.research-drafts.v1';
const newKey = 'mkthot.mobile-handoff.v1';
const exportedAt = '2026-12-04T08:00:00Z';
const v1 = {
  articleId: 'case-1', articleRevision: 'r1', comment: '  第一行\n第二行  ', question: '',
  intent: 'read-only', updatedAt: '2026-11-10T08:00:00.001+08:00', lastExportedAt: null,
};
const oldValue = JSON.stringify({ version: 1, undo: {}, records: [
  v1,
  { ...v1, articleId: 'case-2', intent: 'deepen', comment: '', question: '想比较哪个画面？' },
  { ...v1, articleId: 'case-3', comment: '', lastExportedAt: '2026-11-09T09:01:02Z' },
] });

test('V1 note, deep dive and withdrawal can be exported directly, imported once and replayed without writing the old key', () => {
  const storage = keyedMemoryStorage({ [oldKey]: oldValue });
  const store = createResearchDraftStore(storage);
  const direct = makeMobileHandoff(store.legacyDrafts().records, exportedAt);
  assert.equal(storage.value(newKey), null);
  assert.deepEqual(direct.items, [
    { itemId: 'legacy:case-1:r1', caseId: 'case-1', asset: null, kind: 'note', note: v1.comment, updatedAt: v1.updatedAt, withdrawn: false },
    { itemId: 'legacy:case-2:r1', caseId: 'case-2', asset: null, kind: 'deep-dive', note: '想比较哪个画面？', updatedAt: v1.updatedAt, withdrawn: false },
    { itemId: 'legacy:case-3:r1', caseId: 'case-3', asset: null, kind: 'note', note: null, updatedAt: v1.updatedAt, withdrawn: true },
  ]);
  assert.equal(store.importLegacy(article), 1);
  assert.equal(store.importLegacy(), 2);
  const saved = storage.value(newKey);
  assert.equal(store.importLegacy(), 0);
  const reopened = createResearchDraftStore(storage);
  assert.equal(reopened.importLegacy(), 0);
  assert.equal(storage.value(newKey), saved);
  assert.deepEqual(makeMobileHandoff(reopened.snapshot().records, exportedAt), direct);
  assert.deepEqual(makeMobileHandoff(reopened.legacyDrafts().records, exportedAt), direct);
  assert.equal(storage.value(oldKey), oldValue);
});

test('V1 versions, long comments, questions and citations survive alongside a newer case note', () => {
  const comment = '看'.repeat(800);
  const question = '  追问？ ';
  const draft = { ...v1, comment, question, intent: 'deepen', contentHash: 'hash-1',
    materialLabel: '旧版图注', materialUrl: 'https://example.org/photo' };
  const raw = JSON.stringify({ version: 1, records: [
    draft, draft, { ...draft, contentHash: 'hash-2' }, { ...v1, articleRevision: 'r2', comment: '', question },
    { ...v1, articleId: 'unused', comment: '' }, { ...v1, updatedAt: 'invalid' },
  ] });
  const storage = keyedMemoryStorage({ [oldKey]: raw });
  const store = createResearchDraftStore(storage);
  const current = store.update(article, null, { note: '新版' });
  assert.equal(store.legacyDrafts().skipped, 1);
  assert.equal(store.importLegacy(), 3);
  assert.deepEqual(store.recordFor(article), current);
  const edited = store.update(article, null, { note: '新版更新' });
  assert.deepEqual(store.recordFor(article), edited);
  const { items } = makeMobileHandoff(store.recordsFor(article));
  assert.equal(items.length, 4);
  assert.equal(items[1].kind, 'both');
  assert.equal(items[1].note, `${comment}\n\n${question}\n\n旧版图注 · https://example.org/photo`);
  assert.equal(items[3].note, question);
  assert.equal(storage.value(oldKey), raw);
});

test('an unreadable destination or failed write still allows export without replacing either key', () => {
  for (const value of ['{broken', null]) {
    const storage = keyedMemoryStorage({ [oldKey]: oldValue, [newKey]: value });
    if (value === null) storage.setItem = () => { throw new Error('quota'); };
    const store = createResearchDraftStore(storage);
    assert.equal(store.importLegacy(), 3);
    assert.equal(store.isPersistent(), false);
    assert.equal(store.importLegacy(), 0);
    assert.equal(makeMobileHandoff(store.snapshot().records).items.length, 3);
    store.withdraw(article);
    assert.equal(store.legacyDrafts(article).records[0].withdrawn, true);
    assert.equal(storage.value(newKey), value);
    assert.equal(storage.value(oldKey), oldValue);
  }
});

test('stale tabs cannot resurrect a migrated V1 draft after a newer edit and withdrawal', () => {
  const storage = keyedMemoryStorage({ [oldKey]: oldValue });
  const first = createResearchDraftStore(storage);
  const stale = createResearchDraftStore(storage);
  first.importLegacy();
  first.update(article, null, { note: '改过的短评' });
  const withdrawn = first.withdraw(article);
  assert.equal(stale.importLegacy(), 0);
  assert.deepEqual(stale.legacyDrafts(article).records, [withdrawn]);
  assert.equal(stale.snapshot().records.length, 3);
  assert.equal(storage.value(oldKey), oldValue);
});

test('MKTHOTCore imports the actual V1 migration JSON twice in an isolated workspace', { skip: process.platform !== 'darwin' }, async t => {
  const dir = await mkdtemp(join(tmpdir(), 'mkthot-v1-import-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const store = createResearchDraftStore(keyedMemoryStorage({ [oldKey]: oldValue }));
  store.importLegacy();
  const payload = makeMobileHandoff(store.snapshot().records, exportedAt);
  const core = fileURLToPath(new URL('../../desktop/Sources/MKTHOTCore/', import.meta.url));
  const sources = (await readdir(core)).filter(name => name.endsWith('.swift')).map(name => join(core, name));
  await writeFile(join(dir, 'main.swift'), `
    import Foundation
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let store = PrivateWorkspaceStore(repositoryRoot: root, privateDirectory: root.appendingPathComponent("private"))
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let first = try MobileHandoffImporter.importData(data, into: store)
    let replay = try MobileHandoffImporter.importData(data, into: store)
    precondition(first.inserted == 3 && replay.unchanged == 3)
    FileHandle.standardOutput.write(try JSONEncoder().encode(store.read().collectedItems))
  `);
  execFileSync('swiftc', ['-swift-version', '6', '-module-name', 'MKTHOTCore', '-module-cache-path', 'cache',
    ...sources, 'main.swift', '-o', 'verify'], { cwd: dir });
  const result = execFileSync(join(dir, 'verify'), [], { cwd: dir, input: JSON.stringify(payload) });
  const imported = JSON.parse(result).map(item => ({ asset: null, note: null, ...item }));
  assert.deepEqual(imported, payload.items.map(item => ({ ...item, editHistory: [] })));
});

test('ISO 8601 validation accepts timezone offsets and up to nanosecond fractions', () => {
  assert.equal(isIso8601('2026-01-02T08:00:00+08:00'), true);
  assert.equal(isIso8601('2026-01-02T00:00:00.123456789Z'), true);
  assert.equal(isIso8601('2026-01-02T00:00:00.1234567890Z'), false);
  assert.equal(isIso8601('2026-02-29T00:00:00Z'), false);
  assert.equal(isIso8601('2028-02-29T00:00:00Z'), true);
  assert.equal(isIso8601('2026-02-30T00:00:00Z'), false);
  assert.equal(isIso8601('2026-01-02T24:00:00Z'), false);
  assert.equal(isIso8601('2026-01-02T00:60:00Z'), false);
  assert.equal(isIso8601('0000-01-02T00:00:00Z'), false);
  assert.equal(isIso8601('2026-01-02'), false);
});

test('targeted edits and withdrawals preserve other V2 and migrated versions at the same position', () => {
  const storage = keyedMemoryStorage({ [oldKey]: oldValue });
  const store = createResearchDraftStore(storage);
  const original = store.update(article, null, { note: '整案新版' });
  store.importLegacy(article);
  const migrated = store.recordsFor(article)[1];
  const edited = store.update(article, null, { note: '旧版修订' }, migrated.itemId);
  assert.equal(edited.itemId, migrated.itemId);
  const removed = store.withdraw(article, null, migrated.itemId);
  assert.equal(removed.note, '旧版修订');
  assert.equal(removed.withdrawn, true);
  assert.deepEqual(store.recordsFor(article), [original, removed]);
  assert.throws(() => store.update(article, 1, { note: '错图' }, migrated.itemId), /找不到/);
  assert.throws(() => store.update({ id: 'other' }, null, { note: '错案' }, migrated.itemId), /找不到/);
  assert.equal(storage.value(oldKey), oldValue);
});

test('global export includes all cases and withdrawals once, including unimported V1, and keeps commit feedback', async t => {
  const storage = keyedMemoryStorage({ [oldKey]: oldValue });
  const original = Object.getOwnPropertyDescriptor(globalThis, 'localStorage');
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: storage });
  t.after(() => original ? Object.defineProperty(globalThis, 'localStorage', original) : delete globalThis.localStorage);
  const transfer = await import('../src/lib/research-transfer.ts?all');
  const saved = transfer.updateResearchDraft(article, 2, { note: '图二' });
  const current = () => transfer.researchRecordsFor(article).find(item => item.itemId === saved.itemId);
  assert.match(transfer.recordStatus(current(), false, saved.itemId), /已更新，可继续编辑或导出/);
  transfer.withdrawResearchDraft(article, 2, saved.itemId);
  assert.match(transfer.recordStatus(current(), false, saved.itemId), /已撤回。导出并在 Mac 导入后/);
  assert.match(transfer.recordStatus(current(), true, saved.itemId), /尚未保存/);
  transfer.importLegacyDrafts(article);
  transfer.updateResearchDraft(article, null, { note: '以新版为准' }, 'legacy:case-1:r1');
  const records = transfer.allResearchRecords();
  assert.equal(records.length, 4);
  assert.equal(records.find(item => item.itemId === 'legacy:case-1:r1').note, '以新版为准');
  assert.equal(storage.value(oldKey), oldValue);
  const expected = makeMobileHandoff(records).items;
  assert.equal(new Set(expected.map(item => item.caseId)).size, 3);
  assert.equal(expected.filter(item => item.withdrawn).length, 2);

  const previousNavigator = Object.getOwnPropertyDescriptor(globalThis, 'navigator');
  const nav = {};
  Object.defineProperty(globalThis, 'navigator', { configurable: true, value: nav });
  t.after(() => Object.defineProperty(globalThis, 'navigator', previousNavigator));
  let file, copied;
  nav.share = async data => { [file] = data.files; };
  await transfer.exportRecords(records, 'all', 'share');
  assert.equal(file.type, 'application/json');
  assert.deepEqual(JSON.parse(await file.text()).items, expected);
  nav.share = async () => { throw new DOMException('cancel', 'AbortError'); };
  assert.match((await transfer.exportRecords(records, 'all', 'share')).message, /已取消分享/);
  nav.clipboard = { writeText: async value => { copied = value; } };
  await transfer.exportRecords(records, 'all', 'copy');
  assert.deepEqual(JSON.parse(copied).items, expected);
  delete nav.clipboard;
  assert.deepEqual(JSON.parse((await transfer.exportRecords(records, 'all', 'copy')).manualCopy).items, expected);
});

test('unsupported share downloads JSON and keeps the URL for 60 seconds, including download failure cleanup', async t => {
  const { exportRecords } = await import('../src/lib/research-transfer.ts');
  const records = [createResearchDraftStore(keyedMemoryStorage()).update(article, null, { note: '保存' })];
  let clicks = 0, removals = 0;
  const link = { click() { clicks++; }, remove() { removals++; } };
  globalThis.document = { createElement: () => link, body: { append() {} } };
  t.after(() => { delete globalThis.document; });
  const revoke = t.mock.method(URL, 'revokeObjectURL', () => {});
  t.mock.method(URL, 'createObjectURL', () => 'blob:handoff');
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const result = await exportRecords(records, 'all', 'share');
  assert.match(result.message, /已改用下载/);
  assert.equal(link.download, 'mkthot-mobile-handoff-all.json');
  assert.equal(clicks, 1);
  assert.equal(removals, 1);
  t.mock.timers.tick(59_999);
  assert.equal(revoke.mock.callCount(), 0);
  t.mock.timers.tick(1);
  assert.deepEqual(revoke.mock.calls[0].arguments, ['blob:handoff']);
  link.click = () => { throw new Error('blocked'); };
  assert.match((await exportRecords(records, 'all', 'download')).message, /无法下载.*复制 JSON/);
  assert.equal(removals, 2);
  t.mock.timers.tick(60_000);
  assert.equal(revoke.mock.callCount(), 2);
});
