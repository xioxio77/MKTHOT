import { parseArgs } from 'node:util';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { writeFile } from 'node:fs/promises';
import { parseList, parseDetail } from './lib/v2-discovery-html.mjs';
import { parseFeed } from './lib/v2-discovery-feed.mjs';
import { SOURCES, publicUrl, sourceUrl, sha256, validDay, shanghaiDay } from './lib/v2-sources.mjs';
import { validatePacket } from './lib/v2-packet.mjs';
import { registerDiscovery } from './v2-leads.mjs';
import { urlKey } from './url-normalization.mjs';

export function dateWindow({ start, end, days }, today = shanghaiDay(Date.now())) {
  if (days !== undefined && (start !== undefined || end !== undefined || !/^[1-9]\d*$/.test(days)))
    throw new Error('Use --days=N or --start=YYYY-MM-DD --end=YYYY-MM-DD');
  if (start === undefined && end === undefined) {
    end = today;
    const first = new Date(Date.parse(end) - (Number(days ?? 1) - 1) * 86400000);
    if (!Number.isFinite(+first)) throw new Error('Invalid --days');
    start = first.toISOString().slice(0, 10);
  }
  if (!validDay(start) || !validDay(end) || start > end || end > today) throw new Error('Invalid or future date window');
  return { start, end };
}

function access(response, body) {
  const { status, headers } = response;
  const smallBody = Buffer.byteLength(body, 'utf8') < 20480;
  const hasWswaf = /wswaf/i.test(headers.get('set-cookie') ?? '') || /wswaf/i.test(body);
  if (status === 202 || headers.has('cf-mitigated')
    || /aliyun_waf_aa|_cf_chl_opt|challenge-platform|<title[^>]*>\s*(?:just a moment|attention required)|enable javascript and cookies to continue/i.test(body)
    || (hasWswaf && smallBody))
    return 'waf-challenge';
  if (status === 429) return 'rate-limited';
  if ([401, 403, 451].includes(status)) return 'http-forbidden';
  if (!response.ok) return 'http-error';
  if (/verify you are human|<title[^>]*>[^<]*(?:captcha|安全验证|滑块验证|行为验证)|(?:class|id)=["'](?:g-recaptcha|hcaptcha|cf-turnstile|geetest)/i.test(body)) return 'captcha-challenge';
  if (/sign in to continue|log in to continue|subscribe to read|<title[^>]*>\s*(?:登录|登入|sign in|log in)/i.test(body)) return 'auth-or-paywall';
  return 'ok';
}

// Only configured origins can be requested. Inspect each Location before following it.
export async function readSource(source, url, fetcher) {
  const signal = AbortSignal.timeout(12000);
  try {
    for (let hop = 0; hop <= 3; hop++) {
      try { url = sourceUrl(url, source); } catch { return { accessClass: 'unsafe-redirect' }; }
      const response = await fetcher(url, { redirect: 'manual', signal });
      if (response.headers.has('cf-mitigated') || /aliyun_waf_aa/i.test(response.headers.get('set-cookie') ?? '')) {
        await response.body?.cancel();
        return { accessClass: 'waf-challenge' };
      }
      if ([301, 302, 303, 307, 308].includes(response.status)) {
        await response.body?.cancel();
        const next = response.headers.get('location');
        if (!next || !URL.canParse(next, url)) return { accessClass: 'unsafe-redirect' };
        url = new URL(next, url).href;
        continue;
      }
      const chunks = [];
      let size = 0;
      for await (const chunk of response.body ?? []) {
        if ((size += chunk.length) > 5 * 1024 * 1024) return { accessClass: 'response-too-large' };
        chunks.push(chunk);
      }
      const body = Buffer.concat(chunks).toString('utf8');
      const accessClass = access(response, body);
      return accessClass === 'ok' ? { accessClass, body, url } : { accessClass };
    }
    return { accessClass: 'redirect-limit' };
  } catch {
    return { accessClass: signal.aborted ? 'timeout' : 'network-error' };
  }
}

function safeImages(links) {
  const urls = new Set();
  for (const link of links) {
    try { urls.add(publicUrl(link)); } catch { /* Never emit or fetch private/signed image URLs. */ }
  }
  return [...urls];
}

async function scan(source, window, today, fetcher) {
  const { sourceId, url, type } = source;
  const page = await readSource(source, url, fetcher);
  const row = { sourceId, status: 'failed', candidateCount: null, undatedItemCount: 0,
    evidenceUrls: [url], accessClass: page.accessClass };
  const candidates = [];
  const failed = accessClass => ({ candidates, row: { ...row, accessClass,
    reason: '入口未取得可核列表（' + accessClass + '），无法判断窗口有无候选。' } });
  if (page.accessClass !== 'ok') return failed(page.accessClass);
  let items;
  try {
    items = type === 'feed' ? parseFeed(page.body, page.url) : parseList(sourceId, page.body, page.url);
  } catch { return failed('parse-error'); }
  if (!items.length) return failed('unrecognized-or-empty-list');

  const seen = new Set(), dates = [];
  let stop, details = 0, excluded = 0;
  for (const item of items) {
    let canonicalUrl;
    try { canonicalUrl = sourceUrl(item.url, source); } catch { excluded++; continue; }
    const key = urlKey(canonicalUrl);
    if (seen.has(key)) continue;
    seen.add(key);
    const title = [...item.title.replace(/\s+/g, ' ').trim()].slice(0, 240).join('');
    if (!title || /https?:\/\/\S+[?&]\S*(?:token|secret|signature|password)=/i.test(title)) { excluded++; continue; }
    if (item.day && (!validDay(item.day) || item.day > today)) { excluded++; continue; }
    let day = item.day, dateState = type === 'feed' ? 'feed' : 'list', accessClass = 'ok';
    const images = [...item.materialUrls];
    if (type === 'html' && source.detailMode !== 'list-only') {
      if (!stop && details < 20) {
        details++;
        const detail = await readSource(source, canonicalUrl, fetcher);
        accessClass = detail.accessClass;
        if (accessClass === 'ok') {
          try {
            const info = parseDetail(sourceId, detail.body, detail.url);
            if (info.day) { day = info.day; dateState = 'detail'; }
            images.push(...info.materialUrls);
          } catch { accessClass = 'detail-parse-error'; }
        } else if (accessClass !== 'http-error') stop = accessClass;
      } else accessClass = stop ?? 'detail-limit';
    }
    if (day && (!validDay(day) || day > today)) { excluded++; continue; }
    if (day) dates.push(day);
    if (day && (day < window.start || day > window.end)) continue;
    const materialUrls = safeImages(images);
    const limitations = ['尚未核实原作、活动轮次和图权'];
    if (!day) limitations.push('发布日期未定，不能计入窗口命中');
    if (accessClass !== 'ok') limitations.push('详情受限（' + accessClass + '）');
    if (!materialUrls.length) limitations.push('未提取到原图线索');
    const candidateId = 'candidate-' + sha256(canonicalUrl).slice(0, 12);
    candidates.push({
      candidateId, sourceId, canonicalUrl, title, brand: null, caseName: null,
      sourcePublishedAt: day ?? null, datePrecision: day ? 'source-day' : 'unknown',
      discoveryState: type === 'feed' ? 'feed' : 'list', dateState: day ? dateState : 'unknown',
      imageState: materialUrls.length ? 'hint' : 'missing', accessClass, materialUrls,
      observedAction: '来源标题所述，待核实：' + title, whyFollow: '', evidenceLevel: 'list-only',
      editorialStatus: 'needs-original', limitations, duplicateKey: 'url-' + sha256(key), duplicateOf: null,
    });
  }
  if (!seen.size || (!dates.length && !candidates.length)) return failed('no-usable-items');
  dates.sort();
  if (dates.length) Object.assign(row, { oldestListDay: dates[0], newestListDay: dates.at(-1) });
  row.status = 'partial';
  row.candidateCount = candidates.length;
  row.undatedItemCount = candidates.filter(c => c.dateState === 'unknown').length;
  row.accessClass = stop ?? 'ok';
  row.reason = (type === 'feed' ? '仅本次订阅快照' : '仅首屏列表，已请求 ' + details + ' 个详情')
    + '，未验证完整窗口。' + (stop ? '详情访问停止（' + stop + '）。' : '')
    + (seen.size > details && type === 'html' ? '部分详情未查。' : '')
    + (excluded ? '另有 ' + excluded + ' 项链接、标题或日期异常，已排除。' : '');
  return { row, candidates };
}

export async function discover(options = {}, { fetcher = fetch, now = new Date() } = {}) {
  const today = shanghaiDay(now);
  const window = dateWindow(options, today);
  const ids = options.source ?? SOURCES.map(s => s.sourceId);
  const sources = SOURCES.filter(s => ids.includes(s.sourceId));
  if (!sources.length || sources.length !== new Set(ids).size) throw new Error('Unknown --source');
  const results = await Promise.all(sources.map(source => scan(source, window, today, fetcher)));
  const packet = {
    schemaVersion: 'mkthot-discovery-2', runId: 'discovery-' + window.start + '-' + window.end,
    timezone: 'Asia/Shanghai', window, createdAt: now.toISOString(), runner: { harness: 'node', model: null },
    status: results.every(r => r.row.status === 'failed') ? 'BLOCKED' : 'PARTIAL',
    sourceCoverage: results.map(r => r.row), candidates: results.flatMap(r => r.candidates),
  };
  validatePacket(packet);
  return packet;
}

if (resolve(process.argv[1] ?? '') === fileURLToPath(import.meta.url)) {
  try {
    const { values } = parseArgs({ options: { start: { type: 'string' }, end: { type: 'string' },
      days: { type: 'string' }, source: { type: 'string', multiple: true }, output: { type: 'string' } } });
    const packet = await registerDiscovery(await discover(values));
    const json = JSON.stringify(packet, null, 2) + '\n';
    if (values.output) await writeFile(values.output, json, { flag: 'wx', mode: 0o600 });
    else process.stdout.write(json);
    if (packet.status === 'BLOCKED') process.exitCode = 1;
  } catch (error) { console.error(error.message); process.exitCode = 1; }
}
