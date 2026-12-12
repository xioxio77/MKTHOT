import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { dateWindow, discover, readSource } from './v2-discover.mjs';
import { SOURCES, publicUrl } from './lib/v2-sources.mjs';
import { parseFeed, publicationDay } from './lib/v2-discovery-feed.mjs';

const now = new Date('2026-12-05T16:01:00Z');
const fixture = name => readFile(new URL('./fixtures/v2-' + name, import.meta.url), 'utf8');
const challenge = '<html>' + ' '.repeat(16384) + '<script>var aliyun_waf_aa = "fixture"</script></html>';
const response = body => new Response(body, { status: 200 });
const mock = pages => async (url, { redirect }) => {
  assert.equal(redirect, 'manual');
  if (!pages.has(url)) throw new Error('No network fallback');
  return response(await pages.get(url));
};

test('Shanghai inclusive windows, invalid/leap dates, conflicting switches and future bounds', () => {
  assert.deepEqual(dateWindow({ days: '7' }, '2026-12-06'), { start: '2026-11-30', end: '2026-12-06' });
  assert.deepEqual(dateWindow({ start: '2024-02-29', end: '2024-03-01' }), { start: '2024-02-29', end: '2024-03-01' });
  for (const options of [{ days: 0 }, { days: '-1' }, { days: '1.5' }, { start: '2026-12-01' },
    { start: '2026-02-29', end: '2026-03-01' }, { start: '2026-03-01', end: '2026-02-28' },
    { start: '2026-12-05', end: '2026-12-07' }, { days: '2', end: '2026-12-04' }])
    assert.throws(() => dateWindow(options, '2026-12-06'));
});

test('all eight sources produce a valid packet offline, distinguishing dates, image hints and access gaps', async () => {
  const files = ['feed/brandstar.xml', 'feed/meihua.xml', 'feed/marketing-dive.xml', 'feed/campaigns-world.xml',
    'feed/bpando.xml', 'html/digitaling-list.html', 'html/socialbeta-list.html', 'html/adquan-list.html'];
  const pages = new Map(SOURCES.map((s, i) => [s.url, fixture(files[i])]));
  pages.set('https://www.digitaling.com/projects/311590.html', fixture('html/digitaling-detail.html'));
  pages.set('https://www.digitaling.com/projects/311591.html', '<footer><time>2025-12-05</time></footer>');
  pages.set('https://socialbeta.com/campaign/28716', fixture('html/socialbeta-detail.html'));
  pages.set('https://mobile.adquan.com/article/362553', challenge);
  const packet = await discover({ days: '7' }, { fetcher: mock(pages), now });
  assert.equal(packet.sourceCoverage.length, 8);
  assert.equal(packet.status, 'PARTIAL');
  assert.ok(packet.sourceCoverage.every(r => r.status === 'partial'));
  const get = id => packet.candidates.find(c => c.sourceId === id);
  assert.equal(get('cn-meihua').sourcePublishedAt, '2026-11-30');
  assert.equal(get('cn-brandstar').discoveryState, 'feed');
  assert.equal(get('cn-socialbeta').dateState, 'detail');
  assert.equal(get('cn-socialbeta').imageState, 'hint');
  assert.equal(get('cn-adquan').accessClass, 'ok');
  assert.equal(get('cn-adquan').dateState, 'list');
  assert.equal(packet.sourceCoverage.find(r => r.sourceId === 'cn-digitaling').undatedItemCount, 1);
  assert.equal(packet.candidates.filter(c => c.dateState === 'unknown').length, 3);
  assert.equal(new Set(packet.candidates.map(c => c.sourceId)).size, 8);
  assert.doesNotMatch(JSON.stringify(packet), /aliyun_waf_aa|<html>/);
});

test('a challenge shell is never parsed, list-only sources skip details, and a challenged detail stops remaining requests', async () => {
  const adquan = SOURCES.find(s => s.sourceId === 'cn-adquan');
  const blocked = await discover({ source: [adquan.sourceId] }, { now, fetcher: async () => response(challenge) });
  assert.equal(blocked.status, 'BLOCKED');
  assert.equal(blocked.sourceCoverage[0].candidateCount, null);
  assert.equal(blocked.sourceCoverage[0].accessClass, 'waf-challenge');
  const adquanList = await fixture('html/adquan-list.html');
  let adquanCalls = 0;
  const listOnlyPacket = await discover({ source: [adquan.sourceId], days: '7' }, { now, fetcher: async () => {
    adquanCalls++;
    return response(adquanList + adquanList.replaceAll('362553', '362554'));
  } });
  assert.equal(adquanCalls, 1);
  assert.equal(listOnlyPacket.candidates.length, 2);
  assert.equal(listOnlyPacket.sourceCoverage[0].accessClass, 'ok');

  const socialbeta = SOURCES.find(s => s.sourceId === 'cn-socialbeta');
  const sbList = await fixture('html/socialbeta-list.html');
  let calls = 0;
  const packet = await discover({ source: [socialbeta.sourceId], days: '7' }, { now, fetcher: async () =>
    response(++calls === 1 ? sbList + sbList.replaceAll('28716', '28717') : challenge) });
  assert.equal(calls, 2);
  assert.equal(packet.candidates.length, 2);
  assert.equal(packet.sourceCoverage[0].accessClass, 'waf-challenge');
  assert.match(packet.sourceCoverage[0].reason, /停止/);
});

test('wswaf marker only triggers waf-challenge on small challenge shells, never on full content pages', async () => {
  const source = SOURCES.find(s => s.sourceId === 'cn-digitaling');
  const smallShell = await readSource(source, source.url, async () =>
    new Response('<html><script>wswaf</script></html>', { status: 200, headers: { 'set-cookie': 'wswaf=1' } }));
  assert.deepEqual(smallShell, { accessClass: 'waf-challenge' });
  const largePage = '<html><body>' + 'a'.repeat(25000) + '</body></html>';
  const okPage = await readSource(source, source.url, async () =>
    new Response(largePage, { status: 200, headers: { 'set-cookie': 'wswaf=1' } }));
  assert.equal(okPage.accessClass, 'ok');
});

test('rejects login, CAPTCHA, HTTP gates, oversized payloads, network errors and cross-host redirects', async () => {
  const source = SOURCES[0];
  for (const [expected, status, body, headers] of [
    ['http-forbidden', 403, ''], ['rate-limited', 429, ''], ['http-error', 500, ''],
    ['waf-challenge', 202, ''], ['waf-challenge', 200, '<title>Just a moment...</title>'],
    ['waf-challenge', 403, '', { 'cf-mitigated': 'challenge' }],
    ['waf-challenge', 302, '', { 'set-cookie': 'aliyun_waf_aa=fixture', location: '/gate' }],
    ['captcha-challenge', 200, '<title>安全验证</title>'], ['auth-or-paywall', 200, 'Sign in to continue'],
    ['unsafe-redirect', 302, '', { location: 'https://127.0.0.1/' }],
    ['unsafe-redirect', 302, '', { location: 'https://example.com/offsite' }],
    ['unsafe-redirect', 302, '', { location: '/protected?access_token=fixture' }],
    ['response-too-large', 200, 'x'.repeat(5 * 1024 * 1024 + 1)],
  ]) {
    let calls = 0;
    const result = await readSource(source, source.url, async () => { calls++; return new Response(body, { status, headers }); });
    assert.deepEqual(result, { accessClass: expected });
    assert.equal(calls, 1);
  }
  assert.equal((await readSource(source, source.url, async () => { throw Error('offline'); })).accessClass, 'network-error');
  assert.equal((await readSource(source, source.url, async () =>
    new Response(null, { status: 302, headers: { location: '/loop' } }))).accessClass, 'redirect-limit');
});

test('RSS ignores missing links, unsafe URLs, future and out-of-window dates without assuming sorted entries', async () => {
  const xml = '<rss><channel><item><title>无链接</title></item>' +
    ['2099-01-01', '2026-11-28', '2026-12-05', '2026-12-06'].map((d, i) =>
      '<item><title>样本</title><link>/article/' + i + '</link><pubDate>' + d + '</pubDate>' +
      '<enclosure url="https://cdn.example.com/file?access_token=fixture"/></item>').join('') + '</channel></rss>';
  assert.equal(parseFeed(xml, SOURCES[0].url).length, 4);
  assert.equal(publicationDay('2026-02-30T12:00:00Z'), null);
  const p = await discover({ days: '2', source: ['cn-brandstar'] }, { now, fetcher: async () => response(xml) });
  assert.deepEqual(p.candidates.map(c => c.sourcePublishedAt), ['2026-12-05', '2026-12-06']);
  assert.equal(p.sourceCoverage[0].newestListDay, '2026-12-06');
  assert.doesNotMatch(JSON.stringify(p), /access_token/);
});

test('rejects private or credentialed URLs before tracker removal and keeps content identity', () => {
  for (const raw of ['http://localhost./a', 'https://a.localhost/', 'http://127.1/', 'http://2130706433/',
    'http://[::ffff:127.0.0.1]/', 'http://[fd00::1]/', 'http://169.254.169.254/', 'http://metadata.google.internal/',
    'https://10.0.0.1.nip.io/', 'https://user:pass@example.com/', 'https://example.com/a?share_token=test',
    'https://example.com/a?%41ccess%5FToken=test', 'https://a.example/?url=https%3A%2F%2Fb.example%2F%3Ftoken%3Dx'])
    assert.throws(() => publicUrl(raw), /Unsafe/);
  assert.equal(publicUrl('https://example.com/a?utm_source=demo&id=23#foo'), 'https://example.com/a?id=23');
});
