import test from'node:test';import assert from'node:assert/strict';import{stampDeepReview,validateDeepReading}from'./deep-reading-contract.mjs';
test('deep review binds the actual displayed text and cannot survive an unreviewed edit',()=>{const item={articleId:'case',title:'案例',revision:'r1',body:['具体动作'],value:'判断',boundary:'边界',reviewDetailSections:[{title:'选择与比较',paragraphs:['细节与证据']}],reviewSources:[{url:'https://example.com'}]};item.reviewDisposition=stampDeepReview(item,'review','已逐篇核对');assert.doesNotThrow(()=>validateDeepReading(item));item.body[0]='未经复核的新说法';assert.throws(()=>validateDeepReading(item),/stale/);});
test('ready label alone cannot admit an article, and removal preserves unreviewed historical text',()=>{assert.throws(()=>validateDeepReading({reviewDisposition:{status:'ready'}}),/missing/);assert.doesNotThrow(()=>validateDeepReading({reviewDisposition:{status:'reject-value'},body:['历史原稿']}));});

test('an excluded topic cannot reappear with a formerly valid article approval', () => {
  const record = {
    id: 'excluded', revision: 'r1', reviewDetailSections: [{title: '材料', items: ['图一']}],
    reviewSources: [{url: 'https://example.org/source'}],
    selectionReview: {decision: 'exclude', priority: 'normal', basis: 'source-review', reason: '核心材料缺失'},
  };
  record.reviewDisposition = stampDeepReview(record, 'earlier-review', '旧版通过');
  assert.throws(() => validateDeepReading(record), /excluded article/);
});
