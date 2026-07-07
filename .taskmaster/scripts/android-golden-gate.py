#!/usr/bin/env python3
import hashlib
import json
import re
import sys
from pathlib import Path
from parity_matrix import parse_matrix_rows

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
PLAN_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
EXTERNAL_BEHAVIOR_EVIDENCE_PATH = ROOT / "docs/release/external-behavior-evidence.json"

ALLOWED_STATUSES = {
    "Awaiting Android Artifact",
    "Awaiting Android Golden Outputs",
    "Collecting Android Golden Outputs",
    "Golden Outputs Verified",
}
ALLOWED_KINDS = {"source", "web", "tts", "replace", "backup", "settings", "reader", "webdav", "app", "upload", "search"}
ALLOWED_EXTERNAL_BUCKETS = {
    "external-webdav-qa-needed",
    "full-xcode-device-qa-needed",
    "release-gate-evidence-needed",
}
ALLOWED_EXTERNAL_SOURCES = {
    "webdav-provider-evidence",
    "ios-release-evidence",
    "testflight-gate",
}
HEX64 = re.compile(r"[0-9a-f]{64}")
SECRET_VALUE_PATTERNS = re.compile(
    r"(bearer\s+[a-z0-9._-]+|(?:token|api[_-]?key|password)\s*[:=]\s*[^,\s}\]]+)",
    re.IGNORECASE,
)
NON_EXAMPLE_URL = re.compile(r"https?://(?!(?:[^/\s]+\.)?example\.invalid\b)", re.IGNORECASE)
REDACTED_VALUES = {"<redacted>", ""}


def fail(message):
    print(f"android golden gate failed: {message}", file=sys.stderr)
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


def validate_manifest_shape(manifest):
    if manifest.get("schemaVersion") != 1:
        fail("manifest schemaVersion must be 1")

    status = manifest.get("status")
    if status not in ALLOWED_STATUSES:
        fail(f"manifest status must be one of {sorted(ALLOWED_STATUSES)}")

    baseline = manifest.get("baseline")
    if not isinstance(baseline, dict):
        fail("manifest baseline must be an object")

    cases = manifest.get("cases")
    if not isinstance(cases, list):
        fail("manifest cases must be an array")

    return status, baseline, cases


def validate_external_behavior_evidence(row_ids):
    if not EXTERNAL_BEHAVIOR_EVIDENCE_PATH.exists():
        return set()

    evidence = read_json(EXTERNAL_BEHAVIOR_EVIDENCE_PATH)
    if evidence.get("schemaVersion") != 1:
        fail("external behavior evidence schemaVersion must be 1")
    if evidence.get("status") != "External Evidence Verified":
        fail("external behavior evidence status must be External Evidence Verified")

    sources = evidence.get("sources")
    if not isinstance(sources, dict) or not sources:
        fail("external behavior evidence sources must be a non-empty object")
    for source_id, source in sources.items():
        if source_id not in ALLOWED_EXTERNAL_SOURCES:
            fail(f"external behavior evidence has unexpected source {source_id}")
        if not isinstance(source, dict):
            fail(f"external behavior source {source_id} must be an object")

    rows = evidence.get("rows")
    if not isinstance(rows, list) or not rows:
        fail("external behavior evidence rows must be a non-empty array")

    covered = set()
    for index, row in enumerate(rows):
        if not isinstance(row, dict):
            fail(f"external behavior evidence rows[{index}] must be an object")
        row_id = row.get("id")
        if not isinstance(row_id, str) or not row_id:
            fail(f"external behavior evidence rows[{index}].id must be a non-empty string")
        if row_id not in row_ids:
            fail(f"external behavior evidence references unknown parity row {row_id}")
        bucket = row.get("evidenceBucket")
        if bucket not in ALLOWED_EXTERNAL_BUCKETS:
            fail(f"{row_id}: external behavior evidence bucket is not allowed: {bucket}")
        source = row.get("evidenceSource")
        if source not in ALLOWED_EXTERNAL_SOURCES:
            fail(f"{row_id}: external behavior evidence source is not allowed: {source}")
        if source not in sources:
            fail(f"{row_id}: external behavior evidence source {source} is missing from sources")
        covered.add(row_id)
    return covered


def validate_output_file(case, artifact_sha):
    required_fields = [
        "id",
        "kind",
        "fixturePath",
        "outputPath",
        "sha256",
        "artifactSha256",
        "androidExpectedSha256",
        "parityRows",
    ]
    for field in required_fields:
        if field not in case:
            fail(f"golden case is missing {field}")

    case_id = case["id"]
    if not isinstance(case_id, str) or not case_id:
        fail("golden case id must be a non-empty string")
    if case["kind"] not in ALLOWED_KINDS:
        fail(f"{case_id}: unexpected kind {case['kind']}")
    if case["artifactSha256"] != artifact_sha:
        fail(f"{case_id}: artifactSha256 does not match locked Android artifact/source baseline")
    if not isinstance(case["parityRows"], list) or not case["parityRows"]:
        fail(f"{case_id}: parityRows must be a non-empty array")
    for row_id in case["parityRows"]:
        if not isinstance(row_id, str) or not row_id:
            fail(f"{case_id}: parityRows contains an invalid row id")

    expected_sha = case["sha256"]
    if not isinstance(expected_sha, str) or not HEX64.fullmatch(expected_sha):
        fail(f"{case_id}: sha256 must be a 64-character lowercase hex digest")

    output_path = ROOT / case["outputPath"]
    fixture_path = ROOT / case["fixturePath"]
    if not output_path.is_file():
        fail(f"{case_id}: missing output file {case['outputPath']}")
    if not fixture_path.is_file():
        fail(f"{case_id}: missing fixture file {case['fixturePath']}")
    if not output_path.resolve().is_relative_to((ROOT / "docs/compatibility/android-golden").resolve()):
        fail(f"{case_id}: outputPath must stay under docs/compatibility/android-golden")

    actual_sha = sha256_file(output_path)
    if actual_sha != expected_sha:
        fail(f"{case_id}: output sha256 mismatch, expected {expected_sha}, actual {actual_sha}")

    text = read_text(output_path)
    if NON_EXAMPLE_URL.search(text):
        fail(f"{case_id}: output file contains a non-example URL")

    try:
        output_document = json.loads(text)
    except json.JSONDecodeError as error:
        fail(f"{case_id}: invalid Android output JSON: {error}")

    fixture = read_json(fixture_path)
    if "androidExpected" not in fixture:
        fail(f"{case_id}: fixture does not contain androidExpected")

    expected = fixture["androidExpected"]
    expected_output_sha = case.get("androidExpectedSha256")
    if not isinstance(expected_output_sha, str) or not HEX64.fullmatch(expected_output_sha):
        fail(f"{case_id}: androidExpectedSha256 must be a 64-character lowercase hex digest")
    actual_expected_output_sha = sha256_json_value(expected)
    if actual_expected_output_sha != expected_output_sha:
        fail(
            f"{case_id}: androidExpectedSha256 mismatch, "
            f"expected {expected_output_sha}, actual {actual_expected_output_sha}"
        )

    actual = android_output_value(output_document)
    validate_sanitized_value(actual)
    if actual != expected:
        fail(
            f"{case_id}: Android output does not match fixture androidExpected; "
            f"expected={canonical_json(expected)} actual={canonical_json(actual)}"
        )


def sorted_rows(rows, label):
    if not isinstance(rows, list) or not rows:
        fail(f"{label} must be a non-empty array")
    return sorted(set(rows))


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
        if case_id in by_id:
            fail(f"duplicate planned case id: {case_id}")
        by_id[case_id] = {
            "id": case_id,
            "kind": case.get("kind"),
            "fixturePath": case.get("fixturePath"),
            "outputPath": case.get("plannedOutputPath"),
            "parityRows": sorted_rows(case.get("parityRows"), f"{case_id}: parityRows"),
        }
    return by_id


def validate_verified_manifest_complete(status, cases):
    if status != "Golden Outputs Verified":
        return

    planned = planned_cases_by_id()
    registered = {}
    for case in cases:
        case_id = case.get("id")
        if not isinstance(case_id, str) or not case_id:
            fail("registered Android golden case id must be a non-empty string")
        if case_id in registered:
            fail(f"duplicate Android golden case id: {case_id}")
        registered[case_id] = case

    missing = sorted(set(planned) - set(registered))
    extra = sorted(set(registered) - set(planned))
    if missing:
        fail(f"Golden Outputs Verified status is missing planned cases: {', '.join(missing)}")
    if extra:
        fail(f"Golden Outputs Verified status has cases outside planned-cases: {', '.join(extra)}")

    for case_id, expected in planned.items():
        actual = registered[case_id]
        for field in ["kind", "fixturePath", "outputPath"]:
            if actual.get(field) != expected[field]:
                fail(f"{case_id}: verified manifest {field} does not match planned-cases")
        actual_rows = sorted_rows(actual.get("parityRows"), f"{case_id}: parityRows")
        if actual_rows != expected["parityRows"]:
            fail(f"{case_id}: verified manifest parityRows do not match planned-cases")


def main():
    evidence = read_json(EVIDENCE_PATH)
    manifest = read_json(MANIFEST_PATH)
    rows = parse_matrix_rows(MATRIX_PATH, fail)
    row_ids = {row[0] for row in rows}

    status, baseline, cases = validate_manifest_shape(manifest)
    external_covered_rows = validate_external_behavior_evidence(row_ids)
    validate_verified_manifest_complete(status, cases)

    repo_head = evidence.get("officialRepository", {}).get("head")
    if baseline.get("repositoryHead") != repo_head:
        fail("manifest baseline.repositoryHead does not match android baseline evidence")

    artifact = evidence.get("officialArtifact", {})
    policy = evidence.get("policy", {})
    artifact_locked = artifact.get("artifactLocked") is True
    artifact_sha = artifact.get("sha256")
    artifact_type = artifact.get("artifactType", "apk")

    behavior_rows = [row[0] for row in rows if row[5] == "Yes"]
    equivalent_rows = [row[0] for row in rows if row[3] == "Equivalent"]
    claimed_rows = sorted(set(behavior_rows + equivalent_rows))

    if not artifact_locked:
        if status != "Awaiting Android Artifact":
            fail("unlocked artifact requires manifest status Awaiting Android Artifact")
        if baseline.get("artifactSha256") is not None:
            fail("unlocked artifact requires null manifest baseline.artifactSha256")
        if cases:
            fail("unlocked artifact cannot have Android golden cases")
    else:
        if not isinstance(artifact_sha, str) or not HEX64.fullmatch(artifact_sha):
            fail("locked artifact/source baseline requires a valid sha256 or baseline fingerprint in evidence")
        if artifact_type not in {"apk", "source"}:
            fail("locked artifact/source baseline requires artifactType apk or source")
        manifest_type = baseline.get("artifactType")
        if manifest_type is not None and manifest_type != artifact_type:
            fail("manifest baseline.artifactType does not match locked artifact/source baseline")
        manifest_sha = baseline.get("artifactSha256")
        if manifest_sha is not None and manifest_sha != artifact_sha:
            fail("manifest baseline.artifactSha256 does not match locked artifact/source baseline sha256")
        if status == "Awaiting Android Artifact":
            fail("locked artifact/source baseline cannot keep manifest status Awaiting Android Artifact")

    if claimed_rows:
        if not artifact_locked:
            fail("behavior/equivalent parity claims require a locked Android artifact/source baseline")
        if policy.get("allowBehaviorCompatible") is not True:
            fail("behavior parity claims require allowBehaviorCompatible=true")
        if policy.get("allowEquivalentStatus") is not True:
            fail("equivalent parity claims require allowEquivalentStatus=true")
        if status != "Golden Outputs Verified":
            fail("behavior/equivalent parity claims require Golden Outputs Verified status")
        if baseline.get("artifactSha256") != artifact_sha:
            fail("verified manifest must pin the locked Android artifact/source baseline sha256")

    covered_rows = set()
    seen_case_ids = set()
    for case in cases:
        if case.get("id") in seen_case_ids:
            fail(f"duplicate Android golden case id: {case.get('id')}")
        seen_case_ids.add(case.get("id"))
        validate_output_file(case, artifact_sha)
        covered_rows.update(case["parityRows"])

    missing_rows = [row_id for row_id in claimed_rows if row_id not in covered_rows and row_id not in external_covered_rows]
    if missing_rows:
        fail(f"behavior/equivalent parity claims missing Android golden or external evidence: {', '.join(missing_rows)}")

    print(
        "android golden gate passed: "
        f"status={status}, cases={len(cases)}, claimed_rows={len(claimed_rows)}, "
        f"external_rows={len(external_covered_rows)}"
    )


if __name__ == "__main__":
    main()
