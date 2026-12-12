import assert from "node:assert/strict";
import test from "node:test";
import { validatePacket } from "./lib/v2-packet.mjs";
import { sha256 } from "./lib/v2-sources.mjs";

const LEGACY = {
  "cn-socialbeta": "https://socialbeta.com/campaign", "cn-digitaling": "https://www.digitaling.com/projects",
  "cn-adquan": "https://mobile.adquan.com/case_library/index", "cn-brandstar": "https://www.brandstar.com.cn/feed/",
  "cn-pangjing": "https://pangjing.cn/feed/", "cn-topmarketing": "https://www.itopmarketing.com/",
  "cn-morketing": "https://www.morketing.com/", "cn-meihua": "https://www.meihua.info/feed",
  "cn-cbndata": "https://www.cbndata.com/", "marketing-dive-ai": "https://www.marketingdive.com/feeds/news/",
  "social-media-today": "https://www.socialmediatoday.com/", contagious: "https://www.contagious.com/",
};

const candidate = (url = "https://socialbeta.com/campaign/fixture-2026") => ({
  candidateId: `candidate-${sha256(url).slice(0, 12)}`, sourceId: "cn-socialbeta", canonicalUrl: url,
  title: "脱敏活动样本", sourcePublishedAt: "2026-12-04", datePrecision: "source-day", brand: "示例品牌",
  caseName: "冬季活动", observedAction: "以一组公开物料说明活动动作。", whyFollow: "可继续核对原作和发布方。",
  evidenceLevel: "secondary-read", materialUrls: ["https://cdn.example.com/material.jpg"], editorialStatus: "needs-visual",
  duplicateKey: "示例品牌|冬季活动|2026", duplicateOf: null, limitations: ["效果数据未核"],
  discoveryState: "list", dateState: "detail", imageState: "hint", accessClass: "ok",
});

function packet() {
  return {
    schemaVersion: "mkthot-discovery-2", runId: "discovery-2026-12-01-2026-12-05", timezone: "Asia/Shanghai",
    window: { start: "2026-12-01", end: "2026-12-05" }, createdAt: "2026-12-05T18:00:00Z",
    runner: { harness: "node", model: null }, status: "PARTIAL",
    sourceCoverage: [{ sourceId: "cn-socialbeta", status: "partial", candidateCount: 1,
      evidenceUrls: ["https://socialbeta.com/campaign"], reason: "公开列表已读，列表边界仍未完全跨过窗口下界。",
      accessClass: "ok", newestListDay: "2026-12-05", oldestListDay: "2026-12-01", undatedItemCount: 0 }],
    candidates: [candidate()],
  };
}

function legacy() {
  const sourceCoverage = Object.entries(LEGACY).map(([sourceId]) => ({ sourceId, status: "failed", candidateCount: null, evidenceUrls: [], reason: "公开入口连接失败。" }));
  return {
    schemaVersion: "mkthot-candidate-packet-1.1.0", runId: "mkthot-capture-2026-12-04", targetDay: "2026-12-04",
    timezone: "Asia/Shanghai", window: { start: "2026-12-04T00:00:00+08:00", end: "2026-12-05T00:00:00+08:00" },
    createdAt: "2026-12-05T02:00:00Z", runner: { harness: "codex", model: "gpt-5.2-codex", reasoning: null, manual: true },
    status: "BLOCKED", sourceCoverage, candidates: [], summary: { sourceCount: 12, observedSourceCount: 0, candidateCount: 0, readyForEditorCount: 0 },
    handoff: { state: "awaiting-editor", claimedBy: null, claimedAt: null }, notes: [],
  };
}

test("accepts Node v2 and a legitimate 12-source legacy 1.1 packet without mutation", () => {
  for (const value of [packet(), legacy()]) {
    const before = JSON.stringify(value);
    assert.equal(validatePacket(value), value);
    assert.equal(JSON.stringify(value), before);
  }
});

test("rejects future dates, pre-window creation and exact times later than creation", () => {
  const future = packet(); future.sourceCoverage[0].newestListDay = "2099-01-01";
  assert.throws(() => validatePacket(future), /future day/);
  const stale = packet(); stale.createdAt = "2020-01-01T00:00:00Z";
  assert.throws(() => validatePacket(stale), /precedes discovery window/);
  const late = packet(); late.candidates[0].datePrecision = "exact-time"; late.candidates[0].sourcePublishedAt = "2026-12-05T19:00:00Z";
  assert.throws(() => validatePacket(late), /later than run creation/);
  const impossible = packet(); impossible.candidates[0].datePrecision = "exact-time"; impossible.candidates[0].sourcePublishedAt = "2026-02-30T00:00:00Z";
  assert.throws(() => validatePacket(impossible), /invalid calendar date/);
});

test("rejects model placeholders and preserves the native Node identity", () => {
  for (const model of ["default", "fixture", "test", "unknown", "待填"]) {
    const value = legacy(); value.runner.model = model;
    assert.throws(() => validatePacket(value), /placeholder identity/);
  }
  const value = packet(); value.runner.model = "node";
  assert.throws(() => validatePacket(value), /native Node identity/);
});

test("rejects unsafe URLs on every surface without echoing their values", () => {
  const mutations = [
    value => { value.sourceCoverage[0].evidenceUrls = ["http://127.0.0.1/list"]; },
    value => { value.candidates[0] = candidate("http://10.0.0.8/case"); },
    value => { value.candidates[0].materialUrls = ["https://cdn.example.com/file?access_token=redacted-fixture"]; },
    value => { value.candidates[0].whyFollow = "核对 https://cdn.example.com/file?token=do-not-echo-this-value"; },
  ];
  for (const mutate of mutations) {
    const value = packet(); mutate(value);
    try { validatePacket(value); assert.fail("expected URL rejection"); }
    catch (error) {
      assert.match(error.message, /unsafe or invalid public URL/);
      assert.doesNotMatch(error.message, /redacted-fixture|do-not-echo-this-value/);
    }
  }
});

test("enforces source hosts including the legacy advertising mobile host", () => {
  const old = legacy();
  old.sourceCoverage.find(row => row.sourceId === "cn-adquan").evidenceUrls = [LEGACY["cn-adquan"]];
  assert.equal(validatePacket(old), old);
  old.sourceCoverage.find(row => row.sourceId === "cn-adquan").evidenceUrls = ["https://example.com/case"];
  assert.throws(() => validatePacket(old), /off-source URL/);

  const modern = packet(); modern.candidates[0] = candidate("https://example.com/campaign/elsewhere");
  assert.throws(() => validatePacket(modern), /off-source URL/);
});

test("rejects normalized duplicates, bad groups, counts and closed-field violations", () => {
  const duplicate = packet(), second = candidate("https://socialbeta.com/campaign/fixture-2026?utm_source=rss");
  second.duplicateOf = duplicate.candidates[0].candidateId; duplicate.candidates.push(second); duplicate.sourceCoverage[0].candidateCount = 2;
  assert.throws(() => validatePacket(duplicate), /duplicate after normalization/);
  const group = packet(), other = candidate("https://socialbeta.com/campaign/fixture-2026-b");
  other.duplicateOf = "candidate-000000000000"; group.candidates.push(other); group.sourceCoverage[0].candidateCount = 2;
  assert.throws(() => validatePacket(group), /must reference first candidate/);
  const count = packet(); count.sourceCoverage[0].candidateCount = 0;
  assert.throws(() => validatePacket(count), /candidate count mismatch/);
  const raw = packet(); raw.candidates[0].articleBody = "forbidden";
  assert.throws(() => validatePacket(raw), /forbidden field/);
});

test("keeps undated candidates counted and requires matching four-state fields", () => {
  const value = packet(); value.candidates[0].sourcePublishedAt = null; value.candidates[0].datePrecision = "unknown";
  value.candidates[0].dateState = "unknown"; value.sourceCoverage[0].undatedItemCount = 1;
  assert.equal(validatePacket(value), value);
  value.sourceCoverage[0].undatedItemCount = 0;
  assert.throws(() => validatePacket(value), /undated candidate count mismatch/);
  const image = packet(); image.candidates[0].materialUrls = [];
  assert.throws(() => validatePacket(image), /image hint requires/);
});

test("enforces legacy coverage state semantics and the exact 12-source set", () => {
  const missing = legacy(); missing.sourceCoverage.pop(); missing.summary.sourceCount--;
  assert.throws(() => validatePacket(missing), /12-source legacy set/);
  const partialAllFailed = legacy(); partialAllFailed.status = "PARTIAL";
  assert.throws(() => validatePacket(partialAllFailed), /all-failed run must be BLOCKED|PARTIAL requires/);
  const invalid = legacy(); invalid.status = "MAYBE";
  assert.throws(() => validatePacket(invalid), /invalid status|BLOCKED|PARTIAL/);

  const complete = legacy(); complete.status = "COMPLETE";
  for (const row of complete.sourceCoverage) Object.assign(row, { status: "observed", candidateCount: 0,
    evidenceUrls: [LEGACY[row.sourceId]], reason: "列表日期已跨过目标日。", accessClass: "ok", truncated: false,
    undatedItemCount: 0, oldestListDay: "2026-12-03", newestListDay: "2026-12-04" });
  complete.summary.observedSourceCount = 12;
  assert.equal(validatePacket(complete), complete);
  complete.status = "PARTIAL";
  assert.throws(() => validatePacket(complete), /PARTIAL requires/);
});

test("D4 original 1.1 partial packet passes first, then rejects every single-field counterexample", () => {
  const value = legacy();
  const { discoveryState, dateState, imageState, accessClass, ...row } = candidate();
  value.status = "PARTIAL";
  Object.assign(value.sourceCoverage[0], { status: "partial", candidateCount: 1, reason: "仅列表",
    evidenceUrls: [LEGACY["cn-socialbeta"]], newestListDay: "2026-12-04" });
  value.candidates.push(row);
  value.summary.candidateCount = 1;
  assert.equal(validatePacket(value), value);
  for (const [mutate, expected] of [
    [p => { p.sourceCoverage[0].newestListDay = "2099-01-01"; }, /future day/],
    [p => { p.createdAt = "2020-01-01T00:00:00Z"; }, /precedes discovery window/],
    [p => { p.runner.model = "default"; }, /placeholder identity/],
    ...["http://127.0.0.1/", "http://192.168.0.1/", "https://cdn.example.org/a?access_token=fixture"]
      .map(url => [p => { p.candidates[0].materialUrls = [url]; }, /unsafe or invalid public URL/]),
  ]) {
    const changed = structuredClone(value);
    mutate(changed);
    assert.throws(() => validatePacket(changed), expected);
  }
});
