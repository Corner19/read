#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLAN_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
BASELINE_EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
GOLDEN_MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"

NON_EXAMPLE_URL = re.compile(r"https?://(?!(?:[^/\s]+\.)?example\.invalid\b)", re.IGNORECASE)
SECRET_VALUE_PATTERNS = re.compile(
    r"(bearer\s+[a-z0-9._-]+|(?:token|api[_-]?key|password)\s*[:=]\s*[^,\s}\]]+)",
    re.IGNORECASE,
)
REDACTED_VALUES = {"<redacted>", ""}
HEX64 = re.compile(r"[0-9a-f]{64}")


def fail(message):
    print(f"android golden collection audit failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_text(path):
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        fail(f"missing required file {path}")


def read_json(path):
    try:
        return json.loads(read_text(path))
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path}: {error}")


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def android_output_value(document):
    if isinstance(document, dict) and "androidOutput" in document:
        return document["androidOutput"]
    return document


def is_secret_key(key):
    normalized = key.lower()
    if normalized in {"cookie", "set-cookie", "authorization", "password"}:
        return True
    if normalized in {"api-key", "api_key", "x-api-key"}:
        return True
    if normalized.endswith("token") and not normalized.endswith("count"):
        return True
    return False


def validate_sanitized_value(value, path="$"):
    if isinstance(value, dict):
        for key, child in value.items():
            child_path = f"{path}.{key}"
            if is_secret_key(key):
                if isinstance(child, str) and child in REDACTED_VALUES:
                    continue
                fail(f"Android output contains an unredacted secret-like value at {child_path}")
            validate_sanitized_value(child, child_path)
        return

    if isinstance(value, list):
        for index, child in enumerate(value):
            validate_sanitized_value(child, f"{path}[{index}]")
        return

    if isinstance(value, str) and SECRET_VALUE_PATTERNS.search(value):
        fail(f"Android output contains a secret-like string at {path}")


def canonical_json(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def sha256_json_value(value):
    return hashlib.sha256(canonical_json(value).encode("utf-8")).hexdigest()


def json_diffs(expected, actual, path="$", limit=50):
    if expected == actual:
        return []
    if limit <= 0:
        return []

    if isinstance(expected, dict) and isinstance(actual, dict):
        diffs = []
        for key in sorted(set(expected) | set(actual)):
            child_path = f"{path}.{key}"
            if key not in expected:
                diffs.append({"path": child_path, "expected": "<missing>", "actual": canonical_json(actual[key])})
            elif key not in actual:
                diffs.append({"path": child_path, "expected": canonical_json(expected[key]), "actual": "<missing>"})
            else:
                diffs.extend(json_diffs(expected[key], actual[key], child_path, limit - len(diffs)))
            if len(diffs) >= limit:
                return diffs[:limit]
        return diffs

    if isinstance(expected, list) and isinstance(actual, list):
        diffs = []
        for index in range(max(len(expected), len(actual))):
            child_path = f"{path}[{index}]"
            if index >= len(expected):
                diffs.append({"path": child_path, "expected": "<missing>", "actual": canonical_json(actual[index])})
            elif index >= len(actual):
                diffs.append({"path": child_path, "expected": canonical_json(expected[index]), "actual": "<missing>"})
            else:
                diffs.extend(json_diffs(expected[index], actual[index], child_path, limit - len(diffs)))
            if len(diffs) >= limit:
                return diffs[:limit]
        return diffs

    return [{"path": path, "expected": canonical_json(expected), "actual": canonical_json(actual)}]


def write_report(path, report):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def planned_cases_by_id():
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
        by_id[case_id] = {
            "id": case_id,
            "kind": case.get("kind"),
            "repositoryFixturePath": case.get("fixturePath"),
            "plannedRepositoryOutputPath": case.get("plannedOutputPath"),
            "parityRows": sorted(set(case.get("parityRows", []))),
        }
    return by_id


def current_locked_baseline():
    evidence = read_json(BASELINE_EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    if artifact.get("artifactLocked") is not True or artifact.get("status") != "Locked":
        fail("Android artifact/source baseline must be locked before auditing a golden collection bundle")
    artifact_sha = artifact.get("sha256")
    if not isinstance(artifact_sha, str) or not HEX64.fullmatch(artifact_sha):
        fail("locked Android artifact/source baseline must have a valid 64-character SHA-256 or fingerprint")
    artifact_type = artifact.get("artifactType")
    if artifact_type not in {"apk", "source"}:
        fail("locked Android baseline artifactType must be apk or source")

    manifest = read_json(GOLDEN_MANIFEST_PATH)
    manifest_baseline = manifest.get("baseline", {})
    if manifest_baseline.get("artifactSha256") != artifact_sha:
        fail("Android golden manifest baseline.artifactSha256 does not match locked baseline evidence")
    if manifest_baseline.get("artifactType") != artifact_type:
        fail("Android golden manifest baseline.artifactType does not match locked baseline evidence")

    official_repo = evidence.get("officialRepository", {})
    baseline = {
        "artifactType": artifact_type,
        "artifactSha256": artifact_sha,
        "repositoryHead": official_repo.get("head"),
        "lockedAt": artifact.get("lockedAt"),
        "lockedBy": artifact.get("lockedBy"),
        "baselineEvidencePath": str(BASELINE_EVIDENCE_PATH.relative_to(ROOT)),
        "goldenManifestPath": str(GOLDEN_MANIFEST_PATH.relative_to(ROOT)),
    }
    if artifact_type == "apk":
        baseline.update(
            {
                "apkUrl": artifact.get("apkUrl"),
                "localArtifactName": artifact.get("localArtifactName"),
            }
        )
    else:
        baseline.update(
            {
                "sourceRepository": artifact.get("sourceRepository"),
                "sourceCommit": artifact.get("sourceCommit"),
                "sourceTag": artifact.get("sourceTag"),
                "sourceBuildInputs": artifact.get("sourceBuildInputs"),
            }
        )
    return baseline


def load_bundle(bundle_dir):
    manifest_path = bundle_dir / "android-golden-bundle.json"
    manifest = read_json(manifest_path)
    if manifest.get("schemaVersion") != 1:
        fail("bundle schemaVersion must be 1")

    cases = manifest.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("bundle cases must be a non-empty array")
    return manifest, cases


def validate_locked_baseline(manifest, cases, locked_baseline):
    bundle_baseline = manifest.get("lockedBaseline")
    if bundle_baseline != locked_baseline:
        fail("bundle lockedBaseline does not match current locked Android baseline evidence")
    artifact_sha = locked_baseline["artifactSha256"]
    for case in cases:
        if case.get("artifactSha256") != artifact_sha:
            fail(f"{case.get('id')}: bundle case artifactSha256 does not match locked baseline")


def validate_collection_contract(bundle_dir, cases, locked_baseline):
    contract_path = bundle_dir / "android-golden-collection-contract.json"
    contract = read_json(contract_path)
    if contract.get("schemaVersion") != 1:
        fail("collection contract schemaVersion must be 1")
    if contract.get("lockedBaseline") != locked_baseline:
        fail("collection contract lockedBaseline does not match bundle/current baseline")

    planned_rows = sorted({row for case in cases for row in case.get("parityRows", [])})
    if contract.get("caseCount") != len(cases):
        fail("collection contract caseCount does not match bundle cases")
    if contract.get("plannedRows") != planned_rows:
        fail("collection contract plannedRows does not match bundle parity rows")

    expected_kind_counts = {}
    for case in cases:
        kind = case.get("kind")
        expected_kind_counts[kind] = expected_kind_counts.get(kind, 0) + 1
    if contract.get("kindCounts") != dict(sorted(expected_kind_counts.items())):
        fail("collection contract kindCounts does not match bundle cases")
    if contract.get("collectorManifest") != "android-golden-collector-manifest.json":
        fail("collection contract must point to android-golden-collector-manifest.json")
    if contract.get("collectorWorksheet") != "android-golden-collector-worksheet.md":
        fail("collection contract must point to android-golden-collector-worksheet.md")
    if "SHA-256" not in contract.get("fixtureIntegrity", ""):
        fail("collection contract must document fixture SHA-256 integrity")
    if "androidExpectedSha256" not in contract.get("expectedOutputIntegrity", ""):
        fail("collection contract must document androidExpectedSha256 integrity")

    output_contract = contract.get("outputContract", {})
    accepted_shapes = output_contract.get("acceptedShapes", [])
    if "normalized Android output JSON value" not in accepted_shapes:
        fail("collection contract must allow normalized Android output JSON values")
    if not any("androidOutput" in shape for shape in accepted_shapes):
        fail("collection contract must document the androidOutput wrapper shape")

    safety_rules = "\n".join(contract.get("safetyRules", []))
    for term in ["real book sources", "copyrighted book text", "cookies", "tokens", "DRM", "captcha"]:
        if term not in safety_rules:
            fail(f"collection contract safetyRules must mention {term}")


def validate_collector_manifest(bundle_dir, cases, locked_baseline):
    collector_path = bundle_dir / "android-golden-collector-manifest.json"
    collector = read_json(collector_path)
    if collector.get("schemaVersion") != 1:
        fail("collector manifest schemaVersion must be 1")
    if collector.get("lockedBaseline") != locked_baseline:
        fail("collector manifest lockedBaseline does not match bundle/current baseline")

    planned_rows = sorted({row for case in cases for row in case.get("parityRows", [])})
    if collector.get("caseCount") != len(cases):
        fail("collector manifest caseCount does not match bundle cases")
    if collector.get("plannedRows") != planned_rows:
        fail("collector manifest plannedRows does not match bundle parity rows")

    collector_cases = collector.get("cases")
    if not isinstance(collector_cases, list) or len(collector_cases) != len(cases):
        fail("collector manifest cases must match bundle case count")

    cases_by_id = {case.get("id"): case for case in cases}
    seen = set()
    for collector_case in collector_cases:
        case_id = collector_case.get("id")
        if case_id in seen:
            fail(f"collector manifest has duplicate case id: {case_id}")
        seen.add(case_id)
        bundle_case = cases_by_id.get(case_id)
        if bundle_case is None:
            fail(f"collector manifest contains case outside bundle: {case_id}")

        for field in [
            "kind",
            "artifactSha256",
            "fixtureFile",
            "fixtureSha256",
            "androidOutputFile",
            "repositoryFixturePath",
            "plannedRepositoryOutputPath",
            "androidExpectedSha256",
        ]:
            if collector_case.get(field) != bundle_case.get(field):
                fail(f"{case_id}: collector manifest {field} does not match bundle")

        if sorted(set(collector_case.get("parityRows", []))) != sorted(set(bundle_case.get("parityRows", []))):
            fail(f"{case_id}: collector manifest parityRows do not match bundle")
        if collector_case.get("androidExpectedField") != "androidExpected":
            fail(f"{case_id}: collector manifest androidExpectedField must be androidExpected")
        accepted_shapes = collector_case.get("acceptedOutputShapes", [])
        if "normalized Android output JSON value" not in accepted_shapes:
            fail(f"{case_id}: collector manifest must allow normalized output values")
        if not any("androidOutput" in shape for shape in accepted_shapes):
            fail(f"{case_id}: collector manifest must document androidOutput wrapper shape")


def validate_collector_worksheet(bundle_dir, cases, locked_baseline):
    worksheet_path = bundle_dir / "android-golden-collector-worksheet.md"
    worksheet_text = read_text(worksheet_path)

    for phrase in [
        locked_baseline["artifactSha256"],
        "locked APK/source baseline",
        "sanitized JSON output",
        "androidExpectedSha256",
        "real book sources",
        "copyrighted book text",
        "cookies",
        "tokens",
        "DRM",
        "captcha",
    ]:
        if phrase not in worksheet_text:
            fail(f"collector worksheet must mention {phrase}")

    for case in cases:
        case_id = case.get("id")
        for field in ["fixtureFile", "androidOutputFile"]:
            value = case.get(field)
            if not isinstance(value, str) or value not in worksheet_text:
                fail(f"{case_id}: collector worksheet missing {field}")
        if f"`{case_id}`" not in worksheet_text:
            fail(f"collector worksheet missing case id: {case_id}")


def validate_bundle_plan(cases, planned):
    bundle_by_id = {}
    for case in cases:
        case_id = case.get("id")
        if not isinstance(case_id, str) or not case_id:
            fail("bundle case id must be a non-empty string")
        if case_id in bundle_by_id:
            fail(f"duplicate bundle case id: {case_id}")
        bundle_by_id[case_id] = case

    missing = sorted(set(planned) - set(bundle_by_id))
    extra = sorted(set(bundle_by_id) - set(planned))
    if missing:
        fail(f"bundle is missing planned cases: {', '.join(missing)}")
    if extra:
        fail(f"bundle contains cases outside planned-cases: {', '.join(extra)}")

    for case_id, expected in planned.items():
        actual = bundle_by_id[case_id]
        for field in ["kind", "repositoryFixturePath", "plannedRepositoryOutputPath"]:
            if actual.get(field) != expected[field]:
                fail(f"{case_id}: bundle {field} does not match planned-cases")
        actual_rows = sorted(set(actual.get("parityRows", [])))
        if actual_rows != expected["parityRows"]:
            fail(f"{case_id}: bundle parityRows do not match planned-cases")
    return bundle_by_id


def validate_fixture(bundle_dir, case):
    fixture_file = case.get("fixtureFile")
    if not isinstance(fixture_file, str) or not fixture_file:
        fail(f"{case.get('id')}: fixtureFile must be a non-empty string")

    fixture_path = (bundle_dir / fixture_file).resolve()
    if not fixture_path.is_relative_to(bundle_dir.resolve()):
        fail(f"{case['id']}: fixtureFile must stay inside bundle")

    fixture_text = read_text(fixture_path)
    if NON_EXAMPLE_URL.search(fixture_text):
        fail(f"{case['id']}: fixture contains a non-example URL")

    expected_sha = case.get("fixtureSha256")
    if not isinstance(expected_sha, str) or not HEX64.fullmatch(expected_sha):
        fail(f"{case['id']}: fixtureSha256 must be a 64-character lowercase hex digest")
    actual_sha = sha256_file(fixture_path)
    if actual_sha != expected_sha:
        fail(f"{case['id']}: fixture SHA-256 mismatch, expected {expected_sha}, actual {actual_sha}")

    fixture = read_json(fixture_path)
    if "androidExpected" not in fixture:
        fail(f"{case['id']}: fixture does not contain androidExpected")
    expected_output_sha = case.get("androidExpectedSha256")
    if not isinstance(expected_output_sha, str) or not HEX64.fullmatch(expected_output_sha):
        fail(f"{case['id']}: androidExpectedSha256 must be a 64-character lowercase hex digest")
    actual_expected_output_sha = sha256_json_value(fixture["androidExpected"])
    if actual_expected_output_sha != expected_output_sha:
        fail(
            f"{case['id']}: androidExpectedSha256 mismatch, "
            f"expected {expected_output_sha}, actual {actual_expected_output_sha}"
        )
    return fixture["androidExpected"]


def validate_output(bundle_dir, case, expected):
    output_file = case.get("androidOutputFile")
    if not isinstance(output_file, str) or not output_file:
        fail(f"{case.get('id')}: androidOutputFile must be a non-empty string")

    output_path = (bundle_dir / output_file).resolve()
    if not output_path.is_relative_to(bundle_dir.resolve()):
        fail(f"{case['id']}: androidOutputFile must stay inside bundle")
    if not output_path.exists():
        return {
            "status": "missing",
            "id": case["id"],
            "outputFile": output_file,
            "diffs": [],
        }
    if not output_path.is_file():
        fail(f"{case['id']}: androidOutputFile is not a file")

    output_text = read_text(output_path)
    if NON_EXAMPLE_URL.search(output_text):
        fail(f"{case['id']}: output contains a non-example URL")
    output_document = read_json(output_path)
    actual = android_output_value(output_document)
    validate_sanitized_value(actual)
    if actual != expected:
        return {
            "status": "mismatch",
            "id": case["id"],
            "outputFile": output_file,
            "diffs": json_diffs(expected, actual),
        }
    return {
        "status": "passed",
        "id": case["id"],
        "outputFile": output_file,
        "diffs": [],
    }


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Audit an exported Android golden collection bundle before running "
            "register-android-golden-bundle.py --register. Missing outputs fail unless --allow-missing is set."
        )
    )
    parser.add_argument("--bundle-dir", required=True, help="Directory created by export-android-golden-bundle.py.")
    parser.add_argument(
        "--allow-missing",
        action="store_true",
        help="Allow missing output files while still validating bundle structure and any present outputs.",
    )
    parser.add_argument(
        "--report-path",
        help="Optional path for a machine-readable audit report with per-case status and JSON diffs.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    bundle_dir = Path(args.bundle_dir).expanduser().resolve()
    if not bundle_dir.is_dir():
        fail(f"bundle dir does not exist or is not a directory: {bundle_dir}")

    manifest, cases = load_bundle(bundle_dir)
    locked_baseline = current_locked_baseline()
    validate_locked_baseline(manifest, cases, locked_baseline)
    validate_collection_contract(bundle_dir, cases, locked_baseline)
    validate_collector_manifest(bundle_dir, cases, locked_baseline)
    validate_collector_worksheet(bundle_dir, cases, locked_baseline)
    planned = planned_cases_by_id()
    bundle_by_id = validate_bundle_plan(cases, planned)

    case_reports = []
    for case_id in sorted(bundle_by_id):
        case = bundle_by_id[case_id]
        expected = validate_fixture(bundle_dir, case)
        result = validate_output(bundle_dir, case, expected)
        result["kind"] = case.get("kind")
        result["parityRows"] = case.get("parityRows", [])
        case_reports.append(result)

    planned_rows = sorted({row for case in cases for row in case.get("parityRows", [])})
    missing = [case["id"] for case in case_reports if case["status"] == "missing"]
    mismatched = [case["id"] for case in case_reports if case["status"] == "mismatch"]
    present = len([case for case in case_reports if case["status"] != "missing"])
    passed = len([case for case in case_reports if case["status"] == "passed"])
    status = "failed" if mismatched or (missing and not args.allow_missing) else ("incomplete" if missing else "complete")

    report = {
        "schemaVersion": 1,
        "status": status,
        "bundleDir": str(bundle_dir),
        "lockedBaseline": locked_baseline,
        "caseCount": len(cases),
        "plannedRows": planned_rows,
        "summary": {
            "passed": passed,
            "missing": len(missing),
            "mismatched": len(mismatched),
            "outputsPresent": present,
        },
        "cases": case_reports,
    }
    if args.report_path:
        write_report(Path(args.report_path).expanduser().resolve(), report)

    if mismatched:
        fail(f"Android output mismatch for cases: {', '.join(mismatched)}")
    if missing and not args.allow_missing:
        fail(f"missing Android output files for cases: {', '.join(missing)}")

    print(
        "android golden collection audit passed: "
        f"status={status}, cases={len(cases)}, planned_rows={len(planned_rows)}, "
        f"outputs_present={present}, missing={len(missing)}, mismatched={len(mismatched)}"
    )


if __name__ == "__main__":
    main()
