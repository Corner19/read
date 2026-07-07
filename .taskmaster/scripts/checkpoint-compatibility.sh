#!/usr/bin/env bash
set -euo pipefail

python3 ~/.codex/skills/prd-taskmaster/script.py validate-prd --input .taskmaster/docs/prd.md >/dev/null
swift build --disable-index-store
swift run --disable-index-store ReadCompatibilitySmokeTests
swift run --disable-index-store ReadWebDAVInteropTests
.taskmaster/scripts/webdav-provider-evidence-gate.py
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
.taskmaster/scripts/behavior-evidence-backlog.py --check
.taskmaster/scripts/android-behavior-claim-block-gate.py
.taskmaster/scripts/android-post-lock-simulation-gate.py
.taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py
.taskmaster/scripts/android-settings-audit.py
.taskmaster/scripts/android-backup-inventory-audit.py
.taskmaster/scripts/fixture-safety-gate.py
bundle_dir="$(mktemp -d)"
trap 'rm -rf "$bundle_dir"' EXIT
.taskmaster/scripts/export-android-golden-bundle.py --output-dir "$bundle_dir" >/dev/null
.taskmaster/scripts/audit-android-golden-collection.py --bundle-dir "$bundle_dir" --allow-missing >/dev/null
.taskmaster/scripts/parity-regression.py
.taskmaster/scripts/xcode-app-build-gate.sh
.taskmaster/scripts/taskmaster-status-gate.py
.taskmaster/scripts/remaining-blockers-report.py --check
.taskmaster/scripts/release-state-consistency-gate.py
taskmaster list --format json >/dev/null

printf 'checkpoint compatibility passed\n'
