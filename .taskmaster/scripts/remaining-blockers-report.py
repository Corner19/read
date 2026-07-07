#!/usr/bin/env python3
import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

from parity_matrix import parse_matrix_rows

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
PLAN_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
REPORT_PATH = ROOT / "docs/release/remaining-blockers.json"


def fail(message):
    print(f"remaining blockers report failed: {message}", file=sys.stderr)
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


def parity_summary():
    rows = parse_matrix_rows(MATRIX_PATH, fail)
    total = len(rows)
    format_yes = sum(1 for row in rows if row[4] == "Yes")
    behavior_yes = sum(1 for row in rows if row[5] == "Yes")
    round_trip_yes = sum(1 for row in rows if row[6] == "Yes")
    equivalent = sum(1 for row in rows if row[3] == "Equivalent")
    implemented = sum(1 for row in rows if row[3] == "Implemented")
    return {
        "totalRows": total,
        "implementedRows": implemented,
        "equivalentRows": equivalent,
        "formatCompatibleRows": format_yes,
        "behaviorCompatibleRows": behavior_yes,
        "roundTripCompatibleRows": round_trip_yes,
    }


def planned_case_summary():
    plan = read_json(PLAN_PATH)
    cases = plan.get("cases", [])
    if not isinstance(cases, list):
        fail("planned-cases cases must be an array")
    planned_rows = sorted({row for case in cases for row in case.get("parityRows", [])})
    return {
        "status": plan.get("status"),
        "plannedCases": len(cases),
        "plannedRows": len(planned_rows),
    }


def manifest_summary():
    manifest = read_json(MANIFEST_PATH)
    cases = manifest.get("cases", [])
    if not isinstance(cases, list):
        fail("Android golden manifest cases must be an array")
    registered_rows = sorted({row for case in cases for row in case.get("parityRows", [])})
    baseline = manifest.get("baseline", {})
    return {
        "status": manifest.get("status"),
        "registeredCases": len(cases),
        "registeredRows": len(registered_rows),
        "artifactSha256": baseline.get("artifactSha256"),
        "artifactType": baseline.get("artifactType"),
    }


def executable_script(relative_path):
    path = ROOT / relative_path
    return path.is_file() and os.access(path, os.X_OK)


def gate_status(relative_path):
    path = ROOT / relative_path
    result = subprocess.run([str(path)], cwd=ROOT, text=True, capture_output=True)
    return {
        "passed": result.returncode == 0,
        "output": (result.stdout + result.stderr).strip(),
    }


def local_readiness_summary():
    scripts = {
        "artifactAcquisitionPlan": ".taskmaster/scripts/android-artifact-acquisition-plan.py",
        "artifactIntakeChecklist": ".taskmaster/scripts/android-artifact-intake-checklist.py",
        "artifactIntakeGate": ".taskmaster/scripts/android-artifact-intake-gate.py",
        "artifactLockDryRunGate": ".taskmaster/scripts/android-artifact-lock-dry-run-gate.py",
        "deviceApkPreflight": ".taskmaster/scripts/android-device-apk-preflight.py",
        "deviceApkPreflightGate": ".taskmaster/scripts/android-device-apk-preflight-gate.py",
        "deviceApkPreflightEvidenceGate": ".taskmaster/scripts/android-device-apk-preflight-evidence-gate.py",
        "goldenCollectionDryRun": ".taskmaster/scripts/android-golden-collection-dry-run.py",
        "behaviorEvidenceBacklog": ".taskmaster/scripts/behavior-evidence-backlog.py",
        "postLockSimulationGate": ".taskmaster/scripts/android-post-lock-simulation-gate.py",
        "externalReadinessCompleteSimulationGate": ".taskmaster/scripts/external-evidence-readiness-complete-simulation-gate.py",
        "webDAVProviderQA": ".taskmaster/scripts/webdav-provider-qa.sh",
        "webDAVProviderEvidenceGate": ".taskmaster/scripts/webdav-provider-evidence-gate.py",
        "iosReleaseEvidenceGate": ".taskmaster/scripts/ios-release-evidence-gate.py",
        "externalEvidenceReadinessGate": ".taskmaster/scripts/external-evidence-readiness-gate.py",
        "externalEvidencePacket": ".taskmaster/scripts/external-evidence-packet.py",
        "goldenBundleRegister": ".taskmaster/scripts/register-android-golden-bundle.py",
        "externalBehaviorPromoter": ".taskmaster/scripts/promote-external-behavior-parity.py",
    }
    summary = {
        key: {
            "script": relative_path,
            "executable": executable_script(relative_path),
        }
        for key, relative_path in scripts.items()
    }
    summary["goldenCollectionContract"] = {
        "bundlePath": "android-golden-collection-contract.json",
        "generatedBy": ".taskmaster/scripts/export-android-golden-bundle.py",
        "checkedBy": ".taskmaster/scripts/audit-android-golden-collection.py",
        "requiredByDryRun": True,
    }
    return summary


def add_blocker(blockers, blocker_id, severity, title, evidence, required_action, gates):
    blockers.append(
        {
            "id": blocker_id,
            "severity": severity,
            "title": title,
            "evidence": evidence,
            "requiredAction": required_action,
            "gates": gates,
        }
    )


def build_report():
    evidence = read_json(EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    policy = evidence.get("policy", {})
    manifest = manifest_summary()
    plan = planned_case_summary()
    parity = parity_summary()
    local_readiness = local_readiness_summary()

    artifact_locked = artifact.get("artifactLocked") is True
    apk_preflight_required = artifact.get("artifactType") == "apk"
    if manifest["status"] == "Golden Outputs Verified":
        complete_gate = gate_status(".taskmaster/scripts/android-golden-complete-gate.py")
    else:
        complete_gate = {"passed": False, "output": None}
    golden_verified = manifest["status"] == "Golden Outputs Verified" and complete_gate["passed"]
    all_rows_behavior_verified = (
        parity["behaviorCompatibleRows"] == parity["totalRows"]
        and parity["equivalentRows"] == parity["totalRows"]
        and parity["totalRows"] > 0
    )

    blockers = []
    if not artifact_locked:
        discovery = evidence.get("latestDiscovery", {})
        add_blocker(
            blockers,
            "android-artifact-baseline-unlocked",
            "critical",
            "Android behavior baseline is not locked",
            {
                "artifactStatus": artifact.get("status"),
                "releaseEvidence": artifact.get("releaseEvidence"),
                "artifactLocked": artifact.get("artifactLocked"),
                "manualArtifactCandidates": len(discovery.get("manualArtifactCandidates", [])),
                "intakeChecklistReady": local_readiness["artifactIntakeChecklist"]["executable"],
                "intakeGateReady": local_readiness["artifactIntakeGate"]["executable"],
                "lockDryRunGateReady": local_readiness["artifactLockDryRunGate"]["executable"],
                "postLockSimulationReady": local_readiness["postLockSimulationGate"]["executable"],
            },
            (
                "Run android-artifact-intake-checklist.py for the approved local "
                "APK/source candidate, then lock an official APK or authoritative "
                "source baseline with .taskmaster/scripts/lock-android-artifact.py."
            ),
            [
                ".taskmaster/scripts/android-baseline-gate.py",
                ".taskmaster/scripts/android-artifact-evidence-gate.py",
                ".taskmaster/scripts/android-artifact-intake-checklist.py",
            ],
        )

    if not golden_verified:
        add_blocker(
            blockers,
            "android-golden-outputs-unverified",
            "critical",
            "Android golden outputs are not verified",
            {
                "manifestStatus": manifest["status"],
                "registeredCases": manifest["registeredCases"],
                "plannedCases": plan["plannedCases"],
                "registeredRows": manifest["registeredRows"],
                "plannedRows": plan["plannedRows"],
                "completeGatePassed": complete_gate["passed"],
                "completeGateOutput": complete_gate["output"],
            },
            (
                "Generate outputs from the locked Android baseline, register them "
                "with register-android-golden-bundle.py --register, then pass "
                "android-golden-complete-gate.py --mark-verified."
            ),
            [
                ".taskmaster/scripts/android-golden-plan.py",
                ".taskmaster/scripts/register-android-golden-bundle.py",
                ".taskmaster/scripts/android-golden-complete-gate.py",
            ],
        )

    if apk_preflight_required:
        add_blocker(
            blockers,
            "android-device-apk-preflight-evidence-missing",
            "critical",
            "Android evidence device APK preflight evidence is not supplied",
            {
                "artifactType": artifact.get("artifactType"),
                "artifactSha256": artifact.get("sha256"),
                "packageNameDefault": "io.legado.app.release",
                "preflightGateReady": local_readiness["deviceApkPreflight"]["executable"],
                "evidenceGateReady": local_readiness["deviceApkPreflightEvidenceGate"]["executable"],
                "externalReadinessCheck": "android-device-apk-preflight-evidence",
            },
            (
                "Run android-device-apk-preflight.py --json on the Android evidence "
                "device before output collection, save the sanitized JSON evidence, "
                "and validate it with android-device-apk-preflight-evidence-gate.py."
            ),
            [
                ".taskmaster/scripts/android-device-apk-preflight.py",
                ".taskmaster/scripts/android-device-apk-preflight-evidence-gate.py",
                ".taskmaster/scripts/external-evidence-readiness-gate.py --require-complete",
            ],
        )

    if not all_rows_behavior_verified:
        add_blocker(
            blockers,
            "parity-matrix-behavior-not-complete",
            "critical",
            "Parity matrix cannot claim complete Android behavior equivalence",
            {
                "totalRows": parity["totalRows"],
                "behaviorCompatibleRows": parity["behaviorCompatibleRows"],
                "equivalentRows": parity["equivalentRows"],
            },
            (
                "Promote Android-golden rows only after verified Android outputs, "
                "then promote WebDAV/full-Xcode/release-gate rows only after their "
                "external evidence gates pass, until every required parity row can "
                "honestly be marked Behavior Compatible = Yes / Equivalent."
            ),
            [
                ".taskmaster/scripts/promote-android-behavior-parity.py",
                ".taskmaster/scripts/promote-external-behavior-parity.py",
                ".taskmaster/scripts/parity-regression.py",
            ],
        )

    add_blocker(
        blockers,
        "full-xcode-signing-and-device-qa",
        "high",
        "Full iOS release validation still requires external Apple tooling",
        {
            "xcodeProject": "Apps/ReadIOS/ReadIOS.xcodeproj",
            "currentGate": ".taskmaster/scripts/xcode-app-build-gate.sh skips on Command Line Tools-only machines unless READ_REQUIRE_FULL_XCODE=1 is set.",
            "evidenceGate": ".taskmaster/scripts/ios-release-evidence-gate.py accepts sanitized full-Xcode/device/TestFlight evidence through READ_IOS_RELEASE_EVIDENCE_PATH.",
            "releaseEvidenceDoc": "docs/release/ios-release-qa.md",
        },
        (
            "Run the Xcode build gate on a full Xcode machine with signing assets, "
            "then complete device QA, screenshots, App Store Connect metadata, "
            "and TestFlight upload checks."
        ),
        [
            ".taskmaster/scripts/xcode-app-build-gate.sh",
            ".taskmaster/scripts/ios-release-evidence-gate.py",
            ".taskmaster/scripts/testflight-gate.sh",
        ],
    )

    add_blocker(
        blockers,
        "external-webdav-provider-qa",
        "medium",
        "External WebDAV provider interoperability is opt-in evidence",
        {
            "localInterop": "swift run ReadWebDAVInteropTests",
            "externalGate": ".taskmaster/scripts/webdav-provider-qa.sh skips until READ_WEBDAV_* credentials are supplied.",
            "sanitizedEvidence": "READ_WEBDAV_EVIDENCE_PATH writes provider status, hashes, operation names, and redaction flags without credentials or full URLs.",
            "evidenceFileGate": ".taskmaster/scripts/webdav-provider-evidence-gate.py --evidence-path validates sanitized real provider evidence files.",
            "evidenceGateReady": local_readiness["webDAVProviderEvidenceGate"]["executable"],
        },
        (
            "Run webdav-provider-qa.sh with READ_WEBDAV_EVIDENCE_PATH against "
            "a disposable real provider account, then validate the sanitized "
            "evidence file with webdav-provider-evidence-gate.py --evidence-path "
            "before claiming provider-specific interoperability."
        ),
        [
            "swift run ReadWebDAVInteropTests",
            ".taskmaster/scripts/webdav-provider-qa.sh",
            ".taskmaster/scripts/webdav-provider-evidence-gate.py",
        ],
    )

    can_claim_android_parity = artifact_locked and golden_verified and all_rows_behavior_verified
    return {
        "schemaVersion": 1,
        "asOf": evidence.get("checkedAt"),
        "summary": {
            "canClaimCompleteAndroidBehaviorParity": can_claim_android_parity,
            "androidArtifactLocked": artifact_locked,
            "androidDeviceApkPreflightEvidenceRequired": apk_preflight_required,
            "androidDeviceApkPreflightEvidencePassed": False,
            "androidGoldenOutputsVerified": golden_verified,
            "policyAllowsBehaviorCompatible": policy.get("allowBehaviorCompatible"),
            "policyAllowsEquivalentStatus": policy.get("allowEquivalentStatus"),
            **parity,
            **{
                "plannedAndroidGoldenCases": plan["plannedCases"],
                "plannedAndroidGoldenRows": plan["plannedRows"],
                "registeredAndroidGoldenCases": manifest["registeredCases"],
                "registeredAndroidGoldenRows": manifest["registeredRows"],
                "androidGoldenManifestStatus": manifest["status"],
            },
        },
        "activeBlockers": blockers,
        "localReadiness": local_readiness,
        "postLockSequence": [
            "Run discover-android-baseline.py to refresh official evidence.",
            "Run android-artifact-intake-checklist.py against the approved local APK/source candidate.",
            "Lock an APK/source baseline with lock-android-artifact.py.",
            "For APK baselines, run android-device-apk-preflight.py --json on the Android evidence device and validate the saved evidence before collection.",
            "Export the collection bundle with export-android-golden-bundle.py.",
            "Use android-golden-collection-contract.json as the Android-side output shape and safety contract.",
            "Generate Android outputs from the locked baseline.",
            "Audit the output bundle with audit-android-golden-collection.py.",
            "Register every output with register-android-golden-bundle.py --register, or register individual outputs with register-android-golden-case.py.",
            "Run android-golden-complete-gate.py --mark-verified.",
            "Promote verified rows with promote-android-behavior-parity.py.",
            "Promote externally evidenced rows with promote-external-behavior-parity.py after WebDAV/iOS/release evidence gates pass.",
            "Run checkpoint-compatibility.sh and testflight-gate.sh.",
        ],
    }


def parse_args():
    parser = argparse.ArgumentParser(
        description="Build or verify the machine-readable report of remaining implementation blockers."
    )
    parser.add_argument("--write", action="store_true", help=f"Write {REPORT_PATH.relative_to(ROOT)}.")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Fail when the committed report does not match the current repository state.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    report = build_report()
    output = canonical_json(report)

    if args.write:
        REPORT_PATH.write_text(output, encoding="utf-8")
        print(f"remaining blockers report written: {REPORT_PATH.relative_to(ROOT)}")
        return

    if args.check:
        try:
            existing = REPORT_PATH.read_text(encoding="utf-8")
        except FileNotFoundError:
            fail(f"missing report {REPORT_PATH.relative_to(ROOT)}; run remaining-blockers-report.py --write")
        if existing != output:
            fail(f"stale report {REPORT_PATH.relative_to(ROOT)}; run remaining-blockers-report.py --write")
        print(f"remaining blockers report passed: blockers={len(report['activeBlockers'])}")
        return

    print(output, end="")


if __name__ == "__main__":
    main()
