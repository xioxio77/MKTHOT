import { createHash } from 'node:crypto';
import { constants } from 'node:fs';
import { open, readFile, writeFile, mkdir, readdir, unlink, lstat, rename } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { projectDigest } from './digest-contract.mjs';
import { articleIdentity, assertUniqueArticleIdentities } from './article-identity.mjs';
import { validateResearchFields, validateRelations } from './research-contract.mjs';
import { assertPublicPayload, publicResearchVisual, readOrderedDossiers, isPublicSourceUrl, researchDigestEntry, webParagraphs } from './validate-projection.mjs';
import { validateDeepReading } from './deep-reading-contract.mjs';
import { readingEdition, confirmedReadingEditions } from '../../app/scripts/publication-edition.mjs';
import { resolveBatchEntries, validateItemInsights } from '../../app/server/item-insights.mjs';
import { assertNotRetired, loadRetirementRegistry, retirementStats } from '../../app/scripts/retired-cases.mjs';

const projectRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
// Article sources stay owned by the MKTHOT main product; this site only projects them.
const contentDir = process.env.MKTHOT_CONTENT_DIR
  ?? resolve(projectRoot, '../app/content');
const producerRunsDir = process.env.MKTHOT_PRODUCER_RUNS_DIR
  ?? resolve(projectRoot, '../app/var/legacy-runs');
const canonicalOutput = resolve(projectRoot, 'public/data/site-projection.json');
const outputFile = resolve(process.env.MKTHOT_PROJECTION_FILE ?? canonicalOutput);
// Dry-run projections (including import-digest previews) cannot reconcile the live image directory.
const publicImagesDir = process.env.MKTHOT_PUBLIC_IMAGES_DIR ? resolve(process.env.MKTHOT_PUBLIC_IMAGES_DIR)
  : outputFile === canonicalOutput ? resolve(projectRoot, 'public/images') : null;

const readJson = async (path) => JSON.parse(await readFile(path, 'utf8'));
const consumerConfig = process.env.MKTHOT_CONSUMER_CONFIG ?? resolve(contentDir, '../config/daily-consumer.v1.json');
let consumer = null;
try { consumer = await readJson(consumerConfig); }
catch (error) { if (error.code !== 'ENOENT') throw error; }
const researchCaseRoot = resolve(contentDir, 'research-cases');
let researchIndex = null;
try { researchIndex = await readJson(resolve(researchCaseRoot, 'index.json')); }
catch (error) { if (error.code !== 'ENOENT' || consumer?.mode === 'v2-standalone') throw error; }
const sha256 = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const RASTER_EXTENSIONS = new Set(['.jpg', '.jpeg', '.png', '.webp']);
const rasterExtension = asset => asset.slice(asset.lastIndexOf('.')).toLowerCase();
const hasRasterSignature = (bytes, extension) => extension === '.png'
  ? bytes.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex'))
  : extension === '.jpg' || extension === '.jpeg'
    ? bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff
    : extension === '.webp'
      ? bytes.length >= 12 && bytes.subarray(0, 4).toString() === 'RIFF' && bytes.subarray(8, 12).toString() === 'WEBP'
      : false;
async function readRasterAsset(path, asset) {
  const extension = rasterExtension(asset);
  if (!RASTER_EXTENSIONS.has(extension)) throw new Error('unsupported public raster image: ' + asset);
  let handle;
  try {
    handle = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW);
    const stat = await handle.stat();
    if (!stat.isFile()) throw new Error('material is not a regular file: ' + asset);
    const bytes = await handle.readFile();
    if (!hasRasterSignature(bytes, extension)) throw new Error('material bytes do not match raster extension: ' + asset);
    return bytes;
  } catch (error) {
    if (error.code === 'ELOOP') throw new Error('material must not be a symbolic link: ' + asset);
    throw error;
  } finally {
    await handle?.close();
  }
}
const VALUE_TYPES = new Set(['interesting-case', 'learnable-play', 'recordable-error', 'noteworthy-trend']);
const isPublishable = (item) => ['keep', 'ready'].includes(item.reviewDisposition?.status);

const [personal, insights, backfill] = researchIndex ? [
  { cases: [] },
  { generatedAt: researchIndex.edition, defaultBatchId: null, batches: [], insights: [] },
  { items: [] },
] : await Promise.all([
  readJson(resolve(contentDir, 'personal-mvp-case-content.v1.json')),
  readJson(resolve(contentDir, 'item-insights.v1.json')),
  readJson(resolve(contentDir, 'evaluation-backfill.v1.json')),
]);
const learningContract = await readJson(resolve(contentDir, '../config/learning-model.v1.json'));
let homeCuration = null;
try { homeCuration = await readJson(resolve(contentDir,'home-curation.v1.json')); }
catch(error) {if(error.code!=='ENOENT')throw error;}
if(homeCuration?.readingGuide)for(const item of [...personal.cases,...insights.insights,...backfill.items])validateDeepReading(item);
for (const item of [...personal.cases, ...insights.insights, ...backfill.items]) validateResearchFields(item, learningContract);
const researchFields = item => ({
  ...(item.learning ? { learning: item.learning } : {}),
  ...(item.timeline ? { timeline: item.timeline } : {}),
  ...(item.visualReferences ? { visualReferences: item.visualReferences } : {}),
});
if (!researchIndex) assertUniqueArticleIdentities({
  'personal-mvp-case-content.v1.json': personal,
  'item-insights.v1.json': insights,
  'evaluation-backfill.v1.json': backfill,
});
if (!researchIndex) validateItemInsights(insights);

const normalizeCategory = (value) => String(value || '营销策略').split(' · ')[0];

// 编辑归属决定校验强度：达标内容仍严格，落选池允许缺字段，只为保留可追溯记录。
const dispositionById = new Map([
  ...personal.cases.map(item=>[articleIdentity('personal-mvp-case-content.v1.json',item),item.reviewDisposition ?? null]),
  ...insights.insights.map(item=>[articleIdentity('item-insights.v1.json',item),item.reviewDisposition ?? null]),
  ...backfill.items.map(item=>[articleIdentity('evaluation-backfill.v1.json',item),item.reviewDisposition ?? null]),
]);
const isRejectedItem = (id) => {
  const disposition = dispositionById.get(id);
  return Boolean(disposition) && !['keep', 'ready'].includes(disposition.status);
};

const normalizeThemes = (themes, { category, cohort } = {}) => {
  const result = [...new Set((themes ?? []).filter(Boolean))];
  const add = (value) => { if (!result.includes(value)) result.push(value); };
  if (cohort === 'ai-native' || category === 'AI × 营销') add('AI × 营销');
  if (cohort === 'china' || String(category).startsWith('中国')) add('中国');
  if (cohort === 'global' || String(category).startsWith('全球')) add('全球');
  return result;
};

const CHANNEL_PREFIX_RE = /^(?:项目频道|文章频道)\s*-\s*/;
const VALID_PRECISIONS = new Set(['timestamp', 'day', 'month', 'year', 'range', 'unknown']);
const inferDatePrecision = (publishedAt, timeline, explicitPrecision) => {
  if (explicitPrecision && VALID_PRECISIONS.has(explicitPrecision)) return explicitPrecision;
  const occurredPrecision = timeline?.eventOccurredAt?.precision;
  const sourcePrecision = timeline?.sourcePublishedAt?.precision;
  if (occurredPrecision && VALID_PRECISIONS.has(occurredPrecision) && occurredPrecision !== 'unknown') return occurredPrecision;
  if (sourcePrecision && VALID_PRECISIONS.has(sourcePrecision)) return sourcePrecision;
  if (!publishedAt) return 'unknown';
  if (/^\d{4}-\d{2}-\d{2}T/.test(publishedAt)) return 'timestamp';
  if (/^\d{4}-\d{2}-\d{2}$/.test(publishedAt)) return 'day';
  if (/^\d{4}-\d{2}$/.test(publishedAt)) return 'month';
  if (/^\d{4}$/.test(publishedAt)) return 'year';
  return 'unknown';
};
const isCoarsePrecision = (precision) => Boolean(precision && precision !== 'day' && precision !== 'timestamp');

const finishArticle = (editorial, source, explicitPrecision = null) => {
  const datePrecision = inferDatePrecision(editorial.publishedAt, editorial.timeline, explicitPrecision);
  const nextEditorial = { ...editorial, datePrecision };
  if (!isRejectedItem(nextEditorial.id)) {
    if (CHANNEL_PREFIX_RE.test(nextEditorial.title || '')) {
      throw new Error(`${nextEditorial.id} title must strip channel prefix`);
    }
    if (isCoarsePrecision(datePrecision) && !nextEditorial.timeline) {
      throw new Error(`${nextEditorial.id} coarse-date (${datePrecision}) article requires structured timeline`);
    }
    if (['AI × 营销','中国案例','全球案例'].includes(nextEditorial.category)) throw new Error(`${nextEditorial.id} category must describe a marketing task`);
    if (!VALUE_TYPES.has(nextEditorial.valueType)) throw new Error(`${nextEditorial.id} missing valid valueType`);
    if (!Array.isArray(nextEditorial.themes) || nextEditorial.themes.length === 0) throw new Error(`${nextEditorial.id} missing themes`);
  }
  const contentHash = sha256(nextEditorial);
  return { ...nextEditorial, contentHash, source };
};

const DEFAULT_SUPPORT_FALLBACK = '原始出处记录案例动作与背景（具体支持项待人工拆解）';
const noteFallbackSupports = (note, fallback = DEFAULT_SUPPORT_FALLBACK) => {
  const clean = String(note ?? '').trim();
  return clean && clean.length <= 120 ? [clean] : [fallback];
};

const shortSourceExcerpt = (paragraphs, maxLength = 140) => {
  const paragraph = (Array.isArray(paragraphs) ? paragraphs : [paragraphs])
    .map((value) => String(value ?? '').replace(/\s+/g, ' ').trim())
    .find((value) => value.length >= 12);
  if (!paragraph) return [];
  return [paragraph.length > maxLength ? `${paragraph.slice(0, maxLength - 1)}…` : paragraph];
};

const normalizeReviewSource = (source, fallbackSupports = []) => {
  const url = source.url;
  return {
    publisher: source.publisher ?? new URL(url).hostname,
    title: source.title ?? source.label,
    url,
    type: source.type ?? 'source',
    note: source.note ?? '这条来源用于核对事件、机制或数据口径。',
    supports: source.supports?.length ? source.supports : fallbackSupports,
    excerpts: source.excerpts ?? [],
  };
};

const renderable = {
  case: (item) => item.analysisDepth === 'deep' && Boolean(item.deepDive)
    && (Array.isArray(item.body) || Array.isArray(item.articleNarrative) || (item.summary && item.actionMechanism))
    && Array.isArray(item.transferableInsights) && Array.isArray(item.limitations),
  insight: (item) => item.fetched === true && Array.isArray(item.body) && item.body.length > 0,
  backfill: (item) => (Array.isArray(item.body) || Array.isArray(item.facts)) && Array.isArray(item.sources),
};

const allCaseArticles = personal.cases.filter(renderable.case).map((item) => {
  const customNarrative = Array.isArray(item.articleNarrative) && item.articleNarrative.length >= 3 ? item.articleNarrative : null;
  const body = Array.isArray(item.body) && item.body.length >= 2 ? item.body : customNarrative ? customNarrative.slice(0, -1) : [item.summary, item.actionMechanism, item.effectEvidenceSummary].filter(Boolean);
  const value = item.value ?? (customNarrative ? customNarrative.at(-1) : item.transferableInsights.join(' '));
  const category = item.category ?? normalizeCategory(null, item.cohort);
  return finishArticle({
  id: articleIdentity('personal-mvp-case-content.v1.json', item),
  revision: item.revision ?? 'case-2026-09-01-r5',
  valueType: item.valueType,
  themes: normalizeThemes(item.themes, { category, cohort: item.cohort }),
  category,
  title: item.displayTitle ?? item.title,
  publishedAt: item.occurredAt,
  dateKind: 'occurred',
  whyWorth: body[0],
  body,
  value,
  boundary: item.boundary ?? item.limitations.join(' '),
  detailSections: item.reviewDetailSections ?? [],
  sources: (item.reviewSources ?? item.sourceRelationships).map((source) => normalizeReviewSource(source, source.note ? [source.note] : [])),
  evidenceLabel: item.effectEvidenceStatus === 'independent-directional' ? '独立方向性证据' : '来源边界已标注',
  qualityTier: 'deep-reviewed',
  ...researchFields(item),
  }, { asset: 'personal-mvp-case-content.v1.json', itemId: item.id, analysisDepth: item.analysisDepth }, item.datePrecision ?? null);
});

const allInsightArticles = insights.insights.filter(renderable.insight).map((item) => {
  const supportingSources = (item.supportingSources ?? []).map(({ publisher, title, url, type, note }) => ({
    publisher,
    title,
    url,
    type,
    note: '这条补充来源用于交叉核对下面的具体事实。',
    supports: noteFallbackSupports(note, '补充来源核对项（待拆解）'),
    excerpts: [],
  }));
  const publishedAt = item.sourcePublishedAt ?? item.collectedAt ?? item.interpretedAt ?? null;
  const dateKind = item.sourcePublishedAt ? 'source-published' : item.collectedAt ? 'collected' : item.interpretedAt ? 'interpreted' : null;
  const category = item.category ?? normalizeCategory(item.tag);
  return finishArticle({
    id: articleIdentity('item-insights.v1.json', item),
    revision: item.revision ?? 'insight-2026-09-01-r5',
    valueType: item.valueType,
    themes: normalizeThemes(item.themes, { category }),
    category,
    title: item.displayTitle ?? item.title,
    publishedAt,
    dateKind,
    whyWorth: item.body[0],
    body: item.body,
    value: item.value,
    boundary: item.boundary,
    detailSections: item.reviewDetailSections ?? [],
    sources: item.reviewSources?.length ? item.reviewSources.map((source) => normalizeReviewSource(source)) : [{
      publisher: new URL(item.url).hostname,
      title: item.title,
      url: item.url,
      type: 'source',
      note: '本页只公开解读与核对关系，不转载本机保存的完整原文。',
      supports: [DEFAULT_SUPPORT_FALLBACK],
      excerpts: shortSourceExcerpt(item.originalText),
    }, ...supportingSources],
    evidenceLabel: '来源边界已标注',
    qualityTier: item.qualityTier ?? 'hermes-reviewed',
    ...researchFields(item),
  }, {
    asset: 'item-insights.v1.json',
    itemId: item.url,
    ...(item.equivalentUrls?.length ? {aliases:item.equivalentUrls} : {}),
    collectedAt: item.collectedAt ?? null,
    collectionRunId: item.collectionRunId ?? null,
  });
});

const allBackfillArticles = backfill.items.filter(renderable.backfill).map((item) => {
  const body = item.body ?? [item.facts[0] ?? item.whyWorth, item.interpretation].filter(Boolean);
  const value = item.value ?? item.mechanisms.join(' ');
  const boundary = item.boundary ?? item.limitations.join(' ');
  const category = item.category;
  return finishArticle({
    id: articleIdentity('evaluation-backfill.v1.json', item),
    revision: item.revision ?? 'backfill-2026-09-01-r5',
    valueType: item.valueType,
    themes: normalizeThemes(item.themes, { category }),
    category,
  title: item.displayTitle ?? item.title,
  publishedAt: item.publishedAt,
  dateKind: 'source-published',
  whyWorth: body[0],
  body,
  value,
  boundary,
  detailSections: item.reviewDetailSections ?? [],
  sources: (item.reviewSources ?? item.sources).map((source) => normalizeReviewSource(source, noteFallbackSupports(source.note, '历史研究出处记录（待拆解具体支持项）'))),
  evidenceLabel: item.sources.every((source) => source.type === 'primary') ? '官方一手来源' : '来源边界已标注',
  qualityTier: 'source-reviewed',
  ...researchFields(item),
  }, { asset: 'evaluation-backfill.v1.json', itemId: item.id });
});

// 达标池与编辑落选池共用同一套映射，落选原因挂在哈希之外的字段上。
function splitPool(list) {
  const accepted = [];
  const rejected = [];
  for (const article of list) {
    const disposition = dispositionById.get(article.id) ?? null;
    if (['keep', 'ready'].includes(disposition?.status)) {
      accepted.push(article);
    } else {
      rejected.push({
        ...article,
        editorialStatus: disposition?.status ?? 'unreviewed',
        editorialReason: disposition?.reason ?? '',
        editorialBasis: disposition?.basis ?? '',
        reviewedAt: disposition?.reviewedAt ?? null,
      });
    }
  }
  return { accepted, rejected };
}

const { accepted: caseArticles, rejected: rejectedCases } = splitPool(allCaseArticles);
const { accepted: insightArticles, rejected: rejectedInsights } = splitPool(allInsightArticles);
const { accepted: backfillArticles, rejected: rejectedBackfill } = splitPool(allBackfillArticles);
const historicalArticles = [...rejectedInsights, ...rejectedCases, ...rejectedBackfill];

const appConfigRoot = resolve(contentDir, '..');
const retirementRegistry = await loadRetirementRegistry(appConfigRoot);
let purgedFile = null;
try { purgedFile = await readJson(resolve(appConfigRoot, 'config/purged-selection-hashes.v1.json')); }
catch (error) { if (error.code !== 'ENOENT') throw error; }
for (const article of [...caseArticles, ...insightArticles, ...backfillArticles]) {
  assertNotRetired(retirementRegistry, {
    articleId: article.id,
    eventId: article.eventId ?? null,
    canonicalUrl: /^https?:\/\//i.test(article.source?.itemId ?? '') ? article.source.itemId : null,
    aliases: article.source?.aliases,
    sources: article.sources,
    contentHash: article.contentHash,
  }, { channel: 'projection' });
}

// 落选条目里结构不足以成文的，只报数量，不伪装成文章。
const rejectedSourceCount = [...personal.cases, ...insights.insights, ...backfill.items]
  .filter((item) => item.reviewDisposition && !['keep', 'ready'].includes(item.reviewDisposition.status))
  .length;
const unrenderableRejected = Math.max(rejectedSourceCount - historicalArticles.length, 0);

const todayIds = [
  'cn-2024-miniso-chiikawa-shanghai-popup',
  'global-2024-cerave-michael-cerave',
  'global-2024-heineken-boring-phone',
  'global-2025-vaseline-verified',
  'ai-native-snickers-mourinho-own-goal-2024',
  'ai-native-klarna-marketing-ai-factory-2024',
  'cn-2025-unionpay-poetry-pos',
  'cn-2025-jd-ikea-not-here',
  'global-2025-duolingo-dead-duo',
  'global-2025-lego-f1-driver-parade',
  'ai-native-2025-hm-digital-twins',
  'ai-native-2025-mcdonalds-nl-ai-christmas',
  'bilibili-ai-creation-open-2026',
];

const todaySet = new Set(todayIds);
const orderedCases = [
  ...todayIds.map((id) => caseArticles.find((article) => article.id === id)),
  ...caseArticles.filter((article) => !todaySet.has(article.id)),
].filter(Boolean);
const dailyInsightBatches = insights.batches
  .filter((batch) => batch.id.startsWith('daily-'))
  .sort((a, b) => b.asOf.localeCompare(a.asOf));
const defaultInsightBatch = insights.batches.find((batch) => batch.id === insights.defaultBatchId);
const idsInBatch = batch => resolveBatchEntries(insights,batch).map(item=>articleIdentity('item-insights.v1.json',item));
const priorityInsightBatchIds = dailyInsightBatches.length
  ? dailyInsightBatches.flatMap(idsInBatch) : (defaultInsightBatch ? idsInBatch(defaultInsightBatch) : []);
const insightById = new Map(insightArticles.map((article) => [article.id, article]));
const priorityInsights = priorityInsightBatchIds.map(id => insightById.get(id)).filter(Boolean);
const priorityInsightIds = new Set(priorityInsights.map(article => article.id));
const articles = [
  ...priorityInsights,
  ...orderedCases,
  ...insightArticles.filter((article) => !priorityInsightIds.has(article.id)),
  ...backfillArticles,
];
let digestDocument = { schemaVersion: 'mkthot-digest-issues-1', issues: [] };
try { digestDocument = await readJson(resolve(contentDir, 'digest-issues.v1.json')); }
catch (error) { if (error.code !== 'ENOENT') throw error; }
const rejectedIds = new Set(historicalArticles.map(a => a.id));
const rejectedUrls = new Set(historicalArticles.flatMap(a => a.sources.filter(s => s.type !== 'comparison').map(s => s.url)));
const digestIssues = projectDigest(digestDocument, { articles, rejectedIds, rejectedUrls, retirementRegistry });
const known = new Set(articles.map(a => a.id));
for (const issue of digestIssues) for (const entry of issue.entries) {
  if (!known.has(entry.id)) { articles.push(entry); known.add(entry.id); }
}
const availableArticleIds = new Set(articles.map((article) => article.id));
let readingGuide = null;
try {
  const configured = homeCuration?.readingGuide;
  if (configured) {
    const seen = new Set();
    for (const path of configured.paths ?? []) {
      if (!/^[a-z0-9-]+$/.test(path.id) || seen.has(path.id) || !path.title || !Array.isArray(path.intro) || !Array.isArray(path.comparisons)) throw new Error('invalid reading path');
      seen.add(path.id);
    }
    readingGuide = { title: configured.title, featuredIds: configured.featuredIds.filter(id => availableArticleIds.has(id)),
      paths: configured.paths.map(path => ({...path, comparisons:path.comparisons.filter(item=>availableArticleIds.has(item.articleId))})).filter(path=>path.comparisons.length>=2) };
  }
} catch(error) { if(error.code!=='ENOENT') throw error; }
// Capture a receipt-derived reading view only when content is explicitly projected.
// Recording a successful receipt does not mutate public inputs or force another deployment.
let publicationState = null;
try { publicationState = (await readJson(resolve(contentDir, '../var/daily-consumption/latest.json'))).publication ?? null; }
catch(error) { if(error.code !== 'ENOENT') throw error; }
function projectedReadingEditions(articles) {
  const current = readingEdition(articles, publicationState);
  const editions = [current, ...confirmedReadingEditions(articles, publicationState)]
    .filter((edition, index, list) => edition.id && edition.articleIds.length && list.findIndex(item => item.id === edition.id) === index);
  return { readingEdition: current, readingEditions: editions };
}
let relations = { schemaVersion: 'mkthot-content-relations-1', events: [] };
try { relations = await readJson(resolve(contentDir, 'content-relations.v1.json')); }
catch (error) { if (error.code !== 'ENOENT') throw error; }
validateRelations(relations, [...articles, ...historicalArticles]);
const readingEvents = relations.events
  .map(event => ({ ...event, members: event.members.filter(member => availableArticleIds.has(member.articleId)) }))
  .filter(event => event.members.length);
const batches = insights.batches.map((batch, index) => ({
  id: batch.id, day: index + 1, scheduledFor: batch.asOf,
  status: batch.id === insights.defaultBatchId ? 'active' : 'prepared',
  articleIds: idsInBatch(batch).filter(id => availableArticleIds.has(id)),
}));
const activeBatchId = batches.some(batch => batch.status === 'active') ? insights.defaultBatchId : null;
const scheduledArticleIds = new Set(batches.flatMap(batch => batch.articleIds));
const unscheduledArticleIds = articles.filter(article => !scheduledArticleIds.has(article.id)).map(article => article.id);

// Day coverage includes real zero-selection runs, not only nonempty content batches.
const runDays = researchIndex ? [] : (await readdir(producerRunsDir, { withFileTypes: true }))
  .filter(entry => entry.isDirectory() && /^\d{4}-\d{2}-\d{2}$/.test(entry.name))
  .map(entry => entry.name).sort((a,b) => b.localeCompare(a));
const dailyRuns = [];
for (const day of runDays) {
  try {
    const run = await readJson(resolve(producerRunsDir, day, 'daily-run.json'));
    if (run.targetDay === day && ['READY','PARTIAL'].includes(run.status)) dailyRuns.push(run);
  } catch (error) { if (error.code !== 'ENOENT') throw error; }
}
const coveredDays = dailyRuns.map(run => run.targetDay).sort();
const lastRun = dailyRuns[0];
const latestDailyRun = lastRun ? {
  targetDay: lastRun.targetDay,
  status: lastRun.status,
  selected: lastRun.decisions.selected.length,
  editorialSelected: lastRun.decisions.routed?.length ?? 0,
} : null;

// The three-day cadence lives in the main product config and is the only schedule authority.
const schedule = !researchIndex && consumer?.schedule?.anchorDay ? consumer.schedule : null;

let projection = {
  schemaVersion: '1.4',
  generatedAt: insights.generatedAt,
  canonical: {
    authority: 'MKTHOT app/content',
    relation: 'one-way-controlled-projection',
    knowledgeWritePerformed: false,
    privateVisualUploadPerformed: false,
  },
  activeBatchId,
  readingGuide,
  digestIssues,
  ...projectedReadingEditions(articles),
  counts: {
    total: articles.length,
    canonicalTotal: personal.cases.length + insights.insights.length + backfill.items.length + articles.filter(a => a.readingForm === 'digest').length,
    existingPrivateCases: caseArticles.length,
    existingInterpretedItems: insightArticles.length,
    sixMonthBackfill: backfillArticles.length,
    heldAtSource: [
      ...personal.cases,
      ...insights.insights,
      ...backfill.items,
    ].filter((item) => item.reviewDisposition?.status === 'hold').length,
    unavailableAtSource: insights.insights.filter((item) => item.fetched !== true).length,
    valueTypes: Object.fromEntries([...VALUE_TYPES].map((valueType) => [valueType, articles.filter((item) => item.valueType === valueType).length])),
    rejectedTotal: 0,
    sourceOnlyTotal: historicalArticles.length,
    unrenderableRejected,
    retirement: retirementStats(retirementRegistry, { purgedFile }),
    candidateLedgerTotal: 0,
    candidateRejectedTotal: 0,
  },
  batches,
  latestDailyRun,
  coveredDays,
  schedule,
  learningTasks: learningContract.tasks,
  events: readingEvents.map(({id, title, occurredAt, basis, members, evidenceUrls, reviewHistory}) => ({id, title, occurredAt, basis, members, evidenceUrls,
    ...(reviewHistory ? {reviewHistory:reviewHistory.map(({date,decision,reason,sourceUrl}) => ({date,decision,reason,sourceUrl}))} : {})})),
  partialDayRuns: [],
  unscheduledArticleIds,
  articles,
  rejectedArticles: [],
  candidateLedger: [],
};

// Only reviewed cases listed in the index become public. Leads stay in the local workbench.
const officialMediaCopies = new Map();
const localStudyHashes = new Set();
if (researchIndex) {
const publicSource = source => isPublicSourceUrl(source.url) ? {
  publisher: source.publisher,
  title: source.title,
  url: source.url,
  type: 'research-source',
} : null;
async function publicVisualReferences(references, id) {
  if (references === undefined) return undefined;
  if (!Array.isArray(references)) throw new Error(id + ' invalid visualReferences');
  const projected = [];
  for (const ref of references) {
    const { asset, sha256: expectedHash, displayRights } = ref;
    if (!['official-media', 'local-study'].includes(displayRights)) throw new Error(id + ' invalid displayRights: ' + displayRights);
    if (displayRights === 'official-media') {
      if (typeof asset !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(asset)
        || typeof expectedHash !== 'string' || !/^[a-f0-9]{64}$/.test(expectedHash)) {
        throw new Error(id + ' invalid official-media asset');
      }
      const source = resolve(researchCaseRoot, 'materials', asset);
      const bytes = await readRasterAsset(source, asset);
      const actualHash = createHash('sha256').update(bytes).digest('hex');
      if (actualHash !== expectedHash) throw new Error(id + ' official-media checksum mismatch: ' + asset);
      if (localStudyHashes.has(actualHash)) throw new Error(id + ' material bytes are also registered as local-study: ' + asset);
      const prior = officialMediaCopies.get(asset);
      if (prior && prior.hash !== actualHash) throw new Error('conflicting official-media public filename: ' + asset);
      officialMediaCopies.set(asset, { bytes, hash: actualHash });
    }
    projected.push(publicResearchVisual(ref, id));
  }
  return projected;
}
const researchArticles = [];
const researchDossiers = await readOrderedDossiers(contentDir, researchIndex);
for (const { dossier } of researchDossiers) {
  for (const reference of dossier.visualReferences ?? []) {
    if (reference.displayRights !== 'local-study') continue;
    if (typeof reference.asset !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(reference.asset)
      || typeof reference.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(reference.sha256)) {
      throw new Error(dossier.id + ' invalid local-study asset');
    }
    const strictLocal = process.env.MKTHOT_STRICT_LOCAL_MEDIA === '1';
    try {
      const bytes = await readRasterAsset(resolve(researchCaseRoot, 'materials', reference.asset), reference.asset);
      const actualHash = createHash('sha256').update(bytes).digest('hex');
      if (actualHash !== reference.sha256) throw new Error(dossier.id + ' local-study checksum mismatch: ' + reference.asset);
      localStudyHashes.add(actualHash);
    } catch (error) {
      if (error.code === 'ENOENT' && !strictLocal) {
        localStudyHashes.add(reference.sha256);
      } else {
        throw error;
      }
    }
  }
}
for (const { entry, dossier } of researchDossiers) {
  const dossierHash = dossier.contentHash;
  const sources = dossier.sources.map(publicSource).filter(Boolean);
  if (!sources.length) throw new Error(`research case has no public source: ${entry.id}`);
  const refs = dossier.visualReferences ?? [];
  assertNotRetired(retirementRegistry, {
    articleId: dossier.id,
    contentHash: dossierHash,
    sources: [...sources, ...refs.flatMap(ref => [ref.url, ref.sourcePageUrl])],
  }, { channel: 'projection' });
  const edition = dossier.webEdition;
  const representativeVisualIndex = edition?.representativeAsset
    ? refs.findIndex(reference => reference.asset === edition.representativeAsset)
    : null;
  if (representativeVisualIndex === -1) throw new Error(dossier.id + ' webEdition.representativeAsset must match a visualReferences asset');
  const paragraphs = dossier.sections.flatMap(section => section.paragraphs ?? []);
  for (const text of [edition?.body, dossier.evidenceBoundary, ...paragraphs]) {
    for (const [, digits] of String(text ?? '').matchAll(/\[\s*图\s*(\d+)\s*\]/g)) {
      if (Number(digits) < 1 || Number(digits) > refs.length) {
        throw new Error(`${dossier.id} [ 图 ${digits} ] outside visualReferences (count: ${refs.length})`);
      }
    }
  }
  const visualReferences = await publicVisualReferences(dossier.visualReferences, dossier.id);
  const webEdition = {
    representativeVisualIndex,
    body: edition.body,
  };
  const body = webParagraphs(webEdition, dossier.id);
  const boundary = dossier.evidenceBoundary;
  const themes = dossier.themes;
  const researchArticle = {
    id: dossier.id,
    revision: dossier.revision,
    contentHash: dossierHash,
    valueType: dossier.valueType,
    themes,
    category: '品牌创意与用户体验',
    title: dossier.title,
    publishedAt: null,
    dateKind: null,
    datePrecision: 'unknown',
    whyWorth: dossier.dek,
    body,
    value: `研究中心问题：${dossier.question}`,
    boundary,
    detailSections: [],
    sources,
    evidenceLabel: '原作与公开来源',
    qualityTier: 'deep-reviewed',
    timeline: {
      eventOccurredAt: { value: null, precision: 'unknown', basis: 'dossier 未提供可统一投影的事件日期' },
      sourcePublishedAt: { value: null, precision: 'unknown', basis: '各来源日期保留在原作页面' },
      collectedAt: { value: researchIndex.edition, precision: 'day', basis: '研究 dossier 版本日期' },
      editorialPublishedAt: { value: researchIndex.edition, precision: 'day', basis: '公开概括生成日期' },
    },
    webEdition,
    ...(visualReferences ? { visualReferences } : {}),
    source: { kind: 'research-case', itemId: sources[0].url, analysisDepth: 'deep' },
  };
  researchArticles.push(researchArticle);
}
const publicDigestEntries = researchArticles.map(researchDigestEntry);
const researchIds = researchArticles.map(article => article.id);
const researchBatch = {
  id: `research-${researchIndex.edition}`,
  day: 1,
  scheduledFor: researchIndex.edition,
  status: 'active',
  articleIds: researchIds,
};
projection = {
  schemaVersion: '1.4',
  generatedAt: `${researchIndex.edition}T00:00:00+08:00`,
  canonical: {
    authority: 'MKTHOT app/content/research-cases',
    relation: 'one-way-public-summary-projection',
    knowledgeWritePerformed: false,
    privateVisualUploadPerformed: false,
  },
  activeBatchId: researchBatch.id,
  readingGuide: null,
  digestIssues: [{
    id: `research-${researchIndex.edition}`,
    title: `${researchArticles.length} 案深研`,
    kind: 'retrospective',
    publishedAt: researchIndex.edition,
    coverage: { from: researchIndex.edition, to: researchIndex.edition },
    entries: publicDigestEntries,
  }],
  ...projectedReadingEditions(researchArticles),
  counts: {
    total: researchArticles.length,
    canonicalTotal: researchArticles.length,
    existingPrivateCases: 0,
    existingInterpretedItems: researchArticles.length,
    sixMonthBackfill: 0,
    heldAtSource: 0,
    unavailableAtSource: 0,
    valueTypes: Object.fromEntries([...VALUE_TYPES].map(valueType => [valueType, researchArticles.filter(article => article.valueType === valueType).length])),
    rejectedTotal: 0,
    sourceOnlyTotal: 0,
    unrenderableRejected: 0,
    retirement: retirementStats(retirementRegistry, { purgedFile }),
    candidateLedgerTotal: 0,
    candidateRejectedTotal: 0,
  },
  batches: [researchBatch],
  latestDailyRun: null,
  coveredDays: [],
  schedule: null,
  learningTasks: [],
  events: [],
  partialDayRuns: [],
  unscheduledArticleIds: [],
  articles: researchArticles,
  rejectedArticles: [],
  candidateLedger: [],
};
}

assertPublicPayload(projection);
if (researchIndex && publicImagesDir) {
  await mkdir(publicImagesDir, { recursive: true });
  const dir = await lstat(publicImagesDir);
  if (!dir.isDirectory() || dir.isSymbolicLink()) throw new Error('public images path must be a regular directory');
  const existing = await readdir(publicImagesDir, { withFileTypes: true });
  for (const entry of existing) {
    if (!entry.isFile() || entry.isSymbolicLink()) throw new Error('public images directory contains a non-regular entry: ' + entry.name);
  }
  for (const [asset, { bytes }] of officialMediaCopies) {
    const path = resolve(publicImagesDir, asset);
    // Replace the directory entry, never truncate a possible hard link to an original.
    const temp = path + '.' + process.pid + '.tmp';
    await writeFile(temp, bytes, { flag: 'wx' });
    try { await rename(temp, path); }
    finally { await unlink(temp).catch(error => { if (error.code !== 'ENOENT') throw error; }); }
  }
  for (const entry of existing) {
    if (!officialMediaCopies.has(entry.name)) await unlink(resolve(publicImagesDir, entry.name));
  }
}
await mkdir(dirname(outputFile), { recursive: true });
await writeFile(outputFile, `${JSON.stringify(projection, null, 2)}\n`);
console.log(JSON.stringify({
  output: outputFile,
  counts: projection.counts,
  latestDailyRun: projection.latestDailyRun,
  schedule: projection.schedule,
  coveredDays: projection.coveredDays.slice(-6),
  batches: projection.batches.length,
  rejectedArticles: projection.rejectedArticles.length,
  candidateLedger: projection.candidateLedger.length,
}, null, 2));
