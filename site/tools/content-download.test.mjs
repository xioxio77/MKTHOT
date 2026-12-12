import test from 'node:test';
import assert from 'node:assert/strict';
import { gzipSync, gunzipSync } from 'node:zlib';
import { readFile, mkdtemp, mkdir, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { downloadProjection } from '../src/lib/content-download.ts';
import { emitRouteEntrypoints } from './emit-route-entrypoints.mjs';

const data = {schemaVersion:'1.4',counts:{total:1},batches:[],articles:[{id:'one',revision:'r1',body:['正文保持完整']}],rejectedArticles:[]};
const plain = JSON.stringify(data);
const gzip = gzipSync(plain);

test('compressed and host-decoded assets preserve the full projection', async () => {
  for (const body of [gzip, plain]) {
    const calls=[];
    const result=await downloadProjection({fetcher:async(url,init)=>{
      calls.push(url);assert.equal(init.cache,'no-cache');return new Response(body);
    }});
    assert.deepEqual(result,data);assert.deepEqual(calls,['/data/site-projection.json.gz']);
  }
});

test('missing or invalid compressed assets fall back once; older browsers use plain JSON directly', async () => {
  for (const first of [()=>new Response('',{status:404}),()=>new Response('<html>SPA fallback</html>'),()=>new Response(gzip.subarray(0,15))]) {
    const calls=[];
    assert.deepEqual(await downloadProjection({fetcher:async(url)=>{
      calls.push(url);return calls.length===1?first():new Response(plain);
    }}),data);
    assert.deepEqual(calls,['/data/site-projection.json.gz','/data/site-projection.json']);
  }
  const calls=[];
  assert.deepEqual(await downloadProjection({decompressor:null,fetcher:async(url)=>{calls.push(url);return new Response(plain);}}),data);
  assert.deepEqual(calls,['/data/site-projection.json']);
});

test('an interrupted response body retries the smaller asset once and can recover', async () => {
  const calls=[];let retries=0;
  const result=await downloadProjection({onRetry:()=>retries++,fetcher:async(url)=>{
    calls.push(url);
    return calls.length===1?new Response(new ReadableStream({start(c){c.error(new TypeError('connection closed'));}})):new Response(gzip);
  }});
  assert.deepEqual(result,data);assert.equal(retries,1);
  assert.deepEqual(calls,['/data/site-projection.json.gz','/data/site-projection.json.gz']);
});

test('the deadline covers stalled headers and body, aborts each request and stops after two attempts', async () => {
  for (const stallAt of ['headers','body']) {
    const signals=[];let retries=0;
    await assert.rejects(downloadProjection({timeoutMs:10,onRetry:()=>retries++,fetcher:async(_url,init)=>{
      signals.push(init.signal);
      if(stallAt==='headers')return new Promise(()=>{});
      return new Response(new ReadableStream({start(c){c.enqueue(new Uint8Array([31,139]));}}));
    }}),/超时/);
    assert.equal(signals.length,2);assert(signals.every(s=>s.aborted));assert.equal(retries,1);
  }
});

test('cancellation never retries and permanent service errors do not loop', async () => {
  const controller=new AbortController();let calls=0;
  const pending=downloadProjection({signal:controller.signal,fetcher:async()=>{calls++;return new Promise(()=>{});}});
  controller.abort();await assert.rejects(pending,{name:'AbortError'});assert.equal(calls,1);
  await assert.rejects(downloadProjection({signal:controller.signal,fetcher:async()=>{throw new Error('must not fetch');}}),{name:'AbortError'});
  calls=0;
  await assert.rejects(downloadProjection({fetcher:async()=>{calls++;return new Response('',{status:503});}}),/服务暂时不可用/);
  assert.equal(calls,2);
});

test('build compression is byte-exact and is replaced on the next build', async () => {
  const root=await mkdtemp(join(tmpdir(),'mkthot-content-transfer-'));
  try {
    await mkdir(join(root,'data'));
    await writeFile(join(root,'index.html'),'<div id="root"></div>');
    for (const revision of ['first','second']) {
      const bytes=JSON.stringify({...data,generatedAt:revision},null,2)+'\n';
      await writeFile(join(root,'data/site-projection.json'),bytes);
      const result=await emitRouteEntrypoints({distDir:root});
      const built=await readFile(join(root,'data/site-projection.json.gz'));
      assert.equal(gunzipSync(built).toString(),bytes);
      assert.equal(result.transfer.plainBytes,Buffer.byteLength(bytes));
      assert.equal(result.transfer.compressedBytes,built.length);
    }
  } finally {await rm(root,{recursive:true,force:true});}
});
