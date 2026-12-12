import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { parseDetail, parseList } from "./lib/v2-discovery-html.mjs";

const fixture = name => readFile(new URL(`./fixtures/v2-html/${name}.html`, import.meta.url), "utf8");

test("Digitaling list keeps project cards and never borrows a footer date", async () => {
  const items = parseList("cn-digitaling", await fixture("digitaling-list"), "https://www.digitaling.com/projects");
  assert.deepEqual(items, [
    { url: "https://www.digitaling.com/projects/311590.html", title: "Nike 为郑钦文制作系列海报", day: "2026-12-05", materialUrls: [] },
    { url: "https://www.digitaling.com/projects/311591.html", title: "无日期项目留待详情核日", day: null, materialUrls: [] }
  ]);
});

test("SocialBeta list excludes quick-news, footer and off-host links", async () => {
  assert.deepEqual(parseList("cn-socialbeta", await fixture("socialbeta-list"), "https://socialbeta.com/campaign"), [
    { url: "https://socialbeta.com/campaign/28716", title: "品牌在游客动线上放置指路牌", day: "2026-12-04", materialUrls: [] }
  ]);
});

test("Adquan list accepts its mobile article host only inside case cards", async () => {
  assert.deepEqual(parseList("cn-adquan", await fixture("adquan-list"), "https://www.adquan.com/case_library/index"), [
    { url: "https://mobile.adquan.com/article/362553", title: "街头户外案例", day: "2026-12-03", materialUrls: [] }
  ]);
});

test("detail parsing uses article metadata and same-source content images", async () => {
  assert.deepEqual(parseDetail("cn-digitaling", await fixture("digitaling-detail"), "https://www.digitaling.com/projects/311590.html"), {
    day: "2026-12-05", materialUrls: [
      "https://www.digitaling.com/uploads/campaign-scene.webp",
      "https://media.digitaling.com/uploads/poster.jpg"
    ]
  });
  assert.deepEqual(parseDetail("cn-socialbeta", await fixture("socialbeta-detail"), "https://socialbeta.com/campaign/28716"), {
    day: "2026-12-04", materialUrls: ["https://www.socialbeta.com/upload/guide-sign.jpg"]
  });
  assert.deepEqual(parseDetail("cn-adquan", await fixture("adquan-detail"), "https://www.adquan.com/article/362553"), {
    day: "2026-12-03", materialUrls: ["https://mobile.adquan.com/upload/outdoor-1.jpg"]
  });
});

test("real Digitaling shape uses the works title link, preserves query for public URL validation, and does not guess a month-only detail date", async () => {
  assert.deepEqual(parseList("cn-digitaling", await fixture("digitaling-real-shape-list"), "https://www.digitaling.com/projects"), [
    { url: "https://www.digitaling.com/projects/410001.html?access_token=synthetic", title: "地铁站里的留白", day: "2026-12-05", materialUrls: [] }
  ]);
  assert.deepEqual(parseDetail("cn-digitaling", await fixture("digitaling-real-shape-detail"), "https://www.digitaling.com/projects/410001.html"), {
    day: null, materialUrls: ["https://file.digitaling.com/eImg/uimages/202612/poster.jpg"]
  });
});

test("real SocialBeta shape ignores brand quick-news and resolves detail evidence", async () => {
  assert.deepEqual(parseList("cn-socialbeta", await fixture("socialbeta-real-shape-list"), "https://socialbeta.com/campaign"), [
    { url: "https://socialbeta.com/campaign/420001", title: "品牌把指示牌放到游客脚边", day: null, materialUrls: [] }
  ]);
  assert.deepEqual(parseDetail("cn-socialbeta", await fixture("socialbeta-real-shape-detail"), "https://socialbeta.com/campaign/420001"), {
    day: "2026-10-13", materialUrls: ["https://socialbeta.oss-cn-hangzhou.aliyuncs.com/upload/campaign-scene.jpg"]
  });
});

test("real Adquan shape uses only the article title link and last metadata paragraph", async () => {
  assert.deepEqual(parseList("cn-adquan", await fixture("adquan-real-shape-list"), "https://www.adquan.com/case_library/index"), [
    { url: "https://mobile.adquan.com/article/430001", title: "商场里的互动装置", day: "2026-12-04", materialUrls: [] }
  ]);
});

test("offset timestamps are converted to an Asia Shanghai calendar day", () => {
  const html = '<article class="project-item"><a href="/projects/410003.html">跨时区发布</a><time datetime="2026-12-05T18:30:00-08:00"></time></article>';
  assert.equal(parseList("cn-digitaling", html, "https://www.digitaling.com/projects")[0].day, "2026-12-06");
});

test("JSON-LD dates from non-article entities are ignored", () => {
  const html = '<script type="application/ld+json">{"@type":"WebSite","datePublished":"2020-01-01"}</script><footer>2019-01-01</footer>';
  assert.deepEqual(parseDetail("cn-socialbeta", html, "https://socialbeta.com/campaign/420001"), { day: null, materialUrls: [] });
});

test("unknown sources fail closed", () => {
  assert.throws(() => parseList("unknown", "", "https://example.test/"), /Unsupported HTML discovery source/u);
});
