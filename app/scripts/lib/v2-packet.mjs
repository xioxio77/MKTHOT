import { urlKey } from "../url-normalization.mjs";
import { SOURCES, publicUrl, sha256, shanghaiDay, sourceUrl, validDay } from "./v2-sources.mjs";

const instant = value => typeof value === "string" && Number.isFinite(Date.parse(value))
  && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(value);
const placeholder = /^(?:default|fixture|test|unknown|n\/?a|none|null|tbd|todo|pending|model|placeholder|unset|unspecified|auto|待填|未知|默认)(?:[ _-]model)?$/i;
const sourceIds = new Set(SOURCES.map(source => source.sourceId));
const sourcesById = new Map(SOURCES.map(source => [source.sourceId, source]));
const LEGACY_DEFAULTS = ["cn-socialbeta", "cn-digitaling", "cn-adquan", "cn-brandstar", "cn-pangjing", "cn-topmarketing", "cn-morketing", "cn-meihua", "cn-cbndata", "marketing-dive-ai", "social-media-today", "contagious"];
const LEGACY_HOSTS = new Map(Object.entries({
  "cn-socialbeta": ["socialbeta.com", "www.socialbeta.com"], "cn-digitaling": ["www.digitaling.com"],
  "cn-adquan": ["www.adquan.com", "mobile.adquan.com"], "cn-brandstar": ["www.brandstar.com.cn"],
  "cn-pangjing": ["pangjing.cn", "www.pangjing.cn"], "cn-topmarketing": ["www.itopmarketing.com"],
  "cn-morketing": ["www.morketing.com"], "cn-meihua": ["www.meihua.info"], "cn-cbndata": ["www.cbndata.com"],
  "marketing-dive-ai": ["www.marketingdive.com"], "social-media-today": ["www.socialmediatoday.com"],
  contagious: ["www.contagious.com", "contagious.com"], adweek: ["www.adweek.com"],
  "adexchanger-ai": ["www.adexchanger.com"], "cn-questmobile": ["www.questmobile.com.cn"],
  "cn-newrank": ["www.newrank.cn"], "google-ads-commerce": ["blog.google"], "meta-newsroom": ["about.fb.com"],
  "marketing-ai-institute": ["www.marketingaiinstitute.com"], "ahrefs-product": ["ahrefs.com"],
}));

function fail(at, message) {
  throw new Error(`${at}: ${message}`);
}

function object(value, at, allowed, required = allowed) {
  if (!value || typeof value !== "object" || Array.isArray(value)) fail(at, "expected object");
  for (const key of required) if (!Object.hasOwn(value, key)) fail(`${at}.${key}`, "missing");
  for (const key of Object.keys(value)) if (!allowed.includes(key)) fail(`${at}.${key}`, "forbidden field");
  return value;
}

function array(value, at) {
  if (!Array.isArray(value)) fail(at, "expected array");
  return value;
}

function safeUrl(value, at) {
  try {
    return publicUrl(value);
  } catch {
    fail(at, "unsafe or invalid public URL");
  }
}

function legacySourceUrl(value, sourceId, at) {
  const canonical = safeUrl(value, at);
  const hosts = LEGACY_HOSTS.get(sourceId);
  if (!hosts?.includes(new URL(canonical).hostname)) fail(at, "off-source URL");
  return canonical;
}

function validateEmbeddedUrls(value, at = "$") {
  if (typeof value === "string") {
    for (const match of value.matchAll(/https?:\/\/[^\s<>"']+/gi)) {
      const raw = match[0].replace(/[),.;，。；！]+$/u, "");
      safeUrl(raw, at);
    }
  } else if (Array.isArray(value)) value.forEach((item, index) => validateEmbeddedUrls(item, `${at}[${index}]`));
  else if (value && typeof value === "object") for (const [key, child] of Object.entries(value)) validateEmbeddedUrls(child, `${at}.${key}`);
}

function boundedText(value, at, max, { nullable = false, empty = false } = {}) {
  if (nullable && value === null) return;
  if (typeof value !== "string" || (!empty && !value.trim())) fail(at, "expected non-empty text");
  if ([...value].length > max) fail(at, `exceeds ${max} characters`);
}

function dateWithinRun(day, packet, at, { allowBeforeWindow = false } = {}) {
  if (!validDay(day)) fail(at, "invalid day");
  const createdDay = shanghaiDay(packet.createdAt);
  const windowStart = packet.targetDay ?? packet.window.start;
  const windowEnd = packet.targetDay ?? packet.window.end;
  if (day > createdDay) fail(at, "future day");
  if (!allowBeforeWindow && (day < windowStart || day > windowEnd)) fail(at, "outside discovery window");
}

function validateRunner(runner, legacy) {
  const allowed = legacy ? ["harness", "model", "reasoning", "manual"] : ["harness", "model"];
  object(runner, "$.runner", allowed, legacy ? ["harness", "model", "reasoning"] : allowed);
  if (!legacy) {
    if (runner.harness !== "node" || runner.model !== null) fail("$.runner", "expected native Node identity");
    return;
  }
  if (!["deepseek-harness", "codex", "antigravity"].includes(runner.harness)) fail("$.runner.harness", "unsupported identity");
  boundedText(runner.model, "$.runner.model", 120);
  if (placeholder.test(runner.model.trim())) fail("$.runner.model", "placeholder identity");
  if (runner.reasoning !== null) boundedText(runner.reasoning, "$.runner.reasoning", 80);
  if (runner.harness === "deepseek-harness") {
    if (runner.model !== "Kimi K3.1 Pro" || runner.reasoning !== "high" || Object.hasOwn(runner, "manual")) fail("$.runner", "invalid managed identity");
  } else if (runner.manual !== true) fail("$.runner.manual", "manual execution required");
}

function validateCoverage(packet, legacy) {
  const allowed = legacy
    ? ["sourceId", "status", "candidateCount", "evidenceUrls", "reason", "accessClass", "truncated", "undatedItemCount", "newestListDay", "oldestListDay"]
    : ["sourceId", "status", "candidateCount", "evidenceUrls", "reason", "accessClass", "undatedItemCount", "newestListDay", "oldestListDay"];
  const required = legacy
    ? ["sourceId", "status", "candidateCount", "evidenceUrls", "reason"]
    : ["sourceId", "status", "candidateCount", "evidenceUrls", "reason", "accessClass", "undatedItemCount"];
  const coverage = array(packet.sourceCoverage, "$.sourceCoverage");
  if (!coverage.length) fail("$.sourceCoverage", "must contain a source");
  if (legacy && (coverage.length !== LEGACY_DEFAULTS.length || !LEGACY_DEFAULTS.every(id => coverage.some(row => row?.sourceId === id)))) fail("$.sourceCoverage", "must match the 12-source legacy set");
  const seen = new Set();
  coverage.forEach((row, index) => {
    const at = `$.sourceCoverage[${index}]`;
    object(row, at, allowed, required);
    boundedText(row.sourceId, `${at}.sourceId`, 120);
    if (!legacy && !sourceIds.has(row.sourceId)) fail(`${at}.sourceId`, "unknown source");
    if (seen.has(row.sourceId)) fail(`${at}.sourceId`, "duplicate source");
    seen.add(row.sourceId);
    const statuses = legacy ? ["observed", "partial", "failed"] : ["partial", "failed"];
    if (!statuses.includes(row.status)) fail(`${at}.status`, "invalid status");
    if (row.status === "failed" ? row.candidateCount !== null : !Number.isInteger(row.candidateCount) || row.candidateCount < 0) fail(`${at}.candidateCount`, "inconsistent count");
    array(row.evidenceUrls, `${at}.evidenceUrls`).forEach((url, i) => {
      if (legacy) legacySourceUrl(url, row.sourceId, `${at}.evidenceUrls[${i}]`);
      else {
        safeUrl(url, `${at}.evidenceUrls[${i}]`);
        try { sourceUrl(url, sourcesById.get(row.sourceId)); } catch { fail(`${at}.evidenceUrls[${i}]`, "off-source URL"); }
      }
    });
    if (!legacy && row.status !== "failed" && !row.evidenceUrls.length) fail(`${at}.evidenceUrls`, "partial source needs evidence URL");
    boundedText(row.reason, `${at}.reason`, 600);
    if (/^(?:todo|tbd|pending|unknown|待填|待实际检查|未检查)$/i.test(row.reason.trim())) fail(`${at}.reason`, "placeholder reason");
    if (Object.hasOwn(row, "accessClass")) boundedText(row.accessClass, `${at}.accessClass`, 80);
    if (Object.hasOwn(row, "undatedItemCount") && (!Number.isInteger(row.undatedItemCount) || row.undatedItemCount < 0)) fail(`${at}.undatedItemCount`, "invalid count");
    if (Object.hasOwn(row, "oldestListDay")) dateWithinRun(row.oldestListDay, packet, `${at}.oldestListDay`, { allowBeforeWindow: true });
    if (Object.hasOwn(row, "newestListDay")) dateWithinRun(row.newestListDay, packet, `${at}.newestListDay`, { allowBeforeWindow: true });
    if (row.oldestListDay && row.newestListDay && row.oldestListDay > row.newestListDay) fail(at, "reversed list-day range");
    if (legacy && row.status === "observed") {
      if (row.accessClass !== "ok" || row.truncated !== false || row.undatedItemCount !== 0 || !row.evidenceUrls.length) fail(at, "observed source is incomplete");
      if (!row.oldestListDay || !row.newestListDay || row.oldestListDay >= packet.targetDay || row.newestListDay < packet.targetDay) fail(at, "observed range does not cross target day");
    }
  });
  return { coverage, sourceSet: seen };
}

function validateCandidates(packet, legacy, sourceSet) {
  const allowed = ["candidateId", "sourceId", "canonicalUrl", "title", "sourcePublishedAt", "datePrecision", "brand", "caseName", "observedAction", "whyFollow", "evidenceLevel", "materialUrls", "editorialStatus", "duplicateKey", "duplicateOf", "limitations"];
  const states = ["discoveryState", "dateState", "imageState", "accessClass"];
  const required = legacy ? allowed : [...allowed, ...states];
  const candidates = array(packet.candidates, "$.candidates");
  const ids = new Set(), keys = new Set(), firstByGroup = new Map();
  candidates.forEach((candidate, index) => {
    const at = `$.candidates[${index}]`;
    object(candidate, at, legacy ? allowed : [...allowed, ...states, "valueType", "counterpoint"], required);
    if (candidate.valueType !== undefined && !["interesting-case", "learnable-play", "recordable-error", "noteworthy-trend"].includes(candidate.valueType))
      fail(at, "invalid valueType");
    if (candidate.counterpoint !== undefined) boundedText(candidate.counterpoint, at, 600);
    boundedText(candidate.sourceId, `${at}.sourceId`, 120);
    if (!legacy && (!sourceIds.has(candidate.sourceId) || !sourceSet.has(candidate.sourceId))) fail(`${at}.sourceId`, "source not covered by this run");
    const canonical = legacy ? legacySourceUrl(candidate.canonicalUrl, candidate.sourceId, `${at}.canonicalUrl`) : safeUrl(candidate.canonicalUrl, `${at}.canonicalUrl`);
    if (!legacy) {
      try { sourceUrl(candidate.canonicalUrl, sourcesById.get(candidate.sourceId)); } catch { fail(`${at}.canonicalUrl`, "off-source URL"); }
    }
    if (candidate.candidateId !== `candidate-${sha256(candidate.canonicalUrl).slice(0, 12)}`) fail(`${at}.candidateId`, "hash mismatch");
    if (ids.has(candidate.candidateId)) fail(`${at}.candidateId`, "duplicate ID");
    ids.add(candidate.candidateId);
    const key = urlKey(canonical);
    if (keys.has(key)) fail(`${at}.canonicalUrl`, "duplicate after normalization");
    keys.add(key);
    boundedText(candidate.title, `${at}.title`, 240);
    boundedText(candidate.brand, `${at}.brand`, 160, { nullable: true });
    boundedText(candidate.caseName, `${at}.caseName`, 240, { nullable: true });
    boundedText(candidate.observedAction, `${at}.observedAction`, 600);
    boundedText(candidate.whyFollow, `${at}.whyFollow`, 600, { empty: true });
    if (!["exact-time", "source-day", "unknown"].includes(candidate.datePrecision)) fail(`${at}.datePrecision`, "invalid precision");
    if (candidate.datePrecision === "unknown") {
      if (candidate.sourcePublishedAt !== null) fail(`${at}.sourcePublishedAt`, "unknown date must be null");
    } else if (candidate.datePrecision === "source-day") {
      dateWithinRun(candidate.sourcePublishedAt, packet, `${at}.sourcePublishedAt`);
    } else {
      if (!instant(candidate.sourcePublishedAt)) fail(`${at}.sourcePublishedAt`, "invalid instant");
      if (!validDay(candidate.sourcePublishedAt.slice(0, 10))) fail(`${at}.sourcePublishedAt`, "invalid calendar date");
      if (Date.parse(candidate.sourcePublishedAt) > Date.parse(packet.createdAt)) fail(`${at}.sourcePublishedAt`, "later than run creation");
      dateWithinRun(shanghaiDay(candidate.sourcePublishedAt), packet, `${at}.sourcePublishedAt`);
    }
    if (!["list-only", "secondary-read", "primary-read"].includes(candidate.evidenceLevel)) fail(`${at}.evidenceLevel`, "invalid level");
    if (!["ready-for-editor", "needs-original", "needs-visual"].includes(candidate.editorialStatus)) fail(`${at}.editorialStatus`, "invalid status");
    if (candidate.evidenceLevel === "list-only" && candidate.editorialStatus !== "needs-original") fail(at, "list-only evidence needs original");
    if (candidate.sourceId === "cn-newrank" && candidate.editorialStatus === "ready-for-editor"
      && (candidate.evidenceLevel !== "primary-read" || !candidate.materialUrls?.length)) fail(at, "lead-only source requires primary evidence");
    array(candidate.materialUrls, `${at}.materialUrls`).forEach((url, i) => safeUrl(url, `${at}.materialUrls[${i}]`));
    array(candidate.limitations, `${at}.limitations`).forEach((item, i) => boundedText(item, `${at}.limitations[${i}]`, 600));
    boundedText(candidate.duplicateKey, `${at}.duplicateKey`, 1024);
    if (candidate.duplicateKey !== candidate.duplicateKey.trim()) fail(`${at}.duplicateKey`, "must be trimmed");
    const primary = firstByGroup.get(candidate.duplicateKey) ?? null;
    if (candidate.duplicateOf !== primary) fail(`${at}.duplicateOf`, "must reference first candidate in activity group");
    if (!primary) firstByGroup.set(candidate.duplicateKey, candidate.candidateId);
    if (!legacy) {
      if (!["list", "feed"].includes(candidate.discoveryState)) fail(`${at}.discoveryState`, "invalid state");
      if (!["detail", "list", "feed", "unknown"].includes(candidate.dateState)) fail(`${at}.dateState`, "invalid state");
      if (!["hint", "missing"].includes(candidate.imageState)) fail(`${at}.imageState`, "invalid state");
      boundedText(candidate.accessClass, `${at}.accessClass`, 80);
      if ((candidate.datePrecision === "unknown") !== (candidate.dateState === "unknown")) fail(at, "date state mismatch");
      if (candidate.imageState === "hint" && !candidate.materialUrls.length) fail(at, "image hint requires a material URL");
      if (candidate.imageState === "missing" && candidate.materialUrls.length) fail(at, "image state mismatch");
    }
  });
  return candidates;
}

function validateLegacy(packet) {
  const root = ["schemaVersion", "runId", "targetDay", "timezone", "window", "createdAt", "runner", "status", "sourceCoverage", "candidates", "summary", "handoff", "notes"];
  object(packet, "$", root);
  object(packet.window, "$.window", ["start", "end"]);
  if (!validDay(packet.targetDay) || packet.runId !== `mkthot-capture-${packet.targetDay}`) fail("$.targetDay", "run identity mismatch");
  if (packet.window.start !== `${packet.targetDay}T00:00:00+08:00` || Date.parse(packet.window.end) - Date.parse(packet.window.start) !== 86_400_000) fail("$.window", "invalid daily window");
  return true;
}

export function validatePacket(packet) {
  if (!packet || typeof packet !== "object" || Array.isArray(packet)) fail("$", "expected packet object");
  validateEmbeddedUrls(packet);
  const legacy = packet.schemaVersion === "mkthot-candidate-packet-1.1.0";
  if (!legacy && packet.schemaVersion !== "mkthot-discovery-2") fail("$.schemaVersion", "unsupported version");
  if (legacy) validateLegacy(packet);
  else {
    const root = ["schemaVersion", "runId", "timezone", "window", "createdAt", "runner", "status", "sourceCoverage", "candidates"];
    object(packet, "$", root);
    object(packet.window, "$.window", ["start", "end"]);
    if (!validDay(packet.window.start) || !validDay(packet.window.end) || packet.window.start > packet.window.end) fail("$.window", "invalid date window");
    if (packet.runId !== `discovery-${packet.window.start}-${packet.window.end}`) fail("$.runId", "window mismatch");
    if (!["PARTIAL", "BLOCKED"].includes(packet.status)) fail("$.status", "invalid status");
  }
  if (packet.timezone !== "Asia/Shanghai") fail("$.timezone", "unsupported timezone");
  if (!instant(packet.createdAt)) fail("$.createdAt", "invalid instant");
  if (!validDay(packet.createdAt.slice(0, 10))) fail("$.createdAt", "invalid calendar date");
  if (shanghaiDay(packet.createdAt) < (packet.targetDay ?? packet.window.start)) fail("$.createdAt", "precedes discovery window");
  if (!legacy && packet.window.end > shanghaiDay(packet.createdAt)) fail("$.window.end", "future window");
  if (Date.parse(packet.createdAt) > Date.now() + 300_000) fail("$.createdAt", "future instant");
  validateRunner(packet.runner, legacy);
  const { coverage, sourceSet } = validateCoverage(packet, legacy);
  const candidates = validateCandidates(packet, legacy, sourceSet);
  for (const row of coverage) {
    const count = candidates.filter(candidate => candidate.sourceId === row.sourceId).length;
    if (row.status !== "failed" && count !== row.candidateCount) fail(`$.sourceCoverage.${row.sourceId}`, "candidate count mismatch");
    if (row.status === "failed" && count) fail(`$.sourceCoverage.${row.sourceId}`, "failed source has candidates");
    if (Object.hasOwn(row, "undatedItemCount") && row.undatedItemCount !== candidates.filter(candidate => candidate.sourceId === row.sourceId && candidate.datePrecision === "unknown").length) fail(`$.sourceCoverage.${row.sourceId}.undatedItemCount`, "undated candidate count mismatch");
  }
  const allFailed = coverage.every(row => row.status === "failed");
  const allObserved = legacy && coverage.every(row => row.status === "observed");
  if (packet.status === "BLOCKED" && !allFailed) fail("$.status", "BLOCKED requires every source to fail");
  if (packet.status === "PARTIAL" && (allFailed || allObserved)) fail("$.status", "PARTIAL requires incomplete mixed coverage");
  if (legacy) {
    object(packet.summary, "$.summary", ["sourceCount", "observedSourceCount", "candidateCount", "readyForEditorCount"]);
    object(packet.handoff, "$.handoff", ["state", "claimedBy", "claimedAt"]);
    array(packet.notes, "$.notes").forEach((note, i) => boundedText(note, `$.notes[${i}]`, 600, { empty: true }));
    if (packet.summary.sourceCount !== coverage.length || packet.summary.observedSourceCount !== coverage.filter(row => row.status === "observed").length || packet.summary.candidateCount !== candidates.length || packet.summary.readyForEditorCount !== candidates.filter(candidate => candidate.editorialStatus === "ready-for-editor").length) fail("$.summary", "count mismatch");
    if (packet.handoff.state !== "awaiting-editor" || packet.handoff.claimedBy !== null || packet.handoff.claimedAt !== null) fail("$.handoff", "must be awaiting editor");
    if (packet.status === "COMPLETE" && (!allObserved || Date.parse(packet.createdAt) < Date.parse(`${packet.targetDay}T16:00:00Z`))) fail("$.status", "COMPLETE requires finished fully observed day");
    if (!["COMPLETE", "PARTIAL", "BLOCKED"].includes(packet.status)) fail("$.status", "invalid status");
  }
  return packet;
}
