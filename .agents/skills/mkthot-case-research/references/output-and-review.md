# 双端交付与成稿复核（V2.1）

## 一、单一主库 15 个顶层字段全合同

所有正式案例统一维护于 `app/content/research-cases/<slug>.json`，由同目录 `index.json` 登记。**现行 V2 校验器（`npm run v2:validate`）实行封闭字段检查：全部 15 个顶层字段必填、拒绝未知顶层字段、禁止静默回退。** 权威字段定义以 [MKTHOT V2 数据合同](../../../../docs/DATA_CONTRACT.md) 为准：

| # | 顶层字段 | 承载表面与职责 | 硬标准与格式要求 |
|---:|---|---|---|
| 1 | `id` | 双端唯一标识与路由 | 仅允许 `[a-zA-Z0-9._~-]`；从 `leads` 转正或修订旧案时**必须沿用原 ID**，严禁换壳绕过历史去重。 |
| 2 | `revision` | 编辑版本号 | 非空字符串，首发 `v2-r1`，实质修订依次升版 `v2-r2`、`v2-r3`（供 Mac 私人批注锚定与历史快照对比）。 |
| 3 | `contentHash` | 内容指纹 | 64 位小写 SHA-256。**唯一算法真源为 Swift `CaseRepository.calculatedContentHash()`**（省略 `contentHash`、`sortedKeys`、`withoutEscapingSlashes`、省略 `nil` 可选键）；绝不另写近似算法，写盘后直接以 `npm run v2:validate` 对照校验。 |
| 4 | `valueType` | 主学习价值分类 | 固定取四枚举之一：`interesting-case`、`learnable-play`、`recordable-error`、`noteworthy-trend`。 |
| 5 | `themes` | 跨主题标签数组 | 非空字符串数组（建议 2–4 个，`AI × 营销` 放在这里而非 `valueType`）。 |
| 6 | `title` | 双端主标题 | 非空；目标 14–26 等效中文字宽、390px 手机端 ≤ 3 行，有物件或反差巧思。 |
| 7 | `dek` | 列表副标 / 导语 | 非空；1 句交代核心动作与张力（目标 ≤ 60 等效字宽），不复述标题。 |
| 8 | `question` | 深研版开篇中心问题 | 非空；1–2 句短问，直指最值得判断的取舍。 |
| 9 | `webEdition` | **Web 轻阅读精简版** | 对象 `{ representativeAsset, body }`：`body` 为 **250–380 字**（约 3 短段，`\n\n` 分段，**严禁含 `**` 加粗**），无公网直显图时首句须让纯文本独立可读；`representativeAsset` 匹配本案一幅 `visualReferences[].asset`（无图案例填 `""`）。 |
| 10 | `sections` | **Mac 工作台深研正文** | 非空数组 `[{ title, paragraphs, sourceIds }]`；支持 Markdown 加粗/列表/表格，图号用 `[ 图 01 ]`，每个 `sourceId` 必须存在于本案 `sources`。 |
| 11 | `evidenceBoundary` | **淡色号证据附录** | 单段紧凑说明，**10–450 字符**（建议 ≤ 420 字留余量）：交代未公开排期/预算、自报口径、缺对照组/销量/归因、图权与缺图说明。 |
| 12 | `openQuestions` | **文末带立场的取舍点** | **2–3 条**（优选 2 条），每条采用“议题 + 主编倾向与简短理由 + 开放反问”。 |
| 13 | `sources` | 出处清单 | 非空数组 `[{ id, title, publisher, url, note }]`，至少 1 条规范公网 `https://` 直链；若背景源确实无稳定单页，仅允许 `url: ""` 并在 `note` 明示缺口原因（单案控制在 2–3 条以内）。 |
| 14 | `channels` | 渠道与传播落点 | 非空数组 `[{ channel, finding, sourceIds }]`；无链接的渠道仅在 `finding` 明确说明“未找到/未公开/缺口”时允许 `sourceIds: []`，严禁引用不存在的 `sourceId`。 |
| 15 | `visualReferences` | 原作视觉索引 | 数组 `[{ label, observation, url, sourcePageUrl, asset, sha256, displayRights, observedAt }]`（无图案例填 `[]`）；`asset` 实图存于 `app/content/research-cases/materials/`，文件名无路径、无软链接、`sha256` 与实际文件字节一致、`displayRights` 严限 `official-media` 或 `local-study`、`observedAt` 为 `YYYY-MM-DD`。 |

### 公开投影与图权边界（由代码门禁强约束）
- `site/tools/project-content.mjs` 投影至公开 `site-projection.json` 时：
  1. 彻底剥离 `sections`、`openQuestions`、`visualReferences[].asset`、`sha256`、`webEdition.representativeAsset` 以及 `sources[].note` / `supports`；
  2. 仅将 `official-media` 获准素材复制到 `site/public/images/` 并生成 `publicImageUrl`；同字节素材严禁跨案混标 `official-media` 与 `local-study`；
  3. `local-study` 视觉回源卡对外仅暴露 `sourcePageUrl`（出处页），不透传易失效的第三方图床直链，原图字节绝不进入 `site/public/` 或 `site/dist/`。

---

## 二、新案标准 8 步落盘流程

每篇新案或修订严格按顺序执行，**任一步报错立即停止，不跳过校验直接写正式 `index.json`**：

1. **确认 ID 与去重底线**：若由 `index.json.leads` 转正须沿用其 `id`；周期一键编排直入的新案采用稳定可读 ID（如 `cn-2026-...` / `gl-2026-...`）；先确认所有主要来源 URL 与原图链接未命中 `app/config/purged-selection-hashes.v1.json`（370 条匿名哈希）。
2. **原图落盘与算哈希**：将实际核验过的原图存入 `app/content/research-cases/materials/<asset>`（仅允许 `.jpg/.jpeg/.png/.webp` 常规文件，严禁软链接），计算每张图真实 SHA-256 填入 `visualReferences[].sha256`；逐图明确 `displayRights` 与 `sourcePageUrl`。
3. **登记图序锁**：在 `app/config/research-visual-order.v1.json` 新增本案 `id: [asset1, asset2, ...]`（无图写 `[]`）；既有案例修订时**只允许尾部追加新图，严禁前删或换序**。
4. **写单案 JSON 并用 Swift 真源计算 `contentHash`**：将全部 15 个字段写入 `app/content/research-cases/<slug>.json`（`contentHash` 可先占位再由 `MKTHOTV2Validator` 算出真实值回填），**严禁把未核实的草稿先写进 `index.json`**。
5. **单案写前预检（硬门禁）**：在 `app` 运行：
   ```bash
   npm run v2:validate -- --case=<slug>.json
   ```
   确认 15 字段结构、图序锁、素材 SHA-256、图权枚举、Swift 解码、`contentHash` 与 370 匿名哈希全部通过。
6. **原子更新 `index.json`**：在 `app/content/research-cases/index.json` 中将 `{ "file": "<slug>.json", "id": "<id>" }` 追加到 `cases`，更新 `edition` 日期，并从 `leads` 移除已转正的同 ID 线索。
7. **全库预检 + 独立同步**：在 `app` 运行：
   ```bash
   npm run v2:validate
   npm run v2:sync
   ```
   随后在 `site` 运行 `npm run check` 与 `npm run test:research` 验证 Web 投影、构建与公开产物防泄露扫描全绿（确保原五案与新增案均正常渲染、零 404）。
8. **发布边界**：以上仅完成本机主库与本地静态产物同步；公开站部署须经维护者确认，参见 [系统架构说明](../../../../docs/ARCHITECTURE.md) 中的静态投影与 GitHub Pages 发布流程。

---

## 三、成稿前 7 项人工冷读复核清单

机械过检（`npm run v2:validate`）只守结构和安全底线，编辑质量仍须逐项冷读过检：

1. **原图与事实逐字复核**：画内文案、角标归属、箭头/柱条跨度、不可辨小字边界，以及代理商隶属、赞助身份、不同年份促销节点等高风险事实均已对照一手源独立核实；正文零裸文件名。
2. **横纵深度到位**：具备深挖空间的案子已前置补齐竞品坐标与品牌/品类演进；单作品审美类案子未硬塞无关竞品大表。
3. **独立反方清晰**：至少指出 1 处真实代价、盲区或成立前提，没有滑成公关稿。
4. **双去味扫描通过**：零 AI 评书黑话，零夸张情绪与尬聊台词，保持“克制的专业同行”刻度。
5. **标题与版面呼吸感**：主标题符合 390px 手机端 ≤ 3 行视觉宽度且有巧思；小标题无 `01｜标签：解释` 模板；纯叙述段自然分段；Mac 正文每节最多 1 处加粗，`webEdition.body` 零 `**`。
6. **双端一致与口径诚实**：`webEdition`、`sections`、标题与 `evidenceBoundary` 事实强度一致；主体自述、奖项与商业实效严格分开，不用底部附录替正文强断言兜底。
7. **交互落点与红线核对**：`openQuestions` 为 2–3 条带立场真分歧；`valueType` 准确不凑配额；未越权执行公开发布、正式换包或写入 Obsidian。
