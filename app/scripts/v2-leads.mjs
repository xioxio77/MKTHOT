import { constants } from 'node:fs';
import { lstat, mkdir, open, readFile, realpath, rename, unlink } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { withConsumerLock, assertNotClaimed } from './publication-handoff-state.mjs';
import { urlKey } from './url-normalization.mjs';
import { publicUrl, sha256 } from './lib/v2-sources.mjs';
import { validatePacket } from './lib/v2-packet.mjs';

const app = resolve(import.meta.dirname, '..');
const defaultIndex = join(app, 'content/research-cases/index.json');
const privateDir = join(app, 'var/discovery-ledger');
const latest = join(privateDir, 'latest.json');
const read = path => readFile(path, { flag: constants.O_RDONLY | constants.O_NOFOLLOW });
const unique = values => [...new Set(values)];
const urlHash = url => sha256(urlKey(url));
const digest = /^[a-f0-9]{64}$/;
const nonempty = s => typeof s === 'string' && s.trim().length > 0;

async function currentIndex(file) {
  const before = await read(file);
  const index = JSON.parse(before);
  if (!nonempty(index.edition) || !Array.isArray(index.cases) || !Array.isArray(index.leads))
    throw new Error('Expected V2 index with edition, cases and leads');
  const ids = new Set(), byUrl = new Map();
  for (const { id } of [...index.cases, ...index.leads]) {
    if (!nonempty(id) || ids.has(id)) throw new Error('Invalid or duplicate index ID');
    ids.add(id);
  }
  for (const lead of index.leads) byUrl.set(urlHash(lead.url), lead.id);
  for (const { id, file: name, url } of index.cases) {
    if (!/^[\w-][\w.-]*\.json$/.test(name) || name === 'index.json') throw new Error('Invalid case filename');
    const record = JSON.parse(await read(join(dirname(file), name)));
    if (record.id !== id || !Array.isArray(record.sources)) throw new Error('Invalid case: ' + name);
    const links = [url, record.url, ...record.sources.map(s => s.url),
      ...(record.visualReferences ?? []).flatMap(v => [v.url, v.sourcePageUrl])];
    for (const link of links.filter(Boolean)) byUrl.set(urlHash(link), id);
  }
  return { index, before, ids, byUrl };
}

async function retiredHashes() {
  const table = JSON.parse(await read(join(app, 'config/purged-selection-hashes.v1.json')));
  const hashes = new Set(table.urlKeySha256);
  if (!Array.isArray(table.urlKeySha256) || hashes.size < 370 || hashes.size !== table.urlHashCount ||
    hashes.size !== table.urlKeySha256.length || [...hashes].some(h => !digest.test(h)))
    throw new Error('Invalid or incomplete purged-selection-hashes table');
  return hashes;
}

async function replace(file, data, before, mode = 0o600) {
  const temporary = file + '.promote.tmp';
  const handle = await open(temporary, 'wx', mode);
  try {
    try {
      await handle.writeFile(JSON.stringify(data, null, 2) + '\n');
      await handle.sync();
    } finally { await handle.close(); }
    if (before && !(await read(file)).equals(before)) throw new Error('File changed during promotion');
    await rename(temporary, file);
  } catch (error) { await unlink(temporary); throw error; }
}

async function readLedger(file) {
  let bytes;
  try { bytes = await read(file); }
  catch (error) {
    if (error.code !== 'ENOENT') throw error;
    return { schemaVersion: 'mkthot-discovery-ledger-1', groups: [], shortlists: {} };
  }
  const ledger = JSON.parse(bytes);
  if (ledger?.schemaVersion !== 'mkthot-discovery-ledger-1' || !Array.isArray(ledger.groups) ||
    !ledger.shortlists || typeof ledger.shortlists !== 'object' || Array.isArray(ledger.shortlists))
    throw new Error('Invalid discovery ledger');
  for (const g of ledger.groups) {
    if (!['pending', 'selected', 'existing', 'retired'].includes(g.status) ||
        ![g.activities, g.urls, g.versions].every(a => Array.isArray(a) && a.length && a.every(h => digest.test(h))) ||
        !g.ids?.length || !Array.isArray(g.evidence)) throw new Error('Invalid ledger group');
    for (const e of g.evidence) [e.canonicalUrl, ...e.materialUrls].forEach(publicUrl);
  }
  return ledger;
}

// Activity keys are editor-confirmed across sources. A URL can also bridge two
// previously separate groups. Never infer identity from a brand or a shared image.
function absorb(ledger, candidates, version) {
  const activity = sha256(candidates[0].duplicateKey);
  const urls = candidates.map(c => urlHash(c.canonicalUrl));
  const matches = ledger.groups.filter(g => g.activities.includes(activity) || g.urls.some(h => urls.includes(h)));
  const group = {
    activities: unique([activity, ...matches.flatMap(g => g.activities)]),
    urls: unique([...urls, ...matches.flatMap(g => g.urls)]),
    ids: unique([...matches.flatMap(g => g.ids), ...candidates.map(c => c.candidateId)]),
    versions: unique([...matches.flatMap(g => g.versions), version]),
    leadId: matches.find(g => g.leadId)?.leadId ?? null,
    status: ['retired', 'selected', 'existing'].find(status => matches.some(g => g.status === status)) ?? 'pending',
    evidence: matches.flatMap(g => g.evidence),
  };
  for (const c of candidates) {
    const evidence = {
      candidateId: c.candidateId, sourceId: c.sourceId, canonicalUrl: publicUrl(c.canonicalUrl),
      materialUrls: unique(c.materialUrls.map(publicUrl)), limitations: unique([
        ...c.limitations, ...(c.datePrecision === 'unknown' ? ['发布日期未定'] : []),
      ]),
      sourcePublishedAt: c.sourcePublishedAt, evidenceLevel: c.evidenceLevel, editorialStatus: c.editorialStatus,
      accessClass: c.accessClass ?? null, title: c.title, observedAction: c.observedAction, whyFollow: c.whyFollow,
      valueType: c.valueType ?? null, counterpoint: c.counterpoint ?? null,
    };
    if (!group.evidence.some(e => JSON.stringify(e) === JSON.stringify(evidence))) group.evidence.push(evidence);
  }
  ledger.groups = ledger.groups.filter(g => !matches.includes(g));
  ledger.groups.push(group);
}

function reconcile(group, hashes, index) {
  if (group.status === 'retired' || group.urls.some(h => hashes.has(h)) ||
    group.evidence.some(e => e.materialUrls.some(url => hashes.has(urlHash(url))))) {
    group.status = 'retired';
    group.evidence = []; // retain only anonymous membership, never the purged text or links
    return;
  }
  const existing = group.ids.find(id => index.ids.has(id)) ?? group.urls.map(h => index.byUrl.get(h)).find(Boolean);
  if (existing) {
    group.leadId = existing;
    group.status = index.index.leads.some(l => l.id === existing) ? 'selected' : 'existing';
  }
}

function describe(group) {
  return { status: group.status, leadId: group.leadId, ids: group.ids, versions: group.versions,
    links: unique(group.evidence.flatMap(e => [e.canonicalUrl, ...e.materialUrls])),
    limitations: unique(group.evidence.flatMap(e => e.limitations)), evidence: group.evidence };
}

function formatList(packet, report, byId) {
  const line = s => s.replace(/[\r\n\t<>]+/g, ' ').trim();
  const lines = [packet.runId + ' · 选案单（未写入选本）', '批次版本 ' + report.batchVersion,
    '拦截 ' + report.blocked.length + ' 项，已有或同案 ' + report.skipped.length + ' 项。'];
  const gaps = packet.sourceCoverage.filter(r => r.status !== 'observed');
  if (gaps.length) lines.push('覆盖缺口 ' + gaps.map(r => r.sourceId + '（' + (r.accessClass === 'ok' ? r.status : r.accessClass ?? r.status) + '）').join('、'));
  if (!report.additions.length) lines.push(gaps.length ? '本批无新增可选项，来源覆盖不完整。' : '本批无新增可选项。');
  if (report.additions.length > 5) lines.push('共 ' + report.additions.length + ' 项可选，按包内顺序展示前 5 项。');
  for (const [i, lead] of report.additions.slice(0, 5).entries()) {
    const group = describe(byId.get(lead.id));
    const evidence = group.evidence.findLast(e => e.candidateId === lead.id);
    const state = { 'needs-original': '待补原文', 'needs-visual': '待看关键画面', 'ready-for-editor': '供初筛，图权另核' };
    lines.push('', '#' + (i + 1) + ' ' + line(lead.title) + ' · ' + lead.id + ' · ' + lead.url,
      '动作 ' + line(lead.dek) + ' ｜ 跟进理由 ' + (line(evidence.whyFollow) || '尚待判断') + ' ｜ ' + (evidence.valueType ?? '类型待判'),
      '材料 ' + state[evidence.editorialStatus] + ' ｜ ' + (evidence.sourcePublishedAt ?? '未定日') + ' ｜ ' + group.links.length + ' 条链接 ' +
        group.links.filter(u => u !== lead.url).slice(0, 3).join('  '),
      '反方或看点 ' + (line(evidence.counterpoint ?? '') || '待研判') + ' ｜ 待核 ' + (group.limitations.map(line).join('、') || '未列出额外缺口'));
  }
  return lines.join('\n');
}

function mergePacket(ledger, packet, batchVersion, hashes, index) {
  for (const group of Map.groupBy(packet.candidates, c => c.duplicateKey).values()) absorb(ledger, group, batchVersion);
  const byId = new Map();
  for (const group of ledger.groups) {
    reconcile(group, hashes, index);
    for (const id of group.ids) byId.set(id, group);
  }
  return byId;
}

async function saveLedger(file, ledger) {
  await mkdir(privateDir, { recursive: true, mode: 0o700 });
  if (await realpath(privateDir) !== privateDir) throw new Error('Unsafe ledger directory');
  await replace(file, ledger);
}

// The discovery CLI and selection CLI share the same offline admission rules.
// Never expose or cache an unfiltered packet as the latest selection.
export async function registerDiscovery(packet) {
  validatePacket(packet);
  return withConsumerLock(app, async () => {
    await assertNotClaimed(app);
    const file = join(privateDir, 'ledger.json');
    const ledger = await readLedger(file);
    const version = sha256(JSON.stringify(packet, null, 2) + '\n');
    const byId = mergePacket(ledger, packet, version, await retiredHashes(), await currentIndex(defaultIndex));
    const candidates = packet.candidates.filter(c => byId.get(c.candidateId).status === 'pending');
    const sourceCoverage = packet.sourceCoverage.map(row => {
      if (row.status === 'failed') return row;
      const kept = candidates.filter(c => c.sourceId === row.sourceId);
      const removed = row.candidateCount - kept.length;
      return { ...row, candidateCount: kept.length, undatedItemCount: kept.filter(c => !c.sourcePublishedAt).length,
        reason: row.reason + (removed ? '已过滤入库或退役同案 ' + removed + ' 项。' : '') };
    });
    const filtered = validatePacket({ ...packet, sourceCoverage, candidates });
    await saveLedger(file, ledger);
    await replace(latest, filtered);
    return filtered;
  });
}

async function run(values, packetFile, file, ledgerFile) {
  const ledger = await readLedger(ledgerFile);
  const index = await currentIndex(file);
  const hashes = await retiredHashes();
  if (values.lookup) {
    const group = ledger.groups.find(g => g.leadId === values.lookup || g.ids.includes(values.lookup));
    if (!group) throw new Error('Unknown ledger ID');
    reconcile(group, hashes, index);
    return describe(group);
  }
  const fromList = !packetFile && !values.shortlist;
  packetFile ??= values.shortlist ? latest : ledger.activePacket;
  if (!packetFile) throw new Error('Supply a packet or run --shortlist first');
  const bytes = await read(packetFile);
  const batchVersion = sha256(bytes);
  const packet = validatePacket(JSON.parse(bytes));
  const key = sha256(await realpath(packetFile));
  const prior = ledger.shortlists[key];
  if ((values['batch-version'] !== undefined && values['batch-version'] !== batchVersion) ||
      ((values.apply || fromList) && prior && prior.version !== batchVersion))
    throw new Error('Batch changed. Rerun --shortlist before choosing.');
  const candidates = new Map(packet.candidates.map(c => [c.candidateId, c]));
  const ids = values.shortlist ? packet.candidates.filter(c => !c.duplicateOf).map(c => c.candidateId) : values['candidate-id'];
  for (const id of ids) {
    if (fromList && !prior?.ids.includes(id)) throw new Error('ID not on the displayed shortlist');
    const c = candidates.get(id);
    if (!c) throw new Error('Unknown candidate ID');
    if (c.duplicateOf && !ids.includes(c.duplicateOf)) throw new Error('Select the primary candidate ID: ' + c.duplicateOf);
  }
  const byId = mergePacket(ledger, packet, batchVersion, hashes, index);
  const report = { mode: values.apply ? 'apply' : 'dry-run', batchVersion, additions: [], blocked: [], skipped: [], written: 0 };
  const chosen = new Set();
  for (const id of ids) {
    const c = candidates.get(id), group = byId.get(id);
    if (group.status === 'retired') report.blocked.push({ id, reason: 'purged-url' });
    else if (group.status !== 'pending' || c.duplicateOf || chosen.has(group)) {
      const reason = index.ids.has(id) ? 'duplicate-id' : index.byUrl.has(urlHash(c.canonicalUrl)) ? 'duplicate-url' : 'same-campaign';
      report.skipped.push({ id, reason, primary: group.leadId ?? c.duplicateOf });
    } else {
      report.additions.push({ id, title: c.title.trim(), dek: c.observedAction.trim(), url: publicUrl(c.canonicalUrl) });
      chosen.add(group);
    }
  }
  if (!values.apply && !values.shortlist) return report;
  if (values.shortlist) {
    ledger.activePacket = await realpath(packetFile);
    ledger.shortlists[key] = { version: batchVersion, ids: report.additions.slice(0, 5).map(l => l.id) };
  }
  // Persist evidence (including denials) first. The index is the commit point:
  // if interrupted before saving selected status, reconcile recovers it by ID/URL.
  await saveLedger(ledgerFile, ledger);
  if (values.shortlist) return formatList(packet, report, byId);
  if (!report.blocked.length && report.additions.length) {
    index.index.leads.push(...report.additions);
    await replace(file, index.index, index.before, (await lstat(file)).mode & 0o777);
    report.written = report.additions.length;
    for (const lead of report.additions) Object.assign(byId.get(lead.id), { status: 'selected', leadId: lead.id });
    await replace(ledgerFile, ledger);
  }
  return report;
}

async function main() {
  const { values, positionals } = parseArgs({ allowPositionals: true, options: {
    'candidate-id': { type: 'string', multiple: true }, 'batch-version': { type: 'string' },
    index: { type: 'string' }, lookup: { type: 'string' }, shortlist: { type: 'boolean' },
    apply: { type: 'boolean' }, 'dry-run': { type: 'boolean' },
  } });
  const ids = values['candidate-id'];
  if (values.lookup ? positionals.length || ids || values.apply || values.shortlist || values['dry-run'] || values['batch-version']
    : positionals.length > 1 || (values.shortlist ? ids || values.apply || values['dry-run'] : !ids?.every(nonempty)) || values.apply && values['dry-run'])
    throw new Error('Usage: v2:leads -- [packet] (--shortlist | --candidate-id=<id> ... [--apply] [--batch-version=<sha256>]) or --lookup=<id>');
  const target = resolve(values.index ?? defaultIndex);
  if (!(await lstat(target)).isFile()) throw new Error('Expected a regular index file');
  const file = await realpath(target);
  const name = file === defaultIndex ? 'ledger.json' : sha256(file) + '.json';
  const execute = () => run(values, positionals[0], file, join(privateDir, name));
  if (!values.apply && !values.shortlist) return execute();
  return withConsumerLock(app, async () => {
    await assertNotClaimed(app);
    return execute();
  });
}

if (resolve(process.argv[1] ?? '') === fileURLToPath(import.meta.url)) try {
  const result = await main();
  console.log(typeof result === 'string' ? result : JSON.stringify(result, null, 2));
  if (result.blocked?.length) process.exitCode = 1;
} catch (error) {
  console.error(error instanceof SyntaxError ? 'Invalid JSON input' : error.message);
  process.exitCode = 1;
}
