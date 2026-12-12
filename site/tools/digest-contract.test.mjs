import test from 'node:test';
import assert from 'node:assert/strict';
import { briefHash, DIGEST_SCHEMA, projectDigest } from './digest-contract.mjs';

function brief(id) {
 const entry = {
  id, revision: 'fixture-r1', title: '合成简报', body: ['用于检验日报正文、身份与审核绑定的合成段落。'.repeat(6)],
  whyWorth: '检验简报入口', value: '身份稳定', boundary: '测试专用', category: '测试', themes: ['合同'],
  valueType: 'learnable-play', publishedAt: null, dateKind: null,
  sources: [1, 2].map(n => ({publisher: '合成来源', title: '合成证据', url: `https://example.org/${id}/${n}`,
   type: 'independent', note: '合成证据说明', supports: ['正文']})),
 };
 entry.review = {status: 'approved', contentHash: briefHash(entry), reviewedBy: 'fixture',
  reviewedAt: '2026-11-13T00:00:00Z', basis: 'fixture'};
 return entry;
}
const source = {schemaVersion: DIGEST_SCHEMA, issues: ['daily', 'retrospective'].map((kind, i) => ({
 id: `fixture-${kind}`, kind, title: '合成期次', publishedAt: '2026-11-13',
 coverage: {from: '2026-11-12', to: '2026-11-13'},
 entries: Array.from({length: i === 0 ? 2 : 1}, (_, n) => brief(`fixture-${kind}-${n}`)),
}))};
const fresh = () => structuredClone(source);
test('reviewed digest has stable identity and projects no private extensions', () => {
 const d=fresh();d.issues[0].entries[0].personalNote='private';d.issues[0].entries[0].sources[0].localPath='/private/no';
 const out=projectDigest(d);
 assert.deepEqual(out.map(i=>[i.id,i.entries.length]),[['fixture-daily',2],['fixture-retrospective',1]]);
 assert.ok(!JSON.stringify(out).includes('private'));
 assert.ok(!JSON.stringify(out).includes('reviewedBy'));
});
test('changed body cannot reuse approval',()=>{
 const d=fresh();d.issues[0].entries[0].body[0]+='修改';
 assert.throws(()=>projectDigest(d),/stale/);
});
test('excluded case or URL cannot reenter as a digest',()=>{
 const e=source.issues[0].entries[0];
 assert.throws(()=>projectDigest(fresh(),{rejectedIds:new Set([e.id])}),/excluded/);
 assert.throws(()=>projectDigest(fresh(),{rejectedUrls:new Set([e.sources[0].url])}),/excluded/);
});
test('short edition binds old source version',()=>{
 const e=source.issues[0].entries[0];
 assert.throws(()=>projectDigest(fresh(),{articles:[{id:e.id,revision:'changed',contentHash:'changed'}]}),/basis/);
});
test('duplicate case and invalid date fail closed',()=>{
 const d=fresh();d.issues[0].entries.push(d.issues[0].entries[0]);
 assert.throws(()=>projectDigest(d),/duplicate/);
 const b=fresh();b.issues[0].coverage.from='2026-02-30';
 assert.throws(()=>projectDigest(b),/invalid/);
});

test('existing source cannot be renamed into a second case',()=>{
 const e=source.issues[0].entries[0];
 assert.throws(()=>projectDigest(fresh(),{articles:[{id:'other',sources:[{url:e.sources[0].url}]}]}),/identity/);
});

test('URL variants do not bypass exclusion or identity',()=>{
 const e=source.issues[0].entries[0], variant=e.sources[1].url+'#tracked';
 assert.throws(()=>projectDigest(fresh(),{rejectedUrls:new Set([variant])}),/excluded/);
 assert.throws(()=>projectDigest(fresh(),{articles:[{id:'renamed',sources:[{url:'https://example.org/unrelated'},{url:variant}]}]}),/identity/);
});
test('fragmented full-text excerpts are rejected',()=>{
 const d=fresh();d.issues[0].entries[0].sources[0].excerpts=Array(10).fill('a'.repeat(100));
 assert.throws(()=>projectDigest(d),/excerpt/);
});
test('comparison sources referencing retired cases are allowed while non-comparison sources are blocked',async()=>{
 const { buildRetirementRegistry, RETIRED_CASES_SCHEMA } = await import('../../app/scripts/retired-cases.mjs');
 const d=fresh(), e=d.issues[0].entries[0];
 const registry = buildRetirementRegistry({
  retiredDocument: {
   schemaVersion: RETIRED_CASES_SCHEMA,
   records: [{
    recordId: 'retired-comp-check',
    articleId: 'retired-other',
    title: 'Retired Other',
    canonicalUrl: e.sources[0].url,
    urlScope: 'case-specific',
    status: 'retired',
    retiredReason: 'rejected',
    retiredAt: '2026-11-13T00:00:00Z',
   }],
  },
 });
 assert.throws(()=>projectDigest(d,{retirementRegistry:registry}),/retired case blocked/);
 const withComparison = fresh();
 withComparison.issues[0].entries[0].sources[0].type = 'comparison';
 assert.throws(()=>projectDigest(withComparison,{rejectedUrls:new Set(['https://unrelated.example.com'])}),/comparison|review|stale/);
 // When rejectedUrls contains a comparison-only source, non-retired entry passes
 const cmpEntry = structuredClone(e);
 cmpEntry.sources.push({
  publisher: 'Meihua', title: 'Comparison Case', url: 'https://example.org/comparison',
  type: 'comparison', note: 'contrast benchmark', supports: ['benchmark'], excerpts: [],
 });
 cmpEntry.review = { ...cmpEntry.review, contentHash: briefHash(cmpEntry) };
 const docCmp = { schemaVersion: d.schemaVersion, issues: [{ ...d.issues[0], entries: [cmpEntry] }] };
 const projected = projectDigest(docCmp, { rejectedUrls: new Set(['https://example.org/comparison']) });
 assert.equal(projected[0].entries.length, 1);
});
