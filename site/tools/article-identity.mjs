import { createHash } from 'node:crypto';

export const CONTENT_POOLS = [
  { file: 'personal-mvp-case-content.v1.json', key: 'cases' },
  { file: 'item-insights.v1.json', key: 'insights' },
  { file: 'evaluation-backfill.v1.json', key: 'items' },
];
export function articleIdentity(asset, item) {
  let id = item.articleId;
  if (id === undefined) {
    if (asset === 'personal-mvp-case-content.v1.json') id = item.id;
    else if (asset === 'item-insights.v1.json') {
      if (typeof item.url !== 'string' || !/^https?:\/\//.test(item.url)) throw new Error('insight URL identity missing');
      id = `insight-${createHash('sha256').update(item.url).digest('hex').slice(0, 12)}`;
    } else if (asset === 'evaluation-backfill.v1.json' && typeof item.id === 'string') id = `backfill-${item.id}`;
    else throw new Error(`unknown content identity: ${asset}`);
  }
  if (typeof id !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9._~-]*$/.test(id)) throw new Error(`invalid articleId in ${asset}`);
  return id;
}

export function assertUniqueArticleIdentities(documents) {
  const seen = new Map();
  const rows = [];
  for (const pool of CONTENT_POOLS) {
    const entries = documents[pool.file]?.[pool.key];
    if (!Array.isArray(entries)) throw new Error(`missing content pool: ${pool.file}`);
    for (const item of entries) {
      const articleId = articleIdentity(pool.file, item);
      if (seen.has(articleId)) throw new Error(`duplicate articleId: ${articleId}`);
      const row = { articleId, asset: pool.file, itemId: item.url ?? item.id };
      seen.set(articleId, row);
      rows.push(row);
    }
  }
  return rows;
}
