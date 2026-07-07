# PRD: 阅读 iOS 版 Android 全量能力复刻

**作者:** Codex
**日期:** 2026-07-03
**状态:** Draft
**版本:** 0.2
**TaskMaster 优化:** Yes

---

## 1. Executive Summary / 摘要

本项目目标是开发 iOS 版「阅读」类 App，并以 Android 版 Legado「阅读」当前能力为完整复刻目标，而不是只做核心 MVP。产品需要在 iPhone 和 iPad 上对齐 Android 版的用户可见功能、书源规则能力、书架和阅读器体验、本地书、漫画、TTS、净化替换、备份同步、主题排版、规则调试和迁移能力。

“完全复刻”在本 PRD 中定义为功能与行为等价，而不是逐行照搬 Android 技术实现：Android 专属 API 需要转换为 iOS 可用的等价交互；涉及 App Store、版权、远程代码执行或系统后台限制的能力，需要在不违反平台规则的前提下做合规等价。所有 Android 能力都进入产品范围，交付顺序可以分期，但最终验收以全量能力矩阵 100% 覆盖为准。

Product scope, target users, measurable launch metrics, architecture, dependencies, parity matrix, task breakdown hints, and validation checkpoints are defined below so this PRD can be converted into implementation tasks without guessing.

---

## 2. Problem Statement / 背景与问题

### 2.1 当前情况

Android 端 Legado「阅读」的核心价值是高度可配置和高度完整：用户可以导入书源、订阅源、净化规则、主题、字体和排版配置；可以搜索、发现、换源、缓存、批量更新、听书、阅读本地 TXT/EPUB，也可以通过复杂规则解析网页、JSON、图片章节和需要 WebView 登录的来源。

iOS 用户的痛点不是“缺一个简单阅读器”，而是缺少一个能力完整、迁移成本低、规则兼容度高的 iOS 版本。若 iOS 版只实现基础搜索和阅读，会导致 Android 老用户的书源、备份、阅读设置、订阅、主题和使用习惯无法迁移，产品价值会明显不足。

### 2.2 User Impact / 用户影响

- **迁移断裂:** Android 版备份、书源、书架、阅读进度、主题、字体、净化规则、TTS 设置无法在 iOS 延续。
- **规则不兼容:** 只支持简单 CSS/XPath 会让大量已有 Legado 书源失效，尤其是 JS、变量、替换、分页、WebView 和登录相关规则。
- **体验缩水:** 如果缺少发现、换源、缓存、批量更新、听书、漫画、订阅源和主题排版，用户会认为 iOS 版只是“残缺版”。
- **维护困难:** 若没有从一开始建立能力矩阵和兼容测试，后续会靠个案补洞，导致规则引擎和 UI 逐渐失控。
- **合规风险:** 全量复刻会接触远程规则、WebView、脚本、用户导入来源和版权内容，需要在 PRD 阶段定义清晰边界。

### 2.3 Business Impact / 业务影响

- **保留 Android 用户:** 完整迁移能力能降低换机用户流失，提高口碑传播。
- **形成产品壁垒:** iOS 上有很多本地阅读器，但很少有完整 Legado 规则兼容和迁移能力。
- **降低长期成本:** 先建立 parity matrix、兼容层和自动化 fixtures，比后期靠单个书源适配更可维护。
- **审核成本可控:** 合规设计前置，避免做到后期才发现关键能力无法上架或需要大改。

### 2.4 为什么现在做

- 官方下载页显示历史 iOS 项目已停止，iOS 端存在空白。
- Swift、JavaScriptCore、WKWebView、SQLite、TextKit、SwiftUI/UIKit 混合架构足以支撑复杂阅读器。
- 当前仓库为空，适合先定义“全量复刻”的边界和验收矩阵，避免先做 MVP 后推倒重来。

---

## 3. 产品定位

### 3.1 产品一句话

一款 iOS 端 Legado 能力等价阅读器，支持 Android 版核心和高级能力迁移，让原有用户在 iPhone/iPad 上继续使用书源、书架、规则、主题、缓存、备份和阅读习惯。

### 3.2 目标用户

- **Android 阅读老用户:** 需要迁移已有备份、书源、书架、阅读进度、规则和设置。
- **重度网文读者:** 需要批量搜索、发现、换源、缓存、更新、净化和稳定阅读。
- **本地阅读用户:** 需要 TXT、EPUB、字体、主题、排版和离线阅读。
- **漫画/图片章节用户:** 需要图片章节、连续阅读、缓存和缩放。
- **听书用户:** 需要系统 TTS、在线朗读引擎配置和后台音频体验。
- **规则作者:** 需要完整规则能力、编辑、校验、调试、日志和兼容测试。

### 3.3 非目标用户

- 期望 App 内置盗版内容、默认盗版书源或绕过付费内容的用户。
- 期望官方内容版权库、商业书城、支付和分发平台的用户。
- 期望本项目冒充 Legado 官方 iOS 的用户，除非获得授权。

---

## 4. 复刻原则

### 4.1 Android Parity First

所有 Android 版用户可见能力默认进入范围。无法直接照搬的 Android 系统能力，必须给出 iOS 等价方案、限制说明和自动化验证，不允许简单标记为“不做”。

### 4.2 KISS

全量复刻不等于全量堆代码。架构上使用少量稳定抽象：规则兼容层、内容提供层、阅读渲染层、数据迁移层、平台适配层。每个能力都挂到这些抽象上，避免每个功能单独开一套流程。

### 4.3 YAGNI

不做 Android 版之外的产品扩张，例如商业书城、社交社区、推荐算法、自建内容后端。YAGNI 只约束“不要新增无关能力”，不用于缩减 Android parity 范围。

### 4.4 DRY

搜索、发现、详情、目录、正文、漫画、订阅源、换源都走统一规则管线；TXT/EPUB/网络章节都走统一章节模型；备份、导入、迁移都走统一版本化 codec。

### 4.5 SOLID

- **SRP:** 规则解析、网络请求、WebView 登录、书架存储、阅读排版、TTS、缓存、同步分别承担单一职责。
- **OCP:** 新增规则语法、来源类型或阅读内容类型时扩展协议实现，不改主流程。
- **LSP:** 网络小说、漫画、本地 TXT、本地 EPUB、订阅条目都能替换为 `ReadableContent`。
- **ISP:** Reader UI 只依赖章节/页面提供协议，不依赖书源、缓存、同步的胖接口。
- **DIP:** Feature 层依赖 `RuleEngine`、`ContentRepository`、`BackupService`、`SpeechService` 等抽象。

### 4.6 Seamless Compatibility Contract / 无缝兼容契约

本项目的兼容目标不是“支持类似格式”，而是“Android「阅读」可用的用户资产，在 iOS 上无需手工改写即可继续使用”。书源、订阅源、TTS 在线朗读引擎、净化替换规则、主题、字体、排版、WebDAV 和备份恢复都必须遵循同一套兼容契约。

- **格式兼容:** Android 导出的 JSON、备份文件、书源文件、TTS 引擎配置、净化替换规则可以直接导入；导出后再导入 Android 或 iOS 时，已识别字段和未知字段都必须保留。
- **行为兼容:** 同一份规则、同一组 mock 网络响应、同一段正文输入，在 Android「阅读」和 iOS 版中应产出等价的搜索结果、目录、正文、TTS 请求和净化结果。
- **迁移兼容:** Android 备份导入后，用户不需要重新配置书源、TTS、净化替换、主题和阅读设置；确实无法等价的字段必须进入迁移报告。
- **失败可解释:** 只有平台限制、App Store 合规、版权/DRM/验证码/权限边界可以导致 blocked；blocked 项必须给出原因、影响范围和替代方案。
- **自动化差异测试:** 建立 `CompatibilityGoldenSuite`，用 Android 侧脱敏样本或 golden output 验证书源、TTS、净化替换和备份迁移，不允许只靠人工感觉判定兼容。

---

## 5. Goals & Success Metrics / 成功指标

### Goal 1: Android 能力矩阵 100% 覆盖

- **Metric:** Android parity matrix 覆盖率。
- **Baseline:** 当前 iOS 仓库为空，baseline 为 0%。
- **Target:** Android 用户可见能力 100% 有 iOS 实现、等价实现或合规替代说明；P0/P1/P2 只是交付批次，不代表最终裁剪。
- **Timeframe:** 1.0 正式版前。
- **Measurement:** 功能矩阵逐项验收、截图/录屏对照、人工 QA。

### Goal 2: 书源规则兼容度达到无缝迁移水平

- **Metric:** 合法测试书源 fixtures 兼容率、字段保真率、导入导出 round-trip 成功率。
- **Baseline:** 当前无规则引擎，baseline 为 0%。
- **Target:** Android 书源字段识别率 100%；未知字段保留率 100%；导入导出 round-trip 保真率 100%；合法 fixtures 搜索/发现/详情/目录/正文成功率 >= 95%；带 JS、分页、变量、替换、WebView 登录的高级 fixtures 成功率 >= 90%。
- **Timeframe:** 规则引擎完整阶段结束。
- **Measurement:** 自动化 fixtures、mock HTTP server、WKWebView login harness、解析差异报告。

### Goal 3: Android 备份迁移成功

- **Metric:** Android 备份导入成功率和字段保真率。
- **Baseline:** 当前无迁移能力，baseline 为 0%。
- **Target:** 书源、订阅源、书架、分组、进度、主题、字体引用、排版、净化规则、TTS 配置、WebDAV 配置导入成功率 >= 95%；书源/TTS/净化替换三类核心资产字段保真率 100%；不支持字段必须生成迁移报告。
- **Timeframe:** Beta 前。
- **Measurement:** 使用脱敏 Android 备份样本和合成备份样本自动化验证。

### Goal 4: TTS 与净化替换无缝兼容

- **Metric:** TTS 在线朗读引擎配置兼容率、净化替换规则执行一致率。
- **Baseline:** 当前无 TTS 和净化替换能力，baseline 为 0%。
- **Target:** Android TTS 引擎配置导入导出字段保真率 100%；mock server 下 TTS 请求 method、URL、headers、body、编码一致率 >= 95%；净化替换规则导入导出保真率 100%；同一正文输入的替换输出一致率 >= 99%。
- **Timeframe:** TTS 与净化替换阶段结束。
- **Measurement:** `CompatibilityGoldenSuite`、mock TTS server、正文 golden cases、备份 round-trip 测试。

### Goal 5: 阅读性能与稳定性达到日用标准

- **Metric:** 打开耗时、滚动/翻页帧率、缓存成功率、crash-free sessions。
- **Baseline:** 当前无 App，baseline 为 0。
- **Target:** 已缓存章节 p95 <= 500ms；网络章节 p95 <= 5s；漫画图片翻页 p95 <= 800ms；10 万字 TXT 导入 p95 <= 3s；crash-free sessions >= 99.5%。
- **Timeframe:** TestFlight 外部测试前。
- **Measurement:** Instruments、自动化性能测试、TestFlight 崩溃统计。

### Goal 6: 合规边界可审核

- **Metric:** 合规清单完成率和审核材料准备状态。
- **Baseline:** 当前无合规材料，baseline 为 0%。
- **Target:** 不内置第三方盗版书源、不内置版权文本、不绕过付费/DRM/验证码；隐私政策、免责声明、版权投诉入口、用户导入内容说明完成率 100%。
- **Timeframe:** App Store 提交前。
- **Measurement:** 发布清单、人工审核、法务/合规检查。

---

## 6. User Stories / 用户故事

### Story 1: 从 Android 完整迁移

**作为** Android 阅读老用户，  
**我想要** 导入 Android 版备份文件，  
**以便** 在 iOS 上恢复书源、书架、进度、设置、主题、TTS、净化替换和同步配置。

**验收标准:**

- [ ] 支持 Android 备份文件导入。
- [ ] 支持书源、订阅源、书架、阅读进度、书籍分组、阅读设置、主题、字体、TTS 配置、净化替换规则迁移。
- [ ] 书源、TTS、净化替换导入后可直接启用，不要求用户手工改写 JSON 字段。
- [ ] 恢复前展示差异摘要和覆盖/合并选项。
- [ ] 不支持字段生成迁移报告，不静默丢数据。
- [ ] 恢复失败不破坏当前 iOS 数据。

**Task Breakdown Hint / 任务拆分提示:**

- Android 备份格式审计，大。
- 版本化 migration codec，大。
- 恢复差异 UI，中等。
- 迁移 fixtures 和回归测试，大。

### Story 2: 书源规则无缝兼容

**作为** 书源规则作者，  
**我想要** iOS 版支持 Android 版书源格式、规则语法和调试能力，  
**以便** 既有书源无需重写即可运行。

**验收标准:**

- [ ] Android 可用书源导入 iOS 后默认保持启用状态和原字段，不需要转换脚本或手动改写。
- [ ] 支持 Default、CSS、XPath、JSONPath、Regex、JavaScript 规则。
- [ ] 支持 `{{}}`、`{}`、`@put`、`@get`、`##` 替换、`&&` 拼接、`||` 备用、分页和变量传递。
- [ ] 支持搜索、发现、详情、目录、正文、漫画正文、订阅源规则。
- [ ] 支持 headers、cookies、POST body、charset、User-Agent、并发限制、超时配置。
- [ ] 支持 WebView 登录、登录检测、Cookie 复用和失败说明。
- [ ] 支持规则编辑、校验、调试日志和逐步解析预览。
- [ ] 同一书源在 Android 和 iOS 上对相同 mock 响应产出的标准化结果一致。

**Task Breakdown Hint / 任务拆分提示:**

- Android 规则字段审计，大。
- JavaScriptCore 沙盒和 Android `java` shim，大。
- 多解析器统一 AST，大。
- WebView 规则 harness，大。

### Story 3: 搜索、发现、详情、目录、正文完整链路

**作为** 重度读者，  
**我想要** 使用多个来源搜索、浏览发现页、查看详情、刷新目录并打开正文，  
**以便** 获得与 Android 版一致的找书和阅读路径。

**验收标准:**

- [ ] 支持多书源并发搜索和搜索结果聚合。
- [ ] 支持发现页、分类页、排行页或书源自定义 explore 入口。
- [ ] 支持详情页字段：封面、标题、作者、分类、简介、最新章节、更新时间、来源信息。
- [ ] 支持目录分页、倒序、刷新当前章节、刷新之后章节、刷新全部章节。
- [ ] 支持正文分页、下一页内容、图片章节和空内容错误恢复。
- [ ] 单个来源失败不影响其他来源。

**Task Breakdown Hint / 任务拆分提示:**

- 搜索/发现 pipeline，大。
- 详情/目录/正文 pipeline，大。
- 结果聚合和错误模型，中等。
- UI 回归测试，中等。

### Story 4: 书架、分组、更新、换源

**作为** 追更用户，  
**我想要** 管理书架、分组、置顶、批量更新和换源，  
**以便** 像 Android 版一样维护长期阅读列表。

**验收标准:**

- [ ] 支持书架列表/网格、分组、排序、置顶、删除、归档。
- [ ] 支持未读章节、最新章节、更新时间、来源标识。
- [ ] 支持单本更新、分组更新、全书架批量更新和更新日志。
- [ ] 支持换源、单章换源、章节匹配和源优先级。
- [ ] 支持从分享链接或 URL 识别书源并添加到书架。

**Task Breakdown Hint / 任务拆分提示:**

- 书架数据模型，大。
- 更新队列和调度，中等。
- 换源匹配算法，大。
- Share Extension/URL 导入，中等。

### Story 5: 阅读器完整体验

**作为** 长时间阅读用户，  
**我想要** 阅读器在主题、排版、翻页、滚动、点击区域和章节操作上对齐 Android 版，  
**以便** 保持熟悉的阅读体验。

**验收标准:**

- [ ] 支持左右翻页、上下滚动、仿真/覆盖/平移等可实现的翻页模式。
- [ ] 支持字体、字号、行距、段距、页边距、首行缩进、文字颜色、背景色、背景图。
- [ ] 支持导入字体、主题、排版配置。
- [ ] 支持目录、书签、进度、上一章、下一章、刷新章节、编辑缓存章节。
- [ ] 支持亮度、深色模式、屏幕常亮、横竖屏、点击区域配置。
- [ ] 支持简繁转换、净化替换、段落整理和章节标题显示配置。

**Task Breakdown Hint / 任务拆分提示:**

- Reader 渲染引擎，大。
- 主题/排版模型，大。
- 阅读交互和手势，中等。
- 大文本性能测试，大。

### Story 6: 本地书、漫画、订阅源、听书

**作为** 多内容类型用户，  
**我想要** 阅读 TXT/EPUB、本地和网络漫画、订阅源内容，并使用 TTS 听书，  
**以便** iOS 版不缩水。

**验收标准:**

- [ ] 支持 TXT、EPUB、本地文件夹导入和编码识别。
- [ ] 支持漫画/图片章节展示、缩放、连续阅读、预加载和缓存。
- [ ] 支持订阅源导入、刷新、分组、阅读和规则解析。
- [ ] 支持系统 TTS、在线朗读引擎配置、语速、音调、定时关闭和后台音频。
- [ ] 支持缓存管理、离线阅读和失败重试。

**Task Breakdown Hint / 任务拆分提示:**

- 本地书解析，大。
- 漫画渲染和图片缓存，大。
- 订阅源模型和 UI，中等。
- TTS 服务和后台音频，大。

### Story 7: TTS 与净化替换无缝兼容

**作为** 已经维护朗读引擎和净化规则的 Android 用户，  
**我想要** 直接导入 Android「阅读」里的 TTS 在线朗读引擎和净化替换规则，  
**以便** iOS 上的听书声音、请求参数和正文净化效果尽量保持一致。

**验收标准:**

- [ ] 支持 Android TTS 在线朗读引擎配置导入、导出、编辑、启停、测试。
- [ ] TTS 配置中的 method、URL 模板、headers、body、content type、编码、变量、发音人/语速等字段按 Android 行为映射，未知字段保留。
- [ ] 使用 mock TTS server 验证 iOS 发出的请求与 Android golden case 等价。
- [ ] 支持 Android 净化替换规则导入、导出、启停、排序、分组、作用范围和正则/普通替换。
- [ ] 同一正文输入经过净化替换后，iOS 输出与 Android golden case 一致；差异必须进入兼容报告。

**Task Breakdown Hint / 任务拆分提示:**

- Android TTS engine schema 审计，大。
- TTS request renderer 和 mock server 测试，大。
- Android replace rule schema 审计，中等。
- Replace/Purify golden tests，中等。

---

## 7. Functional Requirements / 功能需求

### 7.1 Must Have (P0): 全量复刻基础与核心闭环

#### REQ-001: 合规与内容边界

**描述:** 产品必须明确自己是阅读工具和规则执行器，不是内容分发平台。全量复刻不得包含内置盗版来源、默认侵权内容、绕过付费或 DRM 的能力。

**验收标准:**

- [ ] 首次启动展示合规说明，用户确认后进入。
- [ ] 导入书源、订阅源、备份、本地书时提示用户仅使用合法授权内容。
- [ ] 设置页提供免责声明、隐私政策、版权投诉和联系方式。
- [ ] 不内置第三方网络书源和受版权保护文本。
- [ ] 不提供绕过付费、DRM、验证码、登录权限或站点条款的内置功能。
- [ ] 若某 Android 行为在 iOS/App Store 不可接受，必须提供合规等价方案和说明。

**Technical Specification:**

```swift
struct ComplianceNotice: Codable, Equatable {
    let version: Int
    let acceptedAt: Date
    let acceptedLocale: String
}

protocol ComplianceGate {
    func hasAcceptedCurrentNotice() async -> Bool
    func acceptCurrentNotice() async throws
}
```

**Task Breakdown:**

- 实现合规确认和版本记录：Small。
- 设置页合规入口：Small。
- 导入流程提示：Small。
- 审核材料模板：Small。

**Dependencies / 依赖:** 无。

#### REQ-002: Android 能力审计与 Parity Matrix

**描述:** 建立 Android 版能力矩阵，作为 iOS 版全量复刻和无缝兼容的唯一验收清单。

**验收标准:**

- [ ] 按模块列出 Android 能力：书源、订阅源、搜索、发现、详情、目录、正文、漫画、本地书、阅读器、书架、换源、缓存、更新、TTS、主题、字体、排版、净化、备份、同步、设置、调试。
- [ ] 每项能力标记 iOS 状态：Not Started、Implemented、Equivalent、Blocked、Needs Review。
- [ ] Blocked 项必须说明平台/法律原因和替代方案。
- [ ] 每项能力有验收方式：自动化测试、人工 QA、截图/录屏对照、迁移样本、golden output。
- [ ] 书源、TTS、净化替换必须单独标记兼容状态：Format Compatible、Behavior Compatible、Round-trip Compatible。
- [ ] PRD 后续任务必须引用能力矩阵 ID。

**Technical Specification:**

```swift
enum ParityStatus: String, Codable {
    case notStarted
    case implemented
    case equivalent
    case blocked
    case needsReview
}

struct ParityItem: Identifiable, Codable {
    let id: String
    let androidFeature: String
    let iosRequirement: String
    let status: ParityStatus
    let validation: String
    let notes: String?
}
```

**Task Breakdown:**

- Android 功能审计：Large。
- 能力矩阵文档和 schema：Medium。
- QA 验收模板：Small。

**Dependencies / 依赖:** REQ-001。

#### REQ-003: Android 备份导入与迁移

**描述:** 支持导入 Android 版备份，恢复用户可迁移数据。

**验收标准:**

- [ ] 支持 Android 备份文件格式识别。
- [ ] 支持书源、订阅源、书架、目录缓存元数据、进度、分组、设置、主题、字体引用、排版、净化规则、TTS、WebDAV 配置迁移。
- [ ] 书源、TTS、净化替换三类资产必须支持导入后立即使用，不允许要求用户手动改写配置。
- [ ] 迁移后导出的备份再次导入时，已识别字段和未知字段保持 round-trip 保真。
- [ ] 支持覆盖、合并、跳过三种恢复策略。
- [ ] 生成迁移报告，列出成功、失败、降级和跳过字段。
- [ ] 迁移过程事务化，失败可回滚。

**Task Breakdown:**

- Android backup parser：Large。
- Migration mapping：Large。
- Restore UI：Medium。
- Fixtures and rollback tests：Large。

**Dependencies / 依赖:** REQ-002。

#### REQ-004: App 信息架构全量对齐

**描述:** iOS 信息架构必须容纳 Android 版主要功能入口，而不是只保留书架/搜索/设置。

**验收标准:**

- [ ] 核心入口覆盖书架、搜索、发现、书源、订阅、我的/设置。
- [ ] iPad 支持侧边栏和多栏布局。
- [ ] 阅读器、书源编辑器、规则调试器、TTS 面板、主题编辑/导入入口可达。
- [x] 支持从分享扩展、文件导入、URL Scheme 进入对应导入流程。
- [ ] 功能隐藏只允许由配置开关控制，不允许产品范围裁剪。

**Task Breakdown:**

- Navigation shell：Medium。
- iPad sidebar：Medium。
- Import routing：Medium。

**Dependencies / 依赖:** REQ-001、REQ-002。

#### REQ-005: 书源模型完整兼容

**描述:** 支持 Android 版 BookSource 及其相关 rule 字段，保留未知字段，避免导入后信息丢失，并确保 Android 可用书源在 iOS 上无需改写即可运行。

**验收标准:**

- [ ] 支持单个书源、书源数组、本地文件、剪贴板、URL 网络导入，以及与 Android「阅读」一致的扫码添加入口。
- [ ] 扫码添加支持普通 HTTP(S) 书源地址、内联书源 JSON、`read://import?...` 兼容链接，以及 Android 常用的 `legado://import/bookSource?src=...` 远程书源二维码。
- [ ] 支持 JSON 和 txt 后缀导入场景。
- [ ] 支持书源分组、启停、排序、编辑、复制、删除、校验、分享。
- [ ] 支持 search、bookInfo、toc、content、explore、login、header、变量、类型、enabled 等字段。
- [ ] 未识别字段必须保存在 `raw` 中并在导出时保留。
- [ ] 导入重复书源时支持覆盖、跳过、保留两者。
- [ ] 对同一书源执行导入 -> 导出 -> 再导入，字段保真率必须为 100%。
- [ ] 对 Android golden 书源 fixtures，iOS 标准化后的搜索、详情、目录、正文输出必须与 golden output 等价。

**Technical Specification:**

```swift
struct BookSource: Identifiable, Codable, Equatable {
    let id: UUID
    var sourceURL: String
    var name: String
    var group: String?
    var type: SourceType
    var enabled: Bool
    var order: Int
    var searchRule: RuleEndpoint?
    var exploreRule: RuleEndpoint?
    var bookInfoRule: RuleEndpoint?
    var tocRule: RuleEndpoint?
    var contentRule: RuleEndpoint?
    var loginRule: LoginRule?
    var headers: [String: String]
    var customVariables: [String: String]
    var raw: [String: JSONValue]
}
```

**Task Breakdown:**

- 书源 schema 审计：Large。
- Codable model and raw preserving：Medium。
- 导入/导出 UI：Medium。
- Duplicate handling tests：Small。

**Dependencies / 依赖:** REQ-002。

#### REQ-006: 规则引擎完整兼容

**描述:** 实现 Legado 规则兼容层，覆盖常用和高级规则语法，并用差异测试保证 Android 行为兼容。

**验收标准:**

- [ ] 支持 Default、CSS、XPath、JSONPath、Regex、JavaScript。
- [ ] 支持 `{{}}`、`{}`、`@put`、`@get`、`##` 替换、`&&` 拼接、`||` 备用、数组规则、嵌套规则、分页规则。
- [ ] 支持 `baseUrl`、`result`、`book`、`source`、临时变量和持久变量。
- [ ] JavaScript 使用受限 JavaScriptCore 沙盒，提供 Android 规则常用 `java.*` shim。
- [ ] 支持搜索、发现、详情、目录、正文、漫画正文、订阅源复用同一 engine。
- [ ] 规则执行日志可记录输入、输出、耗时、错误和中间变量。
- [ ] 每类规则语法必须有 Android golden case；同一输入下 iOS 输出需与 Android 等价，差异进入兼容报告。

**Technical Specification:**

```swift
protocol RuleEngine {
    func execute(_ request: RuleExecutionRequest) async throws -> RuleExecutionResult
}

struct RuleExecutionRequest {
    let source: BookSource
    let endpoint: RuleEndpoint
    let context: RuleContext
    let input: RuleInput
}

protocol RuleParser {
    var kind: RuleParserKind { get }
    func parse(_ input: ParseInput, rule: String, context: RuleContext) throws -> [ParsedValue]
}
```

**Task Breakdown:**

- Rule tokenizer/AST：Large。
- Parser adapters：Large。
- JS sandbox and shim：Large。
- Rule trace UI：Medium。
- Fixture suite：Large。

**Dependencies / 依赖:** REQ-005。

#### REQ-007: 网络、Cookie、WebView 和登录能力

**描述:** 对齐 Android 版网络请求、Cookie 隔离、headers、POST、WebView 登录和登录态复用。

**验收标准:**

- [ ] 支持 GET、POST、JSON body、form body、headers、User-Agent、charset。
- [ ] 每个书源隔离 Cookie，并支持持久化。
- [ ] 支持 WKWebView 登录流程，登录成功后 Cookie 回写对应书源。
- [ ] 支持登录检测、过期提示和手动重新登录。
- [ ] 支持超时、重试、并发限制、失败分类和请求日志。
- [ ] 不实现绕过验证码或权限的自动化能力。

**Task Breakdown:**

- Source HTTP client：Medium。
- Cookie store：Medium。
- WKWebView login bridge：Large。
- Network diagnostics：Medium。

**Dependencies / 依赖:** REQ-006。

#### REQ-008: 搜索、发现、详情、目录、正文

**描述:** 完整实现网络内容核心流程，覆盖搜索和发现两条入口。

**验收标准:**

- [ ] 多书源并发搜索，可按分组和源类型筛选。
- [ ] 支持书源发现页、分类、排行、分页和自定义入口。
- [ ] 详情页展示 Android 字段等价信息。
- [ ] 目录支持分页、刷新当前章节、刷新之后章节、刷新全部章节。
- [ ] 正文支持下一页、多页合并、图片内容、净化和空内容恢复。
- [ ] 搜索/发现/详情/目录/正文均可打开规则调试日志。

**Task Breakdown:**

- Search coordinator：Medium。
- Explore coordinator：Large。
- Book detail and TOC：Large。
- Content loader：Large。

**Dependencies / 依赖:** REQ-006、REQ-007。

#### REQ-009: 书架、更新、换源和链接添加

**描述:** 书架能力对齐 Android 版长期阅读管理。

**验收标准:**

- [ ] 支持书架列表、网格、分组、排序、置顶、批量选择、删除。
- [ ] 支持单本、分组、全书架更新和更新日志。
- [ ] 支持换源、单章换源、源优先级和章节匹配。
- [ ] 支持从分享链接、剪贴板 URL、浏览器分享添加书籍。
- [ ] 支持未读数、最新章节、阅读进度和最近阅读排序。

**Task Breakdown:**

- Library schema：Large。
- Update scheduler：Medium。
- Source switching matcher：Large。
- Share extension：Medium。

**Dependencies / 依赖:** REQ-008。

#### REQ-010: 阅读器全量能力

**描述:** 阅读器对齐 Android 版常用设置、章节操作和阅读体验。

**验收标准:**

- [ ] 支持滚动、翻页、可实现的动画模式和点击区域配置。
- [ ] 支持字体、字号、行距、段距、页边距、首行缩进、背景图、文字颜色、亮度、常亮。
- [ ] 支持目录、书签、进度跳转、上一章、下一章、章节刷新、编辑缓存章节。
- [ ] 支持净化、简繁转换、段落整理、章节标题显示、状态栏/导航栏配置。
- [ ] 支持横竖屏、iPad 分栏、外接键盘翻页。
- [ ] 支持大章节和长时间阅读性能测试。

**Task Breakdown:**

- Reader renderer：Large。
- Pagination/scroll modes：Large。
- Gesture and menu system：Medium。
- Reader settings persistence：Medium。

**Dependencies / 依赖:** REQ-009。

### 7.2 Should Have (P1): Android 高级能力完整补齐

#### REQ-011: 主题、字体、排版配置导入导出

**描述:** 支持 Android 版主题、字体和排版配置迁移与管理。

**验收标准:**

- [ ] 支持导入字体文件并在阅读器选择。
- [ ] 支持主题包、背景图、日夜主题和排版配置导入。
- [ ] 支持导出 iOS 主题/排版配置。
- [ ] Android 不兼容字段必须映射或生成报告。

**Task Breakdown:** Theme codec Medium；Font manager Medium；Reader binding Medium。
**Dependencies / 依赖:** REQ-010。

#### REQ-012: 替换净化、简繁转换和文本处理

**描述:** 无缝兼容 Android 版净化规则、替换规则和文本处理链路，确保导入后无需手工改写即可生效。

**验收标准:**

- [ ] 支持全局、书源、书籍级替换规则。
- [ ] 支持正则替换、普通文本替换、启停、排序、分组、作用范围、导入、导出。
- [ ] 支持标题、目录、正文、朗读文本等作用范围配置，以 Android 行为审计结果为准。
- [ ] 支持简繁转换、段落整理和净化作用顺序配置。
- [ ] Android 净化替换规则导入 -> 导出 -> 再导入字段保真率 100%。
- [ ] 同一正文输入的净化替换输出与 Android golden case 一致率 >= 99%，差异必须记录。

**Task Breakdown:** Android replace schema audit Medium；Replace engine Medium；Rule manager Medium；Reader/TTS integration Medium；Golden tests Medium。
**Dependencies / 依赖:** REQ-010。

#### REQ-013: 本地 TXT/EPUB 和文件夹资源

**描述:** 对齐 Android 版本地资源体验，并转换为 iOS 文件安全模型。

**验收标准:**

- [ ] 支持 TXT、EPUB、本地文件夹导入。
- [ ] 支持 UTF-8、GB18030、Big5 等常见编码识别。
- [ ] 支持 TXT 自动切章、目录重建、超长章节拆分。
- [ ] 支持 EPUB 元数据、封面、目录和正文。
- [ ] 支持字体、主题、书源、排版配置从 Files 导入。

**Task Breakdown:** File access Medium；TXT parser Large；EPUB parser Large；Resource folder mapping Medium。
**Dependencies / 依赖:** REQ-010。

#### REQ-014: 漫画和图片章节

**描述:** 支持 Android 版漫画/图片内容阅读能力。

**验收标准:**

- [ ] 规则引擎可产出图片章节。
- [ ] 支持图片预加载、缓存、缩放、长图、连续阅读。
- [ ] 支持失败重试、占位、清晰度和内存控制。
- [ ] 支持漫画书架、进度和更新。

**Task Breakdown:** Image content model Medium；Comic reader Large；Image cache Medium。
**Dependencies / 依赖:** REQ-006、REQ-010。

#### REQ-015: 订阅源

**描述:** 支持 Android 版订阅源导入、刷新、展示和阅读。

**验收标准:**

- [ ] 支持订阅源规则导入、编辑、启停、分组。
- [ ] 支持订阅列表刷新、分页、条目详情、正文解析。
- [ ] 支持订阅条目收藏、标记已读和阅读器打开。
- [ ] 支持订阅源调试日志。

**Task Breakdown:** Subscription source model Large；Subscription pipeline Large；UI Medium。
**Dependencies / 依赖:** REQ-006、REQ-008。

#### REQ-016: TTS 听书和在线朗读引擎

**描述:** 无缝兼容 Android「阅读」系统 TTS 和在线朗读引擎配置，导入后无需改写即可测试和使用。

**验收标准:**

- [ ] 支持系统语音、语速、音调、音量、定时关闭。
- [ ] 支持后台音频、锁屏控制和耳机控制。
- [ ] 支持在线朗读引擎配置导入、测试和启停。
- [ ] 支持朗读章节队列、上一章/下一章和进度同步。
- [ ] 在线朗读引擎字段支持 method、URL 模板、headers、body、content type、charset、变量、发音人、语速、音调、音量等配置，具体字段以 Android 审计和备份样本为准。
- [ ] Android TTS 配置导入 -> 导出 -> 再导入字段保真率 100%，未知字段保留。
- [ ] 使用 mock TTS server 验证 iOS 请求与 Android golden case 在 method、URL、headers、body、编码上的等价性。

**Task Breakdown:** Android TTS schema audit Large；SpeechService Large；Background audio Medium；Engine config Large；Mock server golden tests Medium。
**Dependencies / 依赖:** REQ-010。

#### REQ-017: 缓存、下载、离线阅读

**描述:** 对齐 Android 版章节缓存和离线阅读能力。

**验收标准:**

- [ ] 支持缓存当前章节、后续 N 章、全书缓存。
- [ ] 支持缓存队列、暂停、继续、失败重试。
- [ ] 支持按书籍、来源、时间、大小清理缓存。
- [ ] 默认备份不包含正文缓存，用户可手动选择。

**Task Breakdown:** Download queue Medium；Cache store Medium；Cache UI Medium。
**Dependencies / 依赖:** REQ-008、REQ-010。

#### REQ-018: WebDAV、备份、恢复和同步

**描述:** 对齐 Android 版备份恢复和 WebDAV 同步能力。

**验收标准:**

- [ ] 支持本地备份导出和恢复。
- [ ] 支持 WebDAV 配置、测试、上传、下载和冲突处理。
- [ ] 支持自动备份策略，遵守 iOS 后台限制。
- [ ] 支持备份版本迁移和恢复前预览。

**Task Breakdown:** Backup codec Large；WebDAV client Medium；Conflict UI Medium。
**Dependencies / 依赖:** REQ-003、REQ-009。

#### REQ-019: 书源编辑器和调试器

**描述:** 提供与 Android 版等价或更强的书源编辑、校验和调试能力。

**验收标准:**

- [ ] 支持字段编辑、JSON 编辑、复制、导入、导出。
- [ ] 支持搜索、发现、详情、目录、正文单步测试。
- [ ] 支持显示请求、响应、解析结果、中间变量和错误。
- [ ] 支持调试日志脱敏导出。

**Task Breakdown:** Source editor Large；Debug runner Large；Trace viewer Medium。
**Dependencies / 依赖:** REQ-006、REQ-007。

#### REQ-020: 设置项全量对齐

**描述:** 对齐 Android 版用户可见设置项，并记录 iOS 等价差异。

**验收标准:**

- [ ] 设置项按阅读、书架、搜索、网络、缓存、TTS、备份、外观、日志、隐私分组。
- [ ] 每个 Android 设置项在 parity matrix 中有 iOS 对应项。
- [ ] Android 专属设置隐藏时必须在迁移报告中说明。
- [ ] 设置支持备份、恢复、搜索。

**Task Breakdown:** Settings audit Large；Settings UI Medium；Backup binding Medium。
**Dependencies / 依赖:** REQ-002。

#### REQ-021: CompatibilityGoldenSuite 兼容基线测试

**描述:** 建立 Android「阅读」兼容基线测试，验证书源、TTS、净化替换等用户资产在 iOS 上达到格式兼容、行为兼容和往返兼容。

**验收标准:**

- [ ] 建立书源 golden fixtures，覆盖搜索、发现、详情、目录、正文、漫画正文、订阅源、JS、分页、变量、WebView 登录。
- [ ] 建立 TTS golden fixtures，覆盖系统 TTS 映射和在线朗读引擎 method、URL、headers、body、charset、变量渲染。
- [ ] 建立净化替换 golden fixtures，覆盖正则、普通替换、启停、排序、作用范围、简繁转换和朗读文本净化。
- [ ] 建立 Android 备份 round-trip fixtures，覆盖导入、导出、再导入和未知字段保留。
- [ ] CI 中可运行兼容测试，失败时输出字段差异、请求差异、正文差异或迁移差异。

**Task Breakdown:** Golden fixture schema Medium；Mock source server Medium；Mock TTS server Medium；Diff reporter Medium；CI integration Small。
**Dependencies / 依赖:** REQ-005、REQ-006、REQ-012、REQ-016、REQ-018。

### 7.3 Nice to Have (P2): Android 之外的 iOS 增强

以下能力不属于 Android parity，但可以在全量复刻后评估：

- iCloud 同步作为 WebDAV 之外的 iOS 增强。
- macOS Catalyst 或原生 macOS 版本。
- 小组件、Spotlight 索引、Shortcuts。
- iPad 多窗口和 Stage Manager 深度适配。
- 更现代的可视化书源编辑器。

---

## 8. Non-Functional Requirements / 非功能需求

### 8.1 性能

- 冷启动到书架可交互 p95 <= 1.5s。
- 已缓存文字章节打开 p95 <= 500ms。
- 网络章节打开 p95 <= 5s。
- 漫画图片章节翻页 p95 <= 800ms。
- 10 万字 TXT 首次导入 p95 <= 3s。
- 搜索默认最大并发 4，缓存队列默认最大并发 3，可配置。

### 8.2 稳定性

- crash-free sessions >= 99.5%。
- 规则解析、JS 执行、WebView 登录失败不能导致 App 崩溃。
- 所有导入、迁移、恢复、备份写入必须事务化。
- 长时间阅读、听书、漫画缓存需要专项压力测试。

### 8.3 隐私与安全

- 默认不上传用户书架、书源、阅读记录、Cookie、备份。
- 诊断日志默认脱敏，不包含完整正文、Cookie、账号、Token。
- JavaScriptCore 沙盒禁止访问本地文件、系统 API、任意 native bridge。
- WebView 登录数据按书源隔离，用户可清除。
- 备份文件可选加密，密钥不上传。

### 8.4 合规

- App Store 审核材料说明 App 不提供内容，只处理用户导入的合法来源和本地文件。
- 不内置第三方盗版书源，不默认展示外部内容。
- 不使用“Legado 官方 iOS”等误导性表述，除非获得授权。
- 若复用 Android GPL 代码，需要遵守 GPL-3.0 许可证义务；若闭源发布，应重新实现兼容层而非复制 GPL 代码。

### 8.5 可访问性

- 阅读器支持动态字体或等效字号控制。
- 主流程支持 VoiceOver 标签。
- 主题色对比度满足长时间阅读。
- TTS、按钮、目录、书签和菜单支持无障碍访问。

### 8.6 兼容性

- 首版建议支持 iOS 16+、iPadOS 16+。
- UI 使用 SwiftUI/UIKit 混合，阅读器和漫画可优先 UIKit/TextKit/UICollectionView。
- 使用 SQLite 或 Core Data，避免因 SwiftData 提高最低系统版本。
- WKWebView 能力仅用于用户明确触发的登录和网页规则场景。

---

## 9. Technical Considerations / 技术方案

### 9.1 推荐技术栈

- **语言:** Swift。
- **UI:** SwiftUI + UIKit，阅读器、漫画、WebView 调试使用 UIKit 封装。
- **异步:** Swift Concurrency。
- **网络:** URLSession + WKWebView Cookie bridge。
- **持久化:** SQLite/GRDB 或 Core Data。
- **HTML/DOM:** SwiftSoup 或等价库，XPath 需 Spike。
- **JSONPath:** 选择兼容 Legado 行为的实现，必要时自研薄层。
- **Regex:** Swift Regex 或 NSRegularExpression。
- **JavaScript:** JavaScriptCore 沙盒，提供受限 Android `java` shim。
- **EPUB:** 许可证兼容的 EPUB parser，复杂排版先转统一章节模型。
- **TTS:** AVSpeechSynthesizer + AVAudioSession，在线引擎通过可配置 HTTP 模板。
- **WebDAV:** URLSession + XML parser。

### 9.2 System Architecture / 架构分层

```text
App Shell
  Navigation / Import Router / Compliance Gate / Platform Adapter

Features
  Bookshelf / Search / Explore / Source Management / Subscription
  Reader / Comic Reader / TTS / Settings / Backup / Debugger

Domain
  Book / Chapter / Source / Subscription / Rule / Theme / Layout
  ReadingProgress / ReplaceRule / SpeechConfig / BackupManifest

Compatibility
  Android Backup Codec
  Legado Rule Engine
  Android Java Shim
  Parity Matrix
  CompatibilityGoldenSuite
  Round-trip Diff Reporter

Infrastructure
  URLSessionSourceClient
  WKWebViewLoginClient
  Parser Implementations
  SQLite Repositories
  FileImporter
  CacheStore
  WebDAVClient
  SpeechEngine
```

### 9.3 核心数据表

```sql
CREATE TABLE parity_items (
  id TEXT PRIMARY KEY,
  android_feature TEXT NOT NULL,
  ios_requirement TEXT NOT NULL,
  status TEXT NOT NULL,
  validation TEXT NOT NULL,
  notes TEXT
);

CREATE TABLE book_sources (
  id TEXT PRIMARY KEY,
  source_url TEXT NOT NULL,
  name TEXT NOT NULL,
  group_name TEXT,
  source_type INTEGER NOT NULL,
  raw_json TEXT NOT NULL,
  is_enabled INTEGER NOT NULL DEFAULT 1,
  order_no INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE subscription_sources (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  raw_json TEXT NOT NULL,
  is_enabled INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT NOT NULL
);

CREATE TABLE library_books (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  author TEXT,
  cover_url TEXT,
  source_id TEXT,
  source_book_url TEXT,
  local_file_bookmark BLOB,
  group_name TEXT,
  latest_chapter_title TEXT,
  added_at TEXT NOT NULL,
  last_read_at TEXT
);

CREATE TABLE chapters (
  id TEXT PRIMARY KEY,
  book_id TEXT NOT NULL,
  title TEXT NOT NULL,
  url TEXT,
  index_no INTEGER NOT NULL,
  content_type TEXT NOT NULL DEFAULT 'text',
  updated_at TEXT,
  UNIQUE(book_id, index_no)
);

CREATE TABLE reading_progress (
  book_id TEXT PRIMARY KEY,
  chapter_id TEXT,
  page_index INTEGER,
  scroll_offset REAL,
  audio_position REAL,
  updated_at TEXT NOT NULL
);

CREATE TABLE chapter_cache (
  chapter_id TEXT PRIMARY KEY,
  content TEXT,
  image_manifest TEXT,
  cached_at TEXT NOT NULL,
  source_hash TEXT
);

CREATE TABLE replace_rules (
  id TEXT PRIMARY KEY,
  scope TEXT NOT NULL,
  pattern TEXT NOT NULL,
  replacement TEXT NOT NULL,
  is_regex INTEGER NOT NULL,
  is_enabled INTEGER NOT NULL,
  order_no INTEGER NOT NULL
);
```

### 9.4 统一规则处理管线

```text
User Action
  -> Source/Subscription Endpoint
  -> RequestBuilder
  -> URLSession or WKWebView
  -> ResponseDecoder
  -> RuleEngine
  -> Normalizer
  -> Replace/Purify Pipeline
  -> Repository/Cache
  -> Feature ViewModel
```

收益：

- 搜索、发现、订阅、详情、目录、正文不重复造流程，符合 DRY。
- 新增解析器、内容类型、平台适配时扩展协议，符合 OCP。
- UI 只消费标准 domain model，符合 DIP。

### 9.5 错误模型

```swift
enum SourceError: Error, Equatable {
    case invalidRule(message: String)
    case unsupportedRuleSyntax(String)
    case network(statusCode: Int?)
    case timeout
    case decoding(charset: String?)
    case parsing(rule: String, reason: String)
    case javascript(reason: String)
    case webViewLoginRequired
    case blockedByCaptcha
    case unauthorized
    case emptyContent
    case migration(message: String)
}
```

### 9.6 测试策略

- **Parity Tests:** 每个 parity item 至少一个验收证据。
- **Rule Fixtures:** 覆盖 Default、CSS、XPath、JSONPath、Regex、JS、分页、变量、WebView。
- **Migration Tests:** Android 备份样本导入、字段保真、回滚。
- **Round-trip Tests:** 书源、TTS、净化替换执行导入 -> 导出 -> 再导入，验证字段保真和未知字段保留。
- **Golden Behavior Tests:** 同一 mock 输入下对比 Android golden output，覆盖书源解析、TTS 请求渲染、净化替换输出。
- **Integration Tests:** 搜索、发现、详情、目录、正文、换源、缓存、订阅、TTS。
- **UI Tests:** 导入、编辑、调试、阅读、漫画、主题、备份、WebDAV。
- **Performance Tests:** 大文本、长章节、漫画缓存、TTS 队列、批量更新。
- **Compliance Tests:** 无内置书源、无默认版权内容、日志脱敏、远程 JS 沙盒限制。

---

## 10. Implementation Roadmap / 实施路线

### Phase 0: Android 能力审计与合规 Spike，1 到 2 周

**目标:** 建立全量复刻基线。

- [ ] 拉取并审计 Android 公开代码、文档、备份格式、设置项和用户可见功能。
- [ ] 建立 parity matrix。
- [ ] 审计 Android 书源、TTS 在线朗读引擎、净化替换规则 schema 和备份字段。
- [ ] 确定 GPL、品牌、App Store、远程规则、WebView、JS 沙盒边界。
- [ ] 准备合法 fixtures 和脱敏 Android 备份样本。
- [ ] 准备书源、TTS、净化替换 golden output 和 round-trip 样本。
- [ ] 输出 iOS 等价实现策略。

**验收:** Parity matrix 初版完成，Blocked 项都有替代方案。

### Phase 1: 工程基础与迁移底座，2 周

**目标:** 创建工程、数据层、导入路由、备份迁移框架。

- [ ] 创建 Xcode 工程和模块目录。
- [ ] 建立 SQLite/Core Data schema。
- [ ] 实现 compliance gate 和 import router。
- [ ] 实现 Android 备份 parser 原型。
- [ ] 实现 parity matrix 存储和 QA 输出。

**验收:** 可导入备份样本并生成迁移报告。

### Phase 2: 书源模型、规则引擎和网络层，4 到 6 周

**目标:** 打通 Legado 规则兼容核心。

- [ ] 实现 BookSource 完整模型和 raw 字段保留。
- [ ] 实现多解析器和规则 AST。
- [ ] 实现 JS 沙盒和 Android `java` shim。
- [ ] 实现 URLSession 请求、Cookie、headers、POST、charset。
- [ ] 实现 WKWebView 登录和 Cookie bridge。
- [ ] 实现规则调试日志。
- [ ] 建立 CompatibilityGoldenSuite、mock source server 和字段差异报告。

**验收:** 合法高级 fixtures 兼容率达到阶段目标，书源 round-trip 保真率 100%。

### Phase 3: 搜索、发现、详情、目录、正文，3 到 4 周

**目标:** 完整网络阅读链路。

- [ ] 多源搜索和结果聚合。
- [ ] 发现页和分页。
- [ ] 详情页、目录页、正文页。
- [ ] 目录刷新、正文分页、图片章节基础输出。
- [ ] 错误恢复和调试入口。

**验收:** 搜索/发现到阅读全链路通过 parity 测试。

### Phase 4: 书架、更新、换源、缓存，3 到 4 周

**目标:** 长期阅读管理能力。

- [ ] 书架分组、排序、置顶、批量操作。
- [ ] 单本/分组/全书架更新。
- [ ] 换源和章节匹配。
- [ ] 缓存队列、失败重试、清理。
- [ ] 分享链接添加书籍。

**验收:** Android 书架相关 parity item 全部通过。

### Phase 5: 阅读器、主题、字体、排版、净化，4 到 6 周

**目标:** 对齐阅读体验。

- [ ] 文字阅读器渲染、翻页、滚动、手势。
- [ ] 主题、背景、字体、排版配置导入。
- [ ] 替换净化、简繁转换、文本处理。
- [ ] 净化替换导入导出、作用范围和 golden 输出一致性测试。
- [ ] 书签、编辑缓存章节、章节刷新。
- [ ] 性能和长时间阅读测试。

**验收:** Android 阅读器核心体验 parity item 全部通过，净化替换 golden 一致率 >= 99%。

### Phase 6: 本地书、漫画、订阅源、TTS，4 到 6 周

**目标:** 补齐内容类型和听书。

- [ ] TXT/EPUB 导入和阅读。
- [ ] 漫画 reader、图片缓存、缩放和预加载。
- [ ] 订阅源导入、刷新和阅读。
- [ ] 系统 TTS、在线朗读引擎和后台音频。
- [ ] TTS 在线朗读引擎导入导出和 mock server 请求一致性测试。

**验收:** 多内容类型和 TTS parity item 全部通过，TTS 配置 round-trip 保真率 100%。

### Phase 7: WebDAV、完整备份恢复、设置对齐，2 到 3 周

**目标:** 完成同步和配置迁移闭环。

- [ ] WebDAV 上传下载和冲突处理。
- [ ] 本地备份导出恢复。
- [ ] 设置项全量审计和搜索。
- [ ] Android 备份迁移补齐。

**验收:** Android 备份迁移成功率 >= 95%。

### Phase 8: TestFlight、审核准备和全量验收，2 到 4 周

**目标:** 完成发布质量。

- [ ] 全量 parity matrix QA。
- [ ] 性能、崩溃、内存、无障碍、iPad 验收。
- [ ] 隐私政策、免责声明、版权投诉、审核说明。
- [ ] TestFlight 外部测试和回归修复。

**验收:** Parity matrix 100% 有结论，P0/P1 阻塞项为 0。

---

## 11. Out of Scope / 不在复刻范围

以下内容不属于“安卓版能力复刻”：

1. 内置第三方盗版书源、默认侵权内容或公开盗版源市场。
2. 绕过付费、DRM、验证码、登录权限或站点条款的内置能力。
3. 冒充 Legado 官方 iOS 或使用未授权品牌资产。
4. 字节级复制 Android UI 或 Android 专属系统实现；目标是 iOS 等价体验。
5. Android 版之外的商业书城、支付、社交社区、推荐算法。
6. 违反 App Store 后台限制的长时间自动抓取；需使用 iOS 等价策略。
7. 未经许可证允许直接复制 GPL 代码到闭源项目。

---

## 12. 风险与应对

| 风险 | 概率 | 影响 | 应对 |
| --- | --- | --- | --- |
| App Store 因内容来源或版权风险拒审 | 高 | 高 | 不内置书源/内容，提供免责声明、版权投诉和审核说明 |
| 完整规则引擎复杂度过高 | 高 | 高 | 先做 parity matrix 和 fixtures，以自动化兼容率驱动 |
| JS 规则被视为下载执行代码 | 中 | 高 | JavaScriptCore 受限沙盒、用户导入、无 native 任意能力、审核说明 |
| WebView 登录和 Cookie 桥接不稳定 | 中 | 中 | 独立 WKWebViewLoginClient，专项测试和手动恢复入口 |
| Android 备份格式变化 | 中 | 中 | 版本化 migration codec，未知字段保留和报告 |
| 阅读器性能不足 | 中 | 高 | UIKit/TextKit 优先，分页缓存，Instruments 性能门槛 |
| 漫画图片内存压力 | 中 | 高 | 图片解码队列、内存缓存上限、预加载窗口 |
| GPL/品牌法律风险 | 中 | 高 | 明确授权策略，避免未授权官方命名，遵守许可证 |

---

## 13. Validation Checkpoints / 验证检查点

### Checkpoint 1: Parity Matrix

- [ ] Android 能力矩阵完成。
- [ ] 每项能力有 iOS 状态和验收方式。
- [ ] 书源、TTS、净化替换三类核心资产有单独兼容矩阵。
- [ ] Blocked 项有平台/法律原因和替代方案。

### Checkpoint 2: 迁移

- [ ] Android 备份可解析。
- [ ] 迁移报告可读。
- [ ] 迁移失败可回滚。
- [ ] 关键字段恢复成功率 >= 95%。
- [ ] 书源、TTS、净化替换导入后无需手工改写即可进入可用状态。
- [ ] 书源、TTS、净化替换 round-trip 字段保真率 100%。

### Checkpoint 3: 规则引擎

- [ ] Default/CSS/XPath/JSONPath/Regex/JS fixtures 通过。
- [ ] 搜索、发现、详情、目录、正文、高级分页 fixtures 通过。
- [ ] WebView 登录 fixtures 通过。
- [ ] 高级合法 fixtures 成功率 >= 90%。
- [ ] 书源 golden output 差异报告无 P0 差异。

### Checkpoint 4: 核心阅读

- [ ] 搜索/发现到阅读全链路稳定。
- [ ] 书架、更新、换源、缓存通过。
- [ ] 阅读器主题、排版、净化、章节操作通过。

### Checkpoint 5: 高级能力

- [ ] TXT/EPUB 通过。
- [ ] 漫画通过。
- [ ] 订阅源通过。
- [ ] TTS 和后台音频通过。
- [ ] TTS mock server 请求 golden 测试通过。
- [ ] 净化替换 golden 输出一致率 >= 99%。
- [ ] WebDAV 和备份恢复通过。

### Checkpoint 6: 发布质量

- [ ] Parity matrix 100% 有结论。
- [ ] P0/P1 阻塞项为 0。
- [ ] crash-free sessions >= 99.5%。
- [ ] 隐私政策、免责声明、版权投诉、审核说明完成。

---

## 14. TaskMaster 拆解建议

建议拆成 55 到 80 个任务，每 5 到 8 个任务加入一次用户验收点。

### 建议任务列表

1. Android 功能审计和 parity matrix。
2. 法务、许可证、品牌和 App Store 合规 Spike。
3. 创建 iOS 工程和基础导航。
4. 建立数据 schema 和 repository 协议。
5. Android 书源、TTS、净化替换 schema 审计。
6. CompatibilityGoldenSuite fixture schema 和 diff reporter。
7. 用户验收：parity matrix、兼容契约和工程骨架。
8. Android 备份 parser。
9. 迁移映射和恢复报告。
10. Android 备份 round-trip 测试。
11. 书源模型完整导入导出。
12. 书源 round-trip 字段保真测试。
13. 书源管理 UI。
14. 用户验收：Android 备份和书源无缝导入。
15. Rule tokenizer/AST。
16. Default/CSS/XPath/JSONPath/Regex 解析器。
17. JavaScriptCore 沙盒和 Android shim。
18. 规则变量、替换、拼接、备用、分页。
19. 书源 golden output 差异测试。
20. 用户验收：规则 fixtures 第一阶段。
21. 网络请求、headers、POST、charset。
22. Cookie 隔离和持久化。
23. WKWebView 登录和 Cookie bridge。
24. 规则调试日志和 trace viewer。
25. 用户验收：高级规则和 WebView。
26. 搜索 pipeline。
27. 发现 pipeline。
28. 详情、目录、正文 pipeline。
29. 图片章节输出。
30. 用户验收：搜索/发现/阅读链路。
31. 书架分组、排序、置顶、批量操作。
32. 更新队列和更新日志。
33. 换源和章节匹配。
34. 缓存队列和离线阅读。
35. 用户验收：书架、更新、换源、缓存。
36. 文字阅读器渲染。
37. 翻页、滚动、手势、点击区域。
38. 主题、字体、排版导入。
39. 替换净化引擎和简繁转换。
40. 净化替换导入导出、作用范围和 golden 输出测试。
41. 用户验收：阅读器和净化替换 parity。
42. TXT 导入和切章。
43. EPUB 导入。
44. 漫画 reader 和图片缓存。
45. 订阅源。
46. 用户验收：本地书、漫画、订阅源。
47. TTS 和后台音频。
48. 在线朗读引擎配置。
49. TTS round-trip 和 mock server 请求 golden 测试。
50. WebDAV。
51. 完整备份导出恢复。
52. 用户验收：TTS、WebDAV、备份。
53. 设置项全量对齐。
54. iPad、无障碍和性能优化。
55. 隐私政策、免责声明、审核说明。
56. TestFlight 发布。
57. 全量 parity matrix 回归。

### 关键路径

```text
Android 审计
  -> Parity Matrix
  -> CompatibilityGoldenSuite
  -> 数据模型/迁移
  -> 书源模型和 round-trip
  -> 规则引擎
  -> 网络/WebView
  -> 搜索/发现/正文
  -> 书架/换源/缓存
  -> 阅读器/净化替换
  -> 本地书/漫画/订阅/TTS
  -> TTS/净化 golden 验收
  -> WebDAV/备份
  -> 全量验收/TestFlight
```

---

## 15. 参考资料

- Legado GitHub 仓库公告和项目说明: https://github.com/gedoor/legado
- 开源阅读官网，说明阅读是可自定义网络来源内容的阅读工具，并展示书架、阅读界面、漫画、发现、书源管理等入口: https://gedoor.github.io/
- 开源阅读下载页，显示 Android 3.0 下载入口和历史 iOS 项目已停止: https://gedoor.github.io/download
- 开源阅读入门文档，说明本地小说、书源、本地/网络导入和资源文件夹结构: https://gedoor.github.io/docs/GettingStarted
- Apple App Store Review Guidelines，重点关注用户生成内容、知识产权、Copycat、第三方服务条款和下载执行代码相关条款: https://developer.apple.com/app-store/review/guidelines/
- Legado 规则教程参考，用于识别 Default、XPath、JSONPath、CSS、JS、变量、替换等规则兼容风险: https://mgz0227.github.io/The-tutorial-of-Legado/Rule/source.html

---

## 16. 当前假设

- 当前仓库为空，本 PRD 按从零开始的 iOS App 规划。
- 用户明确要求完整复刻 Android 版能力，因此 MVP 子集不再作为最终范围，只作为阶段性交付顺序。
- 用户明确要求无缝兼容 Android「阅读」对应的书源、TTS、净化替换等全部功能；无缝兼容定义为无需手工改写、导入导出字段保真、行为通过 golden 差异测试。
- “完整复刻”以 Android 用户可见能力、数据格式、规则行为和迁移结果为准，不要求复用 Android 技术实现。
- 不使用「Legado 官方 iOS」品牌，除非获得授权。
- 不内置第三方盗版来源，不提供绕过付费/DRM/验证码的能力。
- 具体 Android 版本基线需在 Phase 0 锁定；锁定后以 parity matrix 维护版本差异。
