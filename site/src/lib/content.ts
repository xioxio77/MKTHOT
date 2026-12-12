import { downloadProjection } from './content-download';

export type Source = {
  publisher: string;
  title: string;
  url: string;
  type: string;
};

export type DetailSection = {
  title: string;
  paragraphs?: string[];
  items?: string[];
};

export type DateFact = { value: string | null; precision: 'timestamp' | 'day' | 'month' | 'range' | 'unknown'; basis: string; end?: string };
export type Timeline = Record<'eventOccurredAt' | 'sourcePublishedAt' | 'collectedAt' | 'editorialPublishedAt', DateFact>;
export type LearningTask = { id: string; label: string; aliases: string[] };
export type ContentEvent = { id: string; title: string; occurredAt: DateFact; basis: string; members: { articleId: string; role: string }[]; evidenceUrls: string[]; reviewHistory?: {date:string;decision:string;reason:string;sourceUrl:string}[] };

export const VALUE_TYPE_LABELS = {
  'interesting-case': '值得积累的案例',
  'learnable-play': '值得学习的思路',
  'recordable-error': '值得记录的错误',
  'noteworthy-trend': '值得关注的趋势',
} as const;

export type ValueType = keyof typeof VALUE_TYPE_LABELS;
export const VALUE_TYPES = Object.keys(VALUE_TYPE_LABELS) as ValueType[];

export const EDITORIAL_STATUS_LABELS: Record<string, string> = {
  'reject-value': '不保留',
  'reject-evidence': '不保留',
  'reject-visual': '不保留',
  'reject-source': '不保留',
  hold: '编辑暂缓',
  unreviewed: '未经编辑复审',
};

export function editorialStatusLabel(status?: string | null) {
  if (!status) return '编辑落选';
  return EDITORIAL_STATUS_LABELS[status] ?? `编辑落选 · ${status}`;
}

export type RejectedArticle = Article & {
  editorialStatus: string;
  editorialReason: string;
  editorialBasis: string;
  reviewedAt: string | null;
};

export type CandidateEntry = {
  day: string;
  kind: 'accepted' | 'rejected';
  url: string | null;
  title: string;
  decision: string;
  reason: string;
  valueType: string | null;
};

export type Article = {
  id: string;
  revision: string;
  contentHash: string;
  valueType: ValueType;
  themes: string[];
  category: string;
  title: string;
  publishedAt: string | null;
  dateKind: 'source-published' | 'collected' | 'interpreted' | 'occurred' | null;
  datePrecision?: 'timestamp' | 'day' | 'month' | 'year' | 'range' | 'unknown';
  whyWorth: string;
  body: string[];
  value: string;
  boundary: string;
  detailSections: DetailSection[];
  sources: Source[];
  evidenceLabel: string;
  qualityTier: 'deep-reviewed' | 'hermes-reviewed' | 'source-reviewed';
  learning?: { primaryTask: string; question: string; mechanisms: string[]; researchTrack: string; readingForm: string };
  timeline?: Timeline;
  webEdition?: {
    body: string;
    representativeVisualIndex: number | null;
  };
  visualReferences?: {
    label: string;
    url?: string;
    sourcePageUrl?: string;
    publicImageUrl?: string;
    observation: string;
    observedAt: string;
    displayRights: 'official-media' | 'local-study' | 'source-link-only';
  }[];
  source?: { kind?: 'research-case'; asset?: string; itemId?: string | number; analysisDepth?: string; aliases?:string[] };
};

export type Batch = {
  id: string;
  day: number;
  scheduledFor: string;
  status: 'active' | 'prepared';
  articleIds: string[];
};

export type Schedule = {
  timezone: string;
  anchorDay: string;
  intervalDays: number;
  hour: number;
};

export type DailyRun = { targetDay: string; status: string; selected: number } | null;
export type ReadingEdition = {id:string|null;kind:'planned-additions'|'confirmed-additions'|'baseline-unknown';articleIds:string[];publishedAt:string|null};
export type ReadingPath = {id:string;title:string;intro:string[];comparisons:{articleId:string;note:string}[]};
export type DigestIssue = {
  id: string;
  title: string;
  kind: 'retrospective' | 'daily';
  publishedAt: string;
  coverage: { from: string; to: string };
  entries: Article[];
};

export type Projection = {
  schemaVersion: string;
  generatedAt: string;
  activeBatchId: string | null;
  counts: {
    total: number;
    canonicalTotal: number;
    heldAtSource: number;
    unavailableAtSource: number;
    valueTypes: Record<string, number>;
    rejectedTotal?: number;
    unrenderableRejected?: number;
    candidateLedgerTotal?: number;
    candidateRejectedTotal?: number;
  };
  batches: Batch[];
  latestDailyRun: DailyRun;
  coveredDays: string[];
  schedule: Schedule | null;
  articles: Article[];
  rejectedArticles?: RejectedArticle[];
  candidateLedger?: CandidateEntry[];
  learningTasks?: LearningTask[];
  events?: ContentEvent[];
  readingEdition?: ReadingEdition;
  readingEditions?: ReadingEdition[];
  readingGuide?: {title:string;featuredIds:string[];paths:ReadingPath[]} | null;
  digestIssues?: DigestIssue[];
};

export type SiteData = Projection & {
  articleById: Map<string, Article>;
  rejectedById: Map<string, RejectedArticle>;
  contentById: Map<string, Article | RejectedArticle>;
  articleIdBySourceUrl: Map<string, string>;
  articleIdsBySourceUrl: Map<string, string[]>;
  rejectedArticles: RejectedArticle[];
  candidateLedger: CandidateEntry[];
  activeBatch: Batch;
  activeArticles: Article[];
  reviewArticles: Article[];
};

const emptyBatch: Batch = { id: '', day: 0, scheduledFor: '', status: 'prepared', articleIds: [] };

export function buildSiteData(projection: Projection): SiteData {
  const articleById = new Map(projection.articles.map((article) => [article.id, article]));
  // Public reading only exposes admitted articles. Editorial history stays in the source library.
  const rejectedArticles: RejectedArticle[] = [];
  const candidateLedger: CandidateEntry[] = [];
  const rejectedById = new Map<string, RejectedArticle>();
  const contentById = new Map<string, Article | RejectedArticle>(articleById);
  const activeBatch = projection.batches.find((batch) => batch.id === projection.activeBatchId) ?? emptyBatch;
  const recentIds = projection.readingEdition && projection.readingEdition.kind !== 'baseline-unknown'
    ? projection.readingEdition.articleIds : activeBatch.articleIds;
  const recentIdSet = new Set(recentIds);
  const activeArticles = (projection.readingEdition && projection.readingEdition.kind !== 'baseline-unknown'
    ? projection.articles.filter(article => recentIdSet.has(article.id)).map(article => article.id)
    : recentIds)
    .map((id) => articleById.get(id))
    .filter((article): article is Article => Boolean(article));
  const activeIds = new Set(activeArticles.map((article) => article.id));
  const reviewArticles = [...activeArticles, ...projection.articles.filter((article) => !activeIds.has(article.id))];
  const articleIdBySourceUrl = new Map<string, string>();
  const articleIdsBySourceUrl = new Map<string, string[]>();
  for (const article of projection.articles) {
    const urls = [String(article.source?.itemId ?? ''), ...(article.source?.aliases ?? []), ...article.sources.map((source) => source.url ?? '')];
    for (const url of urls) {
      const key = url.trim().replace(/\/$/, '');
      if (key) {const ids=articleIdsBySourceUrl.get(key)??[];if(!ids.includes(article.id))ids.push(article.id);articleIdsBySourceUrl.set(key,ids);}
    }
  }
  for(const [url,ids] of articleIdsBySourceUrl) if(ids.length===1)articleIdBySourceUrl.set(url,ids[0]);
  return {
    ...projection,
    rejectedArticles,
    candidateLedger,
    articleById,
    rejectedById,
    contentById,
    articleIdBySourceUrl,
    articleIdsBySourceUrl,
    activeBatch,
    activeArticles,
    reviewArticles,
  };
}

export async function fetchSiteData(options: {signal?: AbortSignal; onRetry?: () => void} = {}): Promise<SiteData> {
  return buildSiteData(await downloadProjection(options));
}

export function formatDate(value: string) {
  const [year, month, day] = value.slice(0, 10).split('-');
  return `${year} 年 ${Number(month)} 月 ${Number(day)} 日`;
}

export function formatDateFact(fact: DateFact) {
  if (!fact.value || fact.precision === 'unknown') return '尚未确认';
  if (fact.precision === 'month') return `${fact.value.slice(0,4)} 年 ${Number(fact.value.slice(5,7))} 月`;
  if (fact.precision === 'range') return `${formatDate(fact.value)}—${formatDate(fact.end!)}`;
  if (fact.precision === 'timestamp') return new Intl.DateTimeFormat('zh-CN', { timeZone: 'Asia/Shanghai', year: 'numeric', month: 'long', day: 'numeric' }).format(new Date(fact.value));
  return formatDate(fact.value);
}

export function formatArticleDate(article: Article) {
  if (article.timeline) {
    const t = article.timeline;
    if (t.eventOccurredAt.value) return `事件时间 ${formatDateFact(t.eventOccurredAt)}`;
    if (t.sourcePublishedAt.value) return `来源发布 ${formatDateFact(t.sourcePublishedAt)}`;
    return '事件与来源日期待确认';
  }
  if (!article.publishedAt) return null;
  const prefix = article.dateKind === 'source-published'
    ? '来源发布'
    : article.dateKind === 'occurred'
      ? '事件时间'
      : article.dateKind === 'collected'
        ? '收录于'
        : '解读于';
  const precision = /^\d{4}-\d{2}$/.test(article.publishedAt) ? 'month'
    : /T.*(?:Z|[+-]\d{2}:\d{2})$/.test(article.publishedAt) ? 'timestamp' : 'day';
  return `${prefix} ${formatDateFact({value:article.publishedAt,precision,basis:'既有明确日期口径'})}`;
}

export function valueTypeLabel(valueType: ValueType | string | null | undefined) {
  if (!valueType) return '未定价值类型';
  return VALUE_TYPE_LABELS[valueType as ValueType] ?? `未定价值类型 · ${valueType}`;
}

const DAY_MS = 86400000;

function toDayNumber(value: string) {
  return Date.parse(`${value}T00:00:00Z`) / DAY_MS;
}

export function todayInShanghai(now = new Date()) {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit',
  }).format(now);
}

export type Coverage = {
  runDay: string | null;
  windowDays: string[];
  missingDays: string[];
  overdue: boolean;
};

// The cadence authority is the main product schedule: runDay = anchorDay + n * intervalDays,
// and each run covers the three complete Shanghai days before runDay.
export function resolveCoverage(data: Pick<SiteData, 'schedule' | 'coveredDays'>, now = new Date()): Coverage {
  const { schedule } = data;
  if (!schedule?.anchorDay || !schedule.intervalDays) return { runDay: null, windowDays: [], missingDays: [], overdue: false };
  const today = todayInShanghai(now);
  const offset = toDayNumber(today) - toDayNumber(schedule.anchorDay);
  const cycles = Math.floor(offset / schedule.intervalDays);
  const runDayNumber = toDayNumber(schedule.anchorDay) + cycles * schedule.intervalDays;
  const windowDays = Array.from({ length: schedule.intervalDays }, (_, index) =>
    new Date((runDayNumber - schedule.intervalDays + index) * DAY_MS).toISOString().slice(0, 10));
  const covered = new Set(data.coveredDays);
  const missingDays = windowDays.filter((day) => !covered.has(day));
  const runDay = new Date(runDayNumber * DAY_MS).toISOString().slice(0, 10);
  const dueStamp = Date.parse(`${runDay}T00:00:00+08:00`) + (schedule.hour + 4) * 3600000;
  return {
    runDay,
    windowDays,
    missingDays,
    overdue: missingDays.length > 0 && now.getTime() > dueStamp,
  };
}
