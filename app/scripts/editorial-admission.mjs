import { createHash } from 'node:crypto';
import { stampDeepReview, validateDeepReading } from '../../site/tools/deep-reading-contract.mjs';

const POLICY_VERSION = 'mkthot-editorial-admission-1';
const HASH = /^[a-f0-9]{64}$/;
const INTENTS = new Set(['new', 'revise']);

function fail(message) { throw new Error(`editorial admission: ${message}`); }
function object(value) { return Boolean(value && typeof value === 'object' && !Array.isArray(value)); }
function text(value) { return typeof value === 'string' && value.trim().length > 0; }
function httpUrl(value) {
  if (!text(value)) return false;
  try { return ['http:', 'https:'].includes(new URL(value).protocol); } catch { return false; }
}
function approvalKey({ intent, articleId, canonicalUrl, producerContentHash }) {
  return JSON.stringify([intent, articleId, canonicalUrl, producerContentHash]);
}
function approvalId(approval) {
  return approval.approvalId ?? `approval-${createHash('sha256').update(approvalKey(approval)).digest('hex').slice(0, 16)}`;
}

export function shanghaiWeekStart(value) {
  const timestamp = Date.parse(value);
  if (!Number.isFinite(timestamp)) fail('now must be an ISO-compatible timestamp');
  const local = new Date(timestamp + 8 * 60 * 60 * 1000);
  const weekday = local.getUTCDay() || 7;
  local.setUTCDate(local.getUTCDate() - weekday + 1);
  return local.toISOString().slice(0, 10);
}

function validateMaterial(material, pointer) {
  if (!object(material)) fail(`${pointer} must be an object`);
  if (!httpUrl(material.sourceUrl)) fail(`${pointer}.sourceUrl must be HTTP(S)`);
  if (!text(material.supports)) fail(`${pointer}.supports is required`);
  if (!text(material.calibration)) fail(`${pointer}.calibration is required`);
}

function validateDeepReadingAcceptance(value, pointer) {
  if (!object(value) || value.accepted !== true) fail(`${pointer}.accepted must be true`);
  for (const field of ['question', 'background', 'rationale', 'comparison', 'effectsBoundary']) {
    if (!text(value[field])) fail(`${pointer}.${field} is required`);
  }
  if (!Array.isArray(value.actions) || value.actions.length === 0 || !value.actions.every(text)) {
    fail(`${pointer}.actions must contain concrete reviewed actions`);
  }
  if (!Array.isArray(value.calibratedMaterials) || value.calibratedMaterials.length === 0) {
    fail(`${pointer}.calibratedMaterials must contain reviewed material`);
  }
  value.calibratedMaterials.forEach((material, index) => validateMaterial(material, `${pointer}.calibratedMaterials[${index}]`));
}

function validatePolicy(policy) {
  if (!object(policy)) fail('policy must be an object');
  if (policy.schemaVersion !== POLICY_VERSION) fail(`schemaVersion must be ${POLICY_VERSION}`);
  if (policy.mode !== 'curated') fail('mode must be curated');
  if (policy.automaticAdmission !== false) fail('automaticAdmission must be false');
  if (policy.timezone !== 'Asia/Shanghai') fail('timezone must be Asia/Shanghai');
  if (!Number.isSafeInteger(policy.weeklyNewLimit) || policy.weeklyNewLimit < 1) fail('weeklyNewLimit must be a positive integer');
  if (!Array.isArray(policy.approvals)) fail('approvals must be an array');
  const ids = new Set();
  const keys = new Set();
  for (const [index, approval] of policy.approvals.entries()) {
    const pointer = `approvals[${index}]`;
    if (!object(approval)) fail(`${pointer} must be an object`);
    if (!INTENTS.has(approval.intent)) fail(`${pointer}.intent must be new or revise`);
    if (!text(approval.articleId)) fail(`${pointer}.articleId is required`);
    if (!httpUrl(approval.canonicalUrl)) fail(`${pointer}.canonicalUrl must be HTTP(S)`);
    if (!HASH.test(approval.producerContentHash ?? '')) fail(`${pointer}.producerContentHash must be sha256`);
    if (!text(approval.approvedBy)) fail(`${pointer}.approvedBy is required`);
    if (!Number.isFinite(Date.parse(approval.approvedAt ?? ''))) fail(`${pointer}.approvedAt must be a timestamp`);
    validateDeepReadingAcceptance(approval.deepReadingAcceptance, `${pointer}.deepReadingAcceptance`);
    const id = approvalId(approval);
    const key = approvalKey(approval);
    if (ids.has(id)) fail(`duplicate approvalId: ${id}`);
    if (keys.has(key)) fail(`duplicate approval binding: ${approval.articleId}`);
    ids.add(id); keys.add(key);
  }
  return policy;
}

function records(documents) {
  return documents.flatMap(document => document?.insights ?? document?.cases ?? document?.items ?? []);
}

function historicWeeklyNewIds(documents, week) {
  const admitted = new Set();
  for (const record of records(documents)) {
    const identity = record.articleId ?? record.id ?? record.url;
    const original = record.admissionReceipt;
    if (original?.intent === 'new' && original?.shanghaiWeek === week && original.countsAsNewReading !== false) admitted.add(identity);
    for (const revision of record.admissionRevisionReceipts ?? []) {
      if (revision?.shanghaiWeek === week && revision.countsAsNewReading === true) admitted.add(identity);
    }
  }
  return admitted;
}

export function createEditorialAdmission({ configuration = {}, documents = [], now = new Date().toISOString() } = {}) {
  const policy = configuration.editorialAdmission;
  if (policy === undefined) {
    return {
      enabled: false,
      authorize: () => null,
      summary: () => ({ enabled: false, compatibility: 'legacy-no-policy' }),
    };
  }
  validatePolicy(policy);
  const week = shanghaiWeekStart(now);
  const approvals = new Map(policy.approvals.map(approval => [approvalKey(approval), approval]));
  const authorized = new Map();
  const historicIds = historicWeeklyNewIds(documents, week);
  const reservedNewIds = new Set();

  function authorize(candidate) {
    if (!object(candidate) || !INTENTS.has(candidate.intent) || !text(candidate.articleId)
      || !httpUrl(candidate.canonicalUrl) || !HASH.test(candidate.producerContentHash ?? '')) {
      fail('candidate requires intent, articleId, canonicalUrl and producerContentHash');
    }
    if (candidate.enteringReading !== undefined && typeof candidate.enteringReading !== 'boolean') {
      fail('candidate enteringReading must be boolean');
    }
    const key = approvalKey(candidate);
    if (authorized.has(key)) return structuredClone(authorized.get(key));
    const approval = approvals.get(key);
    if (!approval) {
      fail(`approval required for ${candidate.intent} ${candidate.articleId} ${candidate.canonicalUrl} ${candidate.producerContentHash}`);
    }
    if (Date.parse(approval.approvedAt) > Date.parse(now)) fail(`approval is dated after admission: ${approvalId(approval)}`);
    const countsAsNewReading = candidate.intent === 'new' || candidate.enteringReading === true;
    const alreadyCounted = historicIds.has(candidate.articleId) || reservedNewIds.has(candidate.articleId);
    if (countsAsNewReading && !alreadyCounted && historicIds.size + reservedNewIds.size >= policy.weeklyNewLimit) {
      fail(`Asia/Shanghai week ${week} new admission limit ${policy.weeklyNewLimit} exceeded`);
    }
    const receipt = {
      schemaVersion: POLICY_VERSION,
      approvalId: approvalId(approval),
      intent: candidate.intent,
      articleId: candidate.articleId,
      canonicalUrl: candidate.canonicalUrl,
      producerContentHash: candidate.producerContentHash,
      admittedAt: now,
      shanghaiWeek: week,
      approvedAt: approval.approvedAt,
      approvedBy: approval.approvedBy,
      countsAsNewReading,
    };
    authorized.set(key, receipt);
    if (countsAsNewReading && !alreadyCounted) reservedNewIds.add(candidate.articleId);
    return structuredClone(receipt);
  }

  return {
    enabled: true,
    authorize,
    summary: () => ({ enabled: true, mode: policy.mode, automaticAdmission: policy.automaticAdmission,
      shanghaiWeek: week, weeklyNewLimit: policy.weeklyNewLimit, historicNewAdmissions: historicIds.size,
      reservedNewAdmissions: reservedNewIds.size, authorized: authorized.size }),
  };
}

export function appendRevisionAdmission(record, receipt) {
  if (!receipt) return record;
  const next = structuredClone(record);
  const history = [...(next.admissionRevisionReceipts ?? [])];
  if (!history.some(entry => entry.approvalId === receipt.approvalId
    && entry.producerContentHash === receipt.producerContentHash)) history.push(structuredClone(receipt));
  next.admissionRevisionReceipts = history;
  return next;
}

export function stampEditorialAdmission(record, receipt) {
  if (!receipt) return record;
  const next = structuredClone(record);
  // A new, explicitly approved version supersedes the old editorial selection.
  next.selectionReview = {
    decision: 'retain',
    priority: next.selectionReview?.priority ?? 'normal',
    basis: `editorial-admission:${receipt.approvalId}`,
    reason: next.value,
  };
  next.reviewDisposition = stampDeepReview(next, `editorial-admission:${receipt.approvalId}`,
    '精读验收与校准材料已按文章身份、来源URL及生产内容hash精确批准。');
  validateDeepReading(next);
  return next;
}

export { POLICY_VERSION };
