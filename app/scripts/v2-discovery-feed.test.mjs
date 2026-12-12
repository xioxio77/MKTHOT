import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import test from "node:test";
import { parseFeed, publicationDay } from "./lib/v2-discovery-feed.mjs";

const fixtures = join(import.meta.dirname, "fixtures/v2-feed");
const read = name => readFile(join(fixtures, name), "utf8");

test("parses RSS items in feed order while converting explicit zones to Shanghai", async () => {
  const items = parseFeed(await read("brandstar.xml"), "https://www.brandstar.com.cn/feed/");
  assert.deepEqual(items, [
    {
      url: "https://www.brandstar.com.cn/in-depth/fixture-new/",
      title: "品牌甲把路牌放到转角",
      day: "2026-12-06",
      materialUrls: ["https://www.brandstar.com.cn/media/turn.jpg"]
    },
    {
      url: "https://www.brandstar.com.cn/in-depth/fixture-old/",
      title: "较早案例",
      day: "2026-12-01",
      materialUrls: []
    }
  ]);
});

test("preserves a source day without timezone and accepts permalink GUID", async () => {
  const [item] = parseFeed(await read("meihua.xml"), "https://www.meihua.info/feed");
  assert.equal(item.day, "2026-11-30");
  assert.equal(item.url, "https://www.meihua.info/article/fixture-box");
  assert.deepEqual(item.materialUrls, ["https://img.example.invalid/box.webp"]);
});

test("keeps missing dates explicit and reads enclosure media", async () => {
  const items = parseFeed(await read("marketing-dive.xml"), "https://www.marketingdive.com/feeds/news/");
  assert.equal(items[0].day, "2026-12-06");
  assert.deepEqual(items[0].materialUrls, ["https://img.example.invalid/station.jpg"]);
  assert.equal(items[1].day, null);
});

test("keeps malformed dates undated and rejects unsafe embedded media", async () => {
  const [item] = parseFeed(await read("campaigns-world.xml"), "https://campaignsoftheworld.com/feed/");
  assert.equal(item.day, null);
  assert.deepEqual(item.materialUrls, ["https://campaignsoftheworld.com/uploads/front.jpg"]);
});

test("parses Atom alternate links and never uses updated as publication day", async () => {
  const [item] = parseFeed(await read("bpando.xml"), "https://bpando.org/feed/");
  assert.equal(item.url, "https://bpando.org/2026/12/fixture-identity/");
  assert.equal(item.day, "2026-12-06");
  assert.deepEqual(item.materialUrls, ["https://bpando.org/images/identity.png"]);
});

test("publication dates fail closed and HTML shells are rejected", async () => {
  const htmlShell = await read("html-shell.html");
  assert.equal(publicationDay("2026-02-30"), null);
  assert.equal(publicationDay("Dec 6 2026 10:00"), null);
  assert.equal(publicationDay(""), null);
  assert.deepEqual(parseFeed("<rss><channel><item>", "https://example.invalid/feed"), []);
  assert.throws(() => parseFeed(htmlShell, "https://example.invalid/feed"), /RSS or Atom/);
});

test("an Atom entry with only updated remains undated", () => {
  const [item] = parseFeed(`<?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom">
    <entry><title>Only updated</title><link href="/only-updated"/><updated>2099-01-01T00:00:00Z</updated></entry>
  </feed>`, "https://example.invalid/feed");
  assert.equal(item.day, null);
});
