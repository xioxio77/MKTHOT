import assert from 'node:assert/strict';
import test from 'node:test';
import { rankArticle, searchArticles } from '../src/lib/search.ts';

const learningTasks = [
  { id: 'media-distribution', label: '媒介策略', aliases: ['让媒介本身兑现品牌主张'] },
  { id: 'growth-measurement', label: '测量与归因', aliases: ['投放优化'] },
  { id: 'trust-governance', label: '危机回应', aliases: ['责任链'] },
  { id: 'product-experience', label: '产品体验', aliases: ['门店空间'] },
];

const article = (id, overrides = {}) => ({
  id,
  title: id,
  category: '',
  themes: [],
  whyWorth: '',
  body: [],
  value: '',
  boundary: '',
  sources: [],
  ...overrides,
});

const taskArticles = [
  article('media-experience', {
    title: '让广告位真正参与表达',
    themes: ['户外广告'],
    body: ['画面不只承载文案，媒介中的观看节奏和身体动作也能成为体验。'],
    learning: {
      primaryTask: 'media-distribution',
      question: '如何让媒介本身兑现品牌主张',
      mechanisms: ['媒介即信息', '身体动作承接'],
      researchTrack: 'classic-library',
      readingForm: 'case-study',
    },
  }),
  article('ad-control', {
    title: '自动投放需要可解释控制',
    themes: ['AI × 营销'],
    body: ['自动优化前先定义预算、网址和人工审批边界。'],
    learning: {
      primaryTask: 'growth-measurement',
      question: 'AI投放怎样保留透明度与优化控制',
      mechanisms: ['约束测试', '归因边界'],
      researchTrack: 'continuous-observation',
      readingForm: 'brief',
    },
  }),
  article('crisis-order', {
    title: '回应危机前先确认责任链',
    body: ['第三方内容发布不等于品牌可以外包最终审核责任。'],
    learning: {
      primaryTask: 'trust-governance',
      question: '危机回应的顺序和责任链哪里容易出错',
      mechanisms: ['发布审核', '异常升级'],
      researchTrack: 'topic-research',
      readingForm: 'case-study',
    },
  }),
  article('store-space', {
    title: '门店空间怎样承接产品体验',
    body: ['货架、试用和服务流程共同解释产品。'],
    learning: {
      primaryTask: 'product-experience',
      question: '空间怎样帮助顾客理解产品',
      mechanisms: ['空间转译'],
      researchTrack: 'classic-library',
      readingForm: 'creative-reference',
    },
  }),
];

test('empty query preserves the input order and returns every already-filtered article', () => {
  assert.deepEqual(searchArticles(taskArticles, '', learningTasks).map((result) => result.article.id), taskArticles.map(({ id }) => id));
});

test('natural Chinese task queries rank across question, task and mechanism metadata', () => {
  assert.equal(searchArticles(taskArticles, '让媒介本身兑现品牌主张', learningTasks)[0]?.article.id, 'media-experience');
  assert.equal(searchArticles(taskArticles, 'AI投放透明度和优化控制', learningTasks)[0]?.article.id, 'ad-control');
  assert.equal(searchArticles(taskArticles, '危机回应顺序与责任链', learningTasks)[0]?.article.id, 'crisis-order');
  assert.equal(searchArticles(taskArticles, '测量与归因', learningTasks)[0]?.article.id, 'ad-control');
});

test('cross-task queries exclude a semantically unrelated article', () => {
  const media = searchArticles(taskArticles, '媒介本身兑现品牌主张', learningTasks).map((result) => result.article.id);
  assert.ok(media.includes('media-experience'));
  assert.ok(!media.includes('ad-control'));
  const crisis = searchArticles(taskArticles, '危机回应责任链', learningTasks).map((result) => result.article.id);
  assert.ok(crisis.includes('crisis-order'));
  assert.ok(!crisis.includes('store-space'));
});

test('a generic shared word does not activate a complete learning task', () => {
  const ranked = searchArticles(taskArticles, '品牌', learningTasks);
  assert.ok(ranked.length < taskArticles.length);
  assert.ok(ranked.every((result) => !result.matchedFields.includes('task')));
});

test('legacy articles remain searchable through title, body, judgement, themes and sources', () => {
  const legacy = article('legacy', {
    title: '旧文章仍可检索',
    themes: ['社区营销'],
    body: ['角色在剧终后继续运营账号。'],
    value: '品牌进入前应先保护角色关系。',
    sources: [{ publisher: '行业媒体', title: '原始案例', supports: ['直播延长内容周期'] }],
  });
  for (const query of ['旧文章', '剧终后', '保护角色关系', '社区营销', '直播延长']) {
    assert.equal(searchArticles([legacy], query, learningTasks).length, 1, query);
  }
});

test('an unrelated query does not fall back to the whole library', () => {
  assert.deepEqual(searchArticles(taskArticles, '火星冷冻柜量子代言', learningTasks), []);
  assert.equal(rankArticle(taskArticles[0], '火星冷冻柜量子代言', learningTasks), null);
});

test('short multi-concept queries require every explicit concept in rank and collection search', () => {
  const complete = article('complete', { title: '联名怎样进入产品行为' });
  const missingCore = article('missing-core', { title: '产品行为发生变化' });
  assert.ok(rankArticle(complete, '联名产品行为', learningTasks));
  assert.equal(rankArticle(missingCore, '联名产品行为', learningTasks), null);
  assert.deepEqual(searchArticles([missingCore, complete], '联名产品行为', learningTasks).map((result) => result.article.id), ['complete']);
});

test('short corpus queries combine terms across fields and reject an unrelated query', () => {
  const routes = article('route-map', { title: '路口处的围挡', body: ['品牌把步行地图画在入口。'] });
  const labels = article('label-test', { title: '翻盖标签', themes: ['手机'], sources: [
    { publisher: 'PrismLab', title: 'KiteDock observations' },
  ] });
  const distractor = article('corner-only', { title: '路口休息区', sources: [{ publisher: 'PrismLab' }] });
  const corpus = [distractor, labels, routes];
  for (const [query, expected] of [
    ['路口 地图', routes], ['翻盖 手机', labels], ['PrismLab KiteDock', labels], ['品牌', routes],
  ]) {
    assert.deepEqual(searchArticles(corpus, query).map(hit => hit.article.id), [expected.id], query);
  }
  assert.deepEqual(searchArticles(corpus, '极光温度计'), []);
});

test('reader questions retrieve their intended lesson and exclude a neighboring topic', () => {
  const directions = article('directions', { title: '夜间指引', body: ['用反光标记为夜跑者指路。'] });
  const ordering = article('ordering', { title: '预约分流', body: ['用预约时段缩短排队时间。'] });
  const distractor = article('opening-hours', { title: '空间运营', body: ['入口只展示开放时间。'] });
  const corpus = [distractor, ordering, directions];
  for (const [query, first, excluded] of [
    ['如何用反光标记为夜跑者指路', directions, ordering],
    ['怎样用预约时段缩短排队时间', ordering, directions],
  ]) {
    const results = searchArticles(corpus, query).map(hit => hit.article.id);
    assert.equal(results[0], first.id);
    assert.ok(!results.includes(excluded.id));
  }
});

test('a named subject in the title outranks a source-only mention', () => {
  const study = article('full-study', { title: 'LumenKit 标签实验' });
  const citation = article('source-mention', { sources: [{ title: 'LumenKit 标签实验' }] });
  const other = article('other-label', { title: '展柜标签实验' });
  const hits = searchArticles([other, citation, study], 'LumenKit 标签实验');
  assert.deepEqual(hits.map(hit => hit.article.id), [study.id, citation.id]);
  assert.ok(hits[1].matchedFields.includes('source'));
});

test('a partnership query requires all three concepts including equivalent terms', () => {
  const complete = article('partner-action', { title: '联名产品行为' });
  const equivalent = article('shared-service', { title: '品牌合作', body: ['服务通过两人共同参与完成。'] });
  const missingPartner = article('action-only', { title: '产品行为' });
  const missingAction = article('partner-only', { title: '联名产品' });
  const corpus = [missingPartner, equivalent, missingAction, complete];
  const query = '联名产品行为';
  const resultIds = searchArticles(corpus, query).map(hit => hit.article.id);
  assert.deepEqual(resultIds, [complete.id, equivalent.id]);
  for (const item of corpus) {
    assert.equal(Boolean(rankArticle(item, query)), resultIds.includes(item.id), item.id);
  }
});

test('a long question ranks its specific mechanism above a generic mention', () => {
  const study = article('recall-trace', {
    title: '凭批次编号核对召回商品',
    body: ['门店按批次编号追踪召回商品，并向顾客说明替换流程。'],
  });
  const partial = article('counter', { title: '服务台向顾客说明营业时间' });
  const unrelated = article('lightbox', { title: '灯箱海报的印刷色差' });
  const results = searchArticles([partial, unrelated, study], '怎样用批次编号追踪召回商品，同时向顾客说明替换流程');
  assert.equal(results[0].article.id, study.id);
  assert.ok(results.some(hit => hit.article.id === partial.id));
  assert.ok(!results.some(hit => hit.article.id === unrelated.id));
});
