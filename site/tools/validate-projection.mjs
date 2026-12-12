import { publicBrief, validateBrief, briefHash } from './digest-contract.mjs';
import { createHash } from 'node:crypto';
import { readFile, readdir, lstat } from 'node:fs/promises';
import { resolve, dirname, basename } from 'node:path';
import { fileURLToPath } from 'node:url';
import { gunzipSync } from 'node:zlib';
import { isDeepStrictEqual } from 'node:util';
import { urlKey } from '../../app/scripts/url-normalization.mjs';
import { validateDateFact, validateResearchFields, validateRelations } from './research-contract.mjs';

const valueTypes = new Set(['interesting-case', 'learnable-play', 'recordable-error', 'noteworthy-trend']);
const privateKeys = new Set(['sections', 'openQuestions', 'originalText']);
const visualKeys = new Set(['label', 'observation', 'url', 'sourcePageUrl', 'displayRights', 'observedAt', 'publicImageUrl']);
const hasText = value => typeof value === 'string' && Boolean(value.trim());
const localMarker = /file:\/\/|\/(?:__local|private)\//i;
const localMediaKeys = new Set(['asset', 'sha256', 'representativeAsset']);
const orderFile = 'research-visual-order.v1.json';
const orderSchema = 'mkthot-research-visual-order-1';
const dossierFields = ['id', 'revision', 'contentHash', 'title', 'dek', 'question', 'valueType', 'themes', 'evidenceBoundary', 'sections', 'sources', 'channels', 'openQuestions', 'visualReferences', 'webEdition'];
const displayRights = new Set(['official-media', 'local-study']);
const localPath = /(?:^|[^\w/])(?:\/(?:Users|Volumes|home|tmp|var|etc)\/|~[\\/]|[a-z]:[\\/]|\\\\[^\\])/iu;

// Check the whole document both before writing and when validating a saved projection.
export function assertPublicPayload(value, path = 'projection', research = value?.canonical?.authority === 'MKTHOT app/content/research-cases') {
  if (typeof value === 'string' && (value.includes(orderFile) || value.includes(orderSchema))) {
    throw new Error(path + ' exposes the visual order baseline');
  }
  if (typeof value === 'string' && (localMarker.test(value) || localPath.test(value))) {
    throw new Error(path + ' exposes a local path');
  }
  if (!value || typeof value !== 'object') return;
  for (const [key, child] of Object.entries(value)) {
    const childPath = path + '.' + key;
    if (privateKeys.has(key) || (research && localMediaKeys.has(key))) throw new Error(childPath + ' exposes private research content');
    assertPublicPayload(child, childPath, research);
  }
}

export function isPublicSourceUrl(value) {
  if (typeof value !== 'string' || !/^https?:\/\//i.test(value) || localMarker.test(value)) return false;
  try {
    const url = new URL(value);
    return !url.username && !url.password && url.hostname.includes('.') && !/^[\d.]+$/.test(url.hostname)
      && !url.hostname.endsWith('.local') && !url.hostname.endsWith('.internal');
  } catch {
    return false;
  }
}

export function webParagraphs(edition, id) {
  if (!edition || typeof edition !== 'object' || Array.isArray(edition)
    || Object.keys(edition).some(key => !['body', 'representativeVisualIndex'].includes(key))
    || !hasText(edition.body)) throw new Error(id + ' invalid webEdition body or fields');
  const index = edition.representativeVisualIndex;
  if (index !== null && (!Number.isInteger(index) || index < 0)) {
    throw new Error(id + ' invalid representativeVisualIndex');
  }
  return edition.body.split(/\n\s*\n/).map(paragraph => paragraph.trim()).filter(Boolean);
}

export function assertResearchVisual(reference, id) {
  if (!reference || Object.keys(reference).some(key => !visualKeys.has(key))
    || !hasText(reference.label) || !hasText(reference.observation) || !displayRights.has(reference.displayRights)
    || (!isPublicSourceUrl(reference.url) && !isPublicSourceUrl(reference.sourcePageUrl))
    || (reference.publicImageUrl !== undefined && !/^\/images\/[A-Za-z0-9][A-Za-z0-9._-]*\.(?:png|jpe?g|webp)$/i.test(reference.publicImageUrl))
    || (reference.displayRights === 'official-media') !== hasText(reference.publicImageUrl)
    || (reference.sourcePageUrl !== undefined && !isPublicSourceUrl(reference.sourcePageUrl))) {
    throw new Error(id + ' invalid public visual reference');
  }
  validateDateFact({ value: reference.observedAt, precision: 'day', basis: '原作观察日期' });
}

export function validateResearchDossier(dossier, file = 'research case') {
  if (!dossier || typeof dossier !== 'object' || Array.isArray(dossier)) throw new Error(`${file}: case must be an object`);
  for (const field of dossierFields) if (!Object.hasOwn(dossier, field)) throw new Error(`${file}: missing ${field}`);
  if (Object.keys(dossier).some(key => !dossierFields.includes(key))) throw new Error(`${file}: unsupported top-level field`);
  for (const field of ['id', 'revision', 'contentHash', 'title', 'dek', 'question', 'evidenceBoundary']) {
    if (!hasText(dossier[field])) throw new Error(`${file}: invalid ${field}`);
  }
  if (!/^[a-f0-9]{64}$/.test(dossier.contentHash)) throw new Error(`${file}: invalid contentHash`);
  if (!/^[a-zA-Z0-9][a-zA-Z0-9._~-]*$/.test(dossier.id)) throw new Error(`${file}: id cannot be used in an article route`);
  if (dossier.evidenceBoundary.trim().length < 10 || [...dossier.evidenceBoundary].length > 450) throw new Error(`${file}: invalid evidenceBoundary length`);
  if (!valueTypes.has(dossier.valueType)) throw new Error(`${file}: invalid valueType`);
  if (!Array.isArray(dossier.themes) || dossier.themes.length === 0 || dossier.themes.some(theme => !hasText(theme))) throw new Error(`${file}: invalid themes`);
  for (const field of ['sections', 'sources', 'channels', 'openQuestions', 'visualReferences']) {
    if (!Array.isArray(dossier[field])) throw new Error(`${file}: invalid ${field}`);
  }
  if (dossier.sections.length === 0) throw new Error(`${file}: sections must not be empty`);
  if (dossier.sources.length === 0) throw new Error(`${file}: sources must not be empty`);
  if (dossier.channels.length === 0) throw new Error(`${file}: channels must not be empty`);
  const sourceIds = new Set();
  for (const [index, source] of dossier.sources.entries()) {
    const pointer = `${file}: sources[${index}]`;
    for (const field of ['id', 'title', 'publisher', 'note']) if (!hasText(source?.[field])) throw new Error(`${pointer}.${field} is required`);
    if (sourceIds.has(source.id)) throw new Error(`${pointer}.id duplicates ${source.id}`);
    sourceIds.add(source.id);
    const explicitGap = /(?:未找到|无链接|缺口|动态壳|非单页|非单一|无法提供|不可直达|待.{0,20}直链)/.test(source.note);
    if (!isPublicSourceUrl(source.url) && !(source.url === '' && explicitGap)) throw new Error(`${pointer}.url must be public or explain the missing link`);
  }
  if (!dossier.sources.some(source => isPublicSourceUrl(source.url))) throw new Error(`${file}: sources must include a public article source`);
  if (!dossier.openQuestions.length || dossier.openQuestions.some(question => !hasText(question))) throw new Error(`${file}: invalid openQuestions`);
  const validateSourceIds = (items, field) => items.forEach((item, index) => {
    if (field === 'sections' && (!hasText(item?.title) || !Array.isArray(item.paragraphs) || !item.paragraphs.length || item.paragraphs.some(p => !hasText(p)))) {
      throw new Error(`${file}: ${field}[${index}] requires a title and readable paragraphs`);
    }
    if (field === 'channels' && (!hasText(item?.channel) || !hasText(item.finding))) throw new Error(`${file}: ${field}[${index}] requires channel and finding`);
    if (!Array.isArray(item?.sourceIds)) throw new Error(`${file}: invalid ${field}[${index}]`);
    if (field === 'channels' && item.sourceIds.length === 0
      && !/(?:未找到|无链接|缺口|待核|无法|未获|未公开)/.test(item.finding ?? '')) {
      throw new Error(`${file}: channels[${index}].sourceIds is empty without an explicit evidence gap`);
    }
    for (const sourceId of item.sourceIds) if (!sourceIds.has(sourceId)) throw new Error(`${file}: ${field}[${index}].sourceIds references missing ${sourceId}`);
  });
  validateSourceIds(dossier.sections, 'sections');
  validateSourceIds(dossier.channels, 'channels');
  for (const [index, ref] of dossier.visualReferences.entries()) {
    if (!displayRights.has(ref?.displayRights)) throw new Error(`${file}: visualReferences[${index}].displayRights invalid`);
    for (const field of ['label', 'observation', 'asset', 'sha256', 'observedAt']) if (!hasText(ref?.[field])) throw new Error(`${file}: visualReferences[${index}].${field} is required`);
    if (!/^[A-Za-z0-9][A-Za-z0-9._-]*\.(?:png|jpe?g|webp)$/i.test(ref.asset)) throw new Error(`${file}: visualReferences[${index}].asset invalid`);
    if (!/^[a-f0-9]{64}$/.test(ref.sha256)) throw new Error(`${file}: visualReferences[${index}].sha256 invalid`);
  }
  for (const [i, ref] of dossier.visualReferences.entries()) {
    const label = `${file}: visualReferences[${i}]`;
    if (ref.sourcePageUrl && !isPublicSourceUrl(ref.sourcePageUrl)) throw new Error(label + '.sourcePageUrl is not a public page');
    publicResearchVisual(ref, label);
  }
  const visualAssets = dossier.visualReferences.map(reference => reference.asset);
  if (new Set(visualAssets).size !== visualAssets.length) throw new Error(`${file}: visualReferences contains duplicate asset`);
  if (!dossier.webEdition || typeof dossier.webEdition !== 'object' || Array.isArray(dossier.webEdition)
    || Object.keys(dossier.webEdition).some(key => !['body', 'representativeAsset'].includes(key))
    || !hasText(dossier.webEdition.body)
    || dossier.webEdition.body.trim().length < 40 || /\*\*/.test(dossier.webEdition.body)
    || !Object.hasOwn(dossier.webEdition, 'representativeAsset') || typeof dossier.webEdition.representativeAsset !== 'string') {
    throw new Error(`${file}: invalid webEdition`);
  }
  const representative = dossier.webEdition.representativeAsset;
  if ((dossier.visualReferences.length === 0 && representative !== '')
    || (dossier.visualReferences.length > 0 && !dossier.visualReferences.some(reference => reference.asset === representative))) {
    throw new Error(`${file}: webEdition.representativeAsset must match visualReferences or be empty for an image-free case`);
  }
  for (const text of [dossier.webEdition.body, dossier.evidenceBoundary, ...dossier.sections.flatMap(section => section.paragraphs ?? [])]) {
    for (const [, digits] of String(text).matchAll(/\[\s*图\s*(\d+)\s*\]/g)) {
      if (Number(digits) < 1 || Number(digits) > dossier.visualReferences.length) {
        throw new Error(`${file}: [ 图 ${digits} ] outside visualReferences (count: ${dossier.visualReferences.length})`);
      }
    }
  }
  return dossier;
}

// The Mac resolves a 1-based figureNumber against this exact array. Check the private
// identity before stripping asset, even for dry runs and cases with no pictures yet.
export async function readOrderedDossiers(contentRoot, index) {
  const root = resolve(contentRoot, 'research-cases');
  const baseline = JSON.parse(await readFile(resolve(contentRoot, '../config', orderFile), 'utf8'));
  if (baseline?.schemaVersion !== orderSchema || !Array.isArray(index?.cases)) throw new Error('invalid research visual order baseline or index');
  const result = [];
  const rightsByHash = new Map();
  for (const entry of index.cases) {
    if (typeof entry?.file !== 'string' || /[\\/]/.test(entry.file) || !entry.file.endsWith('.json')) {
      throw new Error('invalid research case filename');
    }
    const dossier = JSON.parse(await readFile(resolve(root, entry.file), 'utf8'));
    validateResearchDossier(dossier, entry.file);
    if (dossier.id !== entry.id) throw new Error(`research case identity mismatch: ${entry.file}`);
    const prefix = baseline.cases?.[entry.id];
    const refs = dossier.visualReferences ?? [];
    if (!Array.isArray(prefix) || !prefix.every(hasText) || new Set(prefix).size !== prefix.length) {
      throw new Error(entry.id + ' missing or invalid visual order baseline');
    }
    if (!Array.isArray(refs)) throw new Error(entry.id + ' invalid visualReferences');
    for (const [i, asset] of prefix.entries()) {
      if (refs[i]?.asset !== asset) {
        throw new Error(`${entry.id} visual order mismatch at figure ${i + 1}: expected ${asset}, got ${refs[i]?.asset ?? '(missing)'}. Append new images only.`);
      }
    }
    if (refs.length > prefix.length) {
      throw new Error(`${entry.id} unregistered tail at figure ${prefix.length + 1}. 请按图序将新增尾图同步追加到 app/config/${orderFile}。`);
    }
    const strictLocal = process.env.MKTHOT_STRICT_LOCAL_MEDIA === '1';
    for (const [index, reference] of refs.entries()) {
      const materialPath = resolve(root, 'materials', reference.asset);
      let stat;
      try { stat = await lstat(materialPath); }
      catch (error) {
        if (error.code === 'ENOENT' && reference.displayRights === 'local-study' && !strictLocal) {
          const priorRight = rightsByHash.get(reference.sha256);
          if (priorRight && priorRight !== reference.displayRights) {
            throw new Error(`${entry.file}: visualReferences[${index}] reuses material bytes with conflicting displayRights (${priorRight} vs ${reference.displayRights})`);
          }
          rightsByHash.set(reference.sha256, reference.displayRights);
          continue;
        }
        throw error;
      }
      if (stat.isSymbolicLink()) throw new Error(`${entry.file}: visualReferences[${index}].asset must not be a symbolic link`);
      if (!stat.isFile()) throw new Error(`${entry.file}: visualReferences[${index}].asset is not a regular file`);
      const actualHash = createHash('sha256').update(await readFile(materialPath)).digest('hex');
      if (actualHash !== reference.sha256) throw new Error(`${entry.file}: visualReferences[${index}].sha256 mismatch`);
      const priorRight = rightsByHash.get(actualHash);
      if (priorRight && priorRight !== reference.displayRights) {
        throw new Error(`${entry.file}: visualReferences[${index}] reuses material bytes with conflicting displayRights (${priorRight} vs ${reference.displayRights})`);
      }
      rightsByHash.set(actualHash, reference.displayRights);
    }
    result.push({ entry, dossier });
  }
  return result;
}

export function publicResearchVisual({ label, observation, url, sourcePageUrl, asset, displayRights, observedAt }, id) {
  const page = isPublicSourceUrl(sourcePageUrl) ? sourcePageUrl : undefined;
  const publicUrl = isPublicSourceUrl(url) ? url : undefined;
  if (!page && !publicUrl) throw new Error(id + ' visual reference has no public source URL');
  const link = displayRights === 'local-study' && page
    ? { sourcePageUrl: page }
    : { url: publicUrl ?? page, ...(page && { sourcePageUrl: page }) };
  const reference = { label, observation, ...link, displayRights, observedAt,
    ...(displayRights === 'official-media' && { publicImageUrl: `/images/${asset}` }) };
  assertResearchVisual(reference, id);
  return reference;
}

export function researchDigestEntry(article) {
  const visualReferences = article.visualReferences ?? [];
  const brief = publicBrief({ ...article, visualReferences });
  brief.sources = brief.sources.map(({ publisher, title, url, type }) => ({ publisher, title, url, type }));
  brief.visualReferences = visualReferences.map(reference => ({
    label: reference.label,
    observation: reference.observation,
    ...(reference.sourcePageUrl ? { sourcePageUrl: reference.sourcePageUrl } : { url: reference.url }),
    observedAt: reference.observedAt,
    displayRights: reference.publicImageUrl ? 'official-media' : 'source-link-only',
    ...(reference.publicImageUrl ? { publicImageUrl: reference.publicImageUrl } : {}),
  }));
  return JSON.parse(JSON.stringify({
    ...brief,
    ...(article.webEdition ? { webEdition: article.webEdition } : {}),
    basedOnRevision: article.revision,
    basedOnContentHash: article.contentHash,
    contentHash: briefHash(brief),
  }));
}

async function filesBelow(root) {
  const files = [];
  async function visit(path) {
    let entries;
    try { entries = await readdir(path, { withFileTypes: true }); }
    catch (error) { if (error.code === 'ENOENT') return; throw error; }
    for (const entry of entries) {
      const child = resolve(path, entry.name);
      if (entry.isDirectory()) await visit(child);
      else if (entry.isFile()) files.push(child);
      else throw new Error(child + ' is not a regular public artifact');
    }
  }
  await visit(root);
  return files;
}

export async function assertNoLocalStudyArtifacts({ contentRoot, publicRoots }) {
  const caseRoot = resolve(contentRoot, 'research-cases');
  const index = JSON.parse(await readFile(resolve(caseRoot, 'index.json'), 'utf8'));
  if (!Array.isArray(index?.cases)) throw new Error('invalid research case index');
  const forbidden = [];
  const approved = new Map();
  for (const entry of index.cases) {
    if (typeof entry?.file !== 'string' || /[\\/]/.test(entry.file) || !entry.file.endsWith('.json')) throw new Error('invalid research case filename');
    const dossier = JSON.parse(await readFile(resolve(caseRoot, entry.file), 'utf8'));
    validateResearchDossier(dossier, entry.file);
    for (const reference of dossier.visualReferences ?? []) {
      if (reference.displayRights === 'local-study' && reference.asset) {
        forbidden.push({ asset: reference.asset, sha256: reference.sha256 });
      } else if (reference.displayRights === 'official-media' && reference.asset) {
        if (!/^[A-Za-z0-9][A-Za-z0-9._-]*\.(?:png|jpe?g|webp)$/i.test(reference.asset)
          || !/^[a-f0-9]{64}$/.test(reference.sha256 ?? '')) {
          throw new Error('invalid approved public image: ' + reference.asset);
        }
        if (approved.has(reference.asset) && approved.get(reference.asset) !== reference.sha256) {
          throw new Error('conflicting approved public image: ' + reference.asset);
        }
        approved.set(reference.asset, reference.sha256);
      }
    }
  }
  for (const root of publicRoots) {
    if (!(await lstat(root)).isDirectory()) throw new Error(root + ' is not a regular public directory');
    const imageRoot = resolve(root, 'images');
    let imageEntries;
    try { imageEntries = await readdir(imageRoot, { withFileTypes: true }); }
    catch (error) {
      if (error.code === 'ENOENT' && approved.size === 0) imageEntries = [];
      else if (error.code === 'ENOENT') throw new Error(imageRoot + ' is missing approved public images');
      else throw error;
    }
    const imageNames = new Set();
    for (const entry of imageEntries) {
      const path = resolve(imageRoot, entry.name);
      if (!entry.isFile() || entry.isSymbolicLink()) throw new Error(path + ' is not a regular public image');
      if (!approved.has(entry.name)) throw new Error(path + ' is not in the official-media allowlist');
      const bytes = await readFile(path);
      const hash = createHash('sha256').update(bytes).digest('hex');
      if (hash !== approved.get(entry.name)) throw new Error(path + ' does not match its official-media checksum');
      imageNames.add(entry.name);
    }
    for (const asset of approved.keys()) {
      if (!imageNames.has(asset)) throw new Error(resolve(imageRoot, asset) + ' is missing');
    }
    for (const path of await filesBelow(root)) {
      const raw = await readFile(path);
      const bytes = path.endsWith('.gz') ? gunzipSync(raw) : raw;
      if (basename(path).includes(orderFile) || bytes.includes(orderFile) || bytes.includes(orderSchema)) {
        throw new Error(path + ' exposes the visual order baseline');
      }
      // Approved image names may occur in the public URL, never as a bare asset list.
      for (const asset of approved.keys()) {
        if (bytes.includes(asset) && bytes.toString('utf8').replaceAll('/images/' + asset, '').includes(asset)) {
          throw new Error(path + ' exposes a bare material filename: ' + asset);
        }
      }
      const fileHash = createHash('sha256').update(bytes).digest('hex');
      for (const item of forbidden) {
        if (basename(path) === item.asset || fileHash === item.sha256 || bytes.includes(Buffer.from(item.asset))
          || (item.sha256 && bytes.includes(Buffer.from(item.sha256)))) {
          throw new Error(`${path} exposes local-study material ${item.asset}`);
        }
      }
    }
  }
}

function checkArticle(article, { strict, errors, articleIds, sourceUrls, learningContract }) {
  const id = article.id || 'unknown';
  const isResearchArticle = article.source?.kind === 'research-case';
  if (Object.hasOwn(article, 'selectionReview')) errors.push(`${id} exposes internal editorial selection`);
  try { validateResearchFields({
    learning: article.learning,
    timeline: article.timeline,
    reviewDetailSections: article.detailSections,
    ...(!isResearchArticle ? { visualReferences: article.visualReferences } : {}),
  }, learningContract); }
  catch(error) { errors.push(`${id}: ${error.message}`); }
  if (isResearchArticle && article.visualReferences !== undefined) {
    if (!Array.isArray(article.visualReferences)) throw new Error(id + ' invalid visual references');
    article.visualReferences.forEach(reference => assertResearchVisual(reference, id));
  }
  for (const key of ['id', 'revision', 'contentHash', 'title', 'value', 'boundary', 'qualityTier']) {
    if (!article[key]) errors.push(`${id} missing ${key}`);
  }
  if (strict && /^(?:项目频道|文章频道)\s*-\s*/.test(article.title || '')) {
    errors.push(`${id} title exposes unstripped channel prefix`);
  }
  const derivedPrecision = article.datePrecision
    ?? (article.dateKind === 'occurred' ? article.timeline?.eventOccurredAt?.precision : article.timeline?.sourcePublishedAt?.precision)
    ?? (!article.publishedAt ? 'unknown' : /^\d{4}-\d{2}-\d{2}T/.test(article.publishedAt) ? 'timestamp' : /^\d{4}-\d{2}-\d{2}$/.test(article.publishedAt) ? 'day' : /^\d{4}-\d{2}$/.test(article.publishedAt) ? 'month' : /^\d{4}$/.test(article.publishedAt) ? 'year' : 'unknown');
  if (strict && derivedPrecision !== 'day' && derivedPrecision !== 'timestamp' && !article.timeline) {
    errors.push(`${id} coarse-date (${derivedPrecision}) article missing structured timeline`);
  }
  if (articleIds.has(article.id)) errors.push(`duplicate article id ${article.id}`);
  articleIds.add(article.id);
  const isWebEdition = article.webEdition !== undefined;
  const minimumBodyParagraphs = strict && article.readingForm !== 'digest' && !isWebEdition ? 2 : 1;
  if (!Array.isArray(article.body) || article.body.length < minimumBodyParagraphs) errors.push(`${id} body must contain at least ${minimumBodyParagraphs} paragraphs`);
  if (isWebEdition && !isDeepStrictEqual(article.body, webParagraphs(article.webEdition, id))) errors.push(id + ' body differs from webEdition paragraphs');
  if (isWebEdition && article.webEdition.representativeVisualIndex !== null
    && article.webEdition.representativeVisualIndex >= (article.visualReferences?.length ?? 0)) {
    errors.push(id + ' representativeVisualIndex is outside visualReferences');
  }
  if (!isWebEdition && article.readingForm !== 'digest' && article.body?.some((paragraph) => typeof paragraph !== 'string' || paragraph.length < 40)) errors.push(`${id} body paragraph too short`);
  if (article.readingForm !== 'digest' && (typeof article.value !== 'string' || (isWebEdition ? !article.value.trim() : article.value.length < 40))) errors.push(`${id} value too short`);
  if (typeof article.boundary !== 'string' || article.boundary.trim().length < 10 || [...article.boundary].length > 450) errors.push(`${id} invalid boundary length`);
  if (article.body?.includes(article.value)) errors.push(`${id} repeats value in body`);
  // 落选池允许缺价值分类：分类失败本身可能就是落选原因，但仍必须留下编辑判断。
  if (strict && !valueTypes.has(article.valueType)) errors.push(`${id} invalid value type`);
  if (!strict && article.valueType !== undefined && article.valueType !== null && !valueTypes.has(article.valueType)) errors.push(`${id} invalid value type`);
  if (!Array.isArray(article.themes) || article.themes.some((theme) => typeof theme !== 'string' || !theme.trim())) errors.push(`${id} invalid themes`);
  if (article.publishedAt && !['source-published', 'collected', 'interpreted', 'occurred'].includes(article.dateKind)) errors.push(`${id} invalid date kind`);
  if (!Array.isArray(article.detailSections)) errors.push(`${id} detailSections must be an array`);
  for (const section of article.detailSections || []) {
    if (!section?.title || (!Array.isArray(section.items) && !Array.isArray(section.paragraphs))) errors.push(`${id} has an invalid detail section`);
    if (section.items?.some((item) => typeof item !== 'string' || item.trim().length < 4)) errors.push(`${id} has an invalid detail item`);
    if (section.paragraphs?.some((paragraph) => typeof paragraph !== 'string' || paragraph.trim().length < 20)) errors.push(`${id} has an invalid detail paragraph`);
  }
  // 本机原文摘录、执行者与作者身份都不进公开投影。
  for (const forbidden of ['interpreter', 'interpretedBy', 'author']) {
    if (forbidden in article) errors.push(`${id} exposes ${forbidden}`);
  }
  if (!Array.isArray(article.sources) || article.sources.length === 0) errors.push(`${id} missing sources`);
  const seen = new Set();
  for (const source of article.sources || []) {
    try {
      const parsed = new URL(source.url);
      if (!['http:', 'https:'].includes(parsed.protocol)) errors.push(`${id} invalid source protocol`);
    } catch {
      errors.push(`${id} invalid source URL ${source.url}`);
    }
    if (seen.has(source.url)) errors.push(`${id} repeats source URL ${source.url}`);
    seen.add(source.url);
    sourceUrls.add(source.url);
    if (isResearchArticle) {
      if (!hasText(source.publisher) || !hasText(source.title) || source.type !== 'research-source'
        || Object.keys(source).some(key => !['publisher', 'title', 'url', 'type'].includes(key))) errors.push(`${id} invalid minimal public source`);
    } else {
      if (typeof source.note !== 'string' || source.note.trim().length < 4) errors.push(`${id} source is a bare link`);
      if (!Array.isArray(source.supports) || source.supports.length === 0) errors.push(`${id} source does not explain what it supports`);
      if (source.supports?.some((claim) => typeof claim !== 'string' || claim.trim().length < 4)) errors.push(`${id} source has an invalid support claim`);
      if (Array.isArray(article.body) && source.supports?.some((claim) => article.body.some((paragraph) => String(paragraph).trim() === String(claim).trim()))) errors.push(`${id} source supports must not duplicate article body paragraphs`);
      if (!Array.isArray(source.excerpts)) errors.push(`${id} source excerpts must be an array`);
      if (source.excerpts?.some((excerpt) => typeof excerpt !== 'string' || excerpt.trim().length < 4 || [...excerpt].length > 140)) errors.push(`${id} has an invalid public excerpt`);
    }
  }
  if (article.source?.asset === 'personal-mvp-case-content.v1.json' && article.source.analysisDepth !== 'deep') errors.push(`${id} publishes a non-deep personal case`);
}

function validateProjection(projection, learningContract) {
  const errors = [];
  const articleIds = new Set();
  const sourceUrls = new Set();
  assertPublicPayload(projection);

  for (const article of projection.articles ?? []) checkArticle(article, { strict: true, errors, articleIds, sourceUrls, learningContract });
  const articlesById = new Map((projection.articles ?? []).map((article) => [article.id, article]));
  const digestIds = new Set();
  for (const issue of projection.digestIssues ?? []) {
    if (digestIds.has(issue.id)) errors.push('duplicate digest issue');
    digestIds.add(issue.id);
    for (const entry of issue.entries ?? []) {
      try {
        const article = articlesById.get(entry.id);
        const isWebDigest = entry.webEdition !== undefined;
        if (isWebDigest && (!article?.webEdition || !isDeepStrictEqual(entry, researchDigestEntry(article)))) {
          throw Error('V2 digest differs from its article or version');
        }
        if (isWebDigest) {
          // V2 digest is the exact, already checked research article. Its public sources intentionally keep four fields only.
          const validSources = entry.sources.every(s => s.type === 'research-source' && hasText(s.title)
            && hasText(s.publisher) && isPublicSourceUrl(s.url)
            && Object.keys(s).every(key => ['publisher', 'title', 'url', 'type'].includes(key)));
          if (!validSources || new Set(entry.sources.map(s => urlKey(s.url))).size !== entry.sources.length
            || ![entry.id, entry.revision].every(value => /^[A-Za-z0-9][A-Za-z0-9._~-]*$/.test(value))
            || ![entry.title, entry.whyWorth, entry.category].every(hasText) || !entry.themes.length
            || entry.publishedAt !== null) throw Error('invalid short research digest');
        } else {
          validateBrief(entry);
        }
        for (const ref of entry.visualReferences ?? []) {
          if (Object.keys(ref).some(key => !visualKeys.has(key))) throw Error('unsupported digest visual field');
        }
        if (entry.contentHash !== briefHash(entry) || !articleIds.has(entry.id)) throw Error('invalid digest reference or hash');
      } catch(error) { errors.push(error.message); }
    }
  }
  if (projection.readingEdition) {
    const edition = projection.readingEdition;
    if (!['planned-additions','confirmed-additions','baseline-unknown'].includes(edition.kind)
      || !Array.isArray(edition.articleIds) || new Set(edition.articleIds).size !== edition.articleIds.length
      || edition.articleIds.some(id => !articleIds.has(id))) errors.push('invalid reading edition membership');
    if (edition.kind === 'planned-additions' && edition.publishedAt !== null) errors.push('planned edition cannot claim publication');
  }
  const editionIds = new Set();
  for (const edition of projection.readingEditions ?? []) {
    if (!/^[A-Za-z0-9][A-Za-z0-9._~-]*$/.test(edition.id ?? '') || editionIds.has(edition.id)
      || !Array.isArray(edition.articleIds) || new Set(edition.articleIds).size !== edition.articleIds.length
      || edition.articleIds.some(id=>!articleIds.has(id))) errors.push('invalid reading editions');
    editionIds.add(edition.id);
    if (edition.kind === 'planned-additions' && edition.publishedAt !== null) errors.push('planned edition cannot claim publication');
  }

  const scheduled = (projection.batches ?? []).flatMap((batch) => batch.articleIds ?? []);
  if (new Set(scheduled).size !== scheduled.length) errors.push('duplicate article across batches');
  if (scheduled.some((id) => !articleIds.has(id))) errors.push('batch references unknown article');
  const unscheduled = (projection.articles ?? []).map((article) => article.id).filter((id) => !new Set(scheduled).has(id));
  if (JSON.stringify(unscheduled) !== JSON.stringify(projection.unscheduledArticleIds ?? [])) errors.push('unscheduled article list mismatch');
  const activeBatches = (projection.batches ?? []).filter((batch) => batch.status === 'active');
  if (activeBatches.length > 1) errors.push('more than one batch is active');
  if (projection.activeBatchId && !(projection.batches ?? []).some((batch) => batch.id === projection.activeBatchId && batch.status === 'active')) {
    errors.push('active batch pointer mismatch');
  }

  const rejected = projection.rejectedArticles ?? [];
  if (rejected.length || (projection.candidateLedger ?? []).length) {
    errors.push('reader projection includes excluded articles or editorial candidates');
  }
  try { validateRelations({schemaVersion:'mkthot-content-relations-1', events:projection.events ?? []}, projection.articles); }
  catch(error) { errors.push(error.message); }

  if (projection.canonical?.knowledgeWritePerformed !== false) errors.push('knowledge write boundary changed');
  if (projection.canonical?.privateVisualUploadPerformed !== false) errors.push('private visual boundary changed');
  const projectedValueTypeCounts = projection.counts?.valueTypes ?? {};
  for (const valueType of new Set([...valueTypes, ...Object.keys(projectedValueTypeCounts)])) {
    const count = projectedValueTypeCounts[valueType];
    if (!valueTypes.has(valueType) || count !== (projection.articles ?? []).filter((article) => article.valueType === valueType).length) {
      errors.push(`${valueType} value type count mismatch`);
    }
  }
  if (projection.counts?.total !== (projection.articles ?? []).length) errors.push('counts.total does not match published articles');
  if (projection.canonical?.authority === 'MKTHOT app/content/research-cases') {
    for (const key of ['canonicalTotal', 'existingInterpretedItems']) {
      if (projection.counts?.[key] !== articleIds.size) errors.push('counts.' + key + ' does not match research cases');
    }
  }
  if (projection.counts?.rejectedTotal !== undefined && projection.counts.rejectedTotal !== rejected.length) errors.push('counts.rejectedTotal does not match the rejected pool');
  if (projection.counts?.candidateLedgerTotal !== undefined && projection.counts.candidateLedgerTotal !== (projection.candidateLedger ?? []).length) {
    errors.push('counts.candidateLedgerTotal does not match the ledger');
  }

  if (errors.length) throw new Error(errors.join('\n'));
  return {
    valid: true,
    articles: (projection.articles ?? []).length,
    rejectedArticles: rejected.length,
    candidateLedger: (projection.candidateLedger ?? []).length,
    batches: (projection.batches ?? []).length,
    uniqueArticleIds: articleIds.size,
    uniqueSourceUrls: sourceUrls.size,
    unscheduledArticles: unscheduled.length,
  };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const scriptRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
  const arguments_ = process.argv.slice(2);
  const path = resolve(arguments_.find(argument => !argument.startsWith('--')) ?? resolve(scriptRoot, 'public/data/site-projection.json'));
  const projection = JSON.parse(await readFile(path, 'utf8'));
  const contract = JSON.parse(await readFile(resolve(scriptRoot, '../app/config/learning-model.v1.json'), 'utf8'));
  try {
    const result = validateProjection(projection, contract);
    const contentRoot = resolve(process.env.MKTHOT_CONTENT_DIR ?? resolve(scriptRoot, '../app/content'));
    if (projection.canonical?.authority === 'MKTHOT app/content/research-cases') {
      const index = JSON.parse(await readFile(resolve(contentRoot, 'research-cases/index.json'), 'utf8'));
      const dossiers = await readOrderedDossiers(contentRoot, index);
      const articles = new Map(projection.articles.map(article => [article.id, article]));
      const projectedOrder = projection.articles.map(article => article.id);
      const expectedOrder = dossiers.map(({ dossier }) => dossier.id);
      if (!isDeepStrictEqual(projectedOrder, expectedOrder)) throw new Error('projected research case order or count differs from index.json');
      for (const { dossier } of dossiers) {
        const expected = dossier.visualReferences?.map(ref => publicResearchVisual(ref, dossier.id));
        const article = articles.get(dossier.id);
        if (!article || !isDeepStrictEqual(article.visualReferences, expected)) {
          throw new Error(dossier.id + ' projected visual order differs from the research case');
        }
        const expectedRepresentative = dossier.webEdition.representativeAsset
          ? dossier.visualReferences.findIndex(reference => reference.asset === dossier.webEdition.representativeAsset)
          : null;
        const expectedEdition = { body: dossier.webEdition.body, representativeVisualIndex: expectedRepresentative };
        if (article.title !== dossier.title || article.revision !== dossier.revision || article.contentHash !== dossier.contentHash
          || article.valueType !== dossier.valueType || article.value !== `研究中心问题：${dossier.question}`
          || !isDeepStrictEqual(article.webEdition, expectedEdition)
          || !isDeepStrictEqual(article.body, webParagraphs(expectedEdition, dossier.id))) {
          throw new Error(dossier.id + ' projected title/body/valueType/revision/hash differs from the research case');
        }
      }
    }
    if (arguments_.includes('--scan-public-artifacts')) {
      const publicRoots = process.env.MKTHOT_PUBLIC_SCAN_ROOTS
        ? process.env.MKTHOT_PUBLIC_SCAN_ROOTS.split(':').filter(Boolean).map(value => resolve(value))
        : [resolve(scriptRoot, 'public'), resolve(scriptRoot, 'dist')];
      await assertNoLocalStudyArtifacts({ contentRoot, publicRoots });
      result.publicArtifacts = 'local-study-free';
    }
    console.log(JSON.stringify({ ...result, path }, null, 2));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
