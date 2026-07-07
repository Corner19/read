# Current Execution Summary

Date: 2026-07-07

## Status

This phase is closed at the compatibility-core milestone.

- PRD validation: `57/57 EXCELLENT`, no warnings.
- TaskMaster local gate: `57/57 done`.
- Parity matrix rows: `226`.
- Format compatible rows: `226/226`.
- Round-trip compatible rows: `87/226`.
- Behavior compatible rows: `0/226`.
- Android golden plan: `47` planned cases covering `188` parity rows.
- Behavior evidence backlog: `188` rows planned for Android golden coverage; `38` rows await external/manual evidence from WebDAV provider QA, full Xcode/device QA, or release gates; `0` rows lack a behavior-evidence plan.
- External evidence readiness: `readyForExternalEvidenceCollection=true`, `complete=false`; the local collection/evidence gates are ready, but real Android APK preflight, Android golden, WebDAV, and iOS release evidence are not complete.
- JSON fixtures checked by safety gate: `62`.
- Android artifact baseline: locked to reviewed historical maintainer-owned APK baseline, SHA-256 `87c27df3602c94f8c527253ba647919602da62e7bfaaa10b2ce65897e38c3d6e`.
- Android golden manifest status: `Awaiting Android Golden Outputs`.
- Remaining blockers: `5`.

## What Is Implemented

The repository now contains a Swift compatibility foundation for the iOS remake:

- Swift Package modules for compatibility envelopes, source engine behavior, TTS config/request planning, replace/purify rules, persistence, backup/import routing, WebDAV, reader/app shell support, and smoke-test runners.
- Synthetic fixtures and smoke tests for book source import/round-trip, TTS config, TTS playback/management, replace rules, source request rendering, advanced source pipeline/search/detail/TOC/content flows, source switch, Web login, backup migration, migration assets, settings, WebDAV, bookshelf/update/cache scheduling, local TXT/EPUB import and cache behavior, subscriptions/RSS/OPML refresh, comic reader/image cache behavior, and app shell launch.
- Parser subset coverage now includes JSONPath array slices, index/key unions, dot-plus-bracket key selectors, object wildcards for dynamic-key maps, simple JSONPath filters for truthy fields, string equality/inequality, and numeric comparisons, plus CSS/XPath extraction with explicit element output modes (`@text`, `@html`, `@outerHtml`), simple CSS descendant/child chains, multiple CSS classes, CSS `:first`/`:last`/`:eq(n)` position filters, CSS `:contains(...)` text filters, CSS `:not(...)` exclusions, generic XPath exact/contains/starts-with attribute predicates, XPath `contains(text(), ...)`, `normalize-space(...)`, and `contains(normalize-space(), ...)` predicates/functions, common HTML entity decoding for text/attribute outputs, and HTML line-break preservation for text outputs through the parser subset golden fixture without changing Android behavior-parity claims.
- Source list normalization now accepts HTML CSS/XPath list selectors for search, TOC, explore/discover items, tabs, and categories by evaluating selected list nodes as `outerHTML` fragments before per-item field rules run; existing JSONPath list behavior remains covered.
- Source pipeline response parsing now preserves HTML/XML/text responses as strings when JSON decoding fails but the response content type or body shape indicates markup/text, so CSS/XPath/regex source rules can parse non-JSON pages without weakening malformed JSON decoding failures.
- Source request rendering now includes query-value safe encoded aliases for search keywords, explore values, book/detail URLs, TOC URLs, and chapter/content URLs in URL/body/header templates, structured JSON object/array body template rendering, global `header`/`headers` aliases, header arrays, phase-specific `*Header`/`*Headers`, phase-specific `*Charset`/`*Encoding` overrides, and global/phase/inline `contentType` rendering to `Content-Type` with charset preservation, without changing Android behavior-parity claims.
- TTS request rendering now includes query-value safe encoded text variables across `encodedText`, `encodedSpeakText`, `speakTextEncoded`, `encodedContent`, `contentEncoded`, `urlEncodedText`, `urlEncodedSpeakText`, and `urlEncodedContent`, plus `header`/`headers` object, string, and array request header parsing, covering texts with query separators, plus signs, percent signs, spaces, and non-ASCII characters without changing Android behavior-parity claims.
- Replace/purify coverage now includes comma-delimited and array `scope`, `scopes` alias handling, merged comma-delimited and array `excludeScope`/`excludeScopes` guards, plus Android-compatible regex option aliases for case-insensitive, multiline-anchor, and dot-all matching through `replace-advanced.seed.json`, without changing Android behavior-parity claims.
- GRDB-backed compatibility persistence and import/export paths for the core Android-compatible asset categories.
- SwiftUI app shell and Xcode project scaffold under `Apps/ReadIOS`.
- App launch bootstrap now routes storage initialization failures into a SwiftUI error state instead of `fatalError`, with home-directory redaction in debug summaries and release-gate scanning to prevent launch-path crash regressions.
- Production app launch no longer seeds synthetic demo book sources, shelf books, TTS engines, or subscriptions by default; demo seeding remains an explicit smoke-test/helper path only, and the release gate scans the app launch path for accidental demo seeding.
- Production reader tab no longer displays a hard-coded demo document; it resolves a document only from the user's shelf and cached chapter data, otherwise showing an empty state, with release-gate scanning to prevent built-in reader text regressions.
- Production diagnostics tab no longer displays a synthetic trace event by default; `SourceTraceViewer` now has an empty state until real redacted source/Web login/debug trace events are supplied, app-shell trace storage preserves and clears appended search/add/open/switch runs with separator rows, and the release gate scans for demo trace regressions.
- Production subscription/TXT TOC tooling no longer opens with built-in synthetic preview feed/text titles; feed preview starts empty for user-supplied content, TXT TOC test defaults to a neutral title, and the release gate scans production UI for synthetic preview feed regressions.
- Compliance/support contact handling no longer ships a placeholder support email; local builds show no fake contact, explicit release support contact can be injected, and passed iOS release evidence must include a redacted `supportURLHash`.
- Privacy manifest auditing now scans first-party release sources for Apple required-reason API category patterns and verifies `Apps/ReadIOS/Resources/PrivacyInfo.xcprivacy` stays aligned with the current no-tracking/no-collected-data scaffold.
- Third-party dependency compliance now has `docs/compliance/third-party-notices.md` plus `.taskmaster/scripts/third-party-compliance-audit.py`, covering SwiftPM pins, MIT license text, license SHA-256 values, and dependency privacy manifests for GRDB.swift and ZIPFoundation.
- Release/compliance docs and gates for PRD quality, parity regression, fixture safety, Android baseline lock policy, golden plan collection, WebDAV evidence, and TestFlight readiness.
- Android golden bundle export now includes locked-baseline metadata plus an Android-side collector manifest with per-case artifact SHA-256, fixture SHA-256, `androidExpectedSha256`, input/output mapping, accepted output shapes, and parity row coverage; the audit and dry-run gates require it.
- Android golden bundle export now also includes a collector worksheet for the Android evidence machine, and the audit/dry-run gates require that it names every case, fixture, and output file.
- Android golden bundle audit can now write a machine-readable per-case report with complete, incomplete, and mismatch states plus JSON-path diffs for collected Android outputs.
- Android golden bundle registration can now be done with `.taskmaster/scripts/register-android-golden-bundle.py --bundle-dir <bundle> --register`; the script first audits the completed bundle and then delegates each case to the single-case registrar. The dry-run path is covered by the Android golden collection dry-run.
- Android device APK preflight is available through `.taskmaster/scripts/android-device-apk-preflight.py`; its fake-adb gate verifies SHA match and mismatch handling locally, and `.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py` validates the saved sanitized JSON report before real Android golden collection proceeds.
- External behavior parity promotion is available through `.taskmaster/scripts/promote-external-behavior-parity.py`; it can only run after Android golden verification and Android behavior policy are enabled, then validates WebDAV/iOS/release evidence paths before writing `docs/release/external-behavior-evidence.json` and promoting the 37 non-Android-golden parity rows.
- External evidence readiness complete simulation is guarded by `.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py`; it proves the positive aggregate `--require-complete` path in a temporary workspace with synthetic evidence while leaving repository evidence unchanged.
- Android artifact intake now validates that an APK candidate is outside the repository, is a valid APK/ZIP container with root `AndroidManifest.xml`, matches the reviewed SHA-256 when supplied, and still leaves baseline evidence untouched until the formal lock command runs.
- iOS release QA now has a sanitized evidence schema and gate for full-Xcode build/signing, device QA, screenshots, App Store Connect metadata, and TestFlight upload evidence.
- External WebDAV provider QA now has a reusable evidence-file validation path for sanitized real-provider reports, while still skipping cleanly without credentials.
- External evidence readiness is aggregated by `.taskmaster/scripts/external-evidence-readiness-gate.py` and recorded in `docs/release/external-evidence-readiness.json`; default runs are informational/incomplete, while `--require-complete` is intended for release machines after Android APK preflight evidence, Android golden verification, WebDAV evidence, and iOS release evidence are supplied.
- Release-state consistency is guarded by `.taskmaster/scripts/release-state-consistency-gate.py`, which checks that readiness incomplete items and `remaining-blockers.json` stay aligned.
- External evidence packet generation is available through `.taskmaster/scripts/external-evidence-packet.py`; it now writes a locked-baseline-bound `android-golden-bundle/` with 47 cases and 188 planned parity rows, local Android APK preflight, Android golden, WebDAV, and iOS collection command templates, plus schema-valid skipped examples without creating passing evidence claims.

## What Is Not Proven Yet

Do not claim full Android behavior parity yet.

- Android artifact/source baseline is locked, but no Android-generated golden output is registered.
- `Behavior Compatible` must remain `No`, and no parity row should be promoted to `Equivalent`, until outputs are collected from a locked Android baseline and verified.
- Full Xcode build/signing/device QA is not complete in this Command Line Tools-only environment.
- External WebDAV provider interoperability has a local opt-in QA path, but no real provider evidence has been supplied.

## Documents To Keep

These files are the next phase handoff spine:

- `.taskmaster/docs/prd.md`
- `.taskmaster/tasks/tasks.json`
- `docs/release/next-phase-handoff.md`
- `docs/release/final-acceptance-audit.md`
- `docs/release/remaining-blockers.json`
- `docs/release/behavior-evidence-backlog.json`
- `docs/release/external-evidence-readiness.json`
- `docs/release/external-evidence-packet.md`
- `docs/release/external-behavior-evidence.json` after real external behavior evidence promotion has created it
- `docs/release/testflight-checklist.md`
- `docs/release/ios-release-qa.md`
- `docs/compatibility/parity-matrix.md`
- `docs/compatibility/schema-audit.md`
- `docs/compatibility/android-baseline.md`
- `docs/compatibility/android-baseline-evidence.json`
- `docs/compatibility/android-artifact-acquisition.md`
- `docs/compatibility/android-artifact-lock.md`
- `docs/compatibility/android-golden/manifest.json`
- `docs/compatibility/android-golden/planned-cases.json`
- `docs/compatibility/android-golden/README.md`
- `Sources/ReadCompatibilitySmokeTests/Fixtures`

## Next Phase Entry

Start by collecting artifact-bound Android golden outputs from the locked APK baseline.

Recommended command sequence:

```bash
.taskmaster/scripts/android-device-apk-preflight.py --package-name "${READ_ANDROID_PACKAGE_NAME:-io.legado.app.release}"
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py --evidence-path "$PWD/docs/release/android-device-apk-preflight.local.json"
.taskmaster/scripts/export-android-golden-bundle.py --output-dir "$(mktemp -d)"
.taskmaster/scripts/android-golden-collection-dry-run.py
```

After real Android outputs are collected:

```bash
.taskmaster/scripts/audit-android-golden-collection.py --bundle-dir "$bundle_dir"
.taskmaster/scripts/register-android-golden-bundle.py --bundle-dir "$bundle_dir" --register
.taskmaster/scripts/android-golden-complete-gate.py --mark-verified
.taskmaster/scripts/promote-android-behavior-parity.py
.taskmaster/scripts/promote-external-behavior-parity.py --all-external --webdav-evidence-path "$webdav_evidence" --ios-release-evidence-path "$ios_release_evidence"
.taskmaster/scripts/checkpoint-compatibility.sh
.taskmaster/scripts/testflight-gate.sh
```

## Closeout Verification

Rechecked locally on 2026-07-04:

```bash
python3 ~/.codex/skills/prd-taskmaster/script.py validate-prd --input .taskmaster/docs/prd.md
.taskmaster/scripts/taskmaster-status-gate.py
.taskmaster/scripts/remaining-blockers-report.py --check
.taskmaster/scripts/behavior-evidence-backlog.py --check
.taskmaster/scripts/external-evidence-readiness-gate.py --check
.taskmaster/scripts/external-evidence-packet.py --check
.taskmaster/scripts/android-device-apk-preflight-gate.py
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py --self-test
.taskmaster/scripts/privacy-manifest-audit.py
.taskmaster/scripts/third-party-compliance-audit.py
.taskmaster/scripts/ios-app-scaffold-gate.sh
.taskmaster/scripts/generate-xcode-project.py --check
.taskmaster/scripts/android-golden-plan.py
.taskmaster/scripts/android-golden-collection-dry-run.py
.taskmaster/scripts/checkpoint-compatibility.sh
.taskmaster/scripts/testflight-gate.sh
```

All commands above passed. The generated Xcode project is up to date with the XcodeGen scaffold. The Xcode app build gate inside the checkpoint skipped as expected because this machine currently uses Command Line Tools rather than full Xcode.

Latest continuation recheck also passed the explicit Swift smoke and WebDAV interop entry points:

```bash
swift run ReadCompatibilitySmokeTests
swift run ReadWebDAVInteropTests
.taskmaster/scripts/parity-regression.py
.taskmaster/scripts/android-artifact-intake-gate.py
.taskmaster/scripts/android-artifact-lock-dry-run-gate.py
.taskmaster/scripts/android-behavior-claim-block-gate.py
.taskmaster/scripts/android-post-lock-simulation-gate.py
.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py
```

Key outputs remain: `PASS all smoke tests`, `PASS WebDAV localhost interoperability`, `parity regression passed: 226 rows checked`, `android golden plan passed: cases=47, planned_rows=188`, `remaining blockers report passed: blockers=5`, and `checkpoint compatibility passed`.

Latest source/bookshelf alignment increment on 2026-07-07 added local coverage for Android-style source switch candidate actions: per-book score toggles update cumulative source scores, candidate source top/bottom ordering persists `customOrder`, and both scoring and ordering publish source trace rows. The same checkpoint also covers standalone search-result pages, Android-style row-level search add-state with source-scoped origin-menu add-state, truncated book-source JSON prefix recovery, and `@js:` chapter-list rules that return `{text, href}` arrays. This remains synthetic/local coverage and does not change Android behavior-parity claims.

Latest source-request compatibility increment on 2026-07-04 added local coverage for global `headers`, inline `header` arrays, phase `tocHeaders` arrays, `tocEncoding` overriding global charset, and global/phase/inline `contentType` rendering to `Content-Type`. `swift run ReadCompatibilitySmokeTests`, fixture safety, parity regression, Android golden plan, and behavior evidence backlog checks passed after refreshing `docs/release/behavior-evidence-backlog.json`.

Latest source-list compatibility increment on 2026-07-04 added `SourceListRuleEvaluator`, HTML/text response fallback in `SourcePipeline`, and smoke coverage for HTML CSS/XPath list selectors in search, TOC, and explore/discover normalization. The parity matrix validation notes and behavior evidence backlog were refreshed, but `Behavior Compatible` remains `0/226` until locked Android outputs and external evidence are collected.

Latest JavaScript rule compatibility increment on 2026-07-04 made the JavaScriptCore Android shim seed scripts with `RuleContext.templateVariables` and persist changed JS `put/get` variables back into `RuleContext`, so a later source rule can read values written by an earlier `js:`/`@js:` rule. `javascript-shim.seed.json` now covers that cross-rule persistence; this remains synthetic coverage and does not change Android behavior-parity claims.

Latest JSONPath rule compatibility increment on 2026-07-04 added simple filter selectors for truthy fields, string equality/inequality, and numeric comparisons, including bracket-key paths inside filters such as `$.items[?(@['kind']!='comic')].title`. `parser-subset.seed.json` and direct smoke coverage were updated; this remains synthetic coverage and does not change Android behavior-parity claims.

Latest JSONPath union compatibility increment on 2026-07-04 added index/key union selectors and dot-plus-bracket key selectors, including `$.items[0,2].title`, `$['meta-data']['display.title','quote\\'value']`, and `$.nested['sections'][1].name`. `parser-subset.seed.json` and direct smoke coverage were updated; this remains synthetic coverage and does not change Android behavior-parity claims.

Latest source golden fidelity increment on 2026-07-04 made `SourceGoldenOutputRunner` include normalized search-result `bookURL` values and updated `source-search.seed.json` to cover `kind` plus detail-link extraction, so Android golden collection can compare search result links instead of only title/author labels. This remains synthetic fixture coverage and does not change Android behavior-parity claims.

Latest diff-report contract increment on 2026-07-04 added the explicit `body` diff kind required by the PRD for正文/净化差异, moved replace/purify golden diffs to that kind, and kept legacy `text` diff reports decodable for older saved outputs.

Latest TTS request compatibility increment on 2026-07-04 added local coverage for TTS `headers` arrays, `header`/`headers` string parsing, and `{name,value}` header array entries. `swift run ReadCompatibilitySmokeTests` passed after updating synthetic TTS fixtures and golden expected requests; Android behavior parity remains unclaimed until locked Android outputs exist.

Latest replace/purify compatibility increment on 2026-07-04 added local coverage for `scopes` alias parsing, trim-tolerant scope matching, and merged `excludeScope` plus `excludeScopes` guards in both direct smoke tests and the planned `replace-scope.seed.json` golden fixture. This remains synthetic evidence only.

Latest Android artifact intake increment on 2026-07-04 added APK/ZIP container validation with a required root `AndroidManifest.xml`, machine-readable container metadata in checklist output, and gate coverage for malformed APK rejection. Discovery was refreshed the same day and still found no API-discovered GitHub APK or buildable official source baseline; the baseline was then locked through the reviewed historical maintainer-owned APK path below.

Latest Android baseline increment on 2026-07-04 locked the reviewed historical maintainer-owned APK as the Android behavior baseline because the current `gedoor/legado` GitHub Releases API exposes no APK. The current lock records SHA-256 `87c27df3602c94f8c527253ba647919602da62e7bfaaa10b2ce65897e38c3d6e`; Android behavior parity remains unclaimed until golden outputs are collected from this locked APK and verified.

Latest Android golden bundle increment on 2026-07-04 made exported bundles and registered manifest cases artifact-bound and expected-output-bound: `android-golden-bundle.json`, `android-golden-collection-contract.json`, `android-golden-collector-manifest.json`, and each registered manifest case now carry `lockedBaseline`/`artifactSha256` plus `androidExpectedSha256`; the audit, complete, gate, and dry-run paths reject bundles or registered cases whose baseline metadata or expected-output hash does not match the current locked APK fixture set.

Latest external evidence packet increment on 2026-07-04 made `.taskmaster/scripts/external-evidence-packet.py --check` validate the included Android golden bundle shape: `47` cases, `188` rows, locked-baseline SHA match, per-case expected-output hash checks, and an initial missing-output audit for all cases, alongside skipped Android APK preflight/WebDAV/iOS evidence examples.

Latest Android device APK preflight increment on 2026-07-04 added `.taskmaster/scripts/android-device-apk-preflight.py`, `.taskmaster/scripts/android-device-apk-preflight-gate.py`, and `.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py`. The local gate uses fake adb to prove matching APKs pass and mismatched APKs are blocked; the evidence gate validates saved sanitized JSON reports and blocks mismatched SHA values or retained pulled APK paths. Real Android golden collection must run the preflight against `io.legado.app.release` or the chosen `READ_ANDROID_PACKAGE_NAME` before output collection.

Latest Android golden registration increment on 2026-07-04 added `.taskmaster/scripts/register-android-golden-bundle.py`. A completed bundle can now be audited and registered in one explicit `--register` command, while the default dry-run is covered by `.taskmaster/scripts/android-golden-collection-dry-run.py`.

Latest post-lock simulation increment on 2026-07-04 now exercises `register-android-golden-bundle.py --register` in temporary APK and source baseline workspaces, proving the batch registrar's actual manifest/output write path without mutating this repository.

Latest external evidence readiness increment on 2026-07-04 added `.taskmaster/scripts/promote-external-behavior-parity.py` for the 37 WebDAV/full-Xcode/release-gate backlog rows, taught `android-golden-gate.py` to accept those rows only when backed by `docs/release/external-behavior-evidence.json`, and added `.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py` to prove the full synthetic positive readiness path reaches `complete=true` without mutating repository evidence.
