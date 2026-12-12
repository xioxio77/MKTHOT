const TRACKING_PREFIXES = ['utm_', 'hsa_', 'mtm_', 'pk_', 'matomo_'];

const TRACKING_EXACT_KEYS = new Set([
  'fbclid',
  'gclid',
  'dclid',
  'gbraid',
  'wbraid',
  'msclkid',
  'yclid',
  'twclid',
  'ttclid',
  'li_fat_id',
  'mc_cid',
  'mc_eid',
  '_hsenc',
  '_hsmi',
  'hsctatracking',
  'hs_amp',
  'spm',
  'spm_id_from',
  'from_spmid',
  'vd_source',
  'froms',
  'from_source',
  'igshid',
  'si',
  'nsukey',
  'isappinstalled',
  'chksm',
  'wx_header',
  '_ga',
  '_gl',
  '_gid',
  'share_token',
  'ref_src',
  'ref_url',
  'src_id',
  'trk',
  'trk_src',
  'mkt_tok',
  's_kwcid',
  'ef_id',
  'vero_id',
  'rb_clickid',
  '__cf_chl_tk',
  '__cf_chl_rt_tk',
  'share_source',
  'share_medium',
  'buvid',
  'up_id',
]);

const CONDITIONAL_CHANNEL_KEYS = new Set(['ref', 'source', 'from']);

const CHANNEL_TRACKING_VALUES = new Set([
  '',
  'rss',
  'feed',
  'newsletter',
  'email',
  'digest',
  'share',
  'social',
  'homepage',
  'home',
  'nav',
  'teaser',
  'popup',
  'banner',
  'singlemessage',
  'timeline',
  'groupmessage',
  'appinstall',
  'copy',
  'link',
  'wechat',
  'weixin',
  'weibo',
  'toutiao',
  'index',
  'top',
  'card',
  'recommend',
]);

const WECHAT_IDENTITY_KEYS = new Set(['__biz', 'mid', 'idx', 'sn']);

function isTrackingParam(key, value) {
  const lower = key.toLowerCase();
  if (TRACKING_PREFIXES.some((prefix) => lower.startsWith(prefix))) return true;
  if (TRACKING_EXACT_KEYS.has(lower)) return true;
  if (CONDITIONAL_CHANNEL_KEYS.has(lower) && CHANNEL_TRACKING_VALUES.has(String(value ?? '').trim().toLowerCase())) {
    return true;
  }
  return false;
}

function buildSortedSearchParams(entries) {
  const params = new URLSearchParams();
  for (const [key, value] of entries) params.append(key, value);
  params.sort();
  return params;
}

function filterSearchParams(bareHost, pathname, url) {
  const entries = [...url.searchParams.entries()];
  if (bareHost === 'mp.weixin.qq.com' && (pathname === '/s' || pathname === '/s/')) {
    const keys = new Set(entries.map(([key]) => key));
    if (keys.has('__biz') || keys.has('mid')) {
      return buildSortedSearchParams(entries.filter(([key]) => WECHAT_IDENTITY_KEYS.has(key)));
    }
  }
  if ((bareHost === 'youtube.com' || bareHost === 'm.youtube.com') && pathname === '/watch') {
    const vEntries = entries.filter(([key, value]) => key === 'v' && value);
    if (vEntries.length) return buildSortedSearchParams(vEntries);
    const listEntries = entries.filter(([key, value]) => key === 'list' && value);
    if (listEntries.length) return buildSortedSearchParams(listEntries);
  }
  return buildSortedSearchParams(entries.filter(([key, value]) => !isTrackingParam(key, value)));
}

/**
 * Normalize an HTTP(S) URL into a canonical article URL by removing fragments and
 * tracking parameters while retaining content-identity query parameters.
 */
export function normalizeCanonicalUrl(rawUrl) {
  let url;
  try {
    url = new URL(String(rawUrl ?? '').trim());
  } catch {
    throw new Error(`Invalid HTTP(S) URL: ${rawUrl}`);
  }
  if (!['http:', 'https:'].includes(url.protocol) || !url.hostname) {
    throw new Error(`URL must use http(s): ${rawUrl}`);
  }
  url.hash = '';
  url.hostname = url.hostname.toLowerCase();
  url.pathname = (url.pathname || '/').replace(/\/{2,}/g, '/');
  const bareHost = url.hostname.replace(/^www\./, '');
  url.search = filterSearchParams(bareHost, url.pathname, url).toString();
  return url.toString();
}

/**
 * Derive a scheme- and www-agnostic deduplication key preserving content-identity query parameters.
 */
export function urlKey(rawUrl) {
  const canonical = normalizeCanonicalUrl(rawUrl);
  const url = new URL(canonical);
  const hostname = url.hostname.toLowerCase().replace(/^www\./, '');
  const port = url.port ? `:${url.port}` : '';
  const path = url.pathname.replace(/\/+$/, '');
  return `${hostname}${port}${path}${url.search}`;
}
