import { load } from "cheerio";
import { shanghaiDay, validDay } from "./v2-sources.mjs";

const DATE_ONLY = /^\s*(\d{4})-(\d{2})-(\d{2})(?:\D|$)/;
const EXPLICIT_ZONE = /(?:Z|[+-]\d{2}:?\d{2}|\b(?:UT|UTC|GMT)\b)\s*$/i;

function cleanText(value) {
  return String(value ?? "").replace(/\s+/g, " ").trim();
}

function safeUrl(value, baseUrl) {
  if (!cleanText(value)) return null;
  try {
    const url = new URL(cleanText(value), baseUrl);
    return /^(?:https?):$/.test(url.protocol) ? url.href : null;
  } catch {
    return null;
  }
}

export function publicationDay(value) {
  const raw = cleanText(value);
  if (!raw) return null;
  const dateOnly = raw.match(DATE_ONLY);
  if (dateOnly && !validDay(raw.slice(0, 10))) return null;
  if (dateOnly && !EXPLICIT_ZONE.test(raw)) return raw.slice(0, 10);
  if (!EXPLICIT_ZONE.test(raw)) return null;
  const parsed = new Date(raw);
  return Number.isNaN(parsed.valueOf()) ? null : shanghaiDay(parsed);
}

function childrenByName($, element, names) {
  const wanted = new Set(names.map(name => name.toLowerCase()));
  return $(element).children().toArray().filter(node => wanted.has(String(node.name).toLowerCase()));
}

function firstText($, element, names) {
  const node = childrenByName($, element, names)[0];
  return node ? cleanText($(node).text()) : "";
}

function linkFor($, element, baseUrl) {
  const links = childrenByName($, element, ["link"]);
  for (const node of links) {
    const rel = cleanText($(node).attr("rel")).toLowerCase();
    const href = $(node).attr("href");
    if (href && (!rel || rel === "alternate")) {
      const url = safeUrl(href, baseUrl);
      if (url) return url;
    }
  }
  for (const node of links) {
    const url = safeUrl($(node).text(), baseUrl);
    if (url) return url;
  }
  const guid = $(element).children("guid").first();
  return guid.attr("isPermaLink") === "false" || !/^https?:\/\//i.test(guid.text().trim()) ? null : safeUrl(guid.text(), baseUrl);
}

function materialsFor($, element, baseUrl, articleUrl) {
  const urls = [];
  const add = value => {
    const url = safeUrl(value, baseUrl);
    if (url && url !== articleUrl && !urls.includes(url)) urls.push(url);
  };
  for (const node of $(element).find("*").toArray()) {
    const name = String(node.name).toLowerCase();
    if (["enclosure", "media:content", "media:thumbnail"].includes(name)) {
      add($(node).attr("url") ?? $(node).attr("href"));
    }
  }
  const markupNodes = childrenByName($, element, ["content:encoded", "content", "description", "summary"]);
  for (const node of markupNodes) {
    const fragment = load($(node).text(), { decodeEntities: true });
    fragment("img[src], video[src], source[src], video[poster]").each((_, media) => {
      add(fragment(media).attr("src") ?? fragment(media).attr("poster"));
    });
  }
  return urls;
}

export function parseFeed(xml, baseUrl) {
  if (typeof xml !== "string" || !xml.trim()) throw new Error("Expected non-empty feed XML");
  const $ = load(xml, { xml: true, decodeEntities: true });
  const root = $.root().children().toArray().find(node => ["rss", "feed", "rdf:rdf"].includes(String(node.name).toLowerCase()));
  if (!root) throw new Error("Expected RSS or Atom XML");
  const rootName = String(root.name).toLowerCase();
  const entries = rootName === "feed"
    ? $(root).children().toArray().filter(node => String(node.name).toLowerCase() === "entry")
    : $(root).find("item").toArray();
  return entries.flatMap(element => {
    const url = linkFor($, element, baseUrl);
    const title = firstText($, element, ["title"]);
    if (!url || !title) return [];
    const published = firstText($, element, ["pubdate", "published", "dc:date", "date"]);
    return [{
      url,
      title,
      day: publicationDay(published),
      materialUrls: materialsFor($, element, baseUrl, url)
    }];
  });
}
