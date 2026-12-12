import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import test from 'node:test';
import { build } from 'esbuild';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { emitRouteEntrypoints } from './emit-route-entrypoints.mjs';

test('emitter creates only known static and article shells without embedding projection or private data', async () => {
  const root = await mkdtemp(path.join(tmpdir(), 'mkthot-route-entrypoints-'));
  const dist = path.join(root, 'dist');
  const projectionPath = path.join(root, 'site-projection.json');
  const html = '<!doctype html><html><body><div id="root"></div><script src="/assets/app.js"></script></body></html>';
  const projection = {
    articles: [{ id: 'article-one', title: 'PRIVATE-SENTINEL-TITLE' }, { id: 'article-two' }],
    rejectedArticles: [{ id: 'rejected-three', editorialReason: 'PRIVATE-SENTINEL-REASON' }],
    events: [{ id: 'event-dove' }],
    readingEditions: [{id:'edition-one'}],
    readingGuide: {paths:[{id:'compare-one'}]},
  };
  try {
    await mkdir(dist, { recursive: true });
    await writeFile(path.join(dist, 'index.html'), html);
    await writeFile(projectionPath, JSON.stringify(projection));
    const result = await emitRouteEntrypoints({ distDir: dist, projectionPath });
    assert.deepEqual({ staticRoutes: result.staticRoutes, articles: result.articles, generatedHtmlFiles: result.generatedHtmlFiles }, {
      staticRoutes: 1, articles: 2, generatedHtmlFiles: 7,
    });
    assert(result.outputs.every(file => path.relative(dist, file) && !path.relative(dist, file).startsWith('..')));
    for (const relative of [
      '404.html', 'evaluate.html', 'evaluate/index.html',
      'evaluate/article-one.html', 'evaluate/article-one/index.html',
      'evaluate/article-two.html', 'evaluate/article-two/index.html',
    ]) {
      const output = await readFile(path.join(dist, relative), 'utf8');
      assert.equal(output, html, relative);
      assert.doesNotMatch(output, /PRIVATE-SENTINEL/);
    }
    await assert.rejects(readFile(path.join(dist, 'evaluate/rejected-three.html'), 'utf8'), { code: 'ENOENT' });
    await assert.rejects(readFile(path.join(dist, 'evaluate/unknown.html'), 'utf8'), { code: 'ENOENT' });
  } finally { await rm(root, { recursive: true, force: true }); }
});

test('emitter fails closed on duplicate or unsafe article identities and malformed projection', async () => {
  const root = await mkdtemp(path.join(tmpdir(), 'mkthot-route-invalid-'));
  const dist = path.join(root, 'dist');
  const projectionPath = path.join(root, 'projection.json');
  try {
    await mkdir(dist, { recursive: true });
    await writeFile(path.join(dist, 'index.html'), '<div id="root"></div>');
    for (const [projection, pattern] of [
      [{ articles: [{ id: 'same' }, { id: 'same' }], rejectedArticles: [] }, /duplicate/],
      [{ articles: [{ id: '.' }], rejectedArticles: [] }, /unsafe/],
      [{ articles: [{ id: '..' }], rejectedArticles: [] }, /unsafe/],
      [{ articles: [{ id: '../private' }], rejectedArticles: [] }, /unsafe/],
      [{ articles: [{ id: 'nested/private' }], rejectedArticles: [] }, /unsafe/],
      [{ articles: [], rejectedArticles: null }, /must provide/],
    ]) {
      await writeFile(projectionPath, JSON.stringify(projection));
      await assert.rejects(emitRouteEntrypoints({ distDir: dist, projectionPath }), pattern);
    }
  } finally { await rm(root, { recursive: true, force: true }); }
});

test('public hrefs use explicit html files while route parsing keeps existing internal paths and queries', async () => {
  const root = await mkdtemp(path.join(tmpdir(), 'mkthot-router-bundle-'));
  const bundle = path.join(root, 'router.mjs');
  globalThis.window = {
    location: { pathname: '/evaluate/index.html', search: '?theme=AI%20%C3%97%20%E8%90%A5%E9%94%80', origin: 'https://example.test' },
    history: { pushState() {} },
    addEventListener() {}, removeEventListener() {}, scrollTo() {}, scrollY: 0,
  };
  try {
    await build({
      entryPoints: [fileURLToPath(new URL('../src/lib/router.tsx', import.meta.url))],
      outfile: bundle, bundle: true, platform: 'node', format: 'esm', jsx: 'automatic', logLevel: 'silent',
    });
    const router = await import(`${pathToFileURL(bundle).href}?v=${Date.now()}`);
    assert.equal(router.publicHref('/'), '/');
    assert.equal(router.publicHref('/evaluate?theme=AI%20%C3%97%20%E8%90%A5%E9%94%80'), '/evaluate.html?theme=AI%20%C3%97%20%E8%90%A5%E9%94%80');
    assert.equal(router.publicHref('/evaluate/article-one?scope=all#sources'), '/evaluate/article-one.html?scope=all#sources');
    assert.equal(router.publicHref('/archive?tab=ledger'), '/archive.html?tab=ledger');
    assert.equal(router.publicHref('/progress'), '/progress.html');
    assert.equal(router.publicHref('/qualified'), '/qualified.html');
    assert.equal(router.publicHref('/events/event-dove'), '/events/event-dove.html');
    assert.equal(router.publicHref('/editions/edition-one'), '/editions/edition-one.html');
    assert.equal(router.publicHref('/study/compare-one'), '/study/compare-one.html');
    assert.equal(router.publicHref('https://outside.example/evaluate'), 'https://outside.example/evaluate');
    assert.equal(router.normalizePublicPathname('/evaluate.html'), '/evaluate');
    assert.equal(router.normalizePublicPathname('/evaluate/index.html'), '/evaluate');
    assert.equal(router.normalizePublicPathname('/evaluate/article-one.html'), '/evaluate/article-one');
    assert.equal(router.normalizePublicPathname('/evaluate/article-one/index.html'), '/evaluate/article-one');
    assert.equal(router.normalizePublicPathname('/index.html'), '/');
    assert.equal(router.locationRouteKey(), '/evaluate?theme=AI%20%C3%97%20%E8%90%A5%E9%94%80');
  } finally { await rm(root, { recursive: true, force: true }); }
});

test('public shell declares a valid favicon at the browser default URL', async () => {
  const html = await readFile(new URL('../index.html', import.meta.url), 'utf8');
  assert.match(html, /<link rel="icon" href="\/favicon\.ico" sizes="32x32" \/>/);
  const ico = await readFile(new URL('../public/favicon.ico', import.meta.url));
  assert.equal(ico.readUInt16LE(0), 0);
  assert.equal(ico.readUInt16LE(2), 1);
  assert.equal(ico.readUInt16LE(4), 1);
  assert.equal(ico[6], 32);
  assert.equal(ico[7], 32);
  assert.equal(ico.readUInt16LE(10), 1);
  assert.equal(ico.readUInt16LE(12), 32);
  assert.equal(ico.readUInt32LE(18), 22);
  assert.equal(ico.readUInt32LE(14), ico.length - 22);
  assert.equal(ico.subarray(22, 30).toString('hex'), '89504e470d0a1a0a');
});

test('V2 article reader keeps figure anchors and excludes retired private controls', async () => {
  const source = await readFile(new URL('../src/pages/ArticleDetail.tsx', import.meta.url), 'utf8');
  assert.match(source, /className="figure-anchor"/);
  assert.match(source, /<code key=/);
  assert.doesNotMatch(source, /FeedbackPanel|PersonalPanel|OwnerGate|编辑台账/);
  const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
  assert.doesNotMatch(app, /loadPersonalSession|usePersonalAccess|\/progress|\/archive/);
  assert.match(app, /<h1>无此文章<\/h1>/);
});
