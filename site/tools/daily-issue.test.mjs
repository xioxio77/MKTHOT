import test from 'node:test';
import assert from 'node:assert/strict';
import { issuePublisherCounts, selectDigestIssue } from '../src/lib/daily-issue.mjs';

const entries = [
  { id: 'a', sources: [{ publisher: 'SocialBeta', url: 'https://socialbeta.com/a' }] },
  { id: 'b', sources: [{ publisher: '数英', url: 'https://digitaling.com/b' }] },
  { id: 'c', sources: [{ publisher: 'SocialBeta', url: 'https://socialbeta.com/c' }] },
];
const issues = [
  { id: 'new', kind: 'daily', entries: [entries[0]] },
  { id: 'history', kind: 'retrospective', entries },
];

test('selects a requested historical issue and falls back to newest', () => {
  assert.equal(selectDigestIssue(issues, 'history').id, 'history');
  assert.equal(selectDigestIssue(issues, 'missing').id, 'new');
  assert.equal(selectDigestIssue([], 'missing'), null);
});

test('builds source entrances from the displayed issue', () => {
  const counts = issuePublisherCounts(entries);
  assert.deepEqual([...counts], [['SocialBeta', 2], ['数英', 1]]);
  assert.ok(entries.every((article) => article.sources.every((source) => source.url.startsWith('https://'))));
});
