export type LearningMetadata = {
  primaryTask: string;
  question: string;
  mechanisms: string[];
  researchTrack: string;
  readingForm: string;
};

export type LearningTask = {
  id: string;
  label: string;
  aliases: string[];
};

export type SearchableSource = {
  publisher?: string;
  title?: string;
  note?: string;
  supports?: string[];
  excerpts?: string[];
};

export type SearchableArticle = {
  id: string;
  title: string;
  category?: string;
  themes?: string[];
  whyWorth?: string;
  body?: string[];
  value?: string;
  boundary?: string;
  sources?: SearchableSource[];
  learning?: LearningMetadata;
};

export type SearchField = 'title' | 'task' | 'question' | 'mechanism' | 'theme' | 'category'
  | 'judgement' | 'body' | 'source';

export type SearchResult<T extends SearchableArticle> = {
  article: T;
  score: number;
  matchedFields: SearchField[];
  matchedTerms: string[];
};

type QueryPlan = {
  compact: string;
  phrases: string[];
  fragments: string[];
  concepts: string[];
  namedSubjects: string[];
  strictConceptCoverage: boolean;
  grams: string[];
  tasks: LearningTask[];
};

const FIELD_WEIGHTS: Record<SearchField, number> = {
  title: 16,
  task: 14,
  question: 13,
  mechanism: 11,
  theme: 8,
  category: 7,
  judgement: 6,
  body: 4,
  source: 3,
};

const CONNECTORS = /(?:如何|怎样|怎么|哪些|什么|以及|或者|并且|一个|一种|这篇|文章|案例|做法|最近|全部|[的和与及或把让用从对])/gu;
const NATURAL_QUERY_MARKERS = /(?:如何|怎样|怎么|哪些|什么|以及|或者|并且|[的和与及或把让用从对])/u;
const QUERY_STOP_WORDS = new Set(['如何', '怎样', '怎么', '哪些', '什么', '以及', '或者', '并且', '一个', '一种', '这篇', '文章', '案例', '做法', '最近', '全部']);
// Small, reviewable marketing-language equivalence groups. They only broaden one
// concept inside an AND-style multi-concept query; they never qualify a result alone.
const CONCEPT_SYNONYM_GROUPS = [
  ['联名', '联合品牌', '跨界合作', '品牌合作'],
  ['产品', '服务', '应用'],
  ['行为', '动作', '使用', '参与'],
  ['媒介', '广告位', '广告牌', '户外广告', '地铁', '拉环', '点位'],
  ['兑现', '承接', '落地', '变成', '实现'],
  ['主张', '承诺', '品牌词', '产品词'],
].map((group) => group.map(compact));
const GENERIC_LATIN_CONCEPTS = new Set(['ai', 'api', 'app', 'seo', 'sem', 'roi', 'roas', 'ugc', 'dsp', 'crm']);
const LOW_SIGNAL_CONCEPTS = new Set(['品牌', '条件', '传播', '适用', '反例', '本身']);

type WordSegment = { segment: string; isWordLike?: boolean };
type SegmenterLike = { segment(input: string): Iterable<WordSegment> };
const Segmenter = (Intl as unknown as { Segmenter?: new(locale: string, options: { granularity: 'word' }) => SegmenterLike }).Segmenter;
const WORD_SEGMENTER = Segmenter ? new Segmenter('zh-CN', { granularity: 'word' }) : null;

function normalized(value: unknown) {
  return String(value ?? '')
    .normalize('NFKC')
    .toLocaleLowerCase('zh-CN')
    .replace(/[“”‘’]/gu, '');
}

function compact(value: unknown) {
  return normalized(value).replace(/[\s\p{P}\p{S}]+/gu, '');
}

function unique(values: string[]) {
  return [...new Set(values.filter(Boolean))];
}

function cjkBigrams(value: string) {
  const sequences = value.match(/[\p{Script=Han}]{2,}/gu) ?? [];
  const grams: string[] = [];
  for (const sequence of sequences) {
    for (let index = 0; index < sequence.length - 1; index += 1) grams.push(sequence.slice(index, index + 2));
  }
  return unique(grams);
}

function semanticConcepts(query: string) {
  const segmented = WORD_SEGMENTER
    ? [...WORD_SEGMENTER.segment(query)].filter((item) => item.isWordLike !== false).map((item) => item.segment)
    : query.split(/[\s\p{P}\p{S}]+/u);
  const concepts = unique(segmented
    .map(compact)
    .filter((item) => item.length >= 2 && !QUERY_STOP_WORDS.has(item)));
  if (concepts.length !== 1 || !/^[\p{Script=Han}]{4,8}$/u.test(concepts[0])) return concepts;
  // Conservative fallback for runtimes without useful Chinese word segmentation.
  const value = concepts[0];
  return unique(Array.from({ length: Math.floor(value.length / 2) }, (_, index) => value.slice(index * 2, index * 2 + 2)));
}

function conceptAlternatives(concept: string) {
  return CONCEPT_SYNONYM_GROUPS.find((group) => group.includes(concept)) ?? [concept];
}

function taskMatchesQuery(task: LearningTask, query: string, queryGrams: Set<string>) {
  const names = [task.id, task.label, ...(task.aliases ?? [])].map(compact).filter((item) => item.length >= 2);
  if (names.some((name) => query.includes(name) || (query.length >= 3 && name.includes(query)))) return true;
  // A shared two-character word such as “品牌” must not activate a whole task.
  // Only accept fuzzy task intent when at least two adjacent concepts overlap and
  // they cover a meaningful share of one configured label or alias.
  return names.some((name) => {
    const anchors = cjkBigrams(name);
    const overlap = anchors.filter((anchor) => queryGrams.has(anchor)).length;
    return overlap >= 2 && overlap / anchors.length >= 0.5;
  });
}

function makeQueryPlan(query: string, learningTasks: LearningTask[]): QueryPlan {
  const normalizedQuery = normalized(query).trim();
  const compactQuery = compact(normalizedQuery);
  if (!compactQuery) return { compact: '', phrases: [], fragments: [], concepts: [], namedSubjects: [], strictConceptCoverage: false, grams: [], tasks: [] };

  const spaced = normalizedQuery.replace(/[\p{P}\p{S}]+/gu, ' ');
  const scriptTokens = normalizedQuery.match(/[a-z0-9]+|[\p{Script=Han}]{2,}/gu) ?? [];
  const phrases = unique([
    compactQuery,
    ...spaced.split(/\s+/u).map(compact).filter((item) => item.length >= 2),
    ...scriptTokens.map(compact).filter((item) => item.length >= 2 && item !== compactQuery),
  ]);
  const fragments = unique(
    spaced.split(/\s+/u)
      .flatMap((part) => part.split(CONNECTORS))
      .map(compact)
      .filter((item) => item.length >= 2 && item !== compactQuery),
  );
  const concepts = semanticConcepts(normalizedQuery);
  const namedSubjects = concepts.filter((concept) => /[a-z]/u.test(concept)
    && concept.length >= 3
    && !GENERIC_LATIN_CONCEPTS.has(concept));
  const strictConceptCoverage = compactQuery.length <= 12
    && concepts.length >= 2
    && concepts.length <= 4
    && !NATURAL_QUERY_MARKERS.test(normalizedQuery);
  const grams = cjkBigrams(compactQuery);
  const gramSet = new Set(grams);
  const tasks = learningTasks.filter((task) => taskMatchesQuery(task, compactQuery, gramSet));
  return { compact: compactQuery, phrases, fragments, concepts, namedSubjects, strictConceptCoverage, grams, tasks };
}

const FIELD_CACHE = new WeakMap<object, Record<SearchField, string[]>>();

function articleFields(article: SearchableArticle): Record<SearchField, string[]> {
  const cached = FIELD_CACHE.get(article);
  if (cached) return cached;
  const sources = article.sources ?? [];
  const fields: Record<SearchField, string[]> = {
    title: [article.title],
    task: article.learning ? [article.learning.primaryTask] : [],
    question: article.learning ? [article.learning.question] : [],
    mechanism: article.learning?.mechanisms ?? [],
    theme: article.themes ?? [],
    category: article.category ? [article.category] : [],
    judgement: [article.whyWorth ?? '', article.value ?? '', article.boundary ?? ''],
    body: article.body ?? [],
    source: sources.flatMap((source) => [
      source.publisher ?? '', source.title ?? '', source.note ?? '',
      ...(source.supports ?? []), ...(source.excerpts ?? []),
    ]),
  };
  for (const field of Object.keys(fields) as SearchField[]) fields[field] = fields[field].map(compact).filter(Boolean);
  FIELD_CACHE.set(article, fields);
  return fields;
}

function bestFieldMatch(fields: Record<SearchField, string[]>, term: string) {
  let best: { field: SearchField; exact: boolean } | null = null;
  for (const [field, values] of Object.entries(fields) as [SearchField, string[]][]) {
    for (const raw of values) {
      const value = raw;
      if (!value || !value.includes(term)) continue;
      const candidate = { field, exact: value === term };
      if (!best || FIELD_WEIGHTS[field] > FIELD_WEIGHTS[best.field] || candidate.exact) best = candidate;
    }
  }
  return best;
}

function bestConceptMatch(fields: Record<SearchField, string[]>, concept: string) {
  return conceptAlternatives(concept)
    .map((term) => ({ term, direct: term === concept, match: bestFieldMatch(fields, term) }))
    .filter((candidate): candidate is { term: string; direct: boolean; match: NonNullable<ReturnType<typeof bestFieldMatch>> } => candidate.match !== null)
    .sort((left, right) => Number(right.direct) - Number(left.direct)
      || FIELD_WEIGHTS[right.match.field] - FIELD_WEIGHTS[left.match.field])[0] ?? null;
}

export function rankArticle<T extends SearchableArticle>(
  article: T,
  query: string,
  learningTasks: LearningTask[] = [],
): SearchResult<T> | null {
  const plan = makeQueryPlan(query, learningTasks);
  if (!plan.compact) return { article, score: 0, matchedFields: [], matchedTerms: [] };

  const fields = articleFields(article);
  if (plan.namedSubjects.some((subject) => !bestConceptMatch(fields, subject))) return null;
  const matchedFields = new Set<SearchField>();
  const matchedTerms = new Set<string>();
  let score = 0;
  let strongMatches = 0;
  let conceptMatches = 0;
  let gramMatches = 0;
  let learningGramMatches = 0;

  for (const phrase of unique([...plan.phrases, ...plan.fragments])) {
    const match = bestFieldMatch(fields, phrase);
    if (!match) continue;
    matchedFields.add(match.field);
    matchedTerms.add(phrase);
    score += FIELD_WEIGHTS[match.field] + (phrase === plan.compact ? 12 : 0) + (match.exact ? 2 : 0);
    strongMatches += 1;
  }

  for (const concept of plan.concepts) {
    const match = bestConceptMatch(fields, concept);
    if (!match) continue;
    matchedFields.add(match.match.field);
    matchedTerms.add(concept);
    score += plan.strictConceptCoverage
      ? FIELD_WEIGHTS[match.match.field] + (match.match.exact ? 2 : 0) + (match.direct ? 6 : 0)
      : 0;
    conceptMatches += 1;
  }

  const primaryTask = article.learning?.primaryTask;
  for (const task of plan.tasks) {
    if (primaryTask === task.id) {
      matchedFields.add('task');
      matchedTerms.add(task.label);
      score += 24;
      strongMatches += 1;
      continue;
    }
    const aliases = [task.label, ...(task.aliases ?? [])].map(compact).filter(Boolean);
    const legacyMatch = aliases.map((alias) => bestFieldMatch(fields, alias)).find(Boolean);
    if (legacyMatch) {
      matchedFields.add(legacyMatch.field);
      matchedTerms.add(task.label);
      score += 8;
      strongMatches += 1;
    }
  }

  // Bigrams help a natural Chinese task query find differently phrased metadata, but never
  // qualify a long query on one generic two-character overlap alone.
  for (const gram of plan.grams) {
    const match = bestFieldMatch(fields, gram);
    if (!match) continue;
    matchedFields.add(match.field);
    matchedTerms.add(gram);
    score += Math.max(1, Math.round(FIELD_WEIGHTS[match.field] / 4));
    gramMatches += 1;
    if ([...(fields.question ?? []), ...(fields.mechanism ?? [])].some((value) => value.includes(gram))) {
      learningGramMatches += 1;
    }
  }

  // Curated pilot metadata should disambiguate a task query, while two generic
  // characters in legacy prose are not enough to activate a full task.
  if (article.learning && gramMatches >= 2) score += 4;
  score += Math.min(learningGramMatches * 2, 8);

  if (plan.strictConceptCoverage && conceptMatches < plan.concepts.length) return null;

  const queryIsShort = plan.compact.length <= 2;
  const qualifies = strongMatches > 0 || conceptMatches > 0 || (queryIsShort ? gramMatches > 0 : gramMatches >= 2);
  if (!qualifies) return null;
  return {
    article,
    score,
    matchedFields: [...matchedFields],
    matchedTerms: [...matchedTerms],
  };
}

export function searchArticles<T extends SearchableArticle>(
  articles: T[],
  query: string,
  learningTasks: LearningTask[] = [],
): SearchResult<T>[] {
  if (!compact(query)) {
    return articles.map((article) => ({ article, score: 0, matchedFields: [], matchedTerms: [] }));
  }
  const plan = makeQueryPlan(query, learningTasks);
  const frequencies = new Map(plan.concepts.map((concept) => [concept,
    articles.filter((article) => Boolean(bestConceptMatch(articleFields(article), concept))).length]));
  return articles
    .map((article, index) => ({ result: rankArticle(article, query, learningTasks), index }))
    .filter((item): item is { result: SearchResult<T>; index: number } => item.result !== null)
    .map((item) => ({ ...item, weightedScore: item.result.score + plan.concepts.reduce((bonus, concept) => {
      if (!item.result.matchedTerms.includes(concept)) return bonus;
      const frequency = frequencies.get(concept) ?? articles.length;
      const signalWeight = LOW_SIGNAL_CONCEPTS.has(concept) ? 0.15 : 1;
      return bonus + Math.log2((articles.length + 1) / (frequency + 1)) * 4 * signalWeight;
    }, 0) }))
    .sort((a, b) => b.weightedScore - a.weightedScore || b.result.score - a.result.score || a.index - b.index)
    .map(({ result }) => result);
}
