# 阶段收尾摘要

日期: 2026-07-04

## 当前阶段结论

本阶段已经收尾在“兼容核心可测试底座”里程碑。

可以确认的状态:

- PRD 质量门禁通过: `57/57 EXCELLENT`，无 warning。
- TaskMaster 本地任务门禁通过: `57/57 done`。
- Swift Package 可构建，核心 smoke tests 可运行。
- 本地 WebDAV interoperability 测试通过。
- compatibility checkpoint 通过。
- TestFlight readiness gate 在当前本地环境通过。
- parity matrix 共 `219` 行。
- `Format Compatible`: `219/219`。
- `Round-trip Compatible`: `86/219`。
- `Behavior Compatible`: `0/219`，这是刻意保留的安全状态。
- Android golden plan 已规划 `47` 个 case，覆盖 `182` 行 parity。
- Behavior evidence backlog: `182` 行等待 Android golden 实证，`37` 行等待外部/人工证据，`0` 行缺行为证据计划。
- External evidence readiness: `readyForExternalEvidenceCollection=true`，`complete=false`；本地证据门禁已就绪，但真实 Android APK preflight、Android golden、WebDAV、iOS release 证据尚未补齐。
- External evidence packet: 可用 `.taskmaster/scripts/external-evidence-packet.py` 生成本地采集包，包含已绑定锁定 APK SHA 的 `android-golden-bundle/`、Android APK preflight、Android golden、WebDAV、iOS evidence 命令模板和可通过 schema 检查的 skipped 示例，但不会生成通过证据。
- Release-state consistency gate 已补齐: `.taskmaster/scripts/release-state-consistency-gate.py` 会检查 `external-evidence-readiness.json` 的 incomplete 项和 `remaining-blockers.json` 的 active blockers 是否一致。
- Android golden bundle 现在会导出 `android-golden-collector-worksheet.md`，用于 Android 证据机器逐 case 填写输出状态；audit/dry-run 会强制它和 manifest 保持一致。
- Android golden bundle 注册已补齐: 完整采集并通过 audit 后，可用 `.taskmaster/scripts/register-android-golden-bundle.py --bundle-dir <bundle> --register` 一次注册全部 47 个 case；默认 dry-run 已纳入本地 Android golden collection dry-run，实际写入路径已纳入 post-lock simulation gate。
- Android device APK preflight 已补齐: 真实 Android 证据机器采集前必须用 `.taskmaster/scripts/android-device-apk-preflight.py` 校验已安装 APK 的 SHA-256 与锁定 baseline 一致，并用 `.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py` 校验保存的脱敏 JSON 证据；本地 gate 用 fake adb 覆盖匹配和不匹配两条路径。
- 外部行为证据提升路径已补齐: Android golden 的 182 行通过后，剩余 37 行 WebDAV/full-Xcode/release-gate backlog 可通过 `.taskmaster/scripts/promote-external-behavior-parity.py` 在外部证据 gate 通过后提升，并写入 `docs/release/external-behavior-evidence.json`。
- 完整 readiness 正向模拟已补齐: `.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py` 会在临时 workspace 用合成 passed evidence 验证 `external-evidence-readiness-gate.py --require-complete` 能达到 8/8 complete，且不改动仓库证据文件。
- iOS 隐私清单现在由 `.taskmaster/scripts/privacy-manifest-audit.py` 审计，当前扫描 `93` 个 first-party release 源文件，未检测到 required-reason API 类别，`PrivacyInfo.xcprivacy` 保持无追踪、无采集数据、无 accessed API 声明。
- 第三方依赖声明现在由 `.taskmaster/scripts/third-party-compliance-audit.py` 审计，覆盖 `Package.resolved` 中的 GRDB.swift 与 ZIPFoundation pin、MIT license 正文、license SHA-256 和依赖自带 privacy manifest。
- 当前仍有 `5` 个外部证据阻塞项。

本阶段完成的是 iOS 复刻项目的兼容工程底座，不是完整 Android 行为等价声明，也不是 App Store/TestFlight 最终发布完成声明。

## 必须保留的交接文档

下一阶段继续开发前，请保留并优先阅读这些文件:

- `.taskmaster/docs/prd.md`
- `.taskmaster/tasks/tasks.json`
- `docs/release/current-execution-summary.md`
- `docs/release/next-phase-handoff.md`
- `docs/release/final-acceptance-audit.md`
- `docs/release/remaining-blockers.json`
- `docs/release/behavior-evidence-backlog.json`
- `docs/release/external-evidence-readiness.json`
- `docs/release/external-behavior-evidence.json`，仅在真实外部行为证据提升后出现
- `docs/release/external-evidence-packet.md`
- `docs/release/testflight-checklist.md`
- `docs/release/ios-release-qa.md`
- `docs/release/webdav-provider-qa.md`
- `docs/compatibility/parity-matrix.md`
- `docs/compatibility/schema-audit.md`
- `docs/compatibility/android-baseline.md`
- `docs/compatibility/android-baseline-evidence.json`
- `docs/compatibility/android-artifact-acquisition.md`
- `docs/compatibility/android-artifact-lock.md`
- `docs/compatibility/android-golden/manifest.json`
- `docs/compatibility/android-golden/planned-cases.json`
- `docs/compatibility/android-golden/README.md`

不要删除 `Sources/ReadCompatibilitySmokeTests/Fixtures` 下的合成 fixtures；golden plan、fixture safety gate 和兼容 checkpoint 依赖它们。

## 仍然不能宣称完成的部分

以下事项还没有被外部证据证明:

- Android baseline 已锁定到维护者历史 APK `legado_app_3.22.022719.apk`，但还没有 Android golden 输出实证。
- Android golden manifest 仍是 `Awaiting Android Golden Outputs`。
- 还没有注册真实 Android 运行得到的 golden outputs。
- parity matrix 不能把任何行改为 `Behavior Compatible = Yes` 或 `Equivalent`。
- 当前机器只有 Command Line Tools，完整 Xcode 签名、真机、截图、归档、上传证据仍需在完整 Xcode 环境补齐。
- 外部 WebDAV provider QA 只有本地/可选证据门禁，尚未提供真实 provider 的脱敏 evidence 文件。

## 下一阶段入口

下一阶段目标是从“已锁定 Android artifact”推进到“Android golden outputs 行为实证”。

建议顺序:

```bash
.taskmaster/scripts/android-device-apk-preflight.py --package-name "${READ_ANDROID_PACKAGE_NAME:-io.legado.app.release}" --json > "$PWD/docs/release/android-device-apk-preflight.local.json"
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py --evidence-path "$PWD/docs/release/android-device-apk-preflight.local.json"
.taskmaster/scripts/export-android-golden-bundle.py --output-dir "$(mktemp -d)"
.taskmaster/scripts/android-golden-collection-dry-run.py
```

拿到真实 Android 输出后再运行:

```bash
.taskmaster/scripts/audit-android-golden-collection.py --bundle-dir "$bundle_dir" --report-path "$bundle_dir/audit-report.json"
.taskmaster/scripts/register-android-golden-bundle.py --bundle-dir "$bundle_dir" --register
.taskmaster/scripts/android-golden-complete-gate.py --mark-verified
.taskmaster/scripts/promote-android-behavior-parity.py --all-verified --enable-policy
.taskmaster/scripts/promote-external-behavior-parity.py --all-external --webdav-evidence-path "$webdav_evidence" --ios-release-evidence-path "$ios_release_evidence"
.taskmaster/scripts/checkpoint-compatibility.sh
.taskmaster/scripts/testflight-gate.sh
```

## 本次收尾验证

本次收尾重新跑过:

```bash
python3 ~/.codex/skills/prd-taskmaster/script.py validate-prd --input .taskmaster/docs/prd.md
.taskmaster/scripts/taskmaster-status-gate.py
.taskmaster/scripts/behavior-evidence-backlog.py --check
.taskmaster/scripts/remaining-blockers-report.py --check
.taskmaster/scripts/external-evidence-readiness-gate.py --check
.taskmaster/scripts/external-evidence-packet.py --check
.taskmaster/scripts/android-device-apk-preflight-gate.py
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py --self-test
.taskmaster/scripts/privacy-manifest-audit.py
.taskmaster/scripts/third-party-compliance-audit.py
.taskmaster/scripts/ios-app-scaffold-gate.sh
.taskmaster/scripts/generate-xcode-project.py --check
.taskmaster/scripts/checkpoint-compatibility.sh
.taskmaster/scripts/testflight-gate.sh
```

结果全部通过。`generate-xcode-project.py --check` 确认 `Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj` 与 `Apps/ReadIOS/project.yml` 保持同步。`checkpoint-compatibility.sh` 内部的 Xcode app build gate 因当前环境只选择 Command Line Tools 而按预期 skip。

本轮交接复核补充:

- `swift run ReadCompatibilitySmokeTests`: 通过，最后输出 `PASS all smoke tests`。
- `swift run ReadWebDAVInteropTests`: 通过，最后输出 `PASS WebDAV localhost interoperability`。
- `.taskmaster/scripts/parity-regression.py`: 通过，`219 rows checked`。
- `.taskmaster/scripts/android-golden-plan.py`: 通过，`cases=47, planned_rows=182, smoke_covered=47`。
- `.taskmaster/scripts/android-golden-collection-dry-run.py`: 通过，验证 contract、collector manifest、worksheet、47 个 synthetic placeholder outputs 和 audit report。
- `.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py`: 通过，验证合成完整证据路径可使 aggregate readiness 达到 8/8 complete。
- `.taskmaster/scripts/checkpoint-compatibility.sh`: 通过，仍按预期跳过完整 Xcode app build。
- `.taskmaster/scripts/testflight-gate.sh`: 通过。

本轮复核后状态仍保持: PRD `57/57 EXCELLENT`，TaskMaster `57/57 done`，parity matrix `219` 行，`Behavior Compatible = 0/219`，剩余阻塞项 `5` 个。

本轮最后一次 source-request 兼容增量已补齐到文档: 支持 global/phase/inline `contentType` 渲染为 `Content-Type`，并在缺少 charset 时追加当前请求 charset；相关覆盖仍为合成 fixture 证据，不改变 Android 行为等价状态。

继续推进后的 source-list 兼容增量已补齐: 搜索、目录、发现页现在支持 HTML CSS/XPath 列表选择器；pipeline 会在 HTML/XML/text 响应无法按 JSON 解码时保留为字符串，列表节点会作为 `outerHTML` 片段传给字段规则继续解析；已添加 `Source markup list rules` smoke 覆盖，并刷新 parity validation 说明和 behavior evidence backlog。该覆盖仍为合成证据，不改变 Android 行为等价状态。

继续推进后的 JavaScript 规则兼容增量已补齐: JavaScriptCore Android shim 现在会以模板变量和已存规则变量作为初始上下文，并把 JS `put/get` 变更写回 `RuleContext`，所以后一条规则可以读取前一条 `js:`/`@js:` 规则写入的变量；`javascript-shim.seed.json` 已加入跨规则持久化覆盖。该覆盖仍为合成证据，不改变 Android 行为等价状态。

继续推进后的 JSONPath 规则兼容增量已补齐: JSONPath 现在支持 truthy 字段、字符串等值/不等值、数字比较这类简单过滤选择器，并修正了过滤器内 bracket-key 路径的嵌套 `]` 扫描；`parser-subset.seed.json` 已加入 `$.items[?(@.kind=='book')].title`、`$.items[?(@['kind']!='comic')].title`、`$.items[?(@.rank>=2)].title` 等覆盖。该覆盖仍为合成证据，不改变 Android 行为等价状态。

继续推进后的 JSONPath union 兼容增量已补齐: JSONPath 现在支持数组下标 union、对象 key union，以及 dot 后 bracket key 选择器；`parser-subset.seed.json` 已加入 `$.items[0,2].title`、`$['meta-data']['display.title','quote\\'value']`、`$.nested['sections'][1].name` 等覆盖。该覆盖仍为合成证据，不改变 Android 行为等价状态。

继续推进后的 Android artifact intake 增量已补齐: 官方 discovery 已刷新，仍未发现可自动锁定的 GitHub APK 或可构建官方源码基线；intake checklist 现在会要求 APK 候选是有效 APK/ZIP 容器，并包含根级 `AndroidManifest.xml`，同时保留“不写入证据、不提交 APK、不提升行为等价”的边界。

继续推进后的 Android baseline 增量已补齐: 维护者历史仓库 `gedoor/release` 中的 `legado_app_3.22.022719.apk` 已下载到仓库外临时目录并通过 SHA-256/APK 容器 intake 校验，随后正式锁定为当前 Android 行为基线；manifest 已推进到 `Awaiting Android Golden Outputs`。

## 下一阶段的硬约束

- 不内置真实书源、版权正文、Cookie、Token、密码。
- 不实现或引导 DRM、付费、验证码绕过。
- 如果 Android baseline 后续重新锁到另一个 APK/source，必须重新导出 bundle 并重新采集 Android golden outputs。
- Android golden 未验证前，不把 parity row 提升为行为等价。
- 外部 37 行也不能手改提升；必须先完成 Android golden 行为验证，再由 `.taskmaster/scripts/promote-external-behavior-parity.py` 基于通过的 WebDAV/iOS/release evidence 提升。
- 外部 provider 和 iOS release evidence 必须使用脱敏 evidence 文件。
