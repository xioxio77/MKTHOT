import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { validateDateFact, validateResearchFields, validateRelations } from './research-contract.mjs';
const contract = JSON.parse(await readFile(new URL('../../app/config/learning-model.v1.json',import.meta.url)));
const unknown = {value:null,precision:'unknown',basis:'原材料未能确认'};
test('date precision preserves uncertainty and rejects normalized invalid days and missing timezone', () => {
  for (const value of [{value:'2024-01',precision:'month',basis:'案例月份'},unknown,{value:'2026-10-27',end:'2026-10-29',precision:'range',basis:'分阶段发生'},{value:'2026-10-28T00:00:00+08:00',precision:'timestamp',basis:'实际收录回执'}]) assert.equal(validateDateFact(value),value);
  for (const value of [{value:'2026-02-30',precision:'day'},{value:'2026-10-28T08:00:00',precision:'timestamp'},{value:'2026-10-28',precision:'unknown'},{value:'2026-10-28',end:'2026-10-27',precision:'range'}]) assert.throws(()=>validateDateFact({...value,basis:'错误日期测试'}));
});
test('learning needs controlled tasks and four distinct time facts; details reject empty sections', () => {
  const item={learning:{primaryTask:'brand-assets',question:'怎样让悬念回到品牌资产？',mechanisms:['悬念结算'],researchTrack:'classic-library',readingForm:'case-study'},timeline:Object.fromEntries(['eventOccurredAt','sourcePublishedAt','collectedAt','editorialPublishedAt'].map(k=>[k,unknown]))};
  assert.equal(validateResearchFields(item,contract),item);
  assert.throws(()=>validateResearchFields({...item,learning:{...item.learning,primaryTask:'new-per-article-task'}},contract));
  assert.throws(()=>validateResearchFields({...item,timeline:{sourcePublishedAt:unknown}},contract));
  assert.throws(()=>validateResearchFields({reviewDetailSections:[{title:'空小节',items:[]}]},contract));
});
test('event relations require live article identities, distinct members and traceable evidence', () => {
  const relation={schemaVersion:'mkthot-content-relations-1',events:[{id:'dove-event',title:'德芙事件',basis:'同一活动争议的事实与责任视角',occurredAt:unknown,members:[{articleId:'a',role:'事件事实'},{articleId:'b',role:'责任分析'}],evidenceUrls:['https://example.com/source']}]};
  assert.equal(validateRelations(relation,[{id:'a'},{id:'b'}]),relation);
  assert.throws(()=>validateRelations(relation,[{id:'a'}]),/missing/);
  const duplicate=structuredClone(relation);duplicate.events[0].members[1].articleId='a';assert.throws(()=>validateRelations(duplicate,[{id:'a'}]),/distinct/);
});
test('visual references carry observations and source links but cannot smuggle private image assets', () => {
 const ref={label:'实际画面',url:'https://example.com/source',observation:'现场画面中箭头、方向距离与品牌产品区同时存在，可回到来源核对。',observedAt:'2026-10-28',displayRights:'source-link-only'};
 assert.doesNotThrow(()=>validateResearchFields({visualReferences:[ref]},contract));
 assert.throws(()=>validateResearchFields({visualReferences:[{...ref,imagePath:'/private/photo.png'}]},contract),/cannot be republished/);
 assert.throws(()=>validateResearchFields({visualReferences:[{...ref,url:'file:///private/photo.png'}]},contract),/source required/);
});
