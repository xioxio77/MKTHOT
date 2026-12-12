import { fileURLToPath } from 'node:url';
import test from 'node:test';import assert from 'node:assert/strict';
import{readFile,writeFile,mkdtemp,mkdir,rm,symlink}from'node:fs/promises';import{tmpdir}from'node:os';import{dirname,join}from'node:path';import{execFileSync}from'node:child_process';import{createHash}from'node:crypto';
import { urlKey } from '../../app/scripts/url-normalization.mjs';
import { assertNoLocalStudyArtifacts, researchDigestEntry, validateResearchDossier } from './validate-projection.mjs';
test('two events sharing a URL keep independent identity, disposition and ID batch projection',async()=>{
 const dir=await mkdtemp(join(tmpdir(),'mkthot-project-events-'));try{
  for(const name of ['content','config','runs'])await mkdir(join(dir,name));
  const make=(articleId,eventId,status)=>({articleId,eventId,url:'https://example.com/rolling',revision:'r1',title:'同一来源不同事件 '+eventId,displayTitle:'同一来源不同事件 '+eventId,fetched:true,tag:'营销组织',category:'营销组织',valueType:'learnable-play',themes:['组织协作'],body:['第一件事情有自己的材料、动作和证据边界，不能因为两个事件共用一个页面就混为同一篇文章。','第二段提供独立的判断材料，本文仅验证文章身份和拒绝归属，不代表现实中存在这两件具体事情。'],value:'本条判断只属于当前事件；同一页面更新另一件事情，不得被全局URL去重或上一条文章的状态覆盖。',boundary:'只用于隔离验证，不进入实际主库和公开站点。',originalText:['用于验证的合成短摘录'],sourcePublishedAt:'2026-10-29',reviewDisposition:{status,reason:'合成材料的明确编辑决定'},reviewSources:[{publisher:'Example',title:'测试来源',url:'https://example.com/rolling',type:'fixture',note:'仅验证来源归属，不作为真实证据。',supports:['对应当前事件的独立来源记录'],excerpts:['用于测试的合成短摘录']}]});
  await writeFile(join(dir,'content/item-insights.v1.json'),JSON.stringify({schemaVersion:'mkthot-item-insights-1.2.0',boundaries:{publicBuildIncluded:false,publicApiIncluded:false,originalTextLocalCacheOnly:true,knowledgeWritePerformed:false},generatedAt:'2026-10-29',defaultBatchId:'batch-one',batches:[{id:'batch-one',asOf:'2026-10-29',label:'合成批次',note:'仅用于文章身份隔离测试的批次。',articleIds:['article-one','article-two']}],insights:[make('article-one','event-one','ready'),make('article-two','event-two','reject-value')]}));
  await writeFile(join(dir,'content/personal-mvp-case-content.v1.json'),JSON.stringify({cases:[]}));await writeFile(join(dir,'content/evaluation-backfill.v1.json'),JSON.stringify({items:[]}));
  await writeFile(join(dir,'config/learning-model.v1.json'),JSON.stringify({tasks:[{id:'creative-expression'}],researchTracks:['continuous-observation'],readingForms:['case-study']}));await writeFile(join(dir,'config/consumer.json'),'{}');
  const output=join(dir,'projection.json');execFileSync(process.execPath,[fileURLToPath(new URL('./project-content.mjs',import.meta.url))],{env:{...process.env,MKTHOT_CONTENT_DIR:join(dir,'content'),MKTHOT_PRODUCER_RUNS_DIR:join(dir,'runs'),MKTHOT_CONSUMER_CONFIG:join(dir,'config/consumer.json'),MKTHOT_PROJECTION_FILE:output},stdio:'pipe'});
  const p=JSON.parse(await readFile(output));assert.deepEqual(p.articles.map(a=>a.id),['article-one']);assert.deepEqual(p.rejectedArticles,[]);assert.deepEqual(p.candidateLedger,[]);assert.equal(p.counts.sourceOnlyTotal,1);assert.deepEqual(p.batches[0].articleIds,['article-one']);assert.ok(!JSON.stringify(p).includes('article-two'));assert.equal(p.articles[0].datePrecision,'day');
 }finally{await rm(dir,{recursive:true,force:true});}
});

test('public projection binds the active dossier identities and fingerprints without local material paths', async () => {
  const root=new URL('../../app/content/research-cases/',import.meta.url);
  const index=JSON.parse(await readFile(new URL('index.json',root),'utf8'));
  const projection=JSON.parse(await readFile(new URL('../public/data/site-projection.json',import.meta.url),'utf8'));
  assert.deepEqual(projection.articles.map(article=>article.id),index.cases.map(item=>item.id));
  assert.equal(projection.articles.some(article=>index.leads.some(lead=>lead.id===article.id)),false);
  for(const entry of index.cases){
    const dossier=JSON.parse(await readFile(new URL(entry.file,root),'utf8'));
    const article=projection.articles.find(item=>item.id===entry.id);
    const dossierHash=dossier.contentHash??createHash('sha256').update(JSON.stringify(dossier)).digest('hex');
    assert.equal(article.revision,dossier.revision??`research-${dossierHash.slice(0,12)}`);
    assert.equal(article.contentHash,dossierHash);
    const brief=projection.digestIssues.flatMap(issue=>issue.entries).find(item=>item.id===entry.id);
    assert.equal(brief.basedOnRevision,article.revision);
    assert.equal(brief.basedOnContentHash,article.contentHash);
  }
  const serialized=JSON.stringify(projection);
  assert.equal(serialized.includes('file://'),false);
  assert.equal(serialized.includes('/__local/'),false);
  assert.equal(serialized.includes('openQuestions'),false);
  assert.equal(serialized.includes('sections'),false);
});

test('projects datePrecision, rejects unstripped channel prefix titles, and enforces structured timeline on coarse-date accepted articles',async()=>{
 const dir=await mkdtemp(join(tmpdir(),'mkthot-project-strict-'));try{
  for(const name of ['content','config','runs'])await mkdir(join(dir,name));
  const base=(articleId,extra={})=>({articleId,url:`https://example.com/${articleId}`,revision:'r1',title:'有效测试案例',displayTitle:'有效测试案例',fetched:true,tag:'品牌表达',category:'创意表达与内容',valueType:'learnable-play',themes:['测试'],body:['第一段给出明确的品牌动作、物料场景和实际落点，不写空泛结论以符合基础字数与结构校验要求。','第二段给出可复用动作边界和来源限制说明，保证正文满足最低四十字符的长度与结构限制条件。'],value:'把方法论限定到明确触发场景和前提条件，不能脱离品牌真实供给硬套写法或脱离边界空谈概念。',boundary:'测试合成材料，不代表真实媒体报道或商业归因效果。',originalText:['合成原文摘录用于格式校验'],sourcePublishedAt:'2026-11-13',reviewDisposition:{status:'keep',reason:'测试保留'},reviewSources:[{publisher:'Example',title:'测试来源',url:`https://example.com/${articleId}`,type:'primary',note:'测试标注',supports:['仅证明测试夹具中的事件动作'],excerpts:['合成原文摘录用于格式校验']}],...extra});
  await writeFile(join(dir,'content/personal-mvp-case-content.v1.json'),JSON.stringify({cases:[]}));
  await writeFile(join(dir,'content/evaluation-backfill.v1.json'),JSON.stringify({items:[]}));
  await writeFile(join(dir,'config/learning-model.v1.json'),JSON.stringify({tasks:[{id:'creative-expression'}],researchTracks:['continuous-observation'],readingForms:['case-study']}));
  await writeFile(join(dir,'config/consumer.json'),'{}');
  const writeInsights=(insights)=>writeFile(join(dir,'content/item-insights.v1.json'),JSON.stringify({schemaVersion:'mkthot-item-insights-1.2.0',boundaries:{publicBuildIncluded:false,publicApiIncluded:false,originalTextLocalCacheOnly:true,knowledgeWritePerformed:false},generatedAt:'2026-11-13',defaultBatchId:'batch-test',batches:[{id:'batch-test',asOf:'2026-11-13',label:'测试批次',note:'测试批次仅用于校验投影与通道标题检查。',articleIds:insights.map(x=>x.articleId)}],insights}));
  const runProject=()=>execFileSync(process.execPath,[fileURLToPath(new URL('./project-content.mjs',import.meta.url))],{env:{...process.env,MKTHOT_CONTENT_DIR:join(dir,'content'),MKTHOT_PRODUCER_RUNS_DIR:join(dir,'runs'),MKTHOT_CONSUMER_CONFIG:join(dir,'config/consumer.json'),MKTHOT_PROJECTION_FILE:join(dir,'projection.json')},stdio:'pipe'});

  await writeInsights([base('art-prefix',{displayTitle:'文章频道 - 未去前缀标题'})]);
  assert.throws(runProject,/channel prefix/);

  await writeInsights([base('art-coarse-no-tl',{sourcePublishedAt:'2026-11'})]);
  assert.throws(runProject,/structured timeline/);

  const tl={eventOccurredAt:{value:'2026-11',precision:'month',basis:'测试仅公开年月'},sourcePublishedAt:{value:null,precision:'unknown',basis:'测试未标注具体发稿日'},collectedAt:{value:'2026-11-13',precision:'day',basis:'测试采集日'},editorialPublishedAt:{value:'2026-11-13',precision:'day',basis:'测试审定日'}};
  await writeInsights([base('art-coarse-ok',{sourcePublishedAt:'2026-11',timeline:tl,learning:{primaryTask:'creative-expression',question:'测试问题怎样拆动作？',mechanisms:['动作拆解'],researchTrack:'continuous-observation',readingForm:'case-study'}})]);
  runProject();
  const out=JSON.parse(await readFile(join(dir,'projection.json'),'utf8'));
  assert.equal(out.articles[0].datePrecision,'month');
 }finally{await rm(dir,{recursive:true,force:true});}
});

const projectionScript = fileURLToPath(new URL('./project-content.mjs', import.meta.url));
const validationScript = fileURLToPath(new URL('./validate-projection.mjs', import.meta.url));

async function writeResearchFixtureBase(dir) {
  for (const name of ['content/research-cases/materials', 'config', 'runs', 'var/daily-consumption']) await mkdir(join(dir, name), { recursive: true });
  await writeFile(join(dir, 'content/personal-mvp-case-content.v1.json'), JSON.stringify({ cases: [] }));
  await writeFile(join(dir, 'content/evaluation-backfill.v1.json'), JSON.stringify({ items: [] }));
  await writeFile(join(dir, 'content/item-insights.v1.json'), JSON.stringify({
    schemaVersion: 'mkthot-item-insights-1.2.0',
    boundaries: { publicBuildIncluded: false, publicApiIncluded: false, originalTextLocalCacheOnly: true, knowledgeWritePerformed: false },
    generatedAt: '2026-12-03',
    defaultBatchId: null,
    batches: [],
    insights: [],
  }));
  await writeFile(join(dir, 'config/learning-model.v1.json'), JSON.stringify({ tasks: [], researchTracks: [], readingForms: [] }));
  await writeFile(join(dir, 'config/consumer.json'), '{}');
}

function runResearchProjection(dir, output) {
  execFileSync(process.execPath, [projectionScript], {
    env: {
      ...process.env,
      MKTHOT_CONTENT_DIR: join(dir, 'content'),
      MKTHOT_PRODUCER_RUNS_DIR: join(dir, 'runs'),
      MKTHOT_CONSUMER_CONFIG: join(dir, 'config/consumer.json'),
      MKTHOT_PROJECTION_FILE: output,
      MKTHOT_PUBLIC_IMAGES_DIR: join(dir, 'public/images'),
    },
    stdio: 'pipe',
  });
}

function validateProjection(output) {
  execFileSync(process.execPath, [validationScript, output], {
    env: { ...process.env, MKTHOT_CONTENT_DIR: join(dirname(output), 'content') }, stdio: 'pipe',
  });
}

async function writeOrder(dir, cases) {
  await writeFile(join(dir, 'config/research-visual-order.v1.json'), JSON.stringify({
    schemaVersion: 'mkthot-research-visual-order-1', cases,
  }));
}

const researchId = index => index === 5 ? 'cn-2026-mcdonalds-workbuddy-1024' : `fixture-research-${index}`;
const publicSourceUrl = index => `https://example.com/research/${index}`;

function legacyDossier(index) {
  return {
    id: researchId(index),
    title: `旧版研究案例 ${index}`,
    dek: `这是第 ${index} 个旧版案例的公开概括，用于确认没有 V2 字段的现役研究仍能维持既有投影结构。`,
    question: `第 ${index} 个案例应怎样核对真实物料、动作和判断边界，避免把概括误当作完整研究正文？`,
    sections: [{ title: '本机研究正文', paragraphs: ['完整研究只留在本机。'], sourceIds: ['source-1'] }],
    channels: [{ channel: '线下物料', finding: '现场观察只留在本机。', sourceIds: ['source-1'] }],
    sources: [{ id: 'source-1', title: `公开来源 ${index}`, publisher: 'Fixture', url: publicSourceUrl(index), note: '用于核对案例动作与公开材料。' }],
    openQuestions: ['这个问题只应保留在本机研究中吗？'],
  };
}

function v2Dossier(index, revision = 'r1') {
  const localAsset = index === 5 ? 'local-study.png' : `official-${index}.png`;
  const materialBytes = fixturePng(index);
  return {
    ...legacyDossier(index),
    revision,
    contentHash: createHash('sha256').update(`${researchId(index)}:${revision}`).digest('hex'),
    valueType: ['interesting-case', 'learnable-play', 'recordable-error', 'noteworthy-trend', 'learnable-play'][index - 1],
    question: '读者先看见什么？',
    themes: index === 5 ? ['工作场景', '用户洞察'] : [`主题 ${index}`, '品牌创意'],
    evidenceBoundary: index === 4 ? '界'.repeat(450) : `第 ${index} 案的公开证据只支持对画面、动作和表达方式的观察，不能据此推断整体商业效果或所有用户的真实反应。`,
    sections: [{ title: '完整本机章节', paragraphs: [`PRIVATE_SECTION_SENTINEL_${index} 第 ${index} 案完整研究正文不得进入 Web 投影。`], sourceIds: ['source-1'] }],
    openQuestions: [`PRIVATE_QUESTION_SENTINEL_${index} 第 ${index} 案还需要回到现场核对什么？`, '不同使用场景会不会改变观察结果？'],
    visualReferences: [{
      label: index === 5 ? 'WorkBuddy 无公开图场景' : `公开观察图 ${index}`,
      observation: index === 5 ? '原图仅供本机研读，网页应显示回源信息。' : '画面中的关键动作可以由公开来源复核。',
      url: publicSourceUrl(index),
      sourcePageUrl: `${publicSourceUrl(index)}/page`,
      asset: localAsset,
      sha256: createHash('sha256').update(materialBytes).digest('hex'),
      displayRights: index === 5 ? 'local-study' : 'official-media',
      observedAt: '2026-12-03',
    }],
    webEdition: {
      representativeAsset: localAsset,
      body: index === 2
        ? '这个单段网页版本保留了完整的观察对象、品牌动作与判断边界，同时验证只有一个段落时仍能形成合法文章结构并通过公开校验。'
        : `第 ${index} 案先从公开画面中的具体动作开始，说明读者能够观察到什么，以及品牌怎样安排信息和体验顺序。\n\n第二段把可复用判断限定在当前材料与使用场景内，不把单一物料扩写成未经证实的商业结果，也不公开本机研究正文。`,
    },
  };
}

function fixturePng(index) {
  return Buffer.concat([
    Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=', 'base64'),
    Buffer.from([index]),
  ]);
}

test('V2 dossier contract rejects every missing field, dangling sources, silent channel gaps, short Markdown and unknown rights', () => {
  const base = v2Dossier(1);
  for (const field of ['id', 'revision', 'contentHash', 'title', 'dek', 'question', 'valueType', 'themes', 'evidenceBoundary', 'sections', 'sources', 'channels', 'openQuestions', 'visualReferences', 'webEdition']) {
    const value = structuredClone(base);
    delete value[field];
    assert.throws(() => validateResearchDossier(value, 'sixth.json'), new RegExp(`sixth\\.json: missing ${field}`));
  }
  const mutations = [
    ['dangling section source', value => value.sections[0].sourceIds = ['missing'], /sections\[0\].*missing/],
    ['silent channel gap', value => value.channels[0].sourceIds = [], /channels\[0\].sourceIds is empty/],
    ['empty Mac section', value => value.sections[0].paragraphs = [], /sections\[0\].*paragraphs/],
    ['missing public source', value => { value.sources[0].url = ''; value.sources[0].note = '缺口：无法提供直链'; }, /sources must include/],
    ['invalid deep link', value => value.id = 'nested/case', /id cannot/],
    ['invalid value type', value => value.valueType = 'space-idea', /invalid valueType/],
    ['unknown visual rights', value => value.visualReferences[0].displayRights = 'offical-media', /displayRights invalid/],
    ['short Markdown web copy', value => value.webEdition.body = '**短稿**', /invalid webEdition/],
  ];
  for (const [name, mutate, pattern] of mutations) {
    const value = structuredClone(base);
    mutate(value);
    assert.throws(() => validateResearchDossier(value, 'sixth.json'), pattern, name);
  }
});

test('V2 figure numbers are append-only in the source and the saved public projection', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'mkthot-figure-order-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  await writeResearchFixtureBase(dir);
  const root = join(dir, 'content/research-cases');
  const output = join(dir, 'site-projection.json');
  const dossier = v2Dossier(5);
  const { id } = dossier;
  const refs = [1, 2, 3].map(n => ({
    ...dossier.visualReferences[0], label: `图 ${n}`, asset: `private-${n}.png`,
    sha256: createHash('sha256').update(fixturePng(n)).digest('hex'),
  }));
  await writeFile(join(root, 'index.json'), JSON.stringify({ edition: '2026-12-04', cases: [{ id, file: 'a.json' }], leads: [] }));
  for (const [i, ref] of refs.entries()) await writeFile(join(root, 'materials', ref.asset), fixturePng(i + 1));
  const save = visualReferences => writeFile(join(root, 'a.json'), JSON.stringify({
    ...dossier, visualReferences,
    webEdition: { ...dossier.webEdition, representativeAsset: visualReferences[0]?.asset ?? '' },
  }));
  const [a, b, c] = refs;
  await save([a, b]);
  await writeOrder(dir, {});
  assert.throws(() => runResearchProjection(dir, output), /missing or invalid visual order baseline/);
  await writeOrder(dir, { [id]: [a.asset, b.asset] });
  runResearchProjection(dir, output);
  const original = await readFile(output);
  for (const [name, changed, number] of [
    ['swap', [b, a], 1], ['delete first', [b], 1], ['insert first', [c, a, b], 1], ['truncate', [a], 2],
  ]) {
    await t.test(name, async () => {
      await save(changed);
      const message = new RegExp(`${id} visual order mismatch at figure ${number}: expected private-${number}`);
      assert.throws(() => runResearchProjection(dir, output), message);
      assert.throws(() => validateProjection(output), message);
      assert.deepEqual(await readFile(output), original);
    });
  }
  await t.test('unregistered tail is blocked by both projection and validation', async () => {
    await save([a, b, c]);
    const message = /unregistered tail at figure 3.*research-visual-order\.v1\.json/;
    assert.throws(() => runResearchProjection(dir, output), message);
    assert.throws(() => validateProjection(output), message);
    assert.deepEqual(await readFile(output), original);
  });
  await t.test('append a registered tail and strip all private filenames', async () => {
    await writeOrder(dir, { [id]: [a.asset, b.asset, c.asset] });
    await save([a, b, c]);
    runResearchProjection(dir, output);
    validateProjection(output);
    const json = await readFile(output, 'utf8');
    assert.doesNotMatch(json, /private-\d\.png|research-visual-order/);
    const projection = JSON.parse(json);
    const article = projection.articles[0];
    assert.deepEqual(article.visualReferences.map(ref => ref.label), ['图 1', '图 2', '图 3']);
    article.visualReferences.reverse();
    projection.digestIssues[0].entries[0] = researchDigestEntry(article);
    await writeFile(output, JSON.stringify(projection));
    assert.throws(() => validateProjection(output), /projected visual order differs/);
  });
});

test('the public projection and built site contain no private originals, local filenames or visual order config', async () => {
  const contentRoot = fileURLToPath(new URL('../../app/content/', import.meta.url));
  const publicRoots = ['public', 'dist'].map(name => fileURLToPath(new URL(`../${name}/`, import.meta.url)));
  await assertNoLocalStudyArtifacts({ contentRoot, publicRoots });
  for (const root of publicRoots) {
    const json = await readFile(join(root, 'data/site-projection.json'), 'utf8');
    assert.doesNotMatch(json, /research-visual-order|"(?:asset|representativeAsset|sha256)"\s*:/);
  }
});

test('isolated V2 research projection preserves revisions and public fields while excluding private research data', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'mkthot-project-v2-research-'));
  try {
    await writeResearchFixtureBase(dir);
    const caseDir = join(dir, 'content/research-cases');
    const output = join(dir, 'site-projection.json');
    const entries = Array.from({ length: 5 }, (_, offset) => ({ id: researchId(offset + 1), file: `${researchId(offset + 1)}.json` }));
    await writeOrder(dir, Object.fromEntries(entries.map(entry => [entry.id, []])));

    for (let index = 1; index <= 4; index += 1) {
      const dossier = v2Dossier(index);
      await writeFile(join(caseDir, entries[index - 1].file), JSON.stringify(dossier));
      await writeFile(join(caseDir, 'materials', `official-${index}.png`), fixturePng(index));
    }
    const baselineRows = Array.from({ length: 4 }, (_, offset) => {
      const dossier = v2Dossier(offset + 1);
      return { id: dossier.id, revision: dossier.revision, contentHash: dossier.contentHash };
    });
    await writeFile(join(dir, 'var/daily-consumption/latest.json'), JSON.stringify({
      publication: { status: 'published', publishedAt: '2026-12-02T12:00:00+08:00', articleSnapshot: baselineRows },
    }));
    await writeOrder(dir, Object.fromEntries(entries.slice(0, 4).map((entry, index) => [entry.id, [`official-${index + 1}.png`]])));
    await writeFile(join(caseDir, 'index.json'), JSON.stringify({ edition: '2026-12-02', cases: entries.slice(0, 4), leads: [] }));
    runResearchProjection(dir, output);
    validateProjection(output);
    const baselineProjection = JSON.parse(await readFile(output, 'utf8'));
    await t.test('keeps four complete V2 dossiers compatible with the published baseline', () => {
      assert.equal(baselineProjection.articles.length, 4);
      assert.equal(baselineProjection.digestIssues[0].title, '4 案深研');
      assert.equal(baselineProjection.articles.every(article => Object.hasOwn(article, 'webEdition')), true);
      assert.deepEqual(baselineProjection.readingEdition.articleIds, []);
    });

    for (let index = 1; index <= 5; index += 1) {
      await writeFile(join(caseDir, entries[index - 1].file), JSON.stringify(v2Dossier(index, index === 1 ? 'r2' : 'r1')));
      await writeFile(join(caseDir, 'materials', index < 5 ? `official-${index}.png` : 'local-study.png'), fixturePng(index));
    }
    const order = Object.fromEntries(entries.map((entry, i) => [entry.id, [v2Dossier(i + 1).visualReferences[0].asset]]));
    await writeOrder(dir, order);
    await mkdir(join(dir, 'public/images'), { recursive: true });
    await writeFile(join(dir, 'public/images/revoked.png'), fixturePng(9));
    await writeFile(join(caseDir, 'index.json'), JSON.stringify({ edition: '2026-12-03', cases: entries, leads: [] }));
    runResearchProjection(dir, output);
    validateProjection(output);

    const projection = JSON.parse(await readFile(output, 'utf8'));
    await t.test('projects a same-ID revision and only counts the fifth ID as new', () => {
      assert.equal(projection.articles.length, 5);
      assert.equal(projection.counts.total, 5);
      assert.equal(projection.counts.canonicalTotal, 5);
      assert.equal(projection.digestIssues[0].title, '5 案深研');
      assert.deepEqual(projection.batches[0].articleIds, entries.map(entry => entry.id));
      assert.deepEqual(projection.readingEdition.articleIds, [researchId(5)]);
      assert.equal(projection.articles.find(article => article.id === researchId(1)).revision, 'r2');
      assert.equal(projection.articles.find(article => article.id === researchId(2)).body.length, 1);
      assert.equal(projection.articles.find(article => article.id === researchId(4)).boundary, '界'.repeat(450));
    });

    await t.test('passes through the V2 public allowlist and keeps local-study media on a source link', () => {
      for (let index = 1; index <= 5; index += 1) {
        const dossier = v2Dossier(index, index === 1 ? 'r2' : 'r1');
        const article = projection.articles.find(candidate => candidate.id === dossier.id);
        assert.equal(article.revision, dossier.revision);
        assert.equal(article.contentHash, dossier.contentHash);
        assert.equal(article.valueType, dossier.valueType);
        assert.deepEqual(article.themes, dossier.themes);
        assert.equal(article.boundary, dossier.evidenceBoundary);
        assert.deepEqual(article.webEdition, { body: dossier.webEdition.body, representativeVisualIndex: 0 });
        assert.deepEqual(article.body, dossier.webEdition.body.split('\n\n'));
        assert.deepEqual(article.visualReferences, dossier.visualReferences.map(({ label, observation, url, sourcePageUrl, displayRights, observedAt, asset }) => ({
          label, observation, ...(displayRights === 'local-study' ? { sourcePageUrl } : { url, sourcePageUrl }), displayRights, observedAt,
          ...(displayRights === 'official-media' && { publicImageUrl: `/images/${asset}` }),
        })));
        const brief = projection.digestIssues[0].entries.find(candidate => candidate.id === dossier.id);
        assert.deepEqual(brief.webEdition, article.webEdition);
        assert.deepEqual(brief.body, article.body);
        assert.equal(brief.basedOnRevision, dossier.revision);
        assert.equal(brief.basedOnContentHash, dossier.contentHash);
      }

      const workBuddy = projection.articles.find(article => article.id === researchId(5));
      assert.equal(workBuddy.visualReferences[0].displayRights, 'local-study');
      assert.equal(workBuddy.visualReferences[0].asset, undefined);
      assert.equal(workBuddy.webEdition.representativeVisualIndex, 0);
      const workBuddyBrief = projection.digestIssues[0].entries.find(entry => entry.id === workBuddy.id);
      assert.equal(workBuddyBrief.visualReferences[0].sourcePageUrl, v2Dossier(5).visualReferences[0].sourcePageUrl);
      assert.equal(workBuddyBrief.visualReferences[0].displayRights, 'source-link-only');
    });

    await t.test('copies only approved official-media bytes into the public image directory', async () => {
      for (let index = 1; index <= 4; index += 1) {
        assert.deepEqual(await readFile(join(dir, 'public/images', `official-${index}.png`)), fixturePng(index));
      }
      await assert.rejects(readFile(join(dir, 'public/images/local-study.png')), error => error.code === 'ENOENT');
      await assert.rejects(readFile(join(dir, 'public/images/revoked.png')), error => error.code === 'ENOENT');
    });

    await t.test('does not leak private fields, sentinel text, or local material paths', () => {
      const serialized = JSON.stringify(projection);
      for (const forbidden of ['sections', 'openQuestions', '/private/', '/__local/', 'file://', 'local-study.png']) {
        assert.equal(serialized.includes(forbidden), false, `public projection leaked ${forbidden}`);
      }
      for (let index = 1; index <= 5; index += 1) {
        assert.equal(serialized.includes(`PRIVATE_SECTION_SENTINEL_${index}`), false);
        assert.equal(serialized.includes(`PRIVATE_QUESTION_SENTINEL_${index}`), false);
      }

      const forbiddenKeys = new Set(['sections', 'openQuestions', 'originalText', 'asset', 'sha256', 'representativeAsset']);
      const visit = value => {
        if (Array.isArray(value)) return value.forEach(visit);
        if (!value || typeof value !== 'object') return;
        for (const [key, child] of Object.entries(value)) {
          assert.equal(forbiddenKeys.has(key), false, `public projection leaked key ${key}`);
          visit(child);
        }
      };
      visit(projection);
      for (const article of projection.articles) {
        if (article.source?.kind !== 'research-case') continue;
        assert.equal(Object.hasOwn(article.source, 'asset'), false);
        assert.equal(Object.hasOwn(article.webEdition ?? {}, 'representativeAsset'), false);
        for (const reference of article.visualReferences ?? []) {
          assert.equal(Object.hasOwn(reference, 'asset'), false);
          assert.equal(Object.hasOwn(reference, 'sha256'), false);
        }
      }
    });

    await t.test('projects an image-free WorkBuddy edition and rejects an unrecognized classification', async () => {
      const workBuddy = v2Dossier(5);
      workBuddy.visualReferences = [];
      workBuddy.webEdition = { representativeAsset: '', body: '公开来源只提供了活动文字说明，同时保留了足以让读者理解案例动作、材料范围与判断边界的完整概括。' };
      const file = join(caseDir, entries[4].file);
      await writeFile(file, JSON.stringify(workBuddy));
      await writeOrder(dir, { ...order, [workBuddy.id]: [] });
      runResearchProjection(dir, output);
      validateProjection(output);
      const projected = JSON.parse(await readFile(output));
      const article = projected.articles.find(item => item.id === workBuddy.id);
      assert.deepEqual(article.webEdition, { body: workBuddy.webEdition.body, representativeVisualIndex: null });
      assert.deepEqual(article.visualReferences, []);
      const invalid = { ...workBuddy, valueType: '空间创意' };
      await writeFile(file, JSON.stringify(invalid));
      assert.throws(() => runResearchProjection(dir, output), /invalid valueType/);
      await writeFile(file, JSON.stringify(v2Dossier(5)));
      await writeOrder(dir, order);
    });

    await t.test('strips a sensitive source note containing a local file path', async () => {
      const dossier = v2Dossier(1, 'r3');
      dossier.sources[0].note = '此资料保存在 /private/fixture.jpg';
      await writeFile(join(caseDir, entries[0].file), JSON.stringify(dossier));
      runResearchProjection(dir, output);
      assert.doesNotMatch(await readFile(output, 'utf8'), /private\/fixture|supports|"note"/);
    });

    await t.test('refuses an official-media file whose bytes do not match the declared checksum', async () => {
      const dossier = v2Dossier(1, 'r4');
      dossier.visualReferences[0].sha256 = '0'.repeat(64);
      await writeFile(join(caseDir, entries[0].file), JSON.stringify(dossier));
      assert.throws(() => runResearchProjection(dir, output), /sha256 mismatch/);
    });

    await t.test('refuses a declared visual whose material file is missing', async () => {
      const dossier = v2Dossier(1, 'r4-missing');
      dossier.visualReferences[0].asset = 'missing.png';
      dossier.webEdition.representativeAsset = 'missing.png';
      await writeFile(join(caseDir, entries[0].file), JSON.stringify(dossier));
      await writeOrder(dir, { ...order, [dossier.id]: ['missing.png'] });
      assert.throws(() => runResearchProjection(dir, output), /ENOENT|no such file/i);
      await writeOrder(dir, order);
    });

    await t.test('refuses a symbolic-link official-media source', async () => {
      const dossier = v2Dossier(1, 'r5');
      await writeFile(join(caseDir, entries[0].file), JSON.stringify(dossier));
      await rm(join(caseDir, 'materials/official-1.png'));
      await symlink(join(caseDir, 'materials/official-2.png'), join(caseDir, 'materials/official-1.png'));
      assert.throws(() => runResearchProjection(dir, output), /symbolic link/);
      await rm(join(caseDir, 'materials/official-1.png'));
      await writeFile(join(caseDir, 'materials/official-1.png'), fixturePng(1));
    });

    await t.test('refuses the same bytes registered under official-media and local-study rights', async () => {
      const official = v2Dossier(1, 'r6');
      const local = v2Dossier(5, 'r2');
      local.visualReferences[0].sha256 = official.visualReferences[0].sha256;
      await writeFile(join(caseDir, entries[0].file), JSON.stringify(official));
      await writeFile(join(caseDir, entries[4].file), JSON.stringify(local));
      await writeOrder(dir, order);
      await writeFile(join(caseDir, 'materials/local-study.png'), fixturePng(1));
      assert.throws(() => runResearchProjection(dir, output), /conflicting displayRights|also registered as local-study/);
    });

    for (let index = 1; index <= 5; index += 1) {
      await writeFile(join(caseDir, entries[index - 1].file), JSON.stringify(v2Dossier(index, index === 1 ? 'r2' : 'r1')));
      await writeFile(join(caseDir, 'materials', index < 5 ? `official-${index}.png` : 'local-study.png'), fixturePng(index));
    }
    await writeOrder(dir, order);

    const expectValidationFailure = async (name, mutate, pattern) => t.test(name, async () => {
      const invalid = structuredClone(projection);
      mutate(invalid);
      const invalidPath = join(dir, `invalid-${name.replace(/[^a-z0-9]+/gi, '-')}.json`);
      await writeFile(invalidPath, JSON.stringify(invalid));
      assert.throws(() => validateProjection(invalidPath), pattern);
    });

    await expectValidationFailure('rejects a 451-character evidence boundary', value => {
      value.articles[0].boundary = '界'.repeat(451);
    }, /boundary/i);
    await expectValidationFailure('rejects a blank evidence boundary', value => {
      value.articles[0].boundary = ' '.repeat(20);
    }, /boundary/i);
    await expectValidationFailure('rejects an empty web edition body', value => {
      value.articles[0].webEdition.body = '  ';
    }, /webEdition body/i);
    await expectValidationFailure('rejects an incorrect canonical case count', value => {
      value.counts.canonicalTotal = 4;
    }, /canonicalTotal/);
    await expectValidationFailure('rejects stale projected title against the raw dossier', value => {
      value.articles[0].title = '仍然结构合法但已经过期的公开标题';
      value.digestIssues[0].entries[0] = researchDigestEntry(value.articles[0]);
    }, /projected title\/body\/valueType\/revision\/hash differs/);
    for (const [field, inject] of [
      ['asset', value => { value.articles[0].source.asset = 'research-cases/case.json'; }],
      ['sha256', value => { value.articles[0].visualReferences[0].sha256 = 'a'.repeat(64); }],
      ['representativeAsset', value => { value.digestIssues[0].entries[0].webEdition.representativeAsset = 'local.png'; }],
    ]) {
      await expectValidationFailure('rejects a leaked ' + field, inject, new RegExp(field));
    }
    await expectValidationFailure('rejects a leaked sections field', value => {
      value.articles[0].sections = [{ title: '泄露章节', paragraphs: ['私密正文'] }];
    }, /sections/);
    await expectValidationFailure('rejects a leaked openQuestions field', value => {
      value.articles[0].openQuestions = ['私密问题'];
    }, /openQuestions/);
    await expectValidationFailure('rejects a leaked originalText field', value => {
      value.articles[0].originalText = ['私密原文'];
    }, /originalText/);
    await expectValidationFailure('rejects an invalid value type', value => {
      value.articles[0].valueType = '空间创意';
    }, /value type/i);
    await expectValidationFailure('rejects tampered value type counts', value => {
      value.counts.valueTypes['interesting-case'] += 1;
    }, /count mismatch/i);
    await expectValidationFailure('rejects a negative representative visual index', value => {
      value.articles[0].webEdition.representativeVisualIndex = -1;
    }, /representativeVisualIndex/i);
    await expectValidationFailure('rejects a fractional representative visual index', value => {
      value.articles[0].webEdition.representativeVisualIndex = 0.5;
    }, /representativeVisualIndex/i);
    await expectValidationFailure('rejects a private path in web body', value => {
      value.articles[0].webEdition.body = '公开摘要误带了 /private/fixture.png 本机路径。';
    }, /local path|private/i);
    await expectValidationFailure('rejects a file URL in sources', value => {
      value.articles[0].sources[0].url = 'file:///private/fixture.png';
    }, /file:\/\/|source protocol|local path/i);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test('public artifact scan rejects local-study filenames, checksums, and copied originals', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'mkthot-public-artifact-scan-'));
  try {
    const contentRoot = join(dir, 'content');
    const caseRoot = join(contentRoot, 'research-cases');
    const publicRoot = join(dir, 'public');
    await mkdir(caseRoot, { recursive: true });
    await mkdir(publicRoot, { recursive: true });
    const bytes = Buffer.from('local-study-original');
    const sha256 = createHash('sha256').update(bytes).digest('hex');
    const approvedBytes = fixturePng(7);
    const approvedHash = createHash('sha256').update(approvedBytes).digest('hex');
    await writeFile(join(caseRoot, 'index.json'), JSON.stringify({ cases: [{ id: 'fixture', file: 'fixture.json' }] }));
    const dossier = v2Dossier(1);
    dossier.id = 'fixture';
    dossier.visualReferences = [
      { ...dossier.visualReferences[0], asset: 'private-original.png', sha256, displayRights: 'local-study' },
      { ...dossier.visualReferences[0], asset: 'approved.png', sha256: approvedHash, displayRights: 'official-media' },
    ];
    dossier.webEdition.representativeAsset = 'approved.png';
    await writeFile(join(caseRoot, 'fixture.json'), JSON.stringify(dossier));
    await mkdir(join(publicRoot, 'images'));
    await writeFile(join(publicRoot, 'images/approved.png'), approvedBytes);
    await writeFile(join(publicRoot, 'safe.txt'), 'safe public content');
    await assert.doesNotReject(assertNoLocalStudyArtifacts({ contentRoot, publicRoots: [publicRoot] }));
    const baseline = join(publicRoot, 'research-visual-order.v1.json');
    await writeFile(baseline, '{}');
    await assert.rejects(assertNoLocalStudyArtifacts({ contentRoot, publicRoots: [publicRoot] }), /visual order baseline/);
    await rm(baseline);
    await writeFile(join(publicRoot, 'safe.txt'), 'approved.png');
    await assert.rejects(assertNoLocalStudyArtifacts({ contentRoot, publicRoots: [publicRoot] }), /bare material filename/);
    await writeFile(join(publicRoot, 'safe.txt'), '/images/approved.png');
    await writeFile(join(publicRoot, 'images/revoked.png'), fixturePng(8));
    await assert.rejects(assertNoLocalStudyArtifacts({ contentRoot, publicRoots: [publicRoot] }), /not in the official-media allowlist/);
    await rm(join(publicRoot, 'images/revoked.png'));
    await rm(join(publicRoot, 'images/approved.png'));
    await symlink(join(caseRoot, 'fixture.json'), join(publicRoot, 'images/approved.png'));
    await assert.rejects(assertNoLocalStudyArtifacts({ contentRoot, publicRoots: [publicRoot] }), /not a regular public image/);
    await rm(join(publicRoot, 'images/approved.png'));
    await writeFile(join(publicRoot, 'images/approved.png'), approvedBytes);
    await writeFile(join(publicRoot, 'bundle.js'), `const leaked = "private-original.png:${sha256}";`);
    await assert.rejects(assertNoLocalStudyArtifacts({ contentRoot, publicRoots: [publicRoot] }), /exposes local-study material/);
    await writeFile(join(publicRoot, 'bundle.js'), 'clean');
    await writeFile(join(publicRoot, 'copied.png'), bytes);
    await assert.rejects(assertNoLocalStudyArtifacts({ contentRoot, publicRoots: [publicRoot] }), /exposes local-study material/);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test('V2 guards case identity, every source and visual link, representative and figure anchors before writing', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'mkthot-v2-guards-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  await writeResearchFixtureBase(dir);
  const root = join(dir, 'content/research-cases');
  const output = join(dir, 'projection.json');
  const dossier = v2Dossier(1);
  const { id } = dossier;
  const blocked = 'https://example.com/retired';
  const hash = createHash('sha256').update(urlKey(blocked)).digest('hex');
  const registry = JSON.parse(await readFile(new URL('../../app/config/purged-selection-hashes.v1.json', import.meta.url)));
  assert.equal(new Set(registry.urlKeySha256).size, 370);
  // Keep all real hashes; add a synthetic match without retrieving any purged URL.
  registry.urlKeySha256.push(hash);
  await writeFile(join(dir, 'config/purged-selection-hashes.v1.json'), JSON.stringify(registry));
  await writeFile(join(root, 'index.json'), JSON.stringify({ edition: '2026-12-04', cases: [{ id, file: 'a.json' }], leads: [] }));
  await writeFile(join(root, 'materials/official-1.png'), fixturePng(1));
  await writeOrder(dir, { [id]: ['official-1.png'] });
  const save = value => writeFile(join(root, 'a.json'), JSON.stringify(value));
  dossier.webEdition.body += ' [ 图 01 ]';
  await save(dossier);
  runResearchProjection(dir, output);
  const previous = await readFile(output);
  for (const [name, mutate, pattern] of [
    ['public source', value => value.sources.push({ ...value.sources[0], id: 'source-retired', url: blocked }), /retired case blocked.*opaque hash/],
    ['visual URL', value => value.visualReferences[0].url = blocked, /retired case blocked.*opaque hash/],
    ['visual source page', value => value.visualReferences[0].sourcePageUrl = blocked, /retired case blocked.*opaque hash/],
    ['missing representative', value => value.webEdition.representativeAsset = 'missing.png', /representativeAsset/],
    ['web figure zero', value => value.webEdition.body += ' [ 图 00 ]', /图 00 .*outside visualReferences/],
    ['web figure overflow', value => value.webEdition.body += ' `[图2]`', /图 2 .*outside visualReferences/],
    ['boundary overflow', value => value.evidenceBoundary += ' [ 图 02 ]', /图 02 .*outside visualReferences/],
    ['section overflow', value => value.sections[0].paragraphs.push('[ 图 3 ]'), /图 3 .*outside visualReferences/],
  ]) {
    await t.test(name, async () => {
      const invalid = structuredClone(dossier);
      mutate(invalid);
      await save(invalid);
      assert.throws(() => runResearchProjection(dir, output), pattern);
      assert.deepEqual(await readFile(output), previous);
    });
  }
  await save(dossier);
  await writeFile(join(dir, 'config/retired-cases.v1.json'), JSON.stringify({
    schemaVersion: 'mkthot-retired-cases-1.0.0',
    records: [{ recordId: 'fixture', articleId: id, status: 'retired', retiredReason: 'fixture', retiredAt: '2026-01-01T00:00:00Z' }],
  }));
  assert.throws(() => runResearchProjection(dir, output), /retired case blocked.*articleId/);
  assert.deepEqual(await readFile(output), previous);
});
