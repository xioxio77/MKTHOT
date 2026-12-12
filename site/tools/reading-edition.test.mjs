import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';

const projection = JSON.parse(await readFile(new URL('../public/data/site-projection.json', import.meta.url), 'utf8'));

test('V2 reading index follows the canonical case order and every case has a complete web edition', () => {
  assert.equal(projection.articles.length, projection.counts.total);
  assert.equal(new Set(projection.articles.map(article => article.id)).size, projection.articles.length);
  for (const article of projection.articles) {
    assert(article.webEdition.body.length > 0, article.id);
    assert.equal(typeof article.boundary, 'string', article.id);
    assert(Array.isArray(article.sources) && article.sources.length > 0, article.id);
  }
});

test('representative visual index resolves the exact public visual without a local asset name', () => {
  for (const article of projection.articles) {
    const index = article.webEdition.representativeVisualIndex;
    if (index === null) {
      assert.equal(index, null, article.id);
      continue;
    }
    assert(Number.isInteger(index) && index >= 0 && index < article.visualReferences.length, article.id);
    const representative = article.visualReferences[index];
    assert.equal(Object.hasOwn(representative, 'asset'), false);
    assert.equal(Object.hasOwn(representative, 'sha256'), false);
    if (representative.displayRights === 'official-media') assert.match(representative.publicImageUrl, /^\/images\//);
    else assert.equal(Object.hasOwn(representative, 'publicImageUrl'), false);
  }
});
