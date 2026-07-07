#!/usr/bin/env python3
import argparse
import json
import sys
from pathlib import Path

from parity_matrix import parse_matrix_rows

ROOT = Path(__file__).resolve().parents[2]
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
PLAN_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
REPORT_PATH = ROOT / "docs/release/behavior-evidence-backlog.json"
EXTERNAL_EVIDENCE_BUCKETS = {
    "external-webdav-qa-needed",
    "full-xcode-device-qa-needed",
    "release-gate-evidence-needed",
}


def fail(message):
    print(f"behavior evidence backlog failed: {message}", file=sys.stderr)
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


def planned_case_index():
    plan = read_json(PLAN_PATH)
    cases = plan.get("cases")
    if not isinstance(cases, list):
        fail("planned-cases cases must be an array")

    by_row = {}
    for case in cases:
        case_id = case.get("id")
        if not isinstance(case_id, str) or not case_id:
            fail("planned case id must be a non-empty string")
        for row_id in case.get("parityRows", []):
            by_row.setdefault(row_id, []).append(case_id)
    return {row_id: sorted(case_ids) for row_id, case_ids in by_row.items()}


def registered_case_index():
    manifest = read_json(MANIFEST_PATH)
    cases = manifest.get("cases")
    if not isinstance(cases, list):
        fail("Android golden manifest cases must be an array")

    by_row = {}
    for case in cases:
        case_id = case.get("id")
        for row_id in case.get("parityRows", []):
            by_row.setdefault(row_id, []).append(case_id)
    return manifest.get("status"), {row_id: sorted(case_ids) for row_id, case_ids in by_row.items()}


def evidence_bucket(row_id, planned_cases, registered_cases):
    prefix = row_id.split("-", 1)[0]
    if registered_cases:
        return "android-golden-registered"
    if planned_cases:
        return "android-golden-planned"
    if prefix == "WEBDAV":
        return "external-webdav-qa-needed"
    if prefix in {"APP", "UI", "IPAD", "A11Y", "PERF"}:
        return "full-xcode-device-qa-needed"
    if prefix in {"REL"}:
        return "release-gate-evidence-needed"
    return "needs-behavior-evidence-plan"


def next_action(bucket):
    actions = {
        "android-golden-registered": "Wait for complete Android golden verification, then promote only through promote-android-behavior-parity.py.",
        "android-golden-planned": "Collect and register Android output from the locked baseline for the planned case id(s).",
        "external-webdav-qa-needed": "Run webdav-provider-qa.sh with READ_WEBDAV_EVIDENCE_PATH against a disposable provider account, then validate the sanitized evidence with webdav-provider-evidence-gate.py --evidence-path.",
        "full-xcode-device-qa-needed": "Run full Xcode/device QA, then validate sanitized release evidence with ios-release-evidence-gate.py through READ_IOS_RELEASE_EVIDENCE_PATH.",
        "release-gate-evidence-needed": "Keep release gates passing and bind any Android-behavior claim to locked artifact/golden evidence plus release evidence gates.",
        "needs-behavior-evidence-plan": "Add an Android golden planned case or document a stricter non-Android evidence route before claiming behavior parity.",
    }
    return actions[bucket]


def evidence_gate(bucket):
    gates = {
        "android-golden-registered": ".taskmaster/scripts/android-golden-complete-gate.py --mark-verified",
        "android-golden-planned": ".taskmaster/scripts/android-golden-plan.py",
        "external-webdav-qa-needed": ".taskmaster/scripts/webdav-provider-evidence-gate.py --evidence-path <provider-evidence.local.json>",
        "full-xcode-device-qa-needed": "READ_IOS_RELEASE_EVIDENCE_PATH=<ios-release-evidence.local.json> .taskmaster/scripts/ios-release-evidence-gate.py",
        "release-gate-evidence-needed": ".taskmaster/scripts/testflight-gate.sh",
        "needs-behavior-evidence-plan": None,
    }
    return gates[bucket]


def build_report():
    rows = parse_matrix_rows(MATRIX_PATH, fail)
    planned_by_row = planned_case_index()
    manifest_status, registered_by_row = registered_case_index()

    row_ids = {row[0] for row in rows}
    unknown_planned = sorted(set(planned_by_row) - row_ids)
    unknown_registered = sorted(set(registered_by_row) - row_ids)
    if unknown_planned:
        fail(f"planned Android golden rows missing from parity matrix: {', '.join(unknown_planned)}")
    if unknown_registered:
        fail(f"registered Android golden rows missing from parity matrix: {', '.join(unknown_registered)}")

    backlog_rows = []
    buckets = {}
    for row in rows:
        row_id, android_feature, ios_requirement, status, _, behavior, _, validation = row
        planned_cases = planned_by_row.get(row_id, [])
        registered_cases = registered_by_row.get(row_id, [])
        bucket = evidence_bucket(row_id, planned_cases, registered_cases)
        buckets[bucket] = buckets.get(bucket, 0) + 1
        backlog_rows.append(
            {
                "id": row_id,
                "androidFeature": android_feature,
                "iosRequirement": ios_requirement,
                "matrixStatus": status,
                "behaviorCompatible": behavior,
                "validation": validation,
                "evidenceBucket": bucket,
                "plannedAndroidGoldenCases": planned_cases,
                "registeredAndroidGoldenCases": registered_cases,
                "evidenceGate": evidence_gate(bucket),
                "nextAction": next_action(bucket),
            }
        )

    behavior_yes = [row for row in backlog_rows if row["behaviorCompatible"] == "Yes"]
    equivalent = [row for row in backlog_rows if row["matrixStatus"] == "Equivalent"]
    planned_rows = [row for row in backlog_rows if row["plannedAndroidGoldenCases"]]
    registered_rows = [row for row in backlog_rows if row["registeredAndroidGoldenCases"]]
    missing_plan_rows = [
        row for row in backlog_rows
        if row["evidenceBucket"] == "needs-behavior-evidence-plan"
    ]
    external_evidence_rows = [
        row for row in backlog_rows
        if row["evidenceBucket"] in EXTERNAL_EVIDENCE_BUCKETS
    ]

    return {
        "schemaVersion": 1,
        "sourceMatrix": MATRIX_PATH.relative_to(ROOT).as_posix(),
        "sourcePlannedCases": PLAN_PATH.relative_to(ROOT).as_posix(),
        "androidGoldenManifestStatus": manifest_status,
        "summary": {
            "totalRows": len(backlog_rows),
            "behaviorCompatibleRows": len(behavior_yes),
            "equivalentRows": len(equivalent),
            "plannedAndroidGoldenRows": len(planned_rows),
            "registeredAndroidGoldenRows": len(registered_rows),
            "rowsWithoutAndroidGoldenPlan": len(backlog_rows) - len(planned_rows),
            "rowsAwaitingExternalEvidence": len(external_evidence_rows),
            "rowsStillNeedingBehaviorEvidencePlan": len(missing_plan_rows),
            "buckets": dict(sorted(buckets.items())),
        },
        "rows": backlog_rows,
    }


def parse_args():
    parser = argparse.ArgumentParser(
        description="Generate or verify the per-row behavior evidence backlog from the parity matrix."
    )
    parser.add_argument("--write", action="store_true", help=f"Write {REPORT_PATH.relative_to(ROOT)}.")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Fail when the committed behavior evidence backlog is missing or stale.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    report = build_report()
    output = canonical_json(report)

    if args.write:
        REPORT_PATH.write_text(output, encoding="utf-8")
        print(f"behavior evidence backlog written: {REPORT_PATH.relative_to(ROOT)}")
        return

    if args.check:
        try:
            existing = REPORT_PATH.read_text(encoding="utf-8")
        except FileNotFoundError:
            fail(f"missing report {REPORT_PATH.relative_to(ROOT)}; run behavior-evidence-backlog.py --write")
        if existing != output:
            fail(f"stale report {REPORT_PATH.relative_to(ROOT)}; run behavior-evidence-backlog.py --write")
        print(
            "behavior evidence backlog passed: "
            f"rows={report['summary']['totalRows']}, "
            f"planned={report['summary']['plannedAndroidGoldenRows']}, "
            f"external={report['summary']['rowsAwaitingExternalEvidence']}, "
            f"needs_plan={report['summary']['rowsStillNeedingBehaviorEvidencePlan']}"
        )
        return

    print(output, end="")


if __name__ == "__main__":
    main()
