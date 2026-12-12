import { readFile } from "node:fs/promises";
import path from "node:path";

const ITEM_INSIGHTS_SCHEMAS = new Set(["mkthot-item-insights-1.1.0", "mkthot-item-insights-1.2.0"]);
const BATCH_KEYS_V11 = new Set(["id", "asOf", "label", "note", "urls"]);
const BATCH_KEYS_V12 = new Set(["id", "asOf", "label", "note", "articleIds", "urls"]);
const MAX_PRIVATE_BATCHES = 366;
const MAX_ITEM_INSIGHTS_BYTES = 10 * 1024 * 1024;

function assert(condition, message) {
  if (!condition) {
    const error = new Error(`item insights: ${message}`);
    error.code = "item-insights-invalid";
    throw error;
  }
}

export function validateItemInsights(document) {
  assert(document && typeof document === "object" && !Array.isArray(document), "document must be an object");
  assert(ITEM_INSIGHTS_SCHEMAS.has(document.schemaVersion), "unsupported schemaVersion");
  const version12 = document.schemaVersion === "mkthot-item-insights-1.2.0";
  assert(document.boundaries?.publicBuildIncluded === false && document.boundaries?.publicApiIncluded === false, "insights must stay out of public build and public API");
  assert(document.boundaries?.originalTextLocalCacheOnly === true, "original text must be marked as local cache only");
  assert(document.boundaries?.knowledgeWritePerformed === false, "knowledge writes must stay disabled");
  assert(!Object.hasOwn(document, "privateSelection"), "legacy privateSelection is forbidden in the batch schema");
  assert(Array.isArray(document.batches), "private batches must be an array");
  assert(document.batches.length <= MAX_PRIVATE_BATCHES, `private batches exceed the ${MAX_PRIVATE_BATCHES} batch limit`);
  if (document.batches.length === 0) assert(document.defaultBatchId === null, "an empty batch list requires a null defaultBatchId");
  else assert(typeof document.defaultBatchId === "string" && document.defaultBatchId.trim().length >= 4, "default batch needs an id");
  assert(Array.isArray(document.insights), "insights must be an array");
  const urls = new Map();
  const articleIds = new Map();
  for (const entry of document.insights) {
    assert(isHttpUrl(entry?.url), "insight entry needs an http(s) url key");
    if (version12) {
      assert(typeof entry.articleId === "string" && entry.articleId.trim().length > 0, `insight entry needs an articleId: ${entry.url}`);
      assert(!articleIds.has(entry.articleId), `duplicate insight articleId: ${entry.articleId}`);
      articleIds.set(entry.articleId, entry);
    }
    const localUrls = new Set();
    registerEntryUrl(urls, localUrls, entry, entry.url, `primary URL for ${entry.url}`, version12);
    if (entry.equivalentUrls !== undefined) {
      assert(Array.isArray(entry.equivalentUrls) && entry.equivalentUrls.length >= 1, `equivalentUrls must be a non-empty array: ${entry.url}`);
      for (const alias of entry.equivalentUrls) {
        assert(isHttpUrl(alias), `equivalent URL must use http(s): ${entry.url}`);
        registerEntryUrl(urls, localUrls, entry, alias, `equivalent URL for ${entry.url}`, version12);
      }
    }
    if (entry.fetched === false) {
      assert(typeof entry.reason === "string" && entry.reason.length >= 4, `unfetched entry needs a reason: ${entry.url}`);
      continue;
    }
    assert(typeof entry.tag === "string" && entry.tag.trim().length >= 2, `entry needs a marketing-task tag: ${entry.url}`);
    assert(Array.isArray(entry.body) && entry.body.length >= 2, `entry body must contain at least 2 paragraphs: ${entry.url}`);
    assert(entry.body.every((paragraph) => typeof paragraph === "string" && paragraph.trim().length >= 40), `body paragraphs must be substantive: ${entry.url}`);
    assert(typeof entry.value === "string" && entry.value.trim().length >= 40, `entry needs a value paragraph: ${entry.url}`);
    assert(typeof entry.boundary === "string" && entry.boundary.trim().length >= 10, `entry needs an evidence boundary note: ${entry.url}`);
    assert(Array.isArray(entry.originalText) && entry.originalText.length >= 1, `entry needs original text paragraphs: ${entry.url}`);
    assert(entry.originalText.every((paragraph) => typeof paragraph === "string" && paragraph.trim().length >= 6), `original text paragraphs must be real excerpts: ${entry.url}`);
  }
  const batchIds = new Set();
  const batchDates = new Set();
  const allBatchMembers = new Map();
  for (const batch of document.batches) {
    assert(batch && typeof batch === "object" && !Array.isArray(batch), "private batch must be an object");
    const allowedKeys = version12 ? BATCH_KEYS_V12 : BATCH_KEYS_V11;
    assert(Object.keys(batch).every((key) => allowedKeys.has(key)), `private batch ${batch.id || "unknown"} may only reference insights`);
    assert(typeof batch.id === "string" && batch.id.trim().length >= 4, "private batch needs an id");
    assert(!batchIds.has(batch.id), `duplicate private batch id: ${batch.id}`);
    batchIds.add(batch.id);
    assert(/^\d{4}-\d{2}-\d{2}$/.test(batch.asOf), `private batch ${batch.id} needs an asOf date`);
    assert(!batchDates.has(batch.asOf), `duplicate private batch asOf date: ${batch.asOf}`);
    batchDates.add(batch.asOf);
    assert(typeof batch.label === "string" && batch.label.trim().length >= 2, `private batch ${batch.id} needs a label`);
    assert(typeof batch.note === "string" && batch.note.trim().length >= 10, `private batch ${batch.id} needs a boundary note`);
    const entries = resolveBatchEntries(document, batch);
    assert(entries.length >= 1, `private batch ${batch.id} must not be empty`);
    const batchMembers = new Set();
    for (const entry of entries) {
      assert(entry?.fetched === true, `private batch must reference a fetched insight: ${entry?.articleId ?? entry?.url ?? "unknown"}`);
      const memberKey = version12 ? entry.articleId : normalizeUrlKey(entry.url);
      assert(!batchMembers.has(memberKey), version12
        ? `duplicate insight in private batch ${batch.id}: ${memberKey}`
        : `duplicate canonical insight in private batch ${batch.id}: ${entry.url}`);
      batchMembers.add(memberKey);
      const priorBatchId = allBatchMembers.get(memberKey);
      assert(!priorBatchId, `insight appears in multiple private batches: ${memberKey} (${priorBatchId}, ${batch.id})`);
      allBatchMembers.set(memberKey, batch.id);
    }
  }
  if (document.batches.length > 0) assert(batchIds.has(document.defaultBatchId), `default private batch does not exist: ${document.defaultBatchId}`);
  return document;
}

function isHttpUrl(url) {
  try {
    const parsed = new URL(String(url));
    return (parsed.protocol === "http:" || parsed.protocol === "https:") && Boolean(parsed.hostname);
  } catch {
    return false;
  }
}

function registerEntryUrl(urls, localUrls, entry, url, owner, version12) {
  const key = normalizeUrlKey(url);
  assert(!localUrls.has(key), `conflicting insight URL within ${entry.articleId ?? entry.url}: ${url}`);
  localUrls.add(key);
  const matches = urls.get(key) ?? [];
  if (matches.length) {
    if (!version12) assert(false, `conflicting insight URL: ${url} conflicts with ${matches[0].owner}`);
    assert(typeof entry.eventId === "string" && entry.eventId.trim().length > 0, `shared URL needs eventId: ${url}`);
    for (const match of matches) {
      assert(typeof match.entry.eventId === "string" && match.entry.eventId.trim().length > 0, `shared URL needs eventId: ${url}`);
      assert(match.entry.eventId !== entry.eventId, `shared URL has duplicate eventId ${entry.eventId}: ${url}`);
    }
  }
  matches.push({ entry, owner });
  urls.set(key, matches);
}

export async function loadItemInsights(artifactRoot) {
  let raw;
  try {
    raw = await readFile(path.join(artifactRoot, "content", "item-insights.v1.json"), "utf8");
  } catch (error) {
    if (error?.code === "ENOENT") return null;
    throw error;
  }
  assert(Buffer.byteLength(raw, "utf8") <= MAX_ITEM_INSIGHTS_BYTES, "content artifact exceeds the 10 MiB limit");
  let parsed;
  try {
    parsed = JSON.parse(raw);
  } catch {
    const error = new Error("item insights: content artifact is not valid JSON");
    error.code = "item-insights-invalid";
    throw error;
  }
  return validateItemInsights(parsed);
}

function normalizeUrlKey(url) {
  try {
    const parsed = new URL(String(url));
    parsed.hash = "";
    parsed.hostname = parsed.hostname.toLowerCase();
    let href = parsed.toString();
    if (href.endsWith("/")) href = href.slice(0, -1);
    return href;
  } catch {
    return String(url || "").replace(/\/$/, "");
  }
}

export function findInsightByUrl(document, url) {
  if (!document || !url) return null;
  const wanted = normalizeUrlKey(url);
  const matches = document.insights.filter((entry) => {
    const urls = [entry.url, ...(entry.equivalentUrls || [])];
    return urls.some((candidate) => normalizeUrlKey(candidate) === wanted);
  });
  assert(matches.length <= 1, `ambiguous insight URL: ${url}`);
  return matches[0] || null;
}

export function resolveBatchEntries(document, batch) {
  assert(document && Array.isArray(document.insights), "document insights are required");
  assert(batch && typeof batch === "object" && !Array.isArray(batch), "private batch must be an object");
  if (document.schemaVersion === "mkthot-item-insights-1.1.0") {
    assert(Array.isArray(batch.urls), `private batch ${batch.id || "unknown"} must use urls`);
    assert(batch.urls.length >= 1, `private batch ${batch.id || "unknown"} must not be empty`);
    return batch.urls.map((url) => {
      assert(isHttpUrl(url), `private batch URL must use http(s): ${url}`);
      const entry = findInsightByUrl(document, url);
      assert(entry, `private batch references an unknown URL: ${url}`);
      assert(normalizeUrlKey(entry.url) === normalizeUrlKey(url), `private batch URL must be the fetched insight primary canonical: ${url}`);
      return entry;
    });
  }
  assert(document.schemaVersion === "mkthot-item-insights-1.2.0", "unsupported schemaVersion");
  assert(Array.isArray(batch.articleIds), `private batch ${batch.id || "unknown"} must use articleIds`);
  assert(batch.articleIds.length >= 1, `private batch ${batch.id || "unknown"} must not be empty`);
  const byId = new Map(document.insights.map(entry => [entry.articleId, entry]));
  const entries = batch.articleIds.map(articleId => {
    assert(typeof articleId === "string" && articleId.trim().length > 0, `private batch ${batch.id || "unknown"} has an invalid articleId`);
    const entry = byId.get(articleId);
    assert(entry, `private batch references an unknown articleId: ${articleId}`);
    return entry;
  });
  if (batch.urls !== undefined) {
    assert(Array.isArray(batch.urls) && batch.urls.length === batch.articleIds.length, `private batch ${batch.id || "unknown"} dual references must align`);
    batch.urls.forEach((url, index) => {
      assert(isHttpUrl(url), `private batch URL must use http(s): ${url}`);
      const resolved = findInsightByUrl(document, url);
      assert(resolved && resolved.articleId === entries[index].articleId, `private batch ${batch.id || "unknown"} dual reference mismatch at ${index}`);
      assert(normalizeUrlKey(resolved.url) === normalizeUrlKey(url), `private batch URL must be the fetched insight primary canonical: ${url}`);
    });
  }
  return entries;
}

export function projectItemInsight(entry) {
  if (!entry) return null;
  if (entry.fetched === false) {
    return { fetched: false, reason: entry.reason, url: entry.url, source: entry.source, title: entry.title };
  }
  return {
    fetched: true,
    url: entry.url,
    source: entry.source,
    title: entry.title,
    tag: entry.tag,
    body: entry.body,
    value: entry.value,
    boundary: entry.boundary,
    originalText: entry.originalText,
    interpretedAt: entry.interpretedAt || null,
    interpreter: entry.interpreter || "hermes-human-writing",
  };
}

export function listPrivateInsightBatches(document) {
  if (!document?.batches) return [];
  return document.batches.map((batch) => ({
    id: batch.id,
    asOf: batch.asOf,
    label: batch.label,
    itemCount: resolveBatchEntries(document, batch).length,
    isDefault: batch.id === document.defaultBatchId,
  }));
}

export function projectPrivateInsightBatch(document, batchId = null) {
  if (!document?.batches) return null;
  const wantedId = batchId || document.defaultBatchId;
  const batch = document.batches.find((candidate) => candidate.id === wantedId);
  if (!batch) return null;
  return {
    id: batch.id,
    asOf: batch.asOf,
    label: batch.label,
    note: batch.note,
    items: resolveBatchEntries(document, batch).map((entry) => projectItemInsight(entry)),
  };
}
