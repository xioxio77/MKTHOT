import { urlKey } from '../../app/scripts/url-normalization.mjs';
import { assertNotRetired } from '../../app/scripts/retired-cases.mjs';
import { createHash } from 'node:crypto';

export const DIGEST_SCHEMA = 'mkthot-digest-issues-1';
const safeId = /^[a-zA-Z0-9][a-zA-Z0-9._~-]*$/;
const values = new Set(['interesting-case', 'learnable-play', 'recordable-error', 'noteworthy-trend']);
const requiredText = (value, label) => {
  if (typeof value !== 'string' || !value.trim()) throw new Error('missing ' + label);
};
const date = (value, label) => {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)
    || Number.isNaN(Date.parse(value)) || new Date(value).toISOString().slice(0, 10) !== value) throw new Error('invalid ' + label);
};
function publicUrl(value) {
  const url = new URL(value);
  if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password
    || url.hostname === 'localhost' || !url.hostname.includes('.') || /^[\d.]+$/.test(url.hostname)
    || url.hostname.endsWith('.local') || url.hostname.endsWith('.internal')) throw new Error('invalid public source');
  return value;
}
// Copy the explicit public fields only. Review receipts and private extensions stay in the source.
export function publicBrief(entry) {
  return {
    id: entry.id, revision: entry.revision, title: entry.title,
    body: entry.body, whyWorth: entry.whyWorth, value: entry.value,
    boundary: entry.boundary, category: entry.category, themes: entry.themes,
    valueType: entry.valueType, publishedAt: entry.publishedAt, dateKind: entry.dateKind,
    detailSections: [], qualityTier: 'source-reviewed', readingForm: 'digest',
    evidenceLabel: '来源与材料',
    sources: entry.sources.map(s => ({
      publisher: s.publisher, title: s.title, url: s.url, type: s.type,
      note: s.note, supports: s.supports, excerpts: s.excerpts ?? [],
    })),
    visualReferences: (entry.visualReferences ?? []).map(v => ({
      label: v.label, url: v.url, observation: v.observation,
      observedAt: v.observedAt, displayRights: 'source-link-only',
    })),
  };
}
export function briefHash(entry) {
  return createHash('sha256').update(JSON.stringify(publicBrief(entry))).digest('hex');
}
export function validateBrief(entry) {
  if (!safeId.test(entry.id ?? '') || !safeId.test(entry.revision ?? '')) throw new Error('invalid brief identity');
  for (const k of ['title', 'whyWorth', 'value', 'boundary', 'category']) requiredText(entry[k], k);
  if (!values.has(entry.valueType) || !Array.isArray(entry.themes) || !entry.themes.length
    || entry.themes.some(t => typeof t !== 'string' || !t.trim())) throw new Error('invalid brief classification');
  if (!Array.isArray(entry.body) || !entry.body.length || entry.body.some(p => typeof p !== 'string' || !p.trim())
    || entry.body.join('').length < 100) throw new Error('brief needs a readable body');
  if (!Array.isArray(entry.sources) || !entry.sources.length) throw new Error('brief needs evidence');
  if (entry.sources.every((s) => s.type === 'comparison')) throw new Error('brief requires non-comparison evidence');
  const seenSources = new Set();
  for (const s of entry.sources) {
    publicUrl(s.url);
    const key = urlKey(s.url);
    if (seenSources.has(key)) throw new Error('duplicate source URL');
    seenSources.add(key);
    for (const k of ['publisher','title','note','type']) requiredText(s[k], 'source ' + k);
    if (!Array.isArray(s.supports) || !s.supports.length || s.supports.some(x => typeof x !== 'string' || !x.trim())) throw new Error('source support missing');
    if (s.excerpts && (!Array.isArray(s.excerpts) || s.excerpts.length > 3 || s.excerpts.some(x => typeof x !== 'string' || x.length > 140) || s.excerpts.join('').length > 300)) throw new Error('excerpt too long');
  }
  for (const v of entry.visualReferences ?? []) {
    publicUrl(v.url);
    for (const k of ['label','observation','observedAt']) requiredText(v[k], 'visual ' + k);
    if (v.displayRights !== 'source-link-only') throw new Error('visual rights not approved');
  }
  if (entry.publishedAt !== null) {
    if (typeof entry.publishedAt !== 'string' || Number.isNaN(Date.parse(entry.publishedAt))) throw new Error('invalid source date');
    if (!['source-published','collected','interpreted','occurred'].includes(entry.dateKind)) throw new Error('date meaning missing');
  }
}
export function projectDigest(document, { articles = [], rejectedIds = new Set(), rejectedUrls = new Set(), retirementRegistry = null } = {}) {
  if (document.schemaVersion !== DIGEST_SCHEMA || !Array.isArray(document.issues)) throw new Error('invalid digest schema');
  const ids = new Set();
  const revisions = new Map();
  const current = new Map(articles.map(a => [a.id, a]));
  const excludedSources = new Set([...rejectedUrls].map(urlKey));
  const knownEntries = [...articles];
  return document.issues.map(issue => {
    if (!safeId.test(issue.id ?? '') || ids.has(issue.id)) throw new Error('duplicate or invalid issue ID');
    ids.add(issue.id);
    requiredText(issue.title, 'issue title');
    if (!['daily','retrospective'].includes(issue.kind)) throw new Error('invalid issue kind');
    date(issue.publishedAt, 'issue editorial date');
    date(issue.coverage?.from, 'coverage start'); date(issue.coverage?.to, 'coverage end');
    if (issue.coverage.from > issue.coverage.to || issue.coverage.to > issue.publishedAt) throw new Error('invalid coverage order');
    if (!Array.isArray(issue.entries) || !issue.entries.length) throw new Error('empty issue');
    const seen = new Set();
    const entries = issue.entries.map(entry => {
      validateBrief(entry);
      if (seen.has(entry.id)) throw new Error('duplicate case in issue'); seen.add(entry.id);
      if (rejectedIds.has(entry.id) || entry.sources.some(s => s.type !== 'comparison' && excludedSources.has(urlKey(s.url)))) throw new Error('excluded case requires canonical rereview');
      const hash = briefHash(entry), review = entry.review;
      assertNotRetired(retirementRegistry, { articleId: entry.id, sources: entry.sources, contentHash: hash }, { channel: 'digest' });
      if (!review || review.status !== 'approved' || review.contentHash !== hash
        || !review.reviewedBy || !review.basis || Number.isNaN(Date.parse(review.reviewedAt ?? ''))) throw new Error('missing or stale brief review');
      if (!current.has(entry.id) && knownEntries.some(a => a.id !== entry.id && a.sources?.some(s => entry.sources.some(e => e.type !== 'comparison' && s.type !== 'comparison' && urlKey(s.url) === urlKey(e.url))))) {
        throw new Error('existing source must keep its case identity');
      }
      const old = current.get(entry.id);
      if (old && (review.basedOnRevision !== old.revision || review.basedOnContentHash !== old.contentHash)) throw new Error('brief basis is stale');
      const key = entry.id + '/' + entry.revision;
      if (revisions.has(key) && revisions.get(key) !== hash) throw new Error('conflicting brief revision');
      revisions.set(key, hash);
      knownEntries.push(entry);
      return { ...publicBrief(entry), contentHash: hash };
    });
    return { id: issue.id, title: issue.title, kind: issue.kind, publishedAt: issue.publishedAt,
      coverage: { from: issue.coverage.from, to: issue.coverage.to }, entries };
  }).sort((a,b) => b.publishedAt.localeCompare(a.publishedAt) || a.id.localeCompare(b.id));
}
