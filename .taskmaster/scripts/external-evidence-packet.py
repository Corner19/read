#!/usr/bin/env python3
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
READINESS_PATH = ROOT / "docs/release/external-evidence-readiness.json"
BASELINE_EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
PLANNED_CASES_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
EXPORT_ANDROID_BUNDLE_SCRIPT = ROOT / ".taskmaster/scripts/export-android-golden-bundle.py"
AUDIT_ANDROID_BUNDLE_SCRIPT = ROOT / ".taskmaster/scripts/audit-android-golden-collection.py"
ANDROID_PREFLIGHT_EVIDENCE_GATE_SCRIPT = ROOT / ".taskmaster/scripts/android-device-apk-preflight-evidence-gate.py"

FIXED_TEMPLATE_TIME = "2026-07-04T00:00:00Z"
FORBIDDEN = re.compile(
    r"("
    r"(?:password|token|secret|cookie|authorization)\s*[:=]\s*[^<\s\"']+|"
    r"-----BEGIN [A-Z ]+PRIVATE KEY-----|"
    r"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"
    r")",
    re.IGNORECASE,
)


def fail(message):
    print(f"external evidence packet failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def write_text(path, text):
    path.write_text(text, encoding="utf-8")


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def run(args, env=None):
    result = subprocess.run(
        args,
        cwd=ROOT,
        text=True,
        capture_output=True,
        env=env or os.environ.copy(),
    )
    if result.returncode != 0:
        output = (result.stdout + result.stderr).strip()
        fail(f"command failed: {' '.join(args)}\n{output}")
    return result.stdout.strip()


def planned_summary():
    planned = read_json(PLANNED_CASES_PATH)
    cases = planned.get("cases", [])
    rows = sorted({row for case in cases for row in case.get("parityRows", [])})
    return {"cases": len(cases), "rows": len(rows)}


def locked_baseline_summary(evidence):
    artifact = evidence.get("officialArtifact", {})
    return {
        "artifactLocked": artifact.get("artifactLocked"),
        "artifactStatus": artifact.get("status"),
        "artifactType": artifact.get("artifactType"),
        "artifactSha256": artifact.get("sha256"),
        "apkUrl": artifact.get("apkUrl"),
        "localArtifactName": artifact.get("localArtifactName"),
    }


def manual_candidates(evidence):
    discovery = evidence.get("latestDiscovery", {})
    candidates = discovery.get("manualArtifactCandidates", [])
    lines = []
    for candidate in candidates:
        lines.append(
            f"- {candidate.get('channel')}: {candidate.get('href')} "
            f"({candidate.get('note', 'manual review required')})"
        )
    return "\n".join(lines) if lines else "- None recorded"


def skipped_webdav_evidence():
    return {
        "schemaVersion": 1,
        "status": "skipped",
        "checkedAt": FIXED_TEMPLATE_TIME,
        "providerName": "Template Provider",
        "endpoint": {
            "scheme": None,
            "hostHash": None,
            "pathHash": None,
        },
        "syntheticObject": {
            "pathHash": None,
            "byteCount": None,
            "sha256": None,
        },
        "operations": [],
        "missingEnv": [
            "READ_WEBDAV_BASE_URL",
            "READ_WEBDAV_USERNAME",
            "READ_WEBDAV_PASSWORD",
        ],
        "redaction": {
            "credentialsLogged": False,
            "fullURLLogged": False,
            "responseBodiesLogged": False,
        },
    }


def skipped_android_device_preflight_evidence():
    return {
        "schemaVersion": 1,
        "status": "skipped",
        "checkedAt": FIXED_TEMPLATE_TIME,
        "reason": "Template only. adb and Android evidence device were not supplied.",
        "missingExternalInputs": [
            "adb",
            "android-device",
        ],
    }


def skipped_ios_release_evidence():
    return {
        "schemaVersion": 1,
        "status": "skipped",
        "checkedAt": FIXED_TEMPLATE_TIME,
        "reason": "Template only. Full Xcode signing assets, devices, screenshots, and App Store Connect evidence have not been supplied.",
        "missingExternalInputs": [
            "full-xcode",
            "signing-assets",
            "device-qa",
            "screenshots",
            "app-store-connect",
            "testflight-upload",
        ],
    }


def readme_text(evidence, readiness, planned):
    status = readiness.get("status")
    ready = str(readiness.get("readyForExternalEvidenceCollection")).lower()
    baseline = locked_baseline_summary(evidence)
    return f"""# External Evidence Packet

Generated for the iOS Read compatibility project.

## Current Gate State

- External evidence readiness status: `{status}`.
- Ready for evidence collection: `{ready}`.
- Android artifact status: `{baseline['artifactStatus']}`.
- Android artifact locked: `{baseline['artifactLocked']}`.
- Android artifact type: `{baseline['artifactType']}`.
- Android artifact SHA-256/fingerprint: `{baseline['artifactSha256']}`.
- Planned Android golden cases: `{planned['cases']}`.
- Planned Android parity rows: `{planned['rows']}`.

This packet does not prove Android behavior parity. It is a collection aid for the release machine and Android baseline machine.

## Included Android Golden Bundle

This packet includes `android-golden-bundle/`, exported from the current repository state.

- The bundle is already bound to the locked Android baseline SHA above through `lockedBaseline`.
- The initial audit report is `android-golden-bundle/audit-report.initial.json` and should be `incomplete` with missing outputs before Android execution.
- Run `android-golden-collection.example.sh` from the repository root to re-audit the bundle, fill outputs on the Android evidence machine, and continue with registration.

## Manual Android Artifact Leads

{manual_candidates(evidence)}

## Required Sequence

1. Confirm the locked Android APK/source baseline SHA above matches the Android evidence device/emulator. For APK baselines, run the device APK preflight before collecting outputs and validate the sanitized preflight evidence JSON.
2. Run `android-golden-collection.example.sh` and use `android-golden-bundle/android-golden-collector-worksheet.md` on the Android evidence machine.
3. Register Android outputs, run `.taskmaster/scripts/android-golden-complete-gate.py --mark-verified`, then promote Android-golden rows with `.taskmaster/scripts/promote-android-behavior-parity.py --all-verified --enable-policy`.
4. Run WebDAV provider QA with a disposable provider account.
5. Run full Xcode/signing/device/screenshot/App Store/TestFlight QA.
6. Promote the remaining external-evidence rows with `.taskmaster/scripts/promote-external-behavior-parity.py --all-external`.
7. Run `verify-external-evidence.example.sh` after replacing local evidence paths.

## Safety

- Do not commit APK files, credentials, raw screenshots, archives, provider URLs, cookies, tokens, or real account data.
- Keep provider and iOS release evidence files under `docs/release/*.local.json`.
- Keep `Behavior Compatible = No` and avoid `Equivalent` until artifact-bound Android golden outputs are verified.
- Promote non-Android-golden rows only through `promote-external-behavior-parity.py` after WebDAV/iOS/release evidence gates pass.
"""


def android_artifact_script():
    return """#!/usr/bin/env bash
set -euo pipefail

# The current repository already has a locked Android baseline.
# Use this only if replacing it with a newer approved APK/source candidate.
# Replace every <placeholder> before running and keep the APK outside this repository.
.taskmaster/scripts/android-artifact-intake-checklist.py \\
  --apk-path /path/outside/repo/legado.apk \\
  --apk-url "<approved-source-url-from-baseline-evidence>" \\
  --expected-sha256 "<reviewed-local-sha256>" \\
  --evidence-note "Downloaded from the approved source on YYYY-MM-DD; SHA-256 captured locally."
"""


def android_golden_collection_script():
    return """#!/usr/bin/env bash
set -euo pipefail

# This packet includes a locked-baseline-bound Android golden bundle.
# Do not add real book sources, copyrighted text, cookies, tokens, or account data.
PACKET_DIR="$(cd "$(dirname "$0")" && pwd)"
READ_ANDROID_GOLDEN_BUNDLE_DIR="${READ_ANDROID_GOLDEN_BUNDLE_DIR:-$PACKET_DIR/android-golden-bundle}"
READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH="${READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH:-$PWD/docs/release/android-device-apk-preflight.local.json}"
mkdir -p "$(dirname "$READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH")"

.taskmaster/scripts/android-device-apk-preflight.py \\
  --package-name "${READ_ANDROID_PACKAGE_NAME:-io.legado.app.release}" \\
  --json > "$READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH"

.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py \\
  --evidence-path "$READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH"

.taskmaster/scripts/android-golden-collection-dry-run.py

.taskmaster/scripts/audit-android-golden-collection.py \\
  --bundle-dir "$READ_ANDROID_GOLDEN_BUNDLE_DIR" \\
  --allow-missing \\
  --report-path "$READ_ANDROID_GOLDEN_BUNDLE_DIR/audit-report.initial.json"

echo "Fill outputs using: $READ_ANDROID_GOLDEN_BUNDLE_DIR/android-golden-collector-worksheet.md"
echo "After outputs are complete, audit without --allow-missing and run:"
echo ".taskmaster/scripts/register-android-golden-bundle.py --bundle-dir '$READ_ANDROID_GOLDEN_BUNDLE_DIR' --register"
"""


def webdav_script():
    return """#!/usr/bin/env bash
set -euo pipefail

# Replace every <placeholder> before running.
# Use a disposable provider account or a dedicated empty folder.
READ_WEBDAV_BASE_URL="<provider-base-url>" \\
READ_WEBDAV_USERNAME="<provider-test-user>" \\
READ_WEBDAV_PASSWORD="<provider-app-password>" \\
READ_WEBDAV_PROVIDER_NAME="<provider-name>" \\
READ_WEBDAV_EVIDENCE_PATH="$PWD/docs/release/webdav-provider-evidence.local.json" \\
.taskmaster/scripts/webdav-provider-qa.sh

.taskmaster/scripts/webdav-provider-evidence-gate.py \\
  --evidence-path "$PWD/docs/release/webdav-provider-evidence.local.json"
"""


def verify_script():
    return """#!/usr/bin/env bash
set -euo pipefail

# Replace local evidence paths after the real provider and release-machine runs.
ANDROID_PREFLIGHT_EVIDENCE_PATH="${READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH:-$PWD/docs/release/android-device-apk-preflight.local.json}"
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py \\
  --evidence-path "$ANDROID_PREFLIGHT_EVIDENCE_PATH"

.taskmaster/scripts/promote-android-behavior-parity.py --all-verified --enable-policy

.taskmaster/scripts/promote-external-behavior-parity.py \\
  --all-external \\
  --webdav-evidence-path "$PWD/docs/release/webdav-provider-evidence.local.json" \\
  --ios-release-evidence-path "$PWD/docs/release/ios-release-evidence.local.json"

READ_WEBDAV_PROVIDER_EVIDENCE_PATH="$PWD/docs/release/webdav-provider-evidence.local.json" \\
READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH="$ANDROID_PREFLIGHT_EVIDENCE_PATH" \\
READ_IOS_RELEASE_EVIDENCE_PATH="$PWD/docs/release/ios-release-evidence.local.json" \\
.taskmaster/scripts/external-evidence-readiness-gate.py --require-complete
"""


def assert_packet_safe(output_dir):
    for path in output_dir.rglob("*"):
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8")
        match = FORBIDDEN.search(text)
        if match:
            fail(f"packet template contains secret-like text in {path.name}: {match.group(0)[:48]}")


def validate_android_bundle_in_packet(output_dir, evidence, planned):
    bundle_dir = output_dir / "android-golden-bundle"
    bundle = read_json(bundle_dir / "android-golden-bundle.json")
    report = read_json(bundle_dir / "audit-report.initial.json")
    baseline = locked_baseline_summary(evidence)

    if bundle.get("caseCount") != planned["cases"]:
        fail("packet Android bundle caseCount does not match planned cases")
    if len(bundle.get("plannedRows", [])) != planned["rows"]:
        fail("packet Android bundle plannedRows does not match planned rows")
    locked = bundle.get("lockedBaseline", {})
    if locked.get("artifactSha256") != baseline["artifactSha256"]:
        fail("packet Android bundle lockedBaseline SHA does not match baseline evidence")
    if locked.get("artifactType") != baseline["artifactType"]:
        fail("packet Android bundle lockedBaseline type does not match baseline evidence")

    summary = report.get("summary", {})
    if report.get("status") != "incomplete":
        fail("packet initial Android bundle audit should be incomplete before outputs are collected")
    if summary.get("missing") != planned["cases"]:
        fail("packet initial Android bundle audit should report every output as missing")
    if summary.get("outputsPresent") != 0:
        fail("packet initial Android bundle audit should not contain Android outputs")

    return {
        "cases": bundle.get("caseCount"),
        "rows": len(bundle.get("plannedRows", [])),
        "artifactSha256": locked.get("artifactSha256"),
        "missing": summary.get("missing"),
    }


def generate_packet(output_dir):
    output_dir.mkdir(parents=True, exist_ok=True)
    readiness = read_json(READINESS_PATH)
    evidence = read_json(BASELINE_EVIDENCE_PATH)
    planned = planned_summary()

    write_text(output_dir / "README.md", readme_text(evidence, readiness, planned))
    write_text(output_dir / "android-artifact-intake.example.sh", android_artifact_script())
    write_text(output_dir / "android-golden-collection.example.sh", android_golden_collection_script())
    write_text(output_dir / "webdav-provider-qa.example.sh", webdav_script())
    write_text(output_dir / "verify-external-evidence.example.sh", verify_script())
    write_json(output_dir / "android-device-apk-preflight.skipped.example.json", skipped_android_device_preflight_evidence())
    write_json(output_dir / "webdav-provider-evidence.skipped.example.json", skipped_webdav_evidence())
    write_json(output_dir / "ios-release-evidence.skipped.example.json", skipped_ios_release_evidence())

    android_bundle_dir = output_dir / "android-golden-bundle"
    run(
        [
            str(EXPORT_ANDROID_BUNDLE_SCRIPT),
            "--output-dir",
            str(android_bundle_dir),
            "--force",
        ]
    )
    run(
        [
            str(AUDIT_ANDROID_BUNDLE_SCRIPT),
            "--bundle-dir",
            str(android_bundle_dir),
            "--allow-missing",
            "--report-path",
            str(android_bundle_dir / "audit-report.initial.json"),
        ]
    )

    for script in [
        "android-artifact-intake.example.sh",
        "android-golden-collection.example.sh",
        "webdav-provider-qa.example.sh",
        "verify-external-evidence.example.sh",
    ]:
        (output_dir / script).chmod(0o755)

    assert_packet_safe(output_dir)
    bundle_summary = validate_android_bundle_in_packet(output_dir, evidence, planned)
    run(
        [
            str(ANDROID_PREFLIGHT_EVIDENCE_GATE_SCRIPT),
            "--evidence-path",
            str(output_dir / "android-device-apk-preflight.skipped.example.json"),
        ]
    )
    run(
        [
            str(ROOT / ".taskmaster/scripts/webdav-provider-evidence-gate.py"),
            "--evidence-path",
            str(output_dir / "webdav-provider-evidence.skipped.example.json"),
        ]
    )
    env = os.environ.copy()
    env["READ_IOS_RELEASE_EVIDENCE_PATH"] = str(output_dir / "ios-release-evidence.skipped.example.json")
    run([str(ROOT / ".taskmaster/scripts/ios-release-evidence-gate.py")], env=env)
    return output_dir, bundle_summary


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Generate a local external-evidence collection packet with command templates "
            "and skipped evidence examples that pass schema/redaction gates."
        )
    )
    parser.add_argument("--output-dir", help="Directory to write the packet. Created if missing.")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Generate a temporary packet and validate its skipped evidence examples.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    if args.check:
        with tempfile.TemporaryDirectory(prefix="read-external-evidence-packet-") as temp:
            output_dir, bundle = generate_packet(Path(temp))
            files = sorted(path.relative_to(output_dir).as_posix() for path in output_dir.rglob("*") if path.is_file())
            print(
                "external evidence packet passed: "
                f"files={len(files)}, android_cases={bundle['cases']}, "
                f"android_rows={bundle['rows']}, missing_outputs={bundle['missing']}, "
                "locked_baseline=ok, skipped_evidence=valid"
            )
        return

    if not args.output_dir:
        fail("--output-dir is required unless --check is used")
    output_dir, _ = generate_packet(Path(args.output_dir).expanduser().resolve())
    print(f"external evidence packet written: {output_dir}")


if __name__ == "__main__":
    main()
