export type TimePrecision = 'timestamp' | 'day' | 'month' | 'range' | 'unknown';
export type TimeFact = { value: string | null; precision: TimePrecision; basis: string; end?: string };
export type ArticleSort = 'relevance' | 'change-desc' | 'added-desc';

export type TimeSortableArticle = {
  publishedAt?: string | null;
  dateKind?: 'source-published' | 'collected' | 'interpreted' | 'occurred' | null;
  timeline?: {
    eventOccurredAt: TimeFact;
    sourcePublishedAt: TimeFact;
    collectedAt: TimeFact;
    editorialPublishedAt: TimeFact;
  };
};

type TimePoint = { year: number; month: number; day: number | null; instant: number | null; precisionBucket: number };

const shanghaiParts = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Shanghai',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
});

function usable(fact: TimeFact | undefined): fact is TimeFact {
  return Boolean(fact?.value && fact.precision !== 'unknown');
}

function inferredLegacyFact(article: TimeSortableArticle, allowed: Array<NonNullable<TimeSortableArticle['dateKind']>>): TimeFact | null {
  if (!article.publishedAt || !allowed.includes(article.dateKind ?? 'interpreted')) return null;
  const value = article.publishedAt;
  const precision: TimePrecision = /^\d{4}-\d{2}$/.test(value)
    ? 'month'
    : /^\d{4}-\d{2}-\d{2}T/.test(value) && /(?:Z|[+-]\d{2}:\d{2})$/.test(value)
      ? 'timestamp'
      : /^\d{4}-\d{2}-\d{2}$/.test(value)
        ? 'day'
        : 'unknown';
  return precision === 'unknown' ? null : { value, precision, basis: `legacy-${article.dateKind}` };
}

export function sourceTimeOf(article: TimeSortableArticle): TimeFact | null {
  if (article.timeline) return usable(article.timeline.sourcePublishedAt) ? article.timeline.sourcePublishedAt : null;
  return inferredLegacyFact(article, ['source-published']);
}

export function changeTimeOf(article: TimeSortableArticle): TimeFact | null {
  if (article.timeline) {
    if (usable(article.timeline.eventOccurredAt)) return article.timeline.eventOccurredAt;
    if (usable(article.timeline.sourcePublishedAt)) return article.timeline.sourcePublishedAt;
    return null;
  }
  return inferredLegacyFact(article, ['occurred', 'source-published']);
}

export function editorialTimeOf(article: TimeSortableArticle): TimeFact | null {
  return usable(article.timeline?.editorialPublishedAt) ? article.timeline.editorialPublishedAt : null;
}

function boundaryValue(fact: TimeFact) {
  return fact.precision === 'range' && fact.end ? fact.end : fact.value;
}

function partsInShanghai(value: string) {
  if (!/(?:Z|[+-]\d{2}:\d{2})$/.test(value)) return null;
  const stamp = Date.parse(value);
  if (!Number.isFinite(stamp)) return null;
  const parts = Object.fromEntries(shanghaiParts.formatToParts(new Date(stamp)).map((part) => [part.type, part.value]));
  return { year: Number(parts.year), month: Number(parts.month), day: Number(parts.day), stamp };
}

function timePoint(fact: TimeFact | null): TimePoint | null {
  if (!fact) return null;
  const value = boundaryValue(fact);
  if (!value) return null;
  const endpointIsTimestamp = fact.precision === 'timestamp' || (fact.precision === 'range' && value.includes('T'));
  if (endpointIsTimestamp) {
    const parts = partsInShanghai(value);
    return parts ? { year: parts.year, month: parts.month, day: parts.day, instant: parts.stamp, precisionBucket: 3 } : null;
  }
  const match = value.match(/^(\d{4})-(\d{2})(?:-(\d{2}))?/);
  if (!match) return null;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = match[3] ? Number(match[3]) : null;
  if (!Number.isInteger(year) || month < 1 || month > 12 || (day !== null && (day < 1 || day > 31))) return null;
  if (day !== null && (!Number.isFinite(Date.parse(value.slice(0,10))) || new Date(value.slice(0,10)).toISOString().slice(0,10) !== value.slice(0,10))) return null;
  return { year, month, day, instant: null, precisionBucket: day === null ? 1 : 2 };
}

function comparePoints(left: TimePoint | null, right: TimePoint | null) {
  if (!left && !right) return 0;
  if (!left) return 1;
  if (!right) return -1;
  if (left.year !== right.year) return right.year - left.year;
  if (left.month !== right.month) return right.month - left.month;
  // Exact day/timestamp facts sort ahead of month-only facts within that month.
  // This is a precision bucket, not an invented first/last day for the month.
  if (left.precisionBucket === 1 || right.precisionBucket === 1) {
    if (left.precisionBucket !== right.precisionBucket) return right.precisionBucket - left.precisionBucket;
    return 0;
  }
  if (left.day !== right.day) return (right.day ?? 0) - (left.day ?? 0);
  // On the same explicit day, timestamps precede day-only facts; timestamps then
  // compare by their real instant. This makes the comparator a total order.
  if (left.precisionBucket !== right.precisionBucket) return right.precisionBucket - left.precisionBucket;
  if (left.instant !== null && right.instant !== null && left.instant !== right.instant) return right.instant - left.instant;
  return 0;
}

export function sortArticles<T extends TimeSortableArticle>(articles: T[], sort: ArticleSort): T[] {
  if (sort === 'relevance') return [...articles];
  const factOf = sort === 'change-desc' ? changeTimeOf : editorialTimeOf;
  return articles
    .map((article, index) => ({ article, index, point: timePoint(factOf(article)) }))
    .sort((left, right) => comparePoints(left.point, right.point) || left.index - right.index)
    .map(({ article }) => article);
}

export function sourceMonthOf(article: TimeSortableArticle): string | null {
  const fact = sourceTimeOf(article);
  if (!fact?.value) return null;
  const startPoint = timePoint(fact.precision === 'range' ? { ...fact, end: undefined } : fact);
  const start = startPoint ? `${startPoint.year}-${String(startPoint.month).padStart(2, '0')}` : '';
  if (!/^\d{4}-\d{2}$/.test(start)) return null;
  if (fact.precision !== 'range') return start;
  const endPoint = timePoint(fact);
  const end = endPoint ? `${endPoint.year}-${String(endPoint.month).padStart(2, '0')}` : start;
  return end === start ? start : null;
}

export function articleOccursInSourceMonth(article: TimeSortableArticle, sourceMonth: string) {
  if (!/^\d{4}-\d{2}$/.test(sourceMonth)) return false;
  const fact = sourceTimeOf(article);
  if (!fact?.value) return false;
  const startPoint = timePoint(fact.precision === 'range' ? { ...fact, end: undefined } : fact);
  const startMonth = startPoint ? `${startPoint.year}-${String(startPoint.month).padStart(2, '0')}` : '';
  if (!/^\d{4}-\d{2}$/.test(startMonth)) return false;
  if (fact.precision !== 'range') return startMonth === sourceMonth;
  const endPoint = timePoint(fact);
  const endMonth = endPoint ? `${endPoint.year}-${String(endPoint.month).padStart(2, '0')}` : startMonth;
  return startMonth <= sourceMonth && sourceMonth <= endMonth;
}
