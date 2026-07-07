#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import shlex
import shutil
import sys
from datetime import datetime, timezone
from pathlib import Path
from parity_matrix import matrix_row_ids as parse_matrix_row_ids

ROOT = Path(__file__).resolve().parents[2]
PLAN_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
BASELINE_EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
GOLDEN_MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
OUTPUT_ROOT = ROOT / "docs/compatibility/android-golden/outputs"
REGISTER_SCRIPT = ".taskmaster/scripts/register-android-golden-case.py"

ALLOWED_KINDS = {"source", "web", "tts", "replace", "backup", "settings", "reader", "webdav", "app", "upload", "search"}
NON_EXAMPLE_URL = re.compile(r"https?://(?!(?:[^/\s]+\.)?example\.invalid\b)", re.IGNORECASE)
HEX64 = re.compile(r"[0-9a-f]{64}")


def fail(message):
    print(f"export android golden bundle failed: {message}", file=sys.stderr)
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


def rel(path):
    return path.relative_to(ROOT).as_posix()


def matrix_row_ids():
    return parse_matrix_row_ids(MATRIX_PATH, fail)


def locked_baseline():
    evidence = read_json(BASELINE_EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    if artifact.get("artifactLocked") is not True or artifact.get("status") != "Locked":
        fail("Android artifact/source baseline must be locked before exporting a golden collection bundle")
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
    if manifest.get("status") == "Awaiting Android Artifact":
        fail("Android golden manifest must move past Awaiting Android Artifact before bundle export")

    official_repo = evidence.get("officialRepository", {})
    baseline = {
        "artifactType": artifact_type,
        "artifactSha256": artifact_sha,
        "repositoryHead": official_repo.get("head"),
        "lockedAt": artifact.get("lockedAt"),
        "lockedBy": artifact.get("lockedBy"),
        "baselineEvidencePath": rel(BASELINE_EVIDENCE_PATH),
        "goldenManifestPath": rel(GOLDEN_MANIFEST_PATH),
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


def safe_file_stem(case_id):
    stem = re.sub(r"[^A-Za-z0-9_.-]+", "-", case_id).strip("-")
    if not stem:
        fail(f"case id does not produce a safe fixture file name: {case_id}")
    return stem


def validate_case(case, row_ids, seen_ids, seen_outputs):
    required = ["id", "kind", "fixturePath", "plannedOutputPath", "parityRows"]
    for field in required:
        if field not in case:
            fail(f"planned case is missing {field}")

    case_id = case["id"]
    if not isinstance(case_id, str) or not case_id:
        fail("planned case id must be a non-empty string")
    if case_id in seen_ids:
        fail(f"duplicate planned case id: {case_id}")
    seen_ids.add(case_id)

    kind = case["kind"]
    if kind not in ALLOWED_KINDS:
        fail(f"{case_id}: unexpected kind {kind}")

    fixture_path = ROOT / case["fixturePath"]
    fixture_text = read_text(fixture_path)
    if NON_EXAMPLE_URL.search(fixture_text):
        fail(f"{case_id}: fixture contains a non-example URL")
    fixture = read_json(fixture_path)
    if "androidExpected" not in fixture:
        fail(f"{case_id}: fixture does not contain androidExpected")

    output_path = (ROOT / case["plannedOutputPath"]).resolve()
    if not output_path.is_relative_to(OUTPUT_ROOT.resolve()):
        fail(f"{case_id}: plannedOutputPath must stay under docs/compatibility/android-golden/outputs")
    if output_path in seen_outputs:
        fail(f"{case_id}: duplicate plannedOutputPath {rel(output_path)}")
    seen_outputs.add(output_path)

    parity_rows = case["parityRows"]
    if not isinstance(parity_rows, list) or not parity_rows:
        fail(f"{case_id}: parityRows must be a non-empty array")
    for row_id in parity_rows:
        if row_id not in row_ids:
            fail(f"{case_id}: unknown parity row {row_id}")

    return {
        "id": case_id,
        "kind": kind,
        "fixturePath": rel(fixture_path),
        "plannedOutputPath": rel(output_path),
        "parityRows": sorted(set(parity_rows)),
    }


def load_cases():
    plan = read_json(PLAN_PATH)
    if plan.get("schemaVersion") != 1:
        fail("planned-cases schemaVersion must be 1")
    cases = plan.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("planned-cases must contain at least one case")

    row_ids = matrix_row_ids()
    seen_ids = set()
    seen_outputs = set()
    return [validate_case(case, row_ids, seen_ids, seen_outputs) for case in cases]


def ensure_output_directory(path, force):
    if path.exists():
        if not path.is_dir():
            fail(f"output path exists and is not a directory: {path}")
        if any(path.iterdir()):
            if not force:
                fail(f"output directory is not empty: {path}. Use --force to replace it.")
            shutil.rmtree(path)
    path.mkdir(parents=True, exist_ok=True)


def write_readme(output_dir, case_count, row_count, baseline):
    readme = f"""# Android Golden Collection Bundle

This bundle contains synthetic fixtures only. It must not be mixed with real book sources, copyrighted text, cookies, tokens, account data, or raw provider responses.

Cases: {case_count}
Parity rows planned: {row_count}
Locked baseline type: {baseline['artifactType']}
Locked baseline SHA-256/fingerprint: {baseline['artifactSha256']}

Workflow:

1. Confirm the Android device/emulator is running the locked baseline above.
2. Read `android-golden-collection-contract.json`.
3. Run each fixture in `fixtures/` on the locked Android baseline.
4. Write the normalized Android output JSON to the matching file in `outputs/`.
5. Audit the completed bundle with `.taskmaster/scripts/audit-android-golden-collection.py`.
6. From the repository root, run `.taskmaster/scripts/register-android-golden-bundle.py --bundle-dir <this bundle> --register`.
7. Run `.taskmaster/scripts/android-golden-gate.py`.

The generated Android output may be either the normalized JSON value or an object with an `androidOutput` field.

`android-golden-collector-manifest.json` is the Android-side execution checklist. It pins every fixture file name, output destination, parity row set, fixture SHA-256, and canonical `androidExpectedSha256` that the collector should process.
`android-golden-collector-worksheet.md` is the human checklist for the Android-side run. Fill it while producing the files under `outputs/`; do not commit filled notes if they contain device, account, or provider details.
"""
    (output_dir / "README.md").write_text(readme, encoding="utf-8")


def write_collection_contract(output_dir, exported_cases, planned_rows, baseline):
    kind_counts = {}
    for case in exported_cases:
        kind = case["kind"]
        kind_counts[kind] = kind_counts.get(kind, 0) + 1

    contract = {
        "schemaVersion": 1,
        "purpose": "Android-side golden output collection contract for synthetic Legado compatibility fixtures.",
        "lockedBaseline": baseline,
        "baselineRequirement": (
            "Run this bundle only against the locked Android APK/source baseline identified by lockedBaseline."
        ),
        "caseCount": len(exported_cases),
        "plannedRows": planned_rows,
        "kindCounts": dict(sorted(kind_counts.items())),
        "collectorManifest": "android-golden-collector-manifest.json",
        "collectorWorksheet": "android-golden-collector-worksheet.md",
        "fixtureIntegrity": "Each collector case includes the SHA-256 of the copied fixture file.",
        "expectedOutputIntegrity": (
            "Each collector case includes androidExpectedSha256, the SHA-256 of the fixture androidExpected value "
            "after canonical JSON encoding."
        ),
        "outputContract": {
            "encoding": "UTF-8 without BOM",
            "format": "JSON",
            "acceptedShapes": [
                "normalized Android output JSON value",
                "object containing an androidOutput field whose value is the normalized Android output",
            ],
            "comparisonRule": "The normalized Android output must equal the fixture androidExpected value.",
        },
        "safetyRules": [
            "Do not include real book sources.",
            "Do not include copyrighted book text.",
            "Do not include cookies, tokens, account credentials, or raw provider responses.",
            "Do not include paid-content bypasses, DRM bypasses, or captcha bypasses.",
            "Keep URLs synthetic, preferably under example.invalid.",
        ],
        "requiredWorkflow": [
            "Lock an Android APK/source baseline before registration.",
            "Confirm the Android device/emulator baseline SHA-256 or source fingerprint matches lockedBaseline.artifactSha256.",
            "Run every fixture file in fixtures/ on the locked Android baseline.",
            "Write one sanitized normalized output JSON file per case under outputs/.",
            "Run audit-android-golden-collection.py without --allow-missing.",
            "Run register-android-golden-bundle.py --bundle-dir <bundle> --register from the repository root.",
            "Run android-golden-complete-gate.py --mark-verified after every planned case is registered.",
        ],
    }
    write_json(output_dir / "android-golden-collection-contract.json", contract)
    return contract


def write_collector_manifest(output_dir, exported_cases, planned_rows, baseline):
    collector_cases = []
    for case in exported_cases:
        collector_cases.append(
            {
                "id": case["id"],
                "kind": case["kind"],
                "artifactSha256": baseline["artifactSha256"],
                "fixtureFile": case["fixtureFile"],
                "fixtureSha256": case["fixtureSha256"],
                "androidExpectedField": "androidExpected",
                "androidExpectedSha256": case["androidExpectedSha256"],
                "androidOutputFile": case["androidOutputFile"],
                "acceptedOutputShapes": [
                    "normalized Android output JSON value",
                    "object containing an androidOutput field",
                ],
                "repositoryFixturePath": case["repositoryFixturePath"],
                "plannedRepositoryOutputPath": case["plannedRepositoryOutputPath"],
                "parityRows": case["parityRows"],
            }
        )

    manifest = {
        "schemaVersion": 1,
        "purpose": "Android-side execution checklist for collecting golden outputs from synthetic fixtures.",
        "lockedBaseline": baseline,
        "baselineRequirement": (
            "Use only the locked Android APK/source baseline identified by lockedBaseline."
        ),
        "caseCount": len(exported_cases),
        "plannedRows": planned_rows,
        "cases": collector_cases,
    }
    write_json(output_dir / "android-golden-collector-manifest.json", manifest)
    return manifest


def write_collector_worksheet(output_dir, exported_cases, planned_rows, baseline):
    kind_counts = {}
    for case in exported_cases:
        kind = case["kind"]
        kind_counts[kind] = kind_counts.get(kind, 0) + 1

    lines = [
        "# Android Golden Collector Worksheet",
        "",
        "Use this worksheet on the Android evidence machine while running the locked Android baseline.",
        "It is derived from `android-golden-collector-manifest.json`; the manifest remains the machine-readable source of truth.",
        "",
        "## Locked Baseline",
        "",
        f"- Artifact type: `{baseline['artifactType']}`",
        f"- SHA-256 or source fingerprint: `{baseline['artifactSha256']}`",
        f"- Repository HEAD: `{baseline.get('repositoryHead')}`",
        "",
        "## Run Rules",
        "",
        "- Use only the locked APK/source baseline recorded in `docs/compatibility/android-baseline-evidence.json`.",
        "- Write one sanitized JSON output file per row under the listed `outputs/` path.",
        "- Accepted output shapes are either the normalized Android output JSON value or `{ \"androidOutput\": ... }`.",
        "- Verify each normalized output against the case `androidExpectedSha256` before registration.",
        "- Do not include real book sources, copyrighted book text, cookies, tokens, account credentials, raw provider responses, paid-content bypasses, DRM bypasses, or captcha bypasses.",
        "- After every case is filled, run `audit-android-golden-collection.py` without `--allow-missing` before registration.",
        "",
        "## Summary",
        "",
        f"- Cases: `{len(exported_cases)}`",
        f"- Parity rows: `{len(planned_rows)}`",
        f"- Kind counts: `{json.dumps(dict(sorted(kind_counts.items())), ensure_ascii=False, sort_keys=True)}`",
        "",
        "## Case Checklist",
        "",
        "| Done | Case ID | Kind | Fixture | Expected SHA-256 | Output | Parity Rows | Notes |",
        "| --- | --- | --- | --- | --- | --- | --- | --- |",
    ]
    for case in exported_cases:
        lines.append(
            "| [ ] "
            f"| `{case['id']}` "
            f"| `{case['kind']}` "
            f"| `{case['fixtureFile']}` "
            f"| `{case['androidExpectedSha256']}` "
            f"| `{case['androidOutputFile']}` "
            f"| `{', '.join(case['parityRows'])}` "
            "|  |"
        )
    lines.append("")
    (output_dir / "android-golden-collector-worksheet.md").write_text("\n".join(lines), encoding="utf-8")


def write_register_commands(output_dir, cases):
    lines = [
        "#!/usr/bin/env bash",
        "set -euo pipefail",
        'BUNDLE_DIR="$(cd "$(dirname "$0")" && pwd)"',
        'REPO_ROOT="${REPO_ROOT:-$(pwd)}"',
        'cd "$REPO_ROOT"',
        "",
    ]
    for case in cases:
        output_name = Path(case["plannedOutputPath"]).name
        args = [
            REGISTER_SCRIPT,
            "--id",
            case["id"],
            "--kind",
            case["kind"],
            "--fixture-path",
            case["fixturePath"],
            "--android-output",
            f"$BUNDLE_DIR/outputs/{output_name}",
            "--output-path",
            case["plannedOutputPath"],
            "--generator",
            "android-golden-collection-bundle",
        ]
        for row_id in case["parityRows"]:
            args.extend(["--parity-row", row_id])
        rendered = []
        for arg in args:
            if arg.startswith("$BUNDLE_DIR/"):
                rendered.append(f'"{arg}"')
            else:
                rendered.append(shlex.quote(arg))
        lines.append(" ".join(rendered))
    script_path = output_dir / "register-commands.sh"
    script_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    script_path.chmod(0o755)


def export_bundle(output_dir, cases):
    baseline = locked_baseline()
    fixtures_dir = output_dir / "fixtures"
    outputs_dir = output_dir / "outputs"
    fixtures_dir.mkdir(parents=True, exist_ok=True)
    outputs_dir.mkdir(parents=True, exist_ok=True)

    exported_cases = []
    for case in cases:
        fixture_name = f"{safe_file_stem(case['id'])}.fixture.json"
        output_name = Path(case["plannedOutputPath"]).name
        fixture_source = ROOT / case["fixturePath"]
        fixture_destination = fixtures_dir / fixture_name
        shutil.copyfile(fixture_source, fixture_destination)
        fixture = read_json(fixture_destination)
        exported_cases.append(
            {
                "id": case["id"],
                "kind": case["kind"],
                "artifactSha256": baseline["artifactSha256"],
                "fixtureFile": f"fixtures/{fixture_name}",
                "fixtureSha256": sha256_file(fixture_destination),
                "androidExpectedSha256": sha256_json_value(fixture["androidExpected"]),
                "repositoryFixturePath": case["fixturePath"],
                "androidOutputFile": f"outputs/{output_name}",
                "plannedRepositoryOutputPath": case["plannedOutputPath"],
                "parityRows": case["parityRows"],
            }
        )

    planned_rows = sorted({row_id for case in cases for row_id in case["parityRows"]})
    manifest = {
        "schemaVersion": 1,
        "generatedAt": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        "sourcePlan": rel(PLAN_PATH),
        "lockedBaseline": baseline,
        "caseCount": len(exported_cases),
        "plannedRows": planned_rows,
        "cases": exported_cases,
    }
    write_json(output_dir / "android-golden-bundle.json", manifest)
    write_collection_contract(output_dir, exported_cases, planned_rows, baseline)
    write_collector_manifest(output_dir, exported_cases, planned_rows, baseline)
    write_collector_worksheet(output_dir, exported_cases, planned_rows, baseline)
    write_readme(output_dir, len(exported_cases), len(planned_rows), baseline)
    write_register_commands(output_dir, cases)
    return manifest


def parse_args():
    parser = argparse.ArgumentParser(description="Export planned synthetic Android golden fixtures into a collection bundle.")
    parser.add_argument("--output-dir", required=True, help="Directory to create the Android golden collection bundle in.")
    parser.add_argument("--force", action="store_true", help="Replace output directory contents if it already exists.")
    return parser.parse_args()


def main():
    args = parse_args()
    output_dir = Path(args.output_dir).expanduser().resolve()
    cases = load_cases()
    ensure_output_directory(output_dir, args.force)
    manifest = export_bundle(output_dir, cases)
    print(
        "android golden bundle exported: "
        f"dir={output_dir}, cases={manifest['caseCount']}, planned_rows={len(manifest['plannedRows'])}"
    )


if __name__ == "__main__":
    main()
