import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFile, mkdir, mkdtemp, readFile, rm, stat, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import test from 'node:test';
import { discover } from './v2-discover.mjs';
import { sha256 } from './lib/v2-sources.mjs';
import { urlKey } from './url-normalization.mjs';

const save = (file, value) => writeFile(file, JSON.stringify(value));
const json = async file => JSON.parse(await readFile(file));
const select = c => '--candidate-id=' + c.candidateId;
const lookup = c => '--lookup=' + c.candidateId;
const now = new Date('2026-12-05T02:00:00Z');
const activity = 'brand-2026-winter-round-1';
function item(id, group = activity, social = true) {
  const canonicalUrl = social ? 'https://socialbeta.com/campaign/' + id : 'https://www.digitaling.com/projects/' + id + '.html';
  return { candidateId: 'candidate-' + sha256(canonicalUrl).slice(0, 12), canonicalUrl,
    sourceId: social ? 'cn-socialbeta' : 'cn-digitaling', title: '同品牌站台海报', brand: '同品牌', caseName: null,
    observedAction: '箭头指向出口', whyFollow: '观察动线', sourcePublishedAt: '2026-12-05', datePrecision: 'source-day',
    discoveryState: 'list', dateState: 'detail', imageState: 'hint', accessClass: 'ok', evidenceLevel: 'secondary-read',
    editorialStatus: 'needs-visual', materialUrls: ['https://cdn.example.org/' + id + '.jpg'], limitations: ['缺口-' + id],
    duplicateKey: group, duplicateOf: null };
}
function packet(...candidates) {
  const first = new Map();
  const sourceCoverage = [...Map.groupBy(candidates, c => c.sourceId)].map(([sourceId, rows]) => ({
    sourceId, status: 'partial', accessClass: 'ok', candidateCount: rows.length, undatedItemCount: 0,
    reason: '仅首屏', evidenceUrls: [rows[0].canonicalUrl], newestListDay: '2026-12-05',
  }));
  return { schemaVersion: 'mkthot-discovery-2', runId: 'discovery-2026-12-01-2026-12-05', timezone: 'Asia/Shanghai',
    window: { start: '2026-12-01', end: '2026-12-05' }, createdAt: now.toISOString(), runner: { harness: 'node', model: null },
    status: 'PARTIAL', sourceCoverage, candidates: candidates.map(c => {
      const duplicateOf = first.get(c.duplicateKey) ?? null;
      if (!duplicateOf) first.set(c.duplicateKey, c.candidateId);
      return { ...c, duplicateOf };
    }) };
}

// Mirror only local dependencies. Even a CLI regression that ignores --index
// cannot write to the real index, private ledger or purged table.
async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), 'mkthot-v2-leads-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const table = 'config/purged-selection-hashes.v1.json';
  for (const path of [table, ...['v2-leads', 'publication-handoff-state', 'url-normalization', 'lib/v2-sources', 'lib/v2-packet']
    .map(n => 'scripts/' + n + '.mjs')]) {
    await mkdir(dirname(join(dir, path)), { recursive: true });
    await copyFile(join(import.meta.dirname, '..', path), join(dir, path));
  }
  const index = join(dir, 'content/research-cases/index.json');
  const ledger = join(dir, 'var/discovery-ledger/ledger.json');
  await mkdir(dirname(index), { recursive: true });
  const original = { edition: 'fixture', cases: [{ id: 'existing', file: 'case.json' }], leads: [] };
  await save(index, original);
  await save(join(dirname(index), 'case.json'), { id: 'existing', sources: [{ url: 'https://example.org/existing' }] });
  function run(...args) {
    const result = spawnSync(process.execPath, ['scripts/v2-leads.mjs', ...args], { cwd: dir, encoding: 'utf8' });
    assert.ifError(result.error);
    return { ...result, report: result.stdout.startsWith('{') ? JSON.parse(result.stdout) : null };
  }
  const ok = (...args) => { const r = run(...args); assert.equal(r.status, 0, r.stderr); return r.report ?? r.stdout; };
  const put = async (name, data) => { const path = join(dir, name + '.json'); await save(path, data); return path; };
  return { dir, index, ledger, table: join(dir, table), original, run, ok, put };
}

test('D5 A/B different media, one lead, combined evidence and lookup by either ID across processes', async t => {
  const f = await fixture(t), a = item(1), b = item(2, activity, false);
  const A = await f.put('A', packet(a)), B = await f.put('B', packet(b));
  const before = await stat(f.index);
  assert.equal(f.ok(A, select(a), '--apply').written, 1);
  const after = await stat(f.index);
  assert.notEqual(before.ino, after.ino);
  const report = f.ok(B, select(b), '--apply');
  assert.equal(report.written, 0);
  assert.equal(report.skipped[0].primary, a.candidateId);
  assert.equal(f.ok(B, select(b), '--apply').written, 0);
  assert.equal((await stat(f.index)).ino, after.ino);
  assert.deepEqual(await json(f.index), { ...f.original, leads: [
    { id: a.candidateId, title: a.title, dek: a.observedAction, url: a.canonicalUrl }] });
  const group = f.ok(lookup(a));
  assert.deepEqual(group, f.ok(lookup(b)));
  assert.equal(group.status, 'selected');
  assert.equal(group.versions.length, 2);
  assert.deepEqual(new Set(group.links), new Set([a.canonicalUrl, b.canonicalUrl, ...a.materialUrls, ...b.materialUrls]));
  assert.deepEqual(group.limitations, ['缺口-1', '缺口-2']);
  assert.equal((await stat(f.ledger)).mode & 0o777, 0o600);
  assert.equal((await stat(dirname(f.ledger))).mode & 0o777, 0o700);
  assert.doesNotMatch(f.ok(B, '--shortlist'), /#1 /);
});

for (const type of ['article', 'material']) test('D5 retired ' + type + ' blocks entire batch, alternate alone and new URL, but not the next round', async t => {
  const f = await fixture(t), a = item(11), b = item(12, activity, false), c = item(13), other = item(14, 'brand-2026-winter-round-2');
  const hashes = await json(f.table);
  assert.equal(new Set(hashes.urlKeySha256).size, 370);
  const hit = type === 'article' ? a.canonicalUrl : a.materialUrls[0];
  hashes.urlKeySha256.push(sha256(urlKey(hit + '?utm_campaign=test#x')));
  hashes.urlHashCount++;
  await save(f.table, hashes);
  const A = await f.put('A', packet(a, b, other));
  const result = f.run(A, select(other), select(a), '--apply');
  assert.equal(result.status, 1, result.stderr);
  assert.equal(result.report.written, 0);
  assert.equal(result.report.blocked[0].reason, 'purged-url');
  for (const row of [b, c, { ...b, duplicateKey: 'renamed-key' }]) {
    const B = await f.put('B-' + row.candidateId + '-' + row.duplicateKey, packet(row));
    const retry = f.run(B, select(row), '--apply');
    assert.equal(retry.report?.blocked.length, 1, retry.stderr);
    assert.doesNotMatch(f.ok(B, '--shortlist'), /#1 |https?:\/\//);
  }
  assert.deepEqual(await json(f.index), f.original);
  assert.equal(f.ok(lookup(a)).status, 'retired');
  assert.ok(!(await readFile(f.ledger, 'utf8')).includes(hit));
  assert.equal(f.ok(A, select(other), '--apply').written, 1);
  assert.equal((await json(f.index)).leads[0].id, other.candidateId);
});

test('shortlist binds numbered primary IDs and packet bytes, changes require a fresh preview', async t => {
  const f = await fixture(t), a = item(21), b = item(22, activity, false);
  const file = await f.put('A', packet(a, b));
  const dry = f.ok(file, select(a), '--dry-run');
  assert.equal(dry.written, 0);
  await assert.rejects(stat(f.ledger), { code: 'ENOENT' });
  const list = f.ok(file, '--shortlist');
  assert.ok(list.includes('#1 ' + a.title + ' · ' + a.candidateId));
  assert.ok(list.includes(dry.batchVersion) && list.includes(b.canonicalUrl) && list.includes('缺口-22'));
  assert.doesNotMatch(list, /#2 /);
  assert.deepEqual(await json(f.index), f.original);
  assert.equal(f.run(file, select(b), '--apply').status, 1);
  a.observedAction = '更新后的动作';
  await save(file, packet(a, b));
  assert.match(f.run(file, select(a), '--apply').stderr, /Batch changed/);
  f.ok(file, '--shortlist');
  assert.match(f.run(file, select(a), '--batch-version=' + dry.batchVersion, '--apply').stderr, /Batch changed/);
  const updated = f.ok(file, select(a));
  assert.equal(f.ok(file, select(a), select(b), '--batch-version=' + updated.batchVersion, '--apply').written, 1);
});

test('offline discovery output flows through the CLI and excludes existing case/visual URLs', async t => {
  const f = await fixture(t);
  const xml = await readFile(new URL('./fixtures/v2-feed/brandstar.xml', import.meta.url), 'utf8');
  const p = await discover({ start: '2026-12-01', end: '2026-12-05', source: ['cn-brandstar'] },
    { now, fetcher: async () => new Response(xml) });
  const file = await f.put('A', p), [a] = p.candidates;
  assert.ok(f.ok(file, '--shortlist').includes(a.candidateId));
  await save(join(dirname(f.index), 'case.json'), { id: 'existing', sources: [],
    visualReferences: [{ sourcePageUrl: a.canonicalUrl + '?utm_source=abc' }] });
  assert.equal(f.ok(file, select(a), '--apply').skipped[0].reason, 'duplicate-url');
  assert.deepEqual(await json(f.index), f.original);
});

test('unselected unsafe item, malformed ledger, missing selection and mismatched arguments fail closed', async t => {
  const f = await fixture(t), a = item(31), b = item(32, 'other');
  const A = await f.put('A', packet(a, b));
  for (const args of [['--apply'], ['--apply', '--shortlist'], [select(a), '--apply', '--dry-run'],
    ['--candidate-id=unknown', '--apply'], ['--shortlist', select(a)]]) assert.equal(f.run(A, ...args).status, 1);
  b.materialUrls = ['https://example.org/file?token=sensitive-fixture'];
  await save(A, packet(a, b));
  for (const args of [['--shortlist'], [select(a), '--apply']]) {
    const r = f.run(A, ...args);
    assert.equal(r.status, 1);
    assert.doesNotMatch(r.stdout + r.stderr, /sensitive-fixture/);
  }
  await save(A, packet(a));
  await mkdir(dirname(f.ledger), { recursive: true });
  await save(f.ledger, {});
  assert.match(f.run(A, select(a), '--apply').stderr, /Invalid discovery ledger/);
  assert.deepEqual(await json(f.index), f.original);
});

test('claimed publication, incomplete table, competing stage and symlink cannot mutate index or remove another writer’s file', async t => {
  const f = await fixture(t), a = item(41);
  const A = await f.put('A', packet(a));
  const signal = join(f.dir, 'var/daily-consumption/handoff.json');
  await mkdir(dirname(signal), { recursive: true });
  await save(signal, { status: 'claimed' });
  assert.match(f.run(A, select(a), '--apply').stderr, /claimed/);
  await save(signal, { status: 'working' });
  const temp = f.index + '.promote.tmp';
  await writeFile(temp, 'occupied');
  assert.match(f.run(A, select(a), '--apply').stderr, /EEXIST/);
  assert.equal(await readFile(temp, 'utf8'), 'occupied');
  assert.equal(f.ok(lookup(a)).status, 'pending');
  const alias = join(f.dir, 'alias.json');
  await symlink(f.index, alias);
  assert.equal(f.run(A, select(a), '--index=' + alias, '--apply').status, 1);
  await save(f.table, { urlKeySha256: [], urlHashCount: 0 });
  assert.match(f.run(A, select(a), '--apply').stderr, /purged-selection-hashes/);
  assert.deepEqual(await json(f.index), f.original);
});

test('automatic discovery admission filters retired groups and binds the latest private packet to a no-path selection', async t => {
  const f = await fixture(t);
  const { registerDiscovery } = await import(join(f.dir, 'scripts/v2-leads.mjs'));
  const a = item(51), b = item(52, activity, false), keep = item(53, 'next-round');
  const table = await json(f.table);
  table.urlKeySha256[0] = sha256(urlKey(a.canonicalUrl));
  await save(f.table, table);
  const stored = await registerDiscovery(packet(a, b, keep));
  assert.deepEqual(stored.candidates.map(c => c.candidateId), [keep.candidateId]);
  assert.equal(stored.sourceCoverage[0].candidateCount, 1);
  assert.deepEqual(await json(f.index), f.original);
  const list = f.ok('--shortlist');
  assert.ok(list.includes(keep.candidateId) && !list.includes(a.candidateId));
  assert.equal(f.run(select(a), '--apply').status, 1);
  await registerDiscovery(packet({ ...keep, whyFollow: '修改判断' }));
  assert.match(f.run(select(keep), '--apply').stderr, /Batch changed/);
  f.ok('--shortlist');
  assert.equal(f.ok(select(keep), '--apply').written, 1);
  assert.equal((await registerDiscovery(packet(b, keep))).candidates.length, 0);
});

test('private shortlist remembers a retired group even without applying it and across changed domains', async t => {
  const f = await fixture(t), a = item(61), b = item(62, activity, false);
  const table = await json(f.table);
  table.urlKeySha256[0] = sha256(urlKey(a.materialUrls[0]));
  await save(f.table, table);
  const A = await f.put('A', packet(a));
  const B = await f.put('B', packet(b));
  assert.doesNotMatch(f.ok(A, '--shortlist'), /#1 /);
  assert.equal(f.run(B, select(b), '--apply').report.blocked.length, 1);
  assert.deepEqual(await json(f.index), f.original);
});

test('only the five displayed IDs are eligible for a no-path choice', async t => {
  const f = await fixture(t);
  const rows = Array.from({ length: 6 }, (_, i) => item(101 + i, 'round-' + i));
  const path = await f.put('many', packet(...rows));
  const list = f.ok(path, '--shortlist');
  assert.ok(list.includes('#5 ') && !list.includes('#6 '));
  assert.match(f.run(select(rows[5]), '--apply').stderr, /not on the displayed shortlist/);
  assert.equal(f.ok(select(rows[4]), '--apply').written, 1);
});
