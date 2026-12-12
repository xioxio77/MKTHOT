<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/hero-banner-light.svg">
    <img alt="MKTHOT — 本地优先编辑部研究工作站与口味校准 AI 案例深研系统" src="docs/assets/hero-banner-light.svg" width="100%">
  </picture>
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong> ·
  <a href="https://xioxio77.github.io/MKTHOT/">在线阅读站 Demo</a> ·
  <a href="docs/ARCHITECTURE.md">系统架构</a> ·
  <a href="docs/DECISIONS.md">核心设计取舍 (ADR)</a> ·
  <a href="docs/ADAPT_TO_YOUR_DOMAIN.md">15 分钟改造成你的领域</a> ·
  <a href="ROADMAP.md">路线图</a>
</p>

<p align="center">
  <a href="https://github.com/xioxio77/MKTHOT/actions/workflows/ci.yml"><img src="https://github.com/xioxio77/MKTHOT/actions/workflows/ci.yml/badge.svg" alt="MKTHOT CI"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20纯原生%20SwiftUI-034694?style=flat-square" alt="macOS 13+ 纯原生 SwiftUI">
  <img src="https://img.shields.io/badge/Swift-6.0%20零第三方依赖-16181F?style=flat-square" alt="Swift 6 零第三方依赖">
  <img src="https://img.shields.io/badge/数据主权-本地%20JSON%20无云锁定-16181F?style=flat-square" alt="本地 JSON 无云锁定">
  <img src="https://img.shields.io/badge/现行选本-12%20案深研-034694?style=flat-square" alt="12 案深研">
  <img src="https://img.shields.io/badge/协议-MIT%20(源码)-5B6170?style=flat-square" alt="MIT 协议">
</p>

---

**MKTHOT** 是一套本地优先（Local-First）的个人创意与营销研究系统——把**纯原生 SwiftUI Mac 工作台**（零 Electron、零 WebKit）、**390px 手机优先静态轻阅读站**，以及**人类品味持续校准的 AI Agent 深研飞轮**收进同一个极简仓库。

我们不追求“每天自动抓 50 条新闻让 AI 写公关赞歌”。MKTHOT 只守住一条标尺：**看清未裁切原图、拉出竞品与品牌演进的横纵坐标、至少指出一处真实代价或反方盲区**；你在 Mac 工作台里留下的真实批注与反驳，会回写到活文档 `editorial-taste.md`，让下一期 Agent 选题与判断越跑越准。

<table>
  <tr>
    <td width="50%">
      <img src="docs/assets/preview-warm-paper.png" alt="MKTHOT 暖纸编辑部界面实景" width="100%">
      <p align="center"><sub><strong>暖纸模式</strong>（<code>#F5F3EE</code> + 12 栏印刷网格 · 切尔西皇家蓝 <code>#034694</code>）</sub></p>
    </td>
    <td width="50%">
      <img src="docs/assets/preview-darkroom.png" alt="MKTHOT 暗室编辑部界面实景" width="100%">
      <p align="center"><sub><strong>暗室模式</strong>（<code>#101114</code> · 把视觉焦点完全让给广告原作）</sub></p>
    </td>
  </tr>
</table>

---

## 为什么做 MKTHOT

今天大多数 AI 资讯与研究工具都在卷“产量”，结果只是用更低成本批量制造废话。对真正做品牌、营销、设计或产品研究的人来说，稀缺的是注意力，长期吃 AI 水文反而会钝化审美和判断力。

| 常见 AI 资讯聚合/爬虫工具 | MKTHOT V2 |
|---|---|
| 定时全自动抓新闻，按篇数配额凑日更 | 手动按周期触发深研（`mkthot-issue-run`），宁缺毋滥，明文淘汰大促通稿与无解法热点 |
| 复述二手报道，满屏“心智/抓手/破圈”套话 | 强制目视核验原图、前置横纵调研、强制反方自检与 `evidenceBoundary` 口径附录 |
| 私有云账号锁死笔记，导出困难 | 全本地可读 `0600` 原子 JSON，一键导出给 Obsidian 或外部 Agent 续聊再逐条复核 |
| 固定 Prompt，越跑越像陌生人写的 | 活文档 **主编口味校准本（`editorial-taste.md`）**，用你的真实批注持续训练下一期选题 |

---

## 主编口味校准飞轮

```mermaid
flowchart LR
    A[单仓快扫 + 四路补盲雷达<br/>v2:discover] --> B[高标准自筛 + 370 条防回流<br/>editorial-taste.md]
    B --> C[原图核验 + 并行深研<br/>mkthot-case-research]
    C --> D[(单一高标准案例主库<br/>15 字段 JSON)]
    D -->|Swift MKTHOTV2Validator 强校| E[纯原生 Mac 工作台<br/>01 桌面 · 02 单案 · 03 专题]
    D -->|图权隔离单向投影| F[390px 手机轻阅读站<br/>通勤快读 · 随手记一句]
    F -->|mkthot-mobile-handoff-1 单向包| E
    E -->|批注 · 反驳 · 偏好演进| G[回写 editorial-taste.md]
    G -.->|校准下一期选题与视角| B
```

---

## 核心组成

### 1. 纯原生 macOS 编辑部工作台（`desktop/`）
纯 **Swift 6 + SwiftUI** 编写，**零第三方 Swift 依赖**，不套 Electron 或 `WKWebView`。
- **顶栏三站骨架**：`01 桌面`（`⌘1`）/ `02 单案`（`⌘2`）/ `03 专题`（`⌘3`），全局搜索 `⌘F`，支持暖纸（`#F5F3EE` + 12 栏微弱印刷网格）与暗室（`#101114`）双主题，切尔西皇家蓝（`#034694`）仅作交互与秩序锚点，把视觉主角彻底还给作品本身。
- **原图第一的研读台**：保持原比例绝不裁切（`aspectRatio(.fit)`），支持适合窗口 / 100% 原像素 / 暗室全屏、正文 `[ 图 01 ]` 点击直跳左侧对应图，以及**在原图任意坐标落钉批注**（完整保留编辑与撤回历史）。
- **双图专题对照与外部 Agent 续聊**：把两案或两幅原作并排独立缩放对照、写下差异判断；逐项勾选素材与批注，一键导出带防编造约束的结构化 Markdown 续聊包，粘回外部 Agent 结论后逐条裁决（`adopted / pending / rejected`），高价值结论导出为 Obsidian 候选。
- **开源合规与零折腾体验**：公开仓库为尊重原图版权未打包 `local-study` 素材，桌面端会自动以编辑部排印封面卡与出处卡呈现，支持一键打开原作出处，并内置**「导入本地原图…」**按钮将你下载的研读图直接归位至 `materials/<asset>`。

### 2. 390px 手机优先静态轻阅读站（`site/`）
基于 **Vite + React 19 + TypeScript**，由同一份案例主库单向投影生成，无需任何后端服务器。
- 面向通勤 1–2 分钟独立阅读：每案自带 250–380 字精炼纯文本 `webEdition` 与合规代表图或出处回源卡。
- 零账号随手记：在手机浏览器按案例或具体图号（`figureNumber`）记下想法，手动导出严格符合合同的 `mkthot-mobile-handoff-1` JSON 包回流 Mac 工作台。
- **硬性图权隔离门禁**：构建脚本自动执行 `--scan-public-artifacts`，按文件名与 SHA-256 逐文件扫描 `public/` 与 `dist/`，确保零 `local-study` 原图与零私人字段泄露。

### 3. 单仓 Agent 深研 Skills（`.agents/skills/` + `app/`）
原生兼容 **Claude Code**、**Codex**、**Antigravity** 等支持 `SKILL.md` 约定的 Agent：
- `mkthot-issue-run`：一键周期编排（多源快扫 → 4 路盲区雷达 → 残酷内部自筛 → 原图核验 → 并行深研 → 双端校验入库）。
- `mkthot-case-research`：单案深研规范（去 AI 评书黑话、强制横纵参照与反方自检、清晰 `evidenceBoundary`、2–3 个带分歧空间的 `openQuestions`）。
- `app/config/editorial-taste.md`：随实读反馈演进的活文档，定义你的准入尺子、淘汰红线与正反案例锚点。

---

## 当前公开选本（`2026-12-12` · 共 12 案深研）

每篇案例均位于 `app/content/research-cases/`，包含 Mac 深研全文、Web 轻阅读版、证据边界与待辩论分歧点：

| 序号 | 案例标题 | 价值类型 | 核心看点与反方张力 |
|---:|---|---|---|
| 01 | **Nike × 郑钦文**：赛前预订纪念品，拿输赢赌下半句 | `learnable-play` | 长期资产托底的多节点节奏押注 vs. 非长期绑定品牌硬抄必翻车 |
| 02 | **Nike 2026 上马**：同一套狠话，为何在跑道上被骂登味 | `recordable-error` | 与 01 号正反直对：同样锋利的态度文案，为何奥运夺金叫燃、城市路跑变爹味 |
| 03 | **KFC ×《沙丘3》**：破七十年秘方戒，端出第12种香料 | `learnable-play` | 打破自家 70 年“11 种秘方”禁忌做结构性影视联名，告别贴标换皮 |
| 04 | **麦当劳澳洲 McRib Bib**：外带纸袋加道虚线变围兜 | `interesting-case` | 极简包装结构巧思：一条虚线解决蘸酱弄脏衣服的真实痛点，零新增塑料 |
| 05 | **霸王茶姬篆新菜场店**：摘掉红招牌摆摊，32 元卖给谁 | `interesting-case` | 在昆明网红菜场主动卸下高档红招牌做在地融合 vs. 定价带与场景反差 |
| 06 | **新加坡地铁 17 站设计展**：把美术馆拆进通勤钢印里 | `interesting-case` | 将公共轨道交通导视与车站空间转为分布式城市设计展的克制做法 |
| 07 | **WorkBuddy × 麦当劳**：一顿工作餐，换份开源说明书 | `learnable-play` | 借线下高重合场景把程序员热点好奇真正承接到开源文档上手 |
| 08 | **康恩贝肠炎宁**：先把广告牌借给厕所，再亮绿盒报家门 | `learnable-play` | 景区刚需分屏先替路人指路再做品牌露出 vs. 无提示品牌回忆的实证边界 |
| 09 | **海露地铁留白**：给眼睛放了假，却差点忘了报名字 | `learnable-play` | 在高饱和通勤隧道靠物理留白抢注意力 vs. 低认知品牌的撞名归因漏损 |
| 10 | **滴滴专车十二周年**：藏起导航声，却把验收单贴上街头 | `learnable-play` | 把克制的服务微细节写成街头验收单 vs. 承诺抬高后的履约容错收窄 |
| 11 | **喜茶小奶茉户外**：藏起店名写童言，帮得了货架吗 | `learnable-play` | 隐去品牌名靠童言体户外拉近审美距离 vs. 对终端货架转化的归因模糊 |
| 12 | **999 感冒灵预供暖**：把暖气片贴进地铁，顺手领走药袋 | `learnable-play` | 换季节点用可触摸的地铁装置把“情绪温暖”落到物理派发与心智提醒 |

---

## 三步快速跑起来

### 环境要求
- **macOS 13+** 与 Swift 6 工具链（运行原生 `desktop/` 工作台与 `MKTHOTV2Validator`）
- **Node.js 22+**（运行 `app/` 校验脚本与 `site/` 静态站构建）

### 1. 启动纯原生 Mac 工作台

```bash
git clone https://github.com/xioxio77/MKTHOT.git
cd MKTHOT/desktop
swift test --disable-sandbox
swift run --disable-sandbox MKTHOTApp

# 或一键构建可双击运行的 desktop/dist/MKTHOT.app：
./scripts/build-app.sh
```

### 2. 运行双端内容与仓库策略校验

```bash
cd ../app
npm install
npm run v2:validate
npm run test:policy
npm run test:v2
```

### 3. 构建并预览 390px 手机轻阅读站

```bash
cd ../site
npm install
npm run check          # 内容投影 → 合同校验 → TS 检查 → 静态构建 → 图权泄露扫描
npm run test:research  # 合同、检索、投影与手机交接回归测试
npm run dev            # 本地预览阅读站
```

---

## 15 分钟改造成你自己的行业研究站

MKTHOT 的引擎、Mac 工作台、手机伴侣与口味校准闭环完全不绑定营销行业。只需替换 `app/config/editorial-taste.md` 和 `app/scripts/lib/v2-sources.mjs`，就能 Fork 成**建筑与空间设计、包装与工业设计、游戏系统拆解、产品体验或行业研报**研究工作站。

👉 详细步骤见 [docs/ADAPT_TO_YOUR_DOMAIN.md](docs/ADAPT_TO_YOUR_DOMAIN.md)。

---

## 仓库结构

```text
MKTHOT/
├── desktop/                # 纯原生 Swift 6 + SwiftUI Mac 工作台与 MKTHOTV2Validator CLI
├── site/                   # 390px 手机优先 Vite + React 19 静态阅读站与安全投影脚本
├── app/
│   ├── content/research-cases/  # 单一案例主库：12 案 JSON + 核验官媒合规图
│   ├── config/                  # editorial-taste.md 口味本、图序锁、370 条防回流哈希表
│   └── scripts/                 # v2:validate、v2:sync、v2:discover、v2:leads、策略审计
├── .agents/skills/         # mkthot-issue-run、mkthot-case-research、swiftui-pro
└── docs/                   # 架构说明、数据合同、跨领域改造指南与视觉资产
```

## 版权与数据主权底线

- **严格图权分层**：公开仓库仅包含 `displayRights: "official-media"` 的官方合规媒体图（`nike-qinwen-paris.webp`、`nike-qinwen-gold.webp`）；其余 36 张 `local-study` 现场与报道原图全部留在本机，公开仓在桌面端与 Web 端统一优雅降级为编辑部封面与出处回源卡（`sourcePageUrl`）。
- **私人记录只留本机**：你的批注、专题与手机导入全部存在被 `.gitignore` 忽略的 `app/var/workbench-private/workspace.json`（`0600` 权限、原子写入），绝不上传云端。完整安全边界与核心架构取舍详见 [SECURITY.md](SECURITY.md) 与 [docs/DECISIONS.md](docs/DECISIONS.md)。

## 许可协议

- **源码、架构与 Agent Skills**：[MIT License](LICENSE)
- **原创案例解读与第三方原作图权说明**：详见 [CONTENT_LICENSE.md](CONTENT_LICENSE.md)（原创解读采用 CC BY-NC-SA 4.0；第三方品牌商标与视觉版权归各权利方所有）。
