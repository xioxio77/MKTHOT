import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { urlKey } from './url-normalization.mjs';

export const RETIRED_CASES_SCHEMA = 'mkthot-retired-cases-1.0.0';
const SHA256_RE = /^[a-f0-9]{64}$/;

const sha256 = (value) => createHash('sha256').update(value).digest('hex');
const text = (value) => typeof value === 'string' && value.trim().length > 0;
const validTimestamp = (value) => typeof value === 'string' && Number.isFinite(Date.parse(value));

function safeUrlKey(rawUrl) {
  if (!text(rawUrl)) return null;
  try {
    return urlKey(rawUrl);
  } catch {
    return null;
  }
}

function recordCandidateUrls(record) {
  const multi = new Set((record.multiCasePageUrls ?? []).map(safeUrlKey).filter(Boolean));
  const urls = [];
  if (text(record.canonicalUrl)) urls.push(record.canonicalUrl);
  if (Array.isArray(record.aliases)) urls.push(...record.aliases.filter(text));
  if (Array.isArray(record.sources)) {
    for (const source of record.sources) {
      if (typeof source === 'string' && text(source)) urls.push(source);
      else if (source && typeof source === 'object' && source.type !== 'comparison' && text(source.url)) {
        urls.push(source.url);
      }
    }
  }
  return [...new Set(urls)].filter((u) => {
    const k = safeUrlKey(u);
    return k && !multi.has(k);
  });
}

function candidateUrls(candidate) {
  const urls = [];
  if (text(candidate?.canonicalUrl)) urls.push(candidate.canonicalUrl);
  if (text(candidate?.url) && candidate.url !== candidate.canonicalUrl) urls.push(candidate.url);
  if (Array.isArray(candidate?.aliases)) urls.push(...candidate.aliases.filter(text));
  if (Array.isArray(candidate?.equivalentUrls)) urls.push(...candidate.equivalentUrls.filter(text));
  if (Array.isArray(candidate?.sources)) {
    for (const source of candidate.sources) {
      if (typeof source === 'string' && text(source)) urls.push(source);
      else if (source && typeof source === 'object' && source.type !== 'comparison' && text(source.url)) {
        urls.push(source.url);
      }
    }
  }
  return [...new Set(urls)];
}

function validateReReviewApproval(approval, record, pointer) {
  if (!approval || typeof approval !== 'object' || Array.isArray(approval)) {
    throw new Error(`retired registry: ${pointer}.reReviewApproval is required for readmitted record`);
  }
  for (const field of ['approvedBy', 'basis', 'evidenceSummary']) {
    if (!text(approval[field])) throw new Error(`retired registry: ${pointer}.reReviewApproval.${field} is required`);
  }
  if (!validTimestamp(approval.approvedAt)) {
    throw new Error(`retired registry: ${pointer}.reReviewApproval.approvedAt must be a valid timestamp`);
  }
  if (approval.allowedChannels !== undefined) {
    if (!Array.isArray(approval.allowedChannels) || !approval.allowedChannels.length) {
      throw new Error(`retired registry: ${pointer}.reReviewApproval.allowedChannels must be a non-empty array`);
    }
  }
  if (approval.expectedContentHash !== undefined && !SHA256_RE.test(approval.expectedContentHash)) {
    throw new Error(`retired registry: ${pointer}.reReviewApproval.expectedContentHash must be sha256`);
  }
  if (approval.expectedDigestBriefHash !== undefined && !SHA256_RE.test(approval.expectedDigestBriefHash)) {
    throw new Error(`retired registry: ${pointer}.reReviewApproval.expectedDigestBriefHash must be sha256`);
  }
  if (approval.expectedProducerContentHash !== undefined && !SHA256_RE.test(approval.expectedProducerContentHash)) {
    throw new Error(`retired registry: ${pointer}.reReviewApproval.expectedProducerContentHash must be sha256`);
  }
  if (!approval.expectedContentHash && !approval.expectedDigestBriefHash && !approval.expectedProducerContentHash) {
    throw new Error(`retired registry: ${pointer}.reReviewApproval must bind an expected content hash`);
  }
  if (approval.expectedArticleId && record.articleId && approval.expectedArticleId !== record.articleId) {
    throw new Error(`retired registry: ${pointer}.reReviewApproval.expectedArticleId mismatch`);
  }
}

export function validateRetiredCasesDocument(doc) {
  if (!doc || typeof doc !== 'object' || Array.isArray(doc)) {
    throw new Error('retired registry: document must be an object');
  }
  if (doc.schemaVersion !== RETIRED_CASES_SCHEMA) {
    throw new Error(`retired registry: schemaVersion must be ${RETIRED_CASES_SCHEMA}`);
  }
  if (!Array.isArray(doc.records)) throw new Error('retired registry: records must be an array');
  const seenIds = new Set();
  for (const [index, record] of doc.records.entries()) {
    const pointer = `records[${index}]`;
    if (!record || typeof record !== 'object' || Array.isArray(record)) {
      throw new Error(`retired registry: ${pointer} must be an object`);
    }
    if (!text(record.recordId)) throw new Error(`retired registry: ${pointer}.recordId is required`);
    if (seenIds.has(record.recordId)) throw new Error(`retired registry: duplicate recordId ${record.recordId}`);
    seenIds.add(record.recordId);
    if (!['retired', 'readmitted'].includes(record.status)) {
      throw new Error(`retired registry: ${pointer}.status must be retired or readmitted`);
    }
    if (!['case-specific', 'multi-case-page'].includes(record.urlScope ?? 'case-specific')) {
      throw new Error(`retired registry: ${pointer}.urlScope invalid`);
    }
    if (!text(record.retiredReason)) throw new Error(`retired registry: ${pointer}.retiredReason is required`);
    if (!validTimestamp(record.retiredAt)) throw new Error(`retired registry: ${pointer}.retiredAt must be a timestamp`);
    if (record.status === 'readmitted') validateReReviewApproval(record.reReviewApproval, record, pointer);
  }
  return doc;
}

/**
 * Compile an immutable lookup registry from retired-cases.v1.json and purged-selection-hashes.v1.json.
 */
export function buildRetirementRegistry({
  retiredDocument = null,
  purgedHashes = [],
  opaqueHashes = [],
} = {}) {
  const doc = retiredDocument ? validateRetiredCasesDocument(retiredDocument) : { schemaVersion: RETIRED_CASES_SCHEMA, records: [] };
  const byArticleId = new Map();
  const byEventId = new Map();
  const byCaseUrlHash = new Map();
  const multiCaseUrlHashes = new Set();
  const activeUrlHashes = new Set();
  const readmittedUrlHashes = new Set();

  const indexRecord = (map, key, record) => {
    if (!key) return;
    const list = map.get(key) ?? [];
    list.push(record);
    map.set(key, list);
  };

  for (const record of doc.records) {
    const scope = record.urlScope ?? 'case-specific';
    const isRetired = record.status === 'retired';
    indexRecord(byArticleId, record.articleId, record);
    for (const altId of record.alternateArticleIds ?? []) indexRecord(byArticleId, altId, record);
    indexRecord(byEventId, record.eventId, record);
    for (const altEv of record.alternateEventIds ?? []) indexRecord(byEventId, altEv, record);
    for (const url of recordCandidateUrls(record)) {
      const key = safeUrlKey(url);
      if (!key) continue;
      const hash = sha256(key);
      if (scope === 'multi-case-page') {
        multiCaseUrlHashes.add(hash);
      } else {
        indexRecord(byCaseUrlHash, hash, record);
        if (isRetired) activeUrlHashes.add(hash);
        else readmittedUrlHashes.add(hash);
      }
    }
    for (const multiUrl of record.multiCasePageUrls ?? []) {
      const key = safeUrlKey(multiUrl);
      if (key) multiCaseUrlHashes.add(sha256(key));
    }
  }

  const extraOpaqueHashes = new Set();
  for (const hash of [...purgedHashes, ...opaqueHashes]) {
    if (!SHA256_RE.test(hash ?? '')) continue;
    if (!byCaseUrlHash.has(hash) && !multiCaseUrlHashes.has(hash)) {
      extraOpaqueHashes.add(hash);
    }
  }

  return {
    schemaVersion: doc.schemaVersion,
    records: doc.records,
    byArticleId,
    byEventId,
    byCaseUrlHash,
    multiCaseUrlHashes,
    activeUrlHashes,
    readmittedUrlHashes,
    extraOpaqueHashes,
  };
}

async function readOptionalJson(filePath) {
  try {
    return JSON.parse(await readFile(filePath, 'utf8'));
  } catch (error) {
    if (error.code === 'ENOENT') return null;
    throw error;
  }
}

export async function loadRetirementRegistry(appRoot, {
  retiredCasesFile = 'config/retired-cases.v1.json',
  purgedHashesFile = 'config/purged-selection-hashes.v1.json',
} = {}) {
  const retiredDocument = await readOptionalJson(resolve(appRoot, retiredCasesFile));
  const purgedDocument = await readOptionalJson(resolve(appRoot, purgedHashesFile));
  const purgedHashes = purgedDocument?.urlKeySha256 ?? [];
  const opaqueHashes = purgedDocument?.legacyOpaqueUrlKeySha256 ?? [];
  return buildRetirementRegistry({ retiredDocument, purgedHashes, opaqueHashes });
}

function approvalCoversCandidate(record, candidate, options) {
  const approval = record.reReviewApproval;
  if (record.status !== 'readmitted' || !approval) return { allowed: false, reason: `previously retired (${record.retiredReason})` };
  const channel = options.channel ?? null;
  if (channel && Array.isArray(approval.allowedChannels) && !approval.allowedChannels.includes(channel)) {
    return { allowed: false, reason: `reReviewApproval does not permit channel ${channel}` };
  }
  if (approval.expectedArticleId && text(candidate?.articleId) && candidate.articleId !== approval.expectedArticleId) {
    return { allowed: false, reason: `re-entry articleId ${candidate.articleId} does not match expected ${approval.expectedArticleId}` };
  }
  const hasContentHash = Boolean(candidate?.contentHash);
  const hasProducerHash = Boolean(candidate?.producerContentHash);
  const expectedDigestHash = approval.expectedDigestBriefHash ?? approval.expectedContentHash;
  const matchesContent = channel === 'digest'
    ? Boolean(expectedDigestHash && hasContentHash && candidate.contentHash === expectedDigestHash)
    : Boolean(approval.expectedContentHash && hasContentHash && candidate.contentHash === approval.expectedContentHash);
  const matchesProducer = Boolean(approval.expectedProducerContentHash && hasProducerHash && candidate.producerContentHash === approval.expectedProducerContentHash);
  if (!matchesContent && !matchesProducer) {
    return {
      allowed: false,
      reason: `re-entry hash does not match approved reReviewApproval`,
    };
  }
  return { allowed: true, approval };
}

/**
 * Evaluate whether a candidate is blocked by historical retirement.
 * Returns { blocked, reason, matchedBy, matchedRecordId, matchedStatus }.
 */
export function checkRetiredCandidate(registry, candidate, options = {}) {
  if (!registry) return { blocked: false, reason: null, matchedBy: null, matchedRecordId: null, matchedStatus: null };
  const candidates = [];
  if (text(candidate?.articleId) && registry.byArticleId.has(candidate.articleId)) {
    for (const record of registry.byArticleId.get(candidate.articleId)) {
      candidates.push({ matchedBy: 'articleId', record });
    }
  }
  if (text(candidate?.eventId) && registry.byEventId.has(candidate.eventId)) {
    for (const record of registry.byEventId.get(candidate.eventId)) {
      candidates.push({ matchedBy: 'eventId', record });
    }
  }
  const urlHashes = [];
  for (const url of candidateUrls(candidate)) {
    const key = safeUrlKey(url);
    if (!key) continue;
    const hash = sha256(key);
    urlHashes.push({ url, key, hash });
    if (registry.byCaseUrlHash.has(hash)) {
      for (const record of registry.byCaseUrlHash.get(hash)) {
        candidates.push({ matchedBy: 'url-or-source', record });
      }
    }
  }

  for (const { matchedBy, record } of candidates) {
    const check = approvalCoversCandidate(record, candidate, options);
    if (!check.allowed) {
      return {
        blocked: true,
        reason: `${record.recordId} [${matchedBy}]: ${check.reason}`,
        matchedBy,
        matchedRecordId: record.recordId,
        matchedStatus: record.status,
      };
    }
  }

  for (const { hash, key } of urlHashes) {
    if (registry.extraOpaqueHashes.has(hash)) {
      return {
        blocked: true,
        reason: `purged opaque hash ${hash} (${key})`,
        matchedBy: 'opaque-url-hash',
        matchedRecordId: null,
        matchedStatus: 'retired',
      };
    }
  }

  return { blocked: false, reason: null, matchedBy: null, matchedRecordId: null, matchedStatus: null };
}

export function assertNotRetired(registry, candidate, options = {}) {
  const result = checkRetiredCandidate(registry, candidate, options);
  if (result.blocked) {
    const label = candidate?.articleId ?? candidate?.canonicalUrl ?? candidate?.url ?? 'candidate';
    throw new Error(`retired case blocked (${label}): ${result.reason}`);
  }
  return result;
}

export function retirementStats(registry, { purgedFile = null } = {}) {
  const activeRecords = registry.records.filter((r) => r.status === 'retired');
  const readmittedRecords = registry.records.filter((r) => r.status === 'readmitted');
  const distinctCases = new Set(activeRecords.map((r) => r.caseKey || r.articleId || r.recordId));
  return {
    retiredRecordCount: activeRecords.length,
    distinctCaseCount: distinctCases.size,
    urlHashCount: purgedFile?.urlKeySha256?.length ?? registry.activeUrlHashes.size + registry.extraOpaqueHashes.size,
    opaqueHashCount: purgedFile?.legacyOpaqueUrlKeySha256?.length ?? registry.extraOpaqueHashes.size,
    readmittedCount: readmittedRecords.length,
  };
}
