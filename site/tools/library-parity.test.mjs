import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import test from 'node:test';
import { build } from 'esbuild';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

test('V2 reader consumes the complete public case projection without mounting the V1 private shell', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'mkthot-v2-reader-'));
  const bundle = join(directory, 'app.mjs');
  try {
    await build({
      entryPoints: [fileURLToPath(new URL('../src/App.tsx', import.meta.url))],
      outfile: bundle,
      bundle: true,
      platform: 'browser',
      format: 'esm',
      jsx: 'automatic',
      logLevel: 'silent',
    });
    const [javascript, projectionText] = await Promise.all([
      readFile(bundle, 'utf8'),
      readFile(new URL('../public/data/site-projection.json', import.meta.url), 'utf8'),
    ]);
    const projection = JSON.parse(projectionText);
    assert.equal(projection.articles.length, projection.counts.total);
    assert(projection.articles.length > 0);
    for (const article of projection.articles) {
      assert.equal(typeof article.webEdition?.body, 'string', article.id);
      const index = article.webEdition.representativeVisualIndex;
      assert(index === null || (Number.isInteger(index) && index >= 0 && index < article.visualReferences.length), article.id);
      assert.equal(Object.hasOwn(article.webEdition, 'representativeAsset'), false);
      for (const visual of article.visualReferences) {
        assert.equal(Object.hasOwn(visual, 'asset'), false);
        assert.equal(Object.hasOwn(visual, 'sha256'), false);
      }
    }
    assert.doesNotMatch(javascript, /functions\/v1\/app\?route=session|营销日报|历史样刊|case-material-index/);
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
});
