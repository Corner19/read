#!/usr/bin/env bash
set -euo pipefail

python3 ~/.codex/skills/prd-taskmaster/script.py validate-prd --input .taskmaster/docs/prd.md >/dev/null
swift build >/dev/null
swift run ReadCompatibilitySmokeTests >/dev/null
.taskmaster/scripts/checkpoint-compatibility.sh >/dev/null
.taskmaster/scripts/parity-regression.py >/dev/null
.taskmaster/scripts/ios-app-scaffold-gate.sh >/dev/null

test -s docs/compliance/privacy-policy.md
test -s docs/compliance/disclaimer.md
test -s docs/compliance/copyright-contact.md
test -s docs/compliance/app-review-notes.md
test -s docs/compliance/third-party-notices.md
test -s docs/release/testflight-checklist.md
test -s docs/release/final-acceptance-audit.md
test -s docs/release/webdav-provider-qa.md
test -s docs/release/ios-release-qa.md
test -s docs/release/remaining-blockers.json
test -s docs/release/behavior-evidence-backlog.json
test -s docs/release/external-evidence-readiness.json
test -s docs/release/next-phase-handoff.md
test -s docs/compatibility/android-artifact-lock.md
test -s docs/compatibility/android-artifact-acquisition.md
test -s docs/compatibility/android-backup-inventory-audit.json
test -s docs/compatibility/android-settings-key-audit.json
test -s docs/compatibility/android-golden/manifest.json
test -s docs/compatibility/android-golden/planned-cases.json
test -s docs/compatibility/android-golden/README.md
test -s Apps/ReadIOS/project.yml
test -s Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj
test -x .taskmaster/scripts/android-baseline-gate.py
test -x .taskmaster/scripts/android-device-apk-preflight.py
test -x .taskmaster/scripts/android-device-apk-preflight-gate.py
test -x .taskmaster/scripts/android-device-apk-preflight-evidence-gate.py
test -x .taskmaster/scripts/android-artifact-acquisition-plan.py
test -x .taskmaster/scripts/android-artifact-evidence-gate.py
test -x .taskmaster/scripts/android-artifact-intake-checklist.py
test -x .taskmaster/scripts/android-artifact-intake-gate.py
test -x .taskmaster/scripts/android-artifact-lock-dry-run-gate.py
test -x .taskmaster/scripts/android-golden-gate.py
test -x .taskmaster/scripts/android-golden-plan.py
test -x .taskmaster/scripts/android-golden-collection-dry-run.py
test -x .taskmaster/scripts/behavior-evidence-backlog.py
test -x .taskmaster/scripts/android-behavior-claim-block-gate.py
test -x .taskmaster/scripts/android-post-lock-simulation-gate.py
test -x .taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py
test -x .taskmaster/scripts/audit-android-golden-collection.py
test -x .taskmaster/scripts/android-backup-inventory-audit.py
test -x .taskmaster/scripts/android-settings-audit.py
test -x .taskmaster/scripts/export-android-golden-bundle.py
test -x .taskmaster/scripts/fixture-safety-gate.py
test -x .taskmaster/scripts/parity-regression.py
test -x .taskmaster/scripts/taskmaster-status-gate.py
test -x .taskmaster/scripts/remaining-blockers-report.py
test -x .taskmaster/scripts/release-state-consistency-gate.py
test -x .taskmaster/scripts/external-evidence-readiness-gate.py
test -x .taskmaster/scripts/external-evidence-packet.py
test -x .taskmaster/scripts/generate-xcode-project.py
test -x .taskmaster/scripts/lock-android-artifact.py
test -x .taskmaster/scripts/register-android-golden-case.py
test -x .taskmaster/scripts/register-android-golden-bundle.py
test -x .taskmaster/scripts/promote-android-behavior-parity.py
test -x .taskmaster/scripts/promote-external-behavior-parity.py
test -x .taskmaster/scripts/xcode-app-build-gate.sh
test -x .taskmaster/scripts/webdav-provider-qa.sh
test -x .taskmaster/scripts/webdav-provider-evidence-gate.py
test -x .taskmaster/scripts/ios-release-evidence-gate.py
test -x .taskmaster/scripts/privacy-manifest-audit.py
test -x .taskmaster/scripts/third-party-compliance-audit.py
test -s .taskmaster/scripts/parity_matrix.py

.taskmaster/scripts/lock-android-artifact.py --help >/dev/null
.taskmaster/scripts/register-android-golden-case.py --help >/dev/null
.taskmaster/scripts/register-android-golden-bundle.py --help >/dev/null
.taskmaster/scripts/promote-android-behavior-parity.py --help >/dev/null
.taskmaster/scripts/android-artifact-acquisition-plan.py --help >/dev/null
.taskmaster/scripts/android-artifact-acquisition-plan.py --check >/dev/null
.taskmaster/scripts/android-artifact-evidence-gate.py --help >/dev/null
.taskmaster/scripts/android-artifact-evidence-gate.py >/dev/null
.taskmaster/scripts/android-device-apk-preflight.py --help >/dev/null
.taskmaster/scripts/android-device-apk-preflight-gate.py >/dev/null
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py --self-test >/dev/null
.taskmaster/scripts/android-artifact-intake-checklist.py --help >/dev/null
.taskmaster/scripts/android-artifact-intake-gate.py >/dev/null
.taskmaster/scripts/android-artifact-lock-dry-run-gate.py --help >/dev/null
.taskmaster/scripts/android-artifact-lock-dry-run-gate.py >/dev/null
.taskmaster/scripts/android-golden-plan.py >/dev/null
.taskmaster/scripts/android-golden-collection-dry-run.py --help >/dev/null
.taskmaster/scripts/android-golden-collection-dry-run.py >/dev/null
.taskmaster/scripts/behavior-evidence-backlog.py --check >/dev/null
.taskmaster/scripts/android-behavior-claim-block-gate.py --help >/dev/null
.taskmaster/scripts/android-behavior-claim-block-gate.py >/dev/null
.taskmaster/scripts/android-post-lock-simulation-gate.py --help >/dev/null
.taskmaster/scripts/android-post-lock-simulation-gate.py >/dev/null
.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py --help >/dev/null
.taskmaster/scripts/audit-android-golden-collection.py --help >/dev/null
.taskmaster/scripts/android-backup-inventory-audit.py >/dev/null
.taskmaster/scripts/android-settings-audit.py >/dev/null
.taskmaster/scripts/fixture-safety-gate.py --help >/dev/null
.taskmaster/scripts/fixture-safety-gate.py >/dev/null
.taskmaster/scripts/taskmaster-status-gate.py --help >/dev/null
.taskmaster/scripts/taskmaster-status-gate.py >/dev/null
.taskmaster/scripts/remaining-blockers-report.py --help >/dev/null
.taskmaster/scripts/remaining-blockers-report.py --check >/dev/null
.taskmaster/scripts/release-state-consistency-gate.py >/dev/null
.taskmaster/scripts/external-evidence-readiness-gate.py --help >/dev/null
.taskmaster/scripts/external-evidence-readiness-gate.py --check >/dev/null
.taskmaster/scripts/external-evidence-packet.py --help >/dev/null
.taskmaster/scripts/external-evidence-packet.py --check >/dev/null
.taskmaster/scripts/promote-external-behavior-parity.py --help >/dev/null
.taskmaster/scripts/export-android-golden-bundle.py --help >/dev/null
.taskmaster/scripts/generate-xcode-project.py --check >/dev/null
.taskmaster/scripts/android-golden-gate.py >/dev/null
.taskmaster/scripts/xcode-app-build-gate.sh >/dev/null
env -u READ_WEBDAV_BASE_URL -u READ_WEBDAV_USERNAME -u READ_WEBDAV_PASSWORD \
  .taskmaster/scripts/webdav-provider-qa.sh >/dev/null
.taskmaster/scripts/webdav-provider-evidence-gate.py >/dev/null
.taskmaster/scripts/ios-release-evidence-gate.py >/dev/null
.taskmaster/scripts/privacy-manifest-audit.py >/dev/null
.taskmaster/scripts/third-party-compliance-audit.py >/dev/null

if rg -n -P "https?://(?!(?:[^/\\s]+\\.)?example\\.invalid\\b)" Sources/ReadCompatibilitySmokeTests >/tmp/read-release-url-scan.txt; then
  cat /tmp/read-release-url-scan.txt >&2
  printf 'release gate failed: non-example fixture URL found\n' >&2
  exit 1
fi

if rg -n "fatalError\\(" Sources/ReadIOSApp Apps/ReadIOS/ReadIOSApp Sources/ReadAppShell >/tmp/read-release-fatal-scan.txt; then
  cat /tmp/read-release-fatal-scan.txt >&2
  printf 'release gate failed: app launch path must not use fatalError\n' >&2
  exit 1
fi

if rg -n "seedDemoData:\\s*true|seedDemoDataOnLaunch:\\s*true" Sources/ReadIOSApp Apps/ReadIOS/ReadIOSApp Sources/ReadAppShell >/tmp/read-release-demo-seed-scan.txt; then
  cat /tmp/read-release-demo-seed-scan.txt >&2
  printf 'release gate failed: production app launch path must not seed synthetic demo data\n' >&2
  exit 1
fi

if rg -n "demoDocument|synthetic reader preview" Sources/ReadIOSApp Apps/ReadIOS/ReadIOSApp Sources/ReadAppShell >/tmp/read-release-reader-demo-scan.txt; then
  cat /tmp/read-release-reader-demo-scan.txt >&2
  printf 'release gate failed: production reader path must not display built-in demo text\n' >&2
  exit 1
fi

if rg -n "demoTrace|Synthetic app shell trace" Sources/ReadIOSApp Apps/ReadIOS/ReadIOSApp Sources/ReadAppShell >/tmp/read-release-trace-demo-scan.txt; then
  cat /tmp/read-release-trace-demo-scan.txt >&2
  printf 'release gate failed: production diagnostics path must not display built-in demo trace data\n' >&2
  exit 1
fi

if rg -n "SubscriptionPreviewSamples|Synthetic RSS|Synthetic Atom|Synthetic JSON Feed|subscription\\.example\\.invalid|Synthetic TXT TOC Preview" Sources/ReadUI Sources/ReadIOSApp Apps/ReadIOS/ReadIOSApp >/tmp/read-release-ui-synthetic-scan.txt; then
  cat /tmp/read-release-ui-synthetic-scan.txt >&2
  printf 'release gate failed: production UI must not ship built-in synthetic preview feeds or text samples\n' >&2
  exit 1
fi

if rg -n "support@example\\.invalid" Sources Apps docs/compliance docs/release/ios-release-qa.md .taskmaster/scripts >/tmp/read-release-support-placeholder-scan.txt; then
  cat /tmp/read-release-support-placeholder-scan.txt >&2
  printf 'release gate failed: release support contact must not use a placeholder email\n' >&2
  exit 1
fi

printf 'testflight readiness gate passed\n'
