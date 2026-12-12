---
name: mkthot-issue-run
description: 一键按时间周期执行 MKTHOT V2 全流程：读取主编口味校准本、广域发现与严标准自筛、下载并目视核验原图、并行深度研究与 15 字段成稿、通过双端硬校验直入主库供 Mac 工作台阅读和批注反馈。用于“跑一期 MKTHOT”“复盘近一周/近一月好案例”“按周期挖掘并更新到 APP”。不用于公开发布部署、替换正式 Mac .app 安装包、开启定时任务或自动写入 Obsidian。
---

# MKTHOT 一键周期深研编排（Issue Sprint）

面向“Token 与执行时间充裕、人的阅读注意力稀缺、靠深度成品激发讨论与校准”的个人营销研究飞轮。你手动一句触发，本 Skill 一次走完**周期发现 → 高标准自筛 → 原图核验 → 并行深研 → 校验入库进 Mac App**，中间不打断追问、不端出干瘪的 4 行选案单。

## 一、输入与默认窗口

- **默认时间窗**：以当前上海日期为终点，先覆盖**近 7 天**；若用户明确指定（如近 1 个月、双十一至年末、某两周），或近 7 天过关作品偏少且用户希望同档期复盘，按指定时间窗展开，**严禁跨窗抓远期零散旧闻充数**。
- **数量纪律**：周期内真正过关的有几件就深研几件，不设硬性配额，不凑数；同周期高含金量创意丰富时欢迎一并收录并形成跨案对照。

## 二、固定六步执行链路（一气呵成，中间不打断）

### 第 1 步｜加载口味基线与去重底座
1. 读取 [主编选题与口味校准本](../../../app/config/editorial-taste.md)，先对齐高标准准入尺子、三大淘汰项与历史正反锚点。
2. 检查 [index.json](../../../app/content/research-cases/index.json) 现役主库，以及 `app/var/workbench-private/workspace.json` 中是否已有用户新留下的批注/脑暴反馈（仅作本次选题与解读纠偏参考，绝不泄露私人内容至公开产物）。
3. 确认防回流底线：`app/config/purged-selection-hashes.v1.json`（370 条匿名 URL SHA-256 哈希）。

### 第 2 步｜多路周期发现（工具快扫 + 盲区雷达）
1. **路 1｜核心源快扫**：在 `app` 检查或运行 `npm run v2:discover -- --days=7`（或指定 `--start/--end`），读取 `app/var/discovery-ledger/latest.json` 与 `ledger.json`。对当次因网络/WAF 失败的源（如 `cn-digitaling`、`cn-adquan`）记明缺口，并在路 2 用公开检索定向补查，严禁绕过反爬或登录墙。
2. **路 2｜主动专题补盲雷达**：用实时联网搜索覆盖四条行业站盲区与国际高审美源：
   - ① 街头 / 地铁 / 门店 / 公共空间出圈实拍；
   - ② AI × 营销 / 科技与开发者社区跨界；
   - ③ 真实营销失误、文案翻车与争议复盘（`recordable-error`）；
   - ④ 国际创意与包装/品牌识别高审美源及品牌 Newsroom（如 BP&O、Ads of the World、B&T、Creative Boom、It's Nice That、品牌官号）。
3. **路 3｜本人直投线索**：若用户本轮直接给了链接、品牌或截图，优先纳入核验。

### 第 3 步｜内部残酷自筛与可证性验尸（淘汰留在后台）
对照 [editorial-taste.md](../../../app/config/editorial-taste.md) 与 [研究与证据合同](../mkthot-case-research/references/research-and-evidence.md)，对全部候选做两轮内部过滤：
1. **方向与价值筛**：一刀切掉常规双十一/大促价格战海报、明星官宣通稿、常规联名换皮、融资/财报/比稿/平台后台更新、纯声量奇观无方法增量的热闹。
2. **可证性验尸**：逐条核对**窗口首发日**（不混轮次、不用页脚旧日）、**未裁切原图可得性**（视频为主但遇 YouTube/Vimeo 播放墙看不全正片的直接放弃）、**横纵参照与真实反方空间**、以及**370 匿名防回流 0 命中**。
3. **只留真正打动专业同行的作品**；被内部淘汰的代表性热门案记 1 句死因，留在最终汇报末尾供用户反查是否存在误杀。

### 第 4 步｜原图落盘与逐张目视核验（不可跳过）
1. 为每件入选案例下载经核验的清晰原图至 `app/content/research-cases/materials/<asset>`（仅常规 `.jpg/.jpeg/.png/.webp` 文件，禁软链接），计算精确 SHA-256。
2. **必须用原生文件读取工具逐张打开检查每一张已保存原图**：核清画内逐字文案、角标/Logo 归属、实体结构与现场环境，确认无水印裁切残图或误下无关配图。
3. 严格界定 `displayRights`：仅明确获准公开报道使用的品牌官媒图可标 `official-media`，其余现场实拍、媒体配图与代理商项目图一律标 `local-study`。

### 第 5 步｜并行全深度研究与 15 字段成稿
严格遵循 [mkthot-case-research](../mkthot-case-research/SKILL.md)（V2.2）及其三份参考文档，利用并行研究提升效率：
1. 每案完成前置横轴（同期竞品/反差参照）与纵轴（品牌或品类近 1–3 年演变）核查；
2. 每案过独立品牌专家反方 3 问，指出至少 1 处真实代价、盲区或成立前提；
3. 按四类 `valueType` 真实边界准确归类（不惯性全填 `learnable-play`，也不为凑平衡硬掰分类）；
4. 一次性生成完整 15 顶层字段 JSON：Mac 深研正文（`sections`）、Web 轻阅读纯文本精简版（`webEdition.body` 250–380 字、禁 `**`）、淡色证据附录（`evidenceBoundary` ≤ 450 字）、**2–3 个带主编真实倾向与真实分歧空间的 `openQuestions`**（专供用户在 Mac App 内批注反驳）。

### 第 6 步｜双端硬门禁校验与同步入库（直达 Mac App）
按 [双端交付与成稿复核](../mkthot-case-research/references/output-and-review.md) 逐项执行，任一步报错立即修复，绝不跳过：
1. 在 `app/config/research-visual-order.v1.json` 登记每个新案的图序基线（已有案禁换序）；
2. 用 `desktop` 的 `MKTHOTV2Validator` 算出每个新案精确 `contentHash` 回写 JSON；
3. 逐案运行写前硬预检：`npm run v2:validate -- --case=<slug>.json`；
4. 原子更新 `app/content/research-cases/index.json`（追加新案并更新 `edition` 为当日上海日期，同时移除已转正的同 ID `leads`）；
5. 运行全套验证与本机同步：
   ```bash
   # 在 app
   npm run v2:validate
   npm run v2:sync
   npm run test:policy
   # 在 site
   npm run check && npm run test:research
   # 在 desktop
   /usr/bin/swift test --disable-sandbox
   ```
6. 刷新文档状态（如 `README.md` 与执行手册中的案例数量/最新期数），确保信息一致。

## 三、交付与闭环迭代

1. **最终交付汇报必须包含**：
   - 本期覆盖的时间窗口与实际入库新案清单（案例名、首发日、`valueType`、配图数、核心创意看点与反方张力）；
   - **最值得用户在 Mac App 里先拆开辩论的 2–3 个核心碰撞点**（含跨案专题对比建议，例如同类户外/同品牌正反对照）；
   - **本期内部淘汰的代表性热门案与死因（3–5 条）**及本轮信源覆盖缺口，方便用户校验筛选方向；
   - 明确提示：**所有新案已直接落盘并通过验证，打开本机「MKTHOT 学习工作站」即可看清完整原图、写批注与留意见**。
2. **用户反馈回流**：用户读完在 App 记完笔记或在对话中给出反馈后，按实际意见修订案例，并将新暴露的偏好/红线同步沉淀回 [editorial-taste.md](../../../app/config/editorial-taste.md)。

## 四、不可越界红线

- **不擅自公开发布**：本 Skill 只更新本机主库与本地静态产物，公开站部署须经维护者明确确认，并运行 `site/` 的 `npm run check` 与防泄露扫描后发布。
- **不擅自替换正式 Mac `.app`、不开定时任务、不写入 Obsidian、不恢复 V1 历史内容**。
- **不绕过反爬/登录墙/验证码**，不把未亲眼看过的视频或无实图传闻硬写成正式案例。
