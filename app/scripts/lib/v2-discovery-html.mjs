import { load } from "cheerio";
import { shanghaiDay, validDay } from "./v2-sources.mjs";

const SOURCES = Object.freeze({
  "cn-digitaling": {
    hosts: new Set(["digitaling.com", "www.digitaling.com"]),
    materialHosts: new Set(["file.digitaling.com"]),
    itemPath: /^\/projects\/\d+\.html$/u,
    links: ".work_item .works_title h3 a[title][href], article.project-item a[href], .project-card a[href]",
    card: ".work_item, article.project-item, .project-card",
    listDate: "label.v_m.color_999, time[datetime], time, .project-date",
    detailDate: ".article_con .date, .article-header, .project-header",
    detailContent: ".article_con, .article-content"
  },
  "cn-socialbeta": {
    hosts: new Set(["socialbeta.com", "www.socialbeta.com"]),
    materialHosts: new Set(["socialbeta.oss-cn-hangzhou.aliyuncs.com"]),
    itemPath: /^\/campaign\/\d+\/?$/u,
    links: ".list ul li .con .tit a[href], .campaign-card a[href], article.campaign-item a[href]",
    card: ".list ul li, .campaign-card, article.campaign-item",
    listDate: ".date, .publish-time, time[datetime], time, .campaign-date",
    detailDate: ".inner .info_cam, .campaign-header",
    detailContent: ".cont_cam .content, .campaign-detail"
  },
  "cn-adquan": {
    hosts: new Set(["adquan.com", "www.adquan.com", "mobile.adquan.com"]),
    materialHosts: new Set(),
    itemPath: /^\/(?:article|case)\/\d+\/?$/u,
    links: ".caseData .article_data .article_1 a.article_2_href[href], article.case-item a[href], .case-card a[href]",
    card: ".caseData .article_data, article.case-item, .case-card",
    listDate: ".article_1_fu p:last-child, time[datetime], time",
    detailDate: ".article-header, .detail-header",
    detailContent: ".article-detail, .case-detail"
  }
});

function source(sourceId) {
  const value = SOURCES[sourceId];
  if (!value) throw new Error(`Unsupported HTML discovery source: ${sourceId}`);
  return value;
}

function clean(value) {
  return String(value ?? "").replace(/\s+/gu, " ").trim();
}

function safeUrl(value, baseUrl) {
  try {
    const url = new URL(value, baseUrl);
    if (!/^https?:$/u.test(url.protocol) || url.username || url.password) return null;
    url.hash = "";
    return url;
  } catch {
    return null;
  }
}

function allowedHost(config, hostname) {
  const host = hostname.toLowerCase();
  return config.hosts.has(host) || [...config.hosts].some(root =>
    !root.startsWith("www.") && !root.startsWith("mobile.") && host.endsWith(`.${root}`));
}

function allowedMaterialHost(config, hostname) {
  return allowedHost(config, hostname) || config.materialHosts.has(hostname.toLowerCase());
}

function parseDay(value) {
  const text = clean(value);
  if (/^20\d{2}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d{1,9})?)?(?:Z|[+-]\d{2}:?\d{2})$/u.test(text)) {
    const instant = new Date(text);
    return validDay(text.slice(0, 10)) && Number.isFinite(+instant) ? shanghaiDay(instant) : null;
  }
  const match = text.match(/(?:^|\D)(20\d{2})[年\-/.](0?[1-9]|1[0-2])[月\-/.](0?[1-9]|[12]\d|3[01])(?:日|\D|$)/u);
  if (!match) return null;
  const day = `${match[1]}-${match[2].padStart(2, "0")}-${match[3].padStart(2, "0")}`;
  return validDay(day) ? day : null;
}

function elementDay($, element, selectors) {
  for (const node of $(element).find(selectors).addBack(selectors).toArray()) {
    const day = parseDay($(node).attr("datetime") ?? $(node).attr("data-published-at") ??
      $(node).attr("data-publish-time") ?? $(node).text());
    if (day) return day;
  }
  return null;
}

function jsonLdDay($) {
  for (const node of $("script[type='application/ld+json']").toArray()) {
    try {
      const parsed = JSON.parse($(node).text());
      const queue = Array.isArray(parsed) ? [...parsed] : [parsed];
      while (queue.length) {
        const value = queue.shift();
        if (!value || typeof value !== "object") continue;
        const types = Array.isArray(value["@type"]) ? value["@type"] : [value["@type"]];
        if (types.some(type => ["Article", "NewsArticle", "ReportageNewsArticle"].includes(type))) {
          const day = parseDay(value.datePublished);
          if (day) return day;
        }
        if (Array.isArray(value["@graph"])) queue.push(...value["@graph"]);
      }
    } catch {
      // Malformed analytics JSON is unrelated to the article date.
    }
  }
  return null;
}

function detailDay($, config) {
  for (const selector of [
    "meta[property='article:published_time']", "meta[name='article:published_time']",
    "meta[itemprop='datePublished']", "meta[name='publishdate']", "meta[name='pubdate']"
  ]) {
    const day = parseDay($(selector).first().attr("content"));
    if (day) return day;
  }
  const structured = jsonLdDay($);
  if (structured) return structured;
  const headers = $(config.detailDate);
  for (const header of headers.toArray()) {
    const day = parseDay($(header).attr("datetime") ?? $(header).text());
    if (day) return day;
  }
  return null;
}

function detailMaterials($, baseUrl, config) {
  const roots = $(config.detailContent);
  const urls = new Set();
  const candidates = roots.find("img[src], img[data-src], img[data-original], source[srcset], video[poster]");
  for (const node of candidates.toArray()) {
    const element = $(node);
    const raw = element.attr("data-original") ?? element.attr("data-src") ?? element.attr("src") ??
      element.attr("poster") ?? element.attr("srcset")?.split(",", 1)[0]?.trim().split(/\s+/u, 1)[0];
    const url = safeUrl(raw, baseUrl);
    if (!url || !allowedMaterialHost(config, url.hostname)) continue;
    if (/\b(?:logo|avatar|icon|qr|qrcode|loading|placeholder)\b/iu.test(`${url.pathname} ${element.attr("class") ?? ""} ${element.attr("alt") ?? ""}`)) continue;
    urls.add(url.href);
  }
  return [...urls];
}

export function parseList(sourceId, html, baseUrl) {
  const config = source(sourceId);
  const $ = load(String(html ?? ""));
  $("footer, nav, aside, [role=banner], [role=contentinfo]").remove();
  const found = new Map();
  for (const anchor of $(config.links).toArray()) {
    const element = $(anchor);
    const url = safeUrl(element.attr("href"), baseUrl);
    if (!url || !config.hosts.has(url.hostname.toLowerCase()) || !config.itemPath.test(url.pathname)) continue;
    const title = clean(element.attr("title") ?? element.find("[title]").first().attr("title") ?? element.text());
    if (!title || /^(?:登录|注册|快讯|头条|更多|查看详情)$/u.test(title)) continue;
    const card = element.closest(config.card).first();
    if (!card.length || card.closest("header, nav, footer, aside").length) continue;
    const key = url.href;
    const item = { url: key, title, day: elementDay($, card, config.listDate), materialUrls: [] };
    const previous = found.get(key);
    if (!previous || (!previous.day && item.day) || item.title.length > previous.title.length) found.set(key, item);
  }
  return [...found.values()];
}

export function parseDetail(sourceId, html, baseUrl) {
  const config = source(sourceId);
  const $ = load(String(html ?? ""));
  $("footer, nav, aside, [role=banner], [role=contentinfo]").remove();
  return { day: detailDay($, config), materialUrls: detailMaterials($, baseUrl, config) };
}
