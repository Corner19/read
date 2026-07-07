#!/usr/bin/env python3
import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

from parity_matrix import parse_matrix_rows

ROOT = Path(__file__).resolve().parents[2]
BASELINE_EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
GOLDEN_MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
BEHAVIOR_BACKLOG_PATH = ROOT / "docs/release/behavior-evidence-backlog.json"
REPORT_PATH = ROOT / "docs/release/external-evidence-readiness.json"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
WEBDAV_EVIDENCE_ENV = "READ_WEBDAV_PROVIDER_EVIDENCE_PATH"
IOS_RELEASE_EVIDENCE_ENV = "READ_IOS_RELEASE_EVIDENCE_PATH"
ANDROID_PREFLIGHT_EVIDENCE_ENV = "READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH"


def fail(message):
    print(f"external evidence readiness gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def canonical_json(value):
    return json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"


def executable(relative_path):
    path = ROOT / relative_path
    return path.is_file() and os.access(path, os.X_OK)


def run_gate(args, env=None):
    result = subprocess.run(
        args,
        cwd=ROOT,
        text=True,
        capture_output=True,
        env=env or os.environ.copy(),
    )
    output = (result.stdout + result.stderr).strip()
    return result.returncode == 0, output


def path_status(path_value):
    if not path_value:
        return None
    return Path(path_value).expanduser().resolve()


def check_item(item_id, title, status, evidence, next_action, gate):
    return {
        "id": item_id,
        "title": title,
        "status": status,
        "evidence": evidence,
        "nextAction": next_action,
        "gate": gate,
    }


def parity_summary():
    rows = parse_matrix_rows(MATRIX_PATH, fail)
    total = len(rows)
    behavior_yes = sum(1 for row in rows if row[5] == "Yes")
    equivalent = sum(1 for row in rows if row[3] == "Equivalent")
    return {
        "totalRows": total,
        "behaviorCompatibleRows": behavior_yes,
        "equivalentRows": equivalent,
        "allBehaviorEquivalent": total > 0 and behavior_yes == total and equivalent == total,
    }


def validate_optional_webdav_evidence(evidence_path):
    if not evidence_path:
        return {
            "provided": False,
            "status": "missing",
            "gatePassed": False,
        }

    ok, output = run_gate(
        [
            str(ROOT / ".taskmaster/scripts/webdav-provider-evidence-gate.py"),
            "--evidence-path",
            str(evidence_path),
        ]
    )
    if not ok:
        fail(f"WebDAV provider evidence did not pass validation: {output}")
    evidence = read_json(evidence_path)
    return {
        "provided": True,
        "status": evidence.get("status"),
        "gatePassed": True,
    }


def validate_optional_android_preflight_evidence(evidence_path, artifact):
    if artifact.get("artifactType") != "apk":
        return {
            "provided": False,
            "status": "not-applicable",
            "gatePassed": True,
            "reason": "Locked Android baseline is not an APK.",
        }
    if not evidence_path:
        return {
            "provided": False,
            "status": "missing",
            "gatePassed": False,
        }

    ok, output = run_gate(
        [
            str(ROOT / ".taskmaster/scripts/android-device-apk-preflight-evidence-gate.py"),
            "--evidence-path",
            str(evidence_path),
        ]
    )
    if not ok:
        fail(f"Android device APK preflight evidence did not pass validation: {output}")
    evidence = read_json(evidence_path)
    return {
        "provided": True,
        "status": evidence.get("status"),
        "gatePassed": True,
    }


def validate_optional_ios_release_evidence(evidence_path):
    if not evidence_path:
        return {
            "provided": False,
            "status": "missing",
            "gatePassed": False,
        }

    env = os.environ.copy()
    env[IOS_RELEASE_EVIDENCE_ENV] = str(evidence_path)
    ok, output = run_gate([str(ROOT / ".taskmaster/scripts/ios-release-evidence-gate.py")], env=env)
    if not ok:
        fail(f"iOS release evidence did not pass validation: {output}")
    evidence = read_json(evidence_path)
    return {
        "provided": True,
        "status": evidence.get("status"),
        "gatePassed": True,
    }


def build_report(android_preflight_evidence_path=None, webdav_evidence_path=None, ios_release_evidence_path=None):
    baseline = read_json(BASELINE_EVIDENCE_PATH)
    manifest = read_json(GOLDEN_MANIFEST_PATH)
    backlog = read_json(BEHAVIOR_BACKLOG_PATH)
    parity = parity_summary()

    artifact = baseline.get("officialArtifact", {})
    backlog_summary = backlog.get("summary", {})
    android_preflight = validate_optional_android_preflight_evidence(android_preflight_evidence_path, artifact)
    webdav = validate_optional_webdav_evidence(webdav_evidence_path)
    ios_release = validate_optional_ios_release_evidence(ios_release_evidence_path)

    required_scripts = [
        ".taskmaster/scripts/android-artifact-evidence-gate.py",
        ".taskmaster/scripts/android-device-apk-preflight.py",
        ".taskmaster/scripts/android-device-apk-preflight-gate.py",
        ".taskmaster/scripts/android-device-apk-preflight-evidence-gate.py",
        ".taskmaster/scripts/android-golden-complete-gate.py",
        ".taskmaster/scripts/behavior-evidence-backlog.py",
        ".taskmaster/scripts/promote-external-behavior-parity.py",
        ".taskmaster/scripts/promote-android-behavior-parity.py",
        ".taskmaster/scripts/register-android-golden-bundle.py",
        ".taskmaster/scripts/webdav-provider-evidence-gate.py",
        ".taskmaster/scripts/ios-release-evidence-gate.py",
        ".taskmaster/scripts/checkpoint-compatibility.sh",
        ".taskmaster/scripts/testflight-gate.sh",
    ]
    missing_scripts = [script for script in required_scripts if not executable(script)]
    local_gates_ready = not missing_scripts
    behavior_plan_ready = backlog_summary.get("rowsStillNeedingBehaviorEvidencePlan") == 0
    artifact_locked = artifact.get("artifactLocked") is True and artifact.get("status") == "Locked"
    if manifest.get("status") == "Golden Outputs Verified":
        golden_complete_gate_passed, golden_complete_gate_output = run_gate(
            [str(ROOT / ".taskmaster/scripts/android-golden-complete-gate.py")]
        )
    else:
        golden_complete_gate_passed = False
        golden_complete_gate_output = None
    golden_verified = manifest.get("status") == "Golden Outputs Verified" and golden_complete_gate_passed
    android_preflight_complete = android_preflight.get("status") in {"passed", "not-applicable"}
    webdav_complete = webdav.get("status") == "passed"
    ios_release_complete = ios_release.get("status") == "passed"

    checks = [
        check_item(
            "local-gates-ready",
            "Local evidence gates are present and executable",
            "complete" if local_gates_ready else "incomplete",
            {"missingScripts": missing_scripts},
            "Restore or regenerate the missing gate scripts before collecting external evidence.",
            "test -x <gate-script>",
        ),
        check_item(
            "behavior-evidence-plan-ready",
            "Every parity row has a behavior evidence route",
            "complete" if behavior_plan_ready else "incomplete",
            {
                "totalRows": backlog_summary.get("totalRows"),
                "plannedAndroidGoldenRows": backlog_summary.get("plannedAndroidGoldenRows"),
                "rowsAwaitingExternalEvidence": backlog_summary.get("rowsAwaitingExternalEvidence"),
                "rowsStillNeedingBehaviorEvidencePlan": backlog_summary.get("rowsStillNeedingBehaviorEvidencePlan"),
            },
            "Add Android golden planned cases or a documented external evidence route for every uncovered row.",
            ".taskmaster/scripts/behavior-evidence-backlog.py --check",
        ),
        check_item(
            "android-artifact-locked",
            "Android APK/source baseline is locked",
            "complete" if artifact_locked else "incomplete",
            {
                "artifactLocked": artifact.get("artifactLocked"),
                "artifactStatus": artifact.get("status"),
                "artifactType": artifact.get("artifactType"),
                "hasSha256OrFingerprint": isinstance(artifact.get("sha256"), str),
            },
            "Lock an approved APK/source baseline with lock-android-artifact.py after local intake review.",
            ".taskmaster/scripts/android-artifact-evidence-gate.py",
        ),
        check_item(
            "android-golden-verified",
            "Android golden outputs are verified against the locked baseline",
            "complete" if golden_verified else "incomplete",
            {
                "manifestStatus": manifest.get("status"),
                "registeredCases": len(manifest.get("cases", [])) if isinstance(manifest.get("cases"), list) else None,
                "completeGatePassed": golden_complete_gate_passed,
                "completeGateOutput": golden_complete_gate_output,
            },
            "Collect Android outputs from the locked baseline, register them, then run android-golden-complete-gate.py --mark-verified.",
            ".taskmaster/scripts/android-golden-complete-gate.py --mark-verified",
        ),
        check_item(
            "android-device-apk-preflight-evidence",
            "Android evidence device APK preflight evidence is supplied and passed",
            "complete" if android_preflight_complete else "incomplete",
            android_preflight,
            "Run android-device-apk-preflight.py --json on the Android evidence device and validate the saved JSON with android-device-apk-preflight-evidence-gate.py.",
            ".taskmaster/scripts/android-device-apk-preflight-evidence-gate.py --evidence-path <android-device-apk-preflight.json>",
        ),
        check_item(
            "parity-behavior-promoted",
            "Parity matrix behavior rows are promoted only after verified evidence",
            "complete" if parity["allBehaviorEquivalent"] else "incomplete",
            parity,
            "Promote only verified rows with promote-android-behavior-parity.py after Android golden verification.",
            ".taskmaster/scripts/promote-android-behavior-parity.py",
        ),
        check_item(
            "webdav-provider-evidence",
            "External WebDAV provider evidence is supplied and passed",
            "complete" if webdav_complete else "incomplete",
            webdav,
            "Run WebDAV provider QA against a disposable provider account and pass the sanitized evidence path to this gate.",
            ".taskmaster/scripts/webdav-provider-evidence-gate.py --evidence-path <provider-evidence.json>",
        ),
        check_item(
            "ios-release-evidence",
            "Full Xcode/device/TestFlight release evidence is supplied and passed",
            "complete" if ios_release_complete else "incomplete",
            ios_release,
            "Run full Xcode build/signing/device/screenshot/App Store/TestFlight QA and provide READ_IOS_RELEASE_EVIDENCE_PATH.",
            ".taskmaster/scripts/ios-release-evidence-gate.py",
        ),
    ]

    complete = all(item["status"] == "complete" for item in checks)
    ready = local_gates_ready and behavior_plan_ready
    incomplete = [item["id"] for item in checks if item["status"] != "complete"]
    return {
        "schemaVersion": 1,
        "asOf": baseline.get("checkedAt"),
        "status": "complete" if complete else "incomplete",
        "readyForExternalEvidenceCollection": ready,
        "complete": complete,
        "summary": {
            "checks": len(checks),
            "completeChecks": len(checks) - len(incomplete),
            "incompleteChecks": len(incomplete),
            "incomplete": incomplete,
        },
        "inputs": {
            "androidDevicePreflightEvidenceProvided": android_preflight_evidence_path is not None,
            "webDAVProviderEvidenceProvided": webdav_evidence_path is not None,
            "iosReleaseEvidenceProvided": ios_release_evidence_path is not None,
        },
        "checks": checks,
    }


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Aggregate Android artifact, Android golden, behavior backlog, WebDAV provider, "
            "and iOS release evidence readiness into one release-machine gate."
        )
    )
    parser.add_argument("--write", action="store_true", help=f"Write {REPORT_PATH.relative_to(ROOT)}.")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Fail when the committed report is stale for the current no-external-evidence repository state.",
    )
    parser.add_argument(
        "--require-complete",
        action="store_true",
        help="Fail unless every external evidence check is complete.",
    )
    parser.add_argument(
        "--android-preflight-evidence-path",
        help=f"Sanitized Android device APK preflight evidence JSON. Env fallback: {ANDROID_PREFLIGHT_EVIDENCE_ENV}.",
    )
    parser.add_argument(
        "--webdav-evidence-path",
        help=f"Sanitized WebDAV provider evidence JSON. Env fallback: {WEBDAV_EVIDENCE_ENV}.",
    )
    parser.add_argument(
        "--ios-release-evidence-path",
        help=f"Sanitized iOS release evidence JSON. Env fallback: {IOS_RELEASE_EVIDENCE_ENV}.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    android_preflight_path = path_status(args.android_preflight_evidence_path or os.environ.get(ANDROID_PREFLIGHT_EVIDENCE_ENV))
    webdav_path = path_status(args.webdav_evidence_path or os.environ.get(WEBDAV_EVIDENCE_ENV))
    ios_path = path_status(args.ios_release_evidence_path or os.environ.get(IOS_RELEASE_EVIDENCE_ENV))
    report = build_report(android_preflight_path, webdav_path, ios_path)
    output = canonical_json(report)

    if args.write:
        REPORT_PATH.write_text(output, encoding="utf-8")
        print(f"external evidence readiness report written: {REPORT_PATH.relative_to(ROOT)}")
        return

    if args.check:
        expected = build_report(None, None, None)
        expected_output = canonical_json(expected)
        try:
            existing = REPORT_PATH.read_text(encoding="utf-8")
        except FileNotFoundError:
            fail(f"missing report {REPORT_PATH.relative_to(ROOT)}; run external-evidence-readiness-gate.py --write")
        if existing != expected_output:
            fail(f"stale report {REPORT_PATH.relative_to(ROOT)}; run external-evidence-readiness-gate.py --write")
        print(
            "external evidence readiness gate passed: "
            f"status={expected['status']}, ready={str(expected['readyForExternalEvidenceCollection']).lower()}, "
            f"incomplete={expected['summary']['incompleteChecks']}"
        )
        if args.require_complete and not expected["complete"]:
            fail("external evidence is incomplete")
        return

    print(output, end="")
    if args.require_complete and not report["complete"]:
        fail("external evidence is incomplete")


if __name__ == "__main__":
    main()
