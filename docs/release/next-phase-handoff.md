# Next Phase Handoff

Date: 2026-07-04

## Current Position

The PRD execution and local compatibility-core milestone are closed for this phase.

Current evidence:

- TaskMaster status gate reports `57/57 done`.
- PRD validation reports `57/57 EXCELLENT`.
- Swift package build, smoke tests, local WebDAV interop, compatibility checkpoint, parity regression, and TestFlight readiness gate pass in this environment.
- External WebDAV provider QA can now write sanitized evidence JSON and validate a real-provider evidence file with `.taskmaster/scripts/webdav-provider-evidence-gate.py --evidence-path`, but no real provider account evidence has been supplied.
- iOS release QA can now accept sanitized full-Xcode/signing/device/screenshot/App Store Connect/TestFlight evidence through `READ_IOS_RELEASE_EVIDENCE_PATH`, but no real release-machine evidence has been supplied.
- Parity matrix has `219` implemented rows.
- `Format Compatible`: `219/219`.
- `Round-trip Compatible`: `86/219`.
- `Behavior Compatible`: `0/219`.
- Android golden plan contains `47` planned cases covering `182` parity rows.
- Behavior evidence backlog tracks all `219` parity rows; current summary is `182` rows with planned Android golden coverage, `37` rows awaiting external/manual evidence from WebDAV provider QA, full Xcode/device QA, or release gates, and `0` rows without a behavior-evidence plan.
- External evidence readiness is aggregated in `docs/release/external-evidence-readiness.json`; current status is `incomplete`, but `readyForExternalEvidenceCollection` is `true`, so the next phase can collect real Android APK preflight, Android golden, WebDAV, and iOS release evidence without adding new gate infrastructure first.
- Release-state consistency is checked by `.taskmaster/scripts/release-state-consistency-gate.py`, so readiness incomplete items and `remaining-blockers.json` must move together.
- External evidence packet generation is available through `.taskmaster/scripts/external-evidence-packet.py`, so release/Android evidence machines can start from a local `android-golden-bundle/` already bound to the locked APK SHA, command templates, and schema-valid skipped examples instead of copying JSON by hand.
- Android artifact baseline is locked to the reviewed historical maintainer-owned APK `legado_app_3.22.022719.apk`, SHA-256 `916200c40378598441e2fa3a72c1c91baf120455a8f633c48477d860136692b4`.
- Android golden manifest status is `Awaiting Android Golden Outputs`.
- Official download-page manual artifact candidates are recorded in `docs/compatibility/android-baseline-evidence.json`; current usable acquisition leads are GitHub Releases page, Coolapk, and Beta 蓝奏云. Google Play is recorded separately as an unavailable official lead because the official download page marks it as unavailable. These leads are not locked evidence.
- Android artifact intake checklist now validates a local APK/source candidate, rejects APK files stored inside this repository, rejects malformed APK/ZIP containers without root `AndroidManifest.xml`, checks reviewed checksums, and prints the exact lock/golden follow-up commands without mutating evidence.
- Android golden collection dry-run verifies the exported 47-case bundle, locked-baseline SHA binding, machine-readable collection contract, Android-side collector manifest, per-fixture SHA-256 integrity, per-`androidExpected` canonical JSON SHA-256 integrity, synthetic output placeholders, pre-registration audit, audit report generation for complete/incomplete/mismatch states, and registration command count without registering Android outputs.
- Android golden bundle registration now has `.taskmaster/scripts/register-android-golden-bundle.py`, which audits a completed bundle and then registers every case through the existing single-case registrar when `--register` is supplied.
- Android behavior claim block gate verifies that registering incomplete/mismatched Android golden outputs, marking golden outputs verified, and promoting parity rows are blocked while Android golden outputs remain unverified.
- Android post-lock simulation gate exercises the positive APK/source lock, bulk bundle registration, complete, and parity-promotion update paths in temporary workspaces without mutating this repository.
- External behavior promotion now has `.taskmaster/scripts/promote-external-behavior-parity.py`, which promotes only the 37 WebDAV/full-Xcode/release-gate backlog rows after Android golden rows have been promoted and the relevant external evidence gates pass.
- External evidence readiness complete simulation now has `.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py`, proving the aggregate `external-evidence-readiness-gate.py --require-complete` path can pass in a temporary synthetic evidence workspace without mutating repository evidence.
- Android device APK preflight verifies that the connected Android evidence device has the locked APK installed before collection; local coverage uses fake adb to prove match/mismatch paths, and the evidence gate validates the saved sanitized JSON report without requiring a real device.

This phase proves a synthetic, testable iOS compatibility foundation. It does not prove full Android behavior equivalence or App Store/TestFlight upload readiness.

## Last Closeout Verification

Closeout was rechecked on 2026-07-04 with the project gates below:

- `python3 ~/.codex/skills/prd-taskmaster/script.py validate-prd --input .taskmaster/docs/prd.md`: `57/57 EXCELLENT`, no warnings.
- `.taskmaster/scripts/taskmaster-status-gate.py`: `57/57 done`.
- `.taskmaster/scripts/remaining-blockers-report.py --check`: `blockers=5`.
- `.taskmaster/scripts/privacy-manifest-audit.py`: passed; first-party release sources currently require no `NSPrivacyAccessedAPITypes` declarations.
- `.taskmaster/scripts/third-party-compliance-audit.py`: passed; SwiftPM dependency notices and dependency privacy manifests are covered.
- `.taskmaster/scripts/ios-app-scaffold-gate.sh`: passed.
- `.taskmaster/scripts/generate-xcode-project.py --check`: generated Xcode project is up to date.
- `.taskmaster/scripts/checkpoint-compatibility.sh`: passed, including Swift build, smoke tests, local WebDAV interop, Android baseline/golden guard gates, Android artifact intake gate, fixture safety, parity regression, and checkpoint compatibility.
- `.taskmaster/scripts/testflight-gate.sh`: passed in the current local environment.

Additional continuation recheck on 2026-07-04 also passed `swift run ReadCompatibilitySmokeTests`, `swift run ReadWebDAVInteropTests`, `.taskmaster/scripts/parity-regression.py`, `.taskmaster/scripts/android-artifact-intake-gate.py`, `.taskmaster/scripts/android-artifact-lock-dry-run-gate.py`, `.taskmaster/scripts/android-behavior-claim-block-gate.py`, `.taskmaster/scripts/android-post-lock-simulation-gate.py`, `.taskmaster/scripts/checkpoint-compatibility.sh`, and `.taskmaster/scripts/testflight-gate.sh`.

Latest source-request continuation on 2026-07-04 expanded local request-rendering coverage for global `headers`, inline `header` arrays, phase-specific `*Headers` arrays, phase-specific `*Encoding`/`*Charset` overrides, and global/phase/inline `contentType` rendering to `Content-Type`. This remains synthetic coverage only; `Behavior Compatible` stays `0/219` until locked Android outputs are collected and promoted.

Latest source-list continuation on 2026-07-04 added local support for HTML CSS/XPath list selectors in search, TOC, and explore/discover normalization. The implementation preserves HTML/text responses as strings, then converts selected HTML list nodes to `outerHTML` fragments before running per-item field rules, so Android-style HTML book sources are less likely to fail at the response-decoding or list-rule step. This remains synthetic coverage only.

Latest JavaScript rule continuation on 2026-07-04 made the JavaScriptCore Android shim seed scripts with template/stored rule variables and persist changed JS `put/get` variables back into `RuleContext`, so later source rules can read values written by earlier JS rules. `javascript-shim.seed.json` covers this cross-rule persistence; Android behavior parity remains unclaimed until locked Android outputs exist.

Latest JSONPath rule continuation on 2026-07-04 added simple filter selector support for truthy fields, string equality/inequality, and numeric comparisons, including nested bracket-key paths inside filters. `parser-subset.seed.json` now covers examples like `$.items[?(@.kind=='book')].title`, `$.items[?(@['kind']!='comic')].title`, and `$.items[?(@.rank>=2)].title`; Android behavior parity remains unclaimed until locked Android outputs exist.

Latest JSONPath union continuation on 2026-07-04 added index/key union selectors and dot-plus-bracket key selectors. `parser-subset.seed.json` now covers examples like `$.items[0,2].title`, `$['meta-data']['display.title','quote\\'value']`, and `$.nested['sections'][1].name`; Android behavior parity remains unclaimed until locked Android outputs exist.

Latest source golden fidelity continuation on 2026-07-04 made search golden output include normalized `bookURL` values and expanded `source-search.seed.json` with `kind` plus detail-link extraction. The next Android golden collection should now compare search result detail links in addition to title/author fields.

Latest diff-report contract continuation on 2026-07-04 added explicit `body` diffs for正文/净化 golden mismatches while preserving legacy `text` diff decoding. Next-phase Android output audit should expect replace/purify differences to be categorized as `body`.

Latest TTS request continuation on 2026-07-04 expanded local request-rendering coverage for `headers` arrays and `header`/`headers` string or `{name,value}` array entries. This remains synthetic coverage only and does not change Android golden status.

Latest replace/purify continuation on 2026-07-04 expanded local scope coverage for the `scopes` alias, trim-tolerant scope matching, and merged `excludeScope` plus `excludeScopes` guards. This remains synthetic coverage only and is still queued for Android golden verification through `replace-scope.seed`.

Latest Android artifact intake continuation on 2026-07-04 refreshed official discovery and confirmed there is still no API-discovered `gedoor/legado` GitHub Releases APK or buildable official source baseline. The intake checklist and gate now require real APK candidates to be valid APK/ZIP containers with a root `AndroidManifest.xml`.

Latest Android baseline continuation on 2026-07-04 discovered the maintainer-owned historical `gedoor/release` APK candidates, validated `legado_app_3.22.022719.apk` locally, and locked it as the baseline with SHA-256 `916200c40378598441e2fa3a72c1c91baf120455a8f633c48477d860136692b4`. This does not prove behavior parity; it only unblocks Android golden output collection.

Latest Android device APK preflight increment on 2026-07-04 added `.taskmaster/scripts/android-device-apk-preflight.py`, `.taskmaster/scripts/android-device-apk-preflight-gate.py`, and `.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py`. The real Android evidence machine should run the preflight against `READ_ANDROID_PACKAGE_NAME` before executing fixtures, save the JSON report under `docs/release/*.local.json`, and validate it before output collection.

Latest Android golden registration increment on 2026-07-04 added `.taskmaster/scripts/register-android-golden-bundle.py`; after a completed bundle audit, run it with `--register` to register all 47 cases through the existing single-case validation path.

Latest Android golden evidence-integrity continuation on 2026-07-04 made registered `manifest.json` cases retain `androidExpectedSha256`, and both `android-golden-gate.py` and `android-golden-complete-gate.py` now recompute it from the fixture before allowing verification or promotion.

Latest post-lock simulation increment on 2026-07-04 moved the temporary positive-path registration step to `register-android-golden-bundle.py --register`, so the actual bulk registrar write path is now covered for both synthetic APK and source baselines.

Latest external evidence readiness increment on 2026-07-04 added the missing promotion path for the 37 non-Android-golden rows and a complete-readiness positive simulation. The real release path still needs actual Android APK preflight, Android golden, WebDAV provider, and iOS release evidence before those rows can be promoted.

Note: `python3 ~/.codex/skills/prd-taskmaster/script.py preflight` may report `task_count=0` because it does not read this repository's current TaskMaster CLI task source. Treat `.taskmaster/scripts/taskmaster-status-gate.py` as the authoritative local task status gate for this project.

## Keep These Documents

These files are the handoff spine for the next phase:

- `.taskmaster/docs/prd.md`
- `docs/release/phase-closeout-2026-07-04.md`
- `docs/release/current-execution-summary.md`
- `docs/release/final-acceptance-audit.md`
- `docs/release/remaining-blockers.json`
- `docs/release/behavior-evidence-backlog.json`
- `docs/release/external-evidence-readiness.json`
- `docs/release/external-behavior-evidence.json` after real external behavior evidence promotion creates it
- `docs/release/external-evidence-packet.md`
- `docs/release/testflight-checklist.md`
- `docs/release/webdav-provider-qa.md`
- `docs/release/ios-release-qa.md`
- `docs/compatibility/parity-matrix.md`
- `docs/compatibility/android-baseline.md`
- `docs/compatibility/android-baseline-evidence.json`
- `docs/compatibility/android-artifact-lock.md`
- `docs/compatibility/android-artifact-acquisition.md`
- `docs/compatibility/android-golden/manifest.json`
- `docs/compatibility/android-golden/planned-cases.json`
- `docs/compatibility/android-golden/README.md`
- `docs/compatibility/schema-audit.md`
- `docs/compatibility/android-settings-key-audit.json`
- `docs/compatibility/android-backup-inventory-audit.json`

Do not delete the synthetic fixtures under `Sources/ReadCompatibilitySmokeTests/Fixtures`; the golden plan and compatibility gates depend on them.

## Next Phase Objective

Move from synthetic compatibility evidence to artifact-bound Android behavior evidence.

The next phase should not start by adding more UI. It should collect Android-generated golden outputs from the locked baseline for the existing fixture set. Only after that should rows move from `Implemented` to `Equivalent`.

## Required Sequence

1. Optional: refresh Android baseline discovery before collection:

   ```bash
   .taskmaster/scripts/discover-android-baseline.py
   ```

   If a newer official APK/source baseline is approved, re-run the intake/lock workflow and recollect golden outputs for that new SHA before promoting parity rows. Otherwise continue with the currently locked APK baseline.

2. Verify the acquisition and lock state:

   ```bash
   .taskmaster/scripts/android-artifact-acquisition-plan.py --check
   .taskmaster/scripts/android-artifact-evidence-gate.py
   .taskmaster/scripts/android-golden-gate.py
   ```

   On the Android evidence machine, also verify that the connected device/emulator has the locked APK installed:

   ```bash
   .taskmaster/scripts/android-device-apk-preflight.py \
     --package-name "${READ_ANDROID_PACKAGE_NAME:-io.legado.app.release}" \
     --json > "$PWD/docs/release/android-device-apk-preflight.local.json"

   .taskmaster/scripts/android-device-apk-preflight-evidence-gate.py \
     --evidence-path "$PWD/docs/release/android-device-apk-preflight.local.json"
   ```

3. Export the golden collection bundle:

   ```bash
   bundle_dir="$(mktemp -d)"
   .taskmaster/scripts/export-android-golden-bundle.py --output-dir "$bundle_dir"
   ```

   Before running a real Android collection pass, verify the mechanical bundle path locally:

   ```bash
   .taskmaster/scripts/android-golden-collection-dry-run.py
   ```

   The exported bundle includes `lockedBaseline` in `android-golden-bundle.json`, `android-golden-collection-contract.json`, and `android-golden-collector-manifest.json`; the Android-side collector should treat that SHA as the required APK/source baseline identity.
   The bundle also includes the output shape, safety, fixture integrity, `androidExpectedSha256`, and per-case execution contract.
   The exported bundle also includes `android-golden-collector-worksheet.md`, a human checklist for tracking every Android-side output file while keeping the manifest as the machine-readable source of truth.

4. Run the exported fixture set against the locked Android baseline and write Android output files.

5. Audit the collected output bundle:

   ```bash
   .taskmaster/scripts/audit-android-golden-collection.py \
     --bundle-dir "$bundle_dir" \
     --report-path "$bundle_dir/audit-report.json"
   ```

6. Register every Android output:

   ```bash
   .taskmaster/scripts/register-android-golden-bundle.py \
     --bundle-dir "$bundle_dir" \
     --register
   ```

7. Verify complete Android golden coverage:

   ```bash
   .taskmaster/scripts/android-golden-complete-gate.py --mark-verified
   ```

8. Promote only Android-golden verified parity rows:

   ```bash
   .taskmaster/scripts/promote-android-behavior-parity.py --all-verified --enable-policy
   ```

9. Promote only externally evidenced parity rows after WebDAV/iOS/release evidence is available:

   ```bash
   .taskmaster/scripts/promote-external-behavior-parity.py \
     --all-external \
     --webdav-evidence-path "$webdav_evidence" \
     --ios-release-evidence-path "$ios_release_evidence"
   ```

   This writes `docs/release/external-behavior-evidence.json` and promotes only the 37 backlog rows whose evidence bucket is external. The default release-gate command is `.taskmaster/scripts/testflight-gate.sh`.

10. Re-run local and release gates:

   ```bash
   .taskmaster/scripts/checkpoint-compatibility.sh
   .taskmaster/scripts/testflight-gate.sh
   ```

11. On the release machine, require complete aggregate external evidence:

   ```bash
   READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH="$android_preflight_evidence" \
   READ_WEBDAV_PROVIDER_EVIDENCE_PATH="$webdav_evidence" \
   READ_IOS_RELEASE_EVIDENCE_PATH="$ios_release_evidence" \
   .taskmaster/scripts/external-evidence-readiness-gate.py --require-complete
   ```

## Gate Commands For Resuming Work

Use this command set before and after significant next-phase edits:

```bash
python3 ~/.codex/skills/prd-taskmaster/script.py validate-prd --input .taskmaster/docs/prd.md
swift build
swift run ReadCompatibilitySmokeTests
swift run ReadWebDAVInteropTests
.taskmaster/scripts/webdav-provider-evidence-gate.py
.taskmaster/scripts/ios-release-evidence-gate.py
.taskmaster/scripts/android-baseline-gate.py
.taskmaster/scripts/android-artifact-evidence-gate.py
.taskmaster/scripts/android-device-apk-preflight-gate.py
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py --self-test
.taskmaster/scripts/android-artifact-acquisition-plan.py --check
.taskmaster/scripts/android-artifact-intake-gate.py
.taskmaster/scripts/android-artifact-lock-dry-run-gate.py
.taskmaster/scripts/android-golden-gate.py
.taskmaster/scripts/android-golden-plan.py
.taskmaster/scripts/android-golden-collection-dry-run.py
.taskmaster/scripts/register-android-golden-bundle.py --help
.taskmaster/scripts/promote-external-behavior-parity.py --help
.taskmaster/scripts/behavior-evidence-backlog.py --check
.taskmaster/scripts/external-evidence-readiness-gate.py --check
.taskmaster/scripts/external-evidence-packet.py --check
.taskmaster/scripts/privacy-manifest-audit.py
.taskmaster/scripts/third-party-compliance-audit.py
.taskmaster/scripts/android-behavior-claim-block-gate.py
.taskmaster/scripts/android-post-lock-simulation-gate.py
.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py
.taskmaster/scripts/fixture-safety-gate.py
.taskmaster/scripts/taskmaster-status-gate.py
.taskmaster/scripts/remaining-blockers-report.py --check
.taskmaster/scripts/release-state-consistency-gate.py
.taskmaster/scripts/parity-regression.py
.taskmaster/scripts/checkpoint-compatibility.sh
.taskmaster/scripts/testflight-gate.sh
```

On a release machine after Android APK preflight, Android golden, WebDAV provider, and full Xcode/TestFlight evidence has been supplied, run the stricter aggregate gate:

```bash
READ_WEBDAV_PROVIDER_EVIDENCE_PATH=/path/to/webdav-provider-evidence.json \
READ_IOS_RELEASE_EVIDENCE_PATH=/path/to/ios-release-evidence.json \
.taskmaster/scripts/external-evidence-readiness-gate.py --require-complete
```

To generate a local collection packet for the external-evidence machine:

```bash
.taskmaster/scripts/external-evidence-packet.py \
  --output-dir "$PWD/docs/release/external-evidence-packet.local"
```

## Non-Negotiable Constraints

- Do not bundle real book sources, copyrighted book text, account cookies, API tokens, passwords, paid-content bypasses, DRM bypasses, or captcha-bypass logic.
- Keep fixture URLs under `example.invalid` unless a gate explicitly allows an external provider credential test.
- Keep `Behavior Compatible = No` and avoid `Equivalent` until Android outputs are generated from a locked baseline and verified.
- For the 37 external rows, keep `Behavior Compatible = No` until Android golden rows are verified first and `.taskmaster/scripts/promote-external-behavior-parity.py` validates the WebDAV/iOS/release evidence path.
- Keep `docs/release/remaining-blockers.json` updated with:

  ```bash
  .taskmaster/scripts/remaining-blockers-report.py --write
  ```

## Completion Definition For The Next Phase

The next phase can claim Android behavior parity only when all of the following are true:

- `docs/compatibility/android-baseline-evidence.json` has a locked APK/source baseline with SHA-256 or source-baseline fingerprint evidence.
- `docs/compatibility/android-golden/manifest.json` has status `Golden Outputs Verified`.
- Registered Android outputs cover the planned case set and match fixture `androidExpected` values.
- Parity rows are promoted only through `.taskmaster/scripts/promote-android-behavior-parity.py`.
- External-evidence rows are promoted only through `.taskmaster/scripts/promote-external-behavior-parity.py` after passed WebDAV and iOS release evidence exists.
- `.taskmaster/scripts/checkpoint-compatibility.sh` and `.taskmaster/scripts/testflight-gate.sh` pass after promotion.
- Full Xcode build, signing, device QA, screenshots, App Store metadata, and TestFlight upload checks pass on a full Xcode machine.
- A reviewed `READ_IOS_RELEASE_EVIDENCE_PATH` report passes `.taskmaster/scripts/ios-release-evidence-gate.py`.
