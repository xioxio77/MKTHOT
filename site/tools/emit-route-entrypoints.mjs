import { mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { gzipSync, gunzipSync } from 'node:zlib';

const siteRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STATIC_ROUTES = ['evaluate'];
const SAFE_ARTICLE_ID = /^[A-Za-z0-9][A-Za-z0-9._~-]*$/;

async function writeHtml(file, html) {
  await mkdir(path.dirname(file), { recursive: true });
  await writeFile(file, html, 'utf8');
}

function outputWithin(distDir, ...segments) {
  const file = path.resolve(distDir, ...segments);
  const relative = path.relative(path.resolve(distDir), file);
  if (!relative || relative.startsWith('..') || path.isAbsolute(relative)) throw new Error(`route output escapes dist: ${file}`);
  return file;
}

export async function emitRouteEntrypoints({
  distDir = path.join(siteRoot, 'dist'),
  projectionPath = path.join(distDir, 'data/site-projection.json'),
} = {}) {
  const [html, projectionText] = await Promise.all([
    readFile(path.join(distDir, 'index.html'), 'utf8'),
    readFile(projectionPath, 'utf8'),
  ]);
  if (!html.includes('<div id="root"></div>')) throw new Error('built index.html is not the MKTHOT application shell');
  const projection = JSON.parse(projectionText);
  if (!Array.isArray(projection.articles) || !Array.isArray(projection.rejectedArticles)) {
    throw new Error('public projection must provide articles and rejectedArticles arrays');
  }
  // Historical and rejected records never receive public reader routes.
  const articles = projection.articles;
  const ids = new Set();
  for (const article of articles) {
    if (!article || typeof article.id !== 'string' || !SAFE_ARTICLE_ID.test(article.id)) {
      throw new Error(`unsafe or missing public article id: ${String(article?.id)}`);
    }
    if (ids.has(article.id)) throw new Error(`duplicate public article id: ${article.id}`);
    ids.add(article.id);
  }

  const outputs = [];
  const notFoundPath = outputWithin(distDir, '404.html');
  await writeHtml(notFoundPath, html);
  outputs.push(notFoundPath);
  for (const route of STATIC_ROUTES) {
    const files = [outputWithin(distDir, `${route}.html`), outputWithin(distDir, route, 'index.html')];
    for (const file of files) { await writeHtml(file, html); outputs.push(file); }
  }
  for (const id of ids) {
    const files = [outputWithin(distDir, 'evaluate', `${id}.html`), outputWithin(distDir, 'evaluate', id, 'index.html')];
    for (const file of files) { await writeHtml(file, html); outputs.push(file); }
  }
  const compressed = gzipSync(Buffer.from(projectionText), { level: 9 });
  if (!gunzipSync(compressed).equals(Buffer.from(projectionText))) throw new Error('compressed projection changed bytes');
  const compressedPath = outputWithin(distDir, 'data', 'site-projection.json.gz');
  await mkdir(path.dirname(compressedPath), { recursive: true });
  await writeFile(compressedPath, compressed);
  return { staticRoutes: STATIC_ROUTES.length, articles: ids.size, generatedHtmlFiles: outputs.length, outputs,
    transfer: { plainBytes: Buffer.byteLength(projectionText), compressedBytes: compressed.length, path: compressedPath } };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const result = await emitRouteEntrypoints();
  process.stdout.write(`${JSON.stringify({
    staticRoutes: result.staticRoutes,
    articles: result.articles,
    generatedHtmlFiles: result.generatedHtmlFiles,
    transfer: result.transfer,
  })}\n`);
}
