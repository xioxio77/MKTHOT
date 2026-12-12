import { createHash } from 'node:crypto';

const SHA256 = /^[a-f0-9]{64}$/;
const EXCLUDED = new Set([
  'rejected', 'reject-value', 'reject-evidence', 'reject-visual',
  'hold', 'unreviewed', 'withdrawn', 'retracted', 'merged', 'removed',
]);
const text = value => typeof value === 'string' && value.trim().length > 0;
const sha = value => createHash('sha256').update(value).digest('hex');
const check = (condition, message) => { if (!condition) throw new Error(`publication edition: ${message}`); };

function targetKey(value) {
  return ['projectId', 'siteId', 'host', 'accessMode'].map(key => value?.[key] ?? '').join('\u0000');
}

function sameTarget(left, right) {
  return targetKey(left) === targetKey(right) && text(left?.projectId) && text(left?.siteId);
}

function rowsFrom(value) {
  if (Array.isArray(value)) return value;
  if (Array.isArray(value?.rows)) return value.rows;
  if (Array.isArray(value?.articles)) return value.articles;
  throw new Error('publication edition: article rows are required');
}

function active(row) {
  const status = row?.editorialStatus ?? row?.status ?? row?.reviewDisposition?.status ?? null;
  return !EXCLUDED.has(status);
}

function snapshot(value) {
  const result = [];
  const ids = new Set();
  for (const row of rowsFrom(value).filter(active)) {
    check(text(row?.id), 'article id is required');
    check(!ids.has(row.id), `duplicate article id ${row.id}`);
    check(text(row?.revision), `${row.id} revision is required`);
    check(SHA256.test(row?.contentHash ?? ''), `${row.id} contentHash is invalid`);
    ids.add(row.id);
    result.push({ id: row.id, revision: row.revision, contentHash: row.contentHash });
  }
  return result.sort((a, b) => a.id.localeCompare(b.id));
}

function normalizedAddition(value) {
  if (!value || !Array.isArray(value.articleIds)) return null;
  const ids = [...value.articleIds];
  check(ids.every(text), 'latest additions contain an invalid article id');
  check(new Set(ids).size === ids.length, 'latest additions contain duplicate article ids');
  return { ...value, articleIds: [...ids].sort() };
}

function publishedForTarget(publication, target) {
  let current = publication;
  const seen = new Set();
  while (current && typeof current === 'object' && !seen.has(current)) {
    seen.add(current);
    if (current.status === 'published' && sameTarget(current, target)) return current;
    current = current.previous;
  }
  return null;
}

function verifiedPublished(publication) {
  check(publication?.status === 'published', 'publication is not published');
  check(text(publication.projectId) && text(publication.siteId), 'published target is incomplete');
  check(SHA256.test(publication.projectionHash ?? ''), 'published projectionHash is invalid');
  check(SHA256.test(publication.receiptHash ?? ''), 'published receiptHash is invalid');
  if (text(publication.releaseId)) return;
  check(text(publication.publicationActionId), 'published action id is required');
  check(text(publication.publishOperationId), 'published operation id is required');
  check(publication.platformReadiness === 'publication_completed', 'publication readiness is not completed');
}

function additionId(publication, articleIds) {
  const identity = publication.publishOperationId ?? publication.releaseId ?? publication.receiptHash;
  return `confirmed-${String(identity).slice(0, 36)}-${sha(JSON.stringify(articleIds)).slice(0, 12)}`;
}

/** Return the nearest published node from the current publication history. */
export function latestPublished(publication) {
  let current = publication;
  const seen = new Set();
  while (current && typeof current === 'object' && !seen.has(current)) {
    seen.add(current);
    if (current.status === 'published') return current;
    current = current.previous;
  }
  return null;
}

/**
 * Describe what a future projection would add relative to the latest confirmed
 * publication. Revision/hash-only changes never count as additions.
 */
export function readingEdition(currentArticles, publication) {
  const current = snapshot(currentArticles);
  const confirmed = text(publication?.projectId) && text(publication?.siteId)
    ? publishedForTarget(publication, publication)
    : latestPublished(publication);
  if (!confirmed || !Array.isArray(confirmed.articleSnapshot)) {
    return { id: null, kind: 'baseline-unknown', articleIds: [], publishedAt: null };
  }
  const baseline = snapshot(confirmed.articleSnapshot);
  const baselineIds = new Set(baseline.map(row => row.id));
  const added = current.map(row => row.id).filter(id => !baselineIds.has(id));
  if (added.length) {
    const fingerprint = sha(JSON.stringify({ target: targetKey(confirmed),
      baselineProjectionHash: confirmed.projectionHash ?? null, articleIds: added }));
    return { id: `planned-${fingerprint.slice(0, 16)}`, kind: 'planned-additions', articleIds: added, publishedAt: null };
  }
  const carried = normalizedAddition(confirmed.latestAdditions);
  if (carried) {
    const currentIds = new Set(current.map(row => row.id));
    const readableIds = carried.articleIds.filter(id => currentIds.has(id));
    return { id: carried.id ?? null, kind: 'confirmed-additions', articleIds: readableIds,
      publishedAt: carried.publishedAt ?? confirmed.publishedAt ?? null };
  }
  return { id: null, kind: 'confirmed-additions', articleIds: [], publishedAt: confirmed.publishedAt ?? null };
}

/**
 * Return every evidence-confirmed additions edition retained by the current
 * site's publication history. The result is safe for public projection: it
 * contains no receipt, target, source or runtime fields.
 */
export function confirmedReadingEditions(currentArticles, publication) {
  const readableIds = new Set(snapshot(currentArticles).map(row => row.id));
  const target = text(publication?.projectId) && text(publication?.siteId)
    ? publication
    : latestPublished(publication);
  if (!target || !text(target.projectId) || !text(target.siteId)) return [];
  const editions = [];
  const editionIds = new Set();
  let current = publication;
  const seen = new Set();
  while (current && typeof current === 'object' && !seen.has(current)) {
    seen.add(current);
    if (current.status === 'published' && sameTarget(current, target)) {
      const addition = normalizedAddition(current.latestAdditions);
      if (addition?.id && !editionIds.has(addition.id)) {
        editionIds.add(addition.id);
        const articleIds = addition.articleIds.filter(id => readableIds.has(id));
        if (articleIds.length) editions.push({ id: addition.id, kind: 'confirmed-additions', articleIds,
          publishedAt: addition.publishedAt ?? current.publishedAt ?? null });
      }
    }
    current = current.previous;
  }
  return editions;
}

/**
 * Attach a verified article snapshot to an already-published runtime state.
 * This function is pure and never touches public/source inputs.
 */
export function snapshotPublished(published, projection) {
  verifiedPublished(published);
  check(SHA256.test(projection?.sha256 ?? ''), 'projection sha256 is required');
  check(projection.sha256 === published.projectionHash, 'projection does not match the published binding');
  const articleSnapshot = snapshot(projection);
  const prior = publishedForTarget(published.previous, published);
  const priorSnapshot = Array.isArray(prior?.articleSnapshot) ? snapshot(prior.articleSnapshot) : null;
  const priorIds = priorSnapshot ? new Set(priorSnapshot.map(row => row.id)) : null;
  const added = priorIds ? articleSnapshot.map(row => row.id).filter(id => !priorIds.has(id)) : [];
  let confirmedId = null;
  if (projection.readingEdition !== undefined) {
    check(priorIds, 'planned edition cannot be verified without a prior article snapshot');
    const planned = projection.readingEdition;
    check(planned?.kind === 'planned-additions' && text(planned.id), 'projection readingEdition is not a planned additions edition');
    check(Array.isArray(planned.articleIds) && planned.articleIds.every(text)
      && new Set(planned.articleIds).size === planned.articleIds.length, 'planned edition article ids are invalid');
    check(JSON.stringify([...planned.articleIds].sort()) === JSON.stringify([...added].sort()), 'planned edition membership differs from published additions');
    check(added.length > 0, 'planned edition must contain a published addition');
    confirmedId = planned.id;
  }
  let latestAdditions = null;
  if (added.length) {
    latestAdditions = { id: confirmedId ?? additionId(published, added), articleIds: added,
      publishedAt: published.publishedAt ?? null, projectionHash: published.projectionHash,
      receiptHash: published.receiptHash };
  }
  if (!latestAdditions) latestAdditions = normalizedAddition(published.latestAdditions);
  if (!latestAdditions) latestAdditions = normalizedAddition(prior?.latestAdditions);
  return { ...published, articleSnapshot, latestAdditions: latestAdditions ?? null };
}

function exactBinding(publication, evidence) {
  for (const key of ['projectId', 'siteId', 'host', 'accessMode', 'projectionHash', 'receiptHash', 'publicationActionId', 'publishOperationId']) {
    check(text(evidence?.[key]), `evidence ${key} is required`);
    check(evidence[key] === publication[key], `evidence ${key} does not match publication`);
  }
  check(evidence.published === true, 'evidence does not confirm published');
  check(evidence.platformReadiness === 'publication_completed', 'evidence readiness is not completed');
  check(evidence.operation?.id === evidence.publishOperationId && evidence.operation?.state === 'succeeded'
    && evidence.operation?.committed === true, 'evidence operation is not committed');
}

/**
 * One-time evidence-bound bootstrap for a legacy published state that predates
 * article snapshots. It refuses to infer that all current articles are new.
 */
export function bootstrapSnapshot(publication, baselineProjection, additionIds, evidenceBinding) {
  const confirmed = latestPublished(publication);
  check(confirmed, 'no published baseline exists');
  verifiedPublished(confirmed);
  check(SHA256.test(baselineProjection?.sha256 ?? ''), 'baseline projection sha256 is required');
  check(baselineProjection.sha256 === confirmed.projectionHash, 'baseline projection hash does not match publication');
  exactBinding(confirmed, evidenceBinding);
  check(evidenceBinding.projectionHash === baselineProjection.sha256, 'evidence does not bind the baseline projection');
  const articleSnapshot = snapshot(baselineProjection);
  const knownIds = new Set(articleSnapshot.map(row => row.id));
  check(Array.isArray(additionIds) && additionIds.length > 0, 'addition ids are required');
  check(additionIds.every(text), 'addition ids contain an invalid value');
  check(new Set(additionIds).size === additionIds.length, 'addition ids contain duplicates');
  for (const id of additionIds) check(knownIds.has(id), `addition id ${id} is absent from baseline projection`);
  if (Array.isArray(evidenceBinding.additionIds)) {
    const evidenceIds = [...evidenceBinding.additionIds].sort();
    check(JSON.stringify(evidenceIds) === JSON.stringify([...additionIds].sort()), 'evidence addition membership differs');
  }
  const sortedAdditions = [...additionIds].sort();
  const latestAdditions = { id: additionId(confirmed, sortedAdditions), articleIds: sortedAdditions,
    publishedAt: confirmed.publishedAt ?? null, projectionHash: confirmed.projectionHash,
    receiptHash: confirmed.receiptHash };
  const bootstrapped = { ...confirmed, articleSnapshot, latestAdditions };
  if (confirmed === publication) return bootstrapped;
  // Preserve any current prepared/failed node while replacing only its nearest
  // published predecessor. Histories with a deeper match are deliberately
  // rejected rather than rebuilt ambiguously.
  check(publication?.previous === confirmed, 'published baseline is not the direct predecessor');
  return { ...publication, previous: bootstrapped };
}

