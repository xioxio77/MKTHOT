import { createHash } from 'node:crypto';
import { isIP } from 'node:net';
import { normalizeCanonicalUrl } from '../url-normalization.mjs';

export const SOURCES = [
  ['cn-brandstar', 'https://www.brandstar.com.cn/feed/', 'feed'],
  ['cn-meihua', 'https://www.meihua.info/feed', 'feed'],
  ['marketing-dive', 'https://www.marketingdive.com/feeds/news/', 'feed'],
  ['campaigns-of-the-world', 'https://campaignsoftheworld.com/feed/', 'feed'],
  ['bpo', 'https://bpando.org/feed/', 'feed'],
  ['cn-digitaling', 'https://www.digitaling.com/projects', 'html'],
  ['cn-socialbeta', 'https://socialbeta.com/campaign', 'html'],
  ['cn-adquan', 'https://www.adquan.com/case_library/index', 'html', 'list-only'],
].map(([sourceId, url, type, detailMode]) => ({ sourceId, url, type, ...(detailMode ? { detailMode } : {}) }));

export const sha256 = value => createHash('sha256').update(value).digest('hex');
export const validDay = value => typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)
  && Number.isFinite(Date.parse(value)) && new Date(value).toISOString().startsWith(value);
const calendar = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai' });
export const shanghaiDay = value => calendar.format(new Date(value));

// Check BEFORE normalizing: stripping a tracker or fragment must not hide credentials.
export function publicUrl(raw) {
  const reject = () => { throw new Error('Unsafe public URL'); };
  if (typeof raw !== 'string' || /[\x00-\x20\\]/.test(raw) || !/^https?:\/\//i.test(raw) || !URL.canParse(raw)) reject();
  const u = new URL(raw);
  const host = u.hostname.replace(/\.$/, '');
  // The sources and editorial evidence use public DNS names, never literal IPs.
  if (u.username || u.password || u.port || isIP(host) || !host.includes('.') || host.startsWith('[')
    || !/^[a-z0-9.-]+\.[a-z]{2,}$/i.test(host)
    || /(?:^|\.)(?:localhost|localdomain|local|internal|lan|home|corp|intranet|private|arpa|nip\.io|sslip\.io|localtest\.me)$/i.test(host)) reject();
  for (const [key, value] of u.searchParams) {
    const name = key.toLowerCase().replace(/[^a-z0-9]/g, '');
    if (/token|secret|password|passwd|signature|apikey|accesskey|credential|authorization|session|^auth|^sig$|^key$|^jwt$|^bearer$|^cookie$|^xamz|^xoss/.test(name)
      || /(?:^|[?&])[^&=]*(?:token|signature|secret|password|api[_-]?key)=/i.test(value)) reject();
  }
  u.hostname = host;
  return normalizeCanonicalUrl(u.href);
}

export function sourceUrl(raw, source) {
  const url = publicUrl(raw);
  const domain = value => new URL(value).hostname.replace(/^www\./, '');
  const mobile = source.sourceId === 'cn-adquan' && new URL(url).hostname === 'mobile.adquan.com';
  if (!mobile && domain(url) !== domain(source.url)) throw new Error('Off-source URL');
  return url;
}
