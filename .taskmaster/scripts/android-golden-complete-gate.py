#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
PLAN_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"

HEX64 = re.compile(r"[0-9a-f]{64}")


def fail(message):
    print(f"android golden complete gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_text(path):
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")


def read_json(path):
    try:
        return json.loads(read_text(path))
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_json(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def sha256_json_value(value):
    return hashlib.sha256(canonical_json(value).encode("utf-8")).hexdigest()


def android_output_value(document):
    if isinstance(document, dict) and "androidOutput" in document:
        return document["androidOutput"]
    return document


def sorted_rows(rows):
    if not isinstance(rows, list) or not rows:
        fail("parityRows must be a non-empty array")
    return sorted(set(rows))


def planned_cases():
    plan = read_json(PLAN_PATH)
    if plan.get("schemaVersion") != 1:
        fail("planned-cases schemaVersion must be 1")
    cases = plan.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("planned-cases must contain at least one case")

    by_id = {}
    for case in cases:
        case_id = case.get("id")
        if not isinstance(case_id, str) or not case_id:
            fail("planned case id must be a non-empty string")
        if case_id in by_id:
            fail(f"duplicate planned case id: {case_id}")
        by_id[case_id] = {
            "id": case_id,
            "kind": case.get("kind"),
            "fixturePath": case.get("fixturePath"),
            "plannedOutputPath": case.get("plannedOutputPath"),
            "parityRows": sorted_rows(case.get("parityRows")),
        }
    return by_id


def verify_case(case_id, planned, registered, artifact_sha):
    for field in ["kind", "fixturePath", "plannedOutputPath", "parityRows"]:
        if field == "plannedOutputPath":
            actual = registered.get("outputPath")
        else:
            actual = sorted_rows(registered.get(field)) if field == "parityRows" else registered.get(field)
        expected = planned[field]
        if actual != expected:
            fail(f"{case_id}: manifest {field} does not match planned-cases")

    if registered.get("artifactSha256") != artifact_sha:
        fail(f"{case_id}: artifactSha256 does not match locked Android artifact/source baseline")

    output_path = ROOT / registered["outputPath"]
    fixture_path = ROOT / registered["fixturePath"]
    if not output_path.is_file():
        fail(f"{case_id}: missing registered output file {registered['outputPath']}")
    if not fixture_path.is_file():
        fail(f"{case_id}: missing fixture file {registered['fixturePath']}")

    expected_sha = registered.get("sha256")
    if not isinstance(expected_sha, str) or not HEX64.fullmatch(expected_sha):
        fail(f"{case_id}: registered output sha256 must be a 64-character lowercase hex digest")
    actual_sha = sha256_file(output_path)
    if actual_sha != expected_sha:
        fail(f"{case_id}: output sha256 mismatch, expected {expected_sha}, actual {actual_sha}")

    fixture = read_json(fixture_path)
    if "androidExpected" not in fixture:
        fail(f"{case_id}: fixture does not contain androidExpected")
    expected_output_sha = registered.get("androidExpectedSha256")
    if not isinstance(expected_output_sha, str) or not HEX64.fullmatch(expected_output_sha):
        fail(f"{case_id}: androidExpectedSha256 must be a 64-character lowercase hex digest")
    actual_expected_output_sha = sha256_json_value(fixture["androidExpected"])
    if actual_expected_output_sha != expected_output_sha:
        fail(
            f"{case_id}: androidExpectedSha256 mismatch, "
            f"expected {expected_output_sha}, actual {actual_expected_output_sha}"
        )
    output_document = read_json(output_path)
    actual_output = android_output_value(output_document)
    if actual_output != fixture["androidExpected"]:
        fail(
            f"{case_id}: Android output does not match fixture androidExpected; "
            f"expected={canonical_json(fixture['androidExpected'])} actual={canonical_json(actual_output)}"
        )


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Verify that every planned Android golden case has been registered "
            "against the locked Android artifact/source baseline."
        )
    )
    parser.add_argument(
        "--mark-verified",
        action="store_true",
        help="After all checks pass, set manifest status to Golden Outputs Verified.",
    )
    parser.add_argument(
        "--generated-at",
        default=datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        help="Timestamp to write when --mark-verified is used.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    evidence = read_json(EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    artifact_sha = artifact.get("sha256")
    if artifact.get("artifactLocked") is not True:
        fail("Android artifact/source baseline must be locked before complete golden verification")
    if not isinstance(artifact_sha, str) or not HEX64.fullmatch(artifact_sha):
        fail("locked Android artifact/source baseline must have a 64-character sha256 or baseline fingerprint")

    manifest = read_json(MANIFEST_PATH)
    baseline = manifest.get("baseline", {})
    if baseline.get("repositoryHead") != evidence.get("officialRepository", {}).get("head"):
        fail("manifest baseline.repositoryHead does not match android baseline evidence")
    if baseline.get("artifactSha256") != artifact_sha:
        fail("manifest baseline.artifactSha256 does not match locked Android artifact/source baseline")
    if baseline.get("artifactType") != artifact.get("artifactType"):
        fail("manifest baseline.artifactType does not match locked Android artifact/source baseline")

    planned_by_id = planned_cases()
    registered_cases = manifest.get("cases")
    if not isinstance(registered_cases, list):
        fail("manifest cases must be an array")
    registered_by_id = {}
    for case in registered_cases:
        case_id = case.get("id")
        if case_id in registered_by_id:
            fail(f"duplicate registered Android golden case id: {case_id}")
        registered_by_id[case_id] = case

    missing = sorted(set(planned_by_id) - set(registered_by_id))
    extra = sorted(set(registered_by_id) - set(planned_by_id))
    if missing:
        fail(f"missing registered planned cases: {', '.join(missing)}")
    if extra:
        fail(f"registered cases are not in planned-cases: {', '.join(extra)}")

    for case_id, planned in planned_by_id.items():
        verify_case(case_id, planned, registered_by_id[case_id], artifact_sha)

    planned_rows = sorted({row_id for case in planned_by_id.values() for row_id in case["parityRows"]})
    if args.mark_verified:
        manifest["status"] = "Golden Outputs Verified"
        manifest["generatedAt"] = args.generated_at
        manifest["generator"] = manifest.get("generator") or "android-golden-complete-gate.py"
        write_json(MANIFEST_PATH, manifest)

    print(
        "android golden complete gate passed: "
        f"cases={len(planned_by_id)}, planned_rows={len(planned_rows)}, "
        f"status={manifest.get('status')}"
    )


if __name__ == "__main__":
    main()
