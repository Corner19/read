#!/usr/bin/env python3
import argparse
import json
import re
import shlex
import sys
from pathlib import Path
from parity_matrix import matrix_row_ids as parse_matrix_row_ids

ROOT = Path(__file__).resolve().parents[2]
PLAN_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
OUTPUT_ROOT = ROOT / "docs/compatibility/android-golden/outputs"
GOLDEN_FIXTURE_ROOT = ROOT / "Sources/ReadCompatibilitySmokeTests/Fixtures/golden"
SMOKE_TEST_ROOT = ROOT / "Sources/ReadCompatibilitySmokeTests"
REGISTER_SCRIPT = ".taskmaster/scripts/register-android-golden-case.py"

ALLOWED_KINDS = {"source", "web", "tts", "replace", "backup", "settings", "reader", "webdav", "app", "upload", "search"}


def fail(message):
    print(f"android golden plan failed: {message}", file=sys.stderr)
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


def read_smoke_test_text():
    if not SMOKE_TEST_ROOT.is_dir():
        fail(f"missing smoke test directory {SMOKE_TEST_ROOT.relative_to(ROOT)}")
    swift_files = sorted(SMOKE_TEST_ROOT.glob("*.swift"))
    if not swift_files:
        fail(f"no Swift smoke test files found in {SMOKE_TEST_ROOT.relative_to(ROOT)}")
    return "\n".join(read_text(path) for path in swift_files)


def rel(path):
    return path.relative_to(ROOT).as_posix()


def matrix_row_ids():
    return parse_matrix_row_ids(MATRIX_PATH, fail)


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
    if not fixture_path.is_file():
        fail(f"{case_id}: missing fixture file {case['fixturePath']}")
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


def load_plan():
    plan = read_json(PLAN_PATH)
    if plan.get("schemaVersion") != 1:
        fail("planned-cases schemaVersion must be 1")
    cases = plan.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("planned-cases must contain at least one case")

    row_ids = matrix_row_ids()
    seen_ids = set()
    seen_outputs = set()
    checked = [validate_case(case, row_ids, seen_ids, seen_outputs) for case in cases]
    validate_fixture_smoke_coverage(checked)
    return checked


def validate_fixture_smoke_coverage(cases):
    if not GOLDEN_FIXTURE_ROOT.is_dir():
        fail(f"missing golden fixture directory {GOLDEN_FIXTURE_ROOT.relative_to(ROOT)}")

    planned_paths = {str((ROOT / case["fixturePath"]).resolve()) for case in cases}
    fixture_paths = {str(path.resolve()) for path in GOLDEN_FIXTURE_ROOT.glob("*.json")}
    missing_from_plan = sorted(
        Path(path).relative_to(ROOT).as_posix()
        for path in fixture_paths - planned_paths
    )
    if missing_from_plan:
        fail(f"golden fixture files missing from planned-cases: {', '.join(missing_from_plan)}")

    smoke_text = read_smoke_test_text()
    missing_smoke_coverage = []
    for case in cases:
        fixture_name = Path(case["fixturePath"]).stem
        pattern = re.compile(
            r'fixtureData\(\s*"'
            + re.escape(fixture_name)
            + r'"\s*,\s*subdirectory:\s*"Fixtures/golden"'
        )
        if not pattern.search(smoke_text):
            missing_smoke_coverage.append(case["id"])
    if missing_smoke_coverage:
        fail(f"planned cases missing smoke fixture execution: {', '.join(missing_smoke_coverage)}")


def print_register_commands(cases, android_output_dir):
    output_dir = Path(android_output_dir)
    for case in cases:
        android_output = output_dir / Path(case["plannedOutputPath"]).name
        args = [
            REGISTER_SCRIPT,
            "--id",
            case["id"],
            "--kind",
            case["kind"],
            "--fixture-path",
            case["fixturePath"],
            "--android-output",
            str(android_output),
            "--output-path",
            case["plannedOutputPath"],
        ]
        for row_id in case["parityRows"]:
            args.extend(["--parity-row", row_id])
        print(" ".join(shlex.quote(arg) for arg in args))


def parse_args():
    parser = argparse.ArgumentParser(
        description="Validate planned synthetic Android golden cases and optionally print registration commands."
    )
    parser.add_argument(
        "--print-register-commands",
        metavar="ANDROID_OUTPUT_DIR",
        help="Print register-android-golden-case commands using files from ANDROID_OUTPUT_DIR.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    cases = load_plan()
    planned_rows = sorted({row_id for case in cases for row_id in case["parityRows"]})

    if args.print_register_commands:
        print_register_commands(cases, args.print_register_commands)
        return

    print(
        "android golden plan passed: "
        f"cases={len(cases)}, planned_rows={len(planned_rows)}, smoke_covered={len(cases)}"
    )


if __name__ == "__main__":
    main()
