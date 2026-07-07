#!/usr/bin/env python3
import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
PLAN_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
REGISTER_SCRIPT = ROOT / ".taskmaster/scripts/register-android-golden-case.py"
COMPLETE_SCRIPT = ROOT / ".taskmaster/scripts/android-golden-complete-gate.py"
PROMOTE_SCRIPT = ROOT / ".taskmaster/scripts/promote-android-behavior-parity.py"


def fail(message):
    print(f"android behavior claim block gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def file_digest(path):
    if not path.exists():
        return {"exists": False, "sha256": None}
    if not path.is_file():
        fail(f"expected file path, got non-file: {path.relative_to(ROOT)}")
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"exists": True, "sha256": digest.hexdigest()}


def state(paths):
    return {str(path.relative_to(ROOT)): file_digest(path) for path in paths}


def assert_state_unchanged(before, paths, label):
    after = state(paths)
    if after != before:
        fail(f"{label} mutated protected files: before={before} after={after}")


def run_expect_fail(command, expected_text, protected_paths, label):
    before = state(protected_paths)
    result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True)
    if result.returncode == 0:
        fail(f"{label} unexpectedly succeeded")
    combined = f"{result.stdout}\n{result.stderr}"
    if expected_text not in combined:
        fail(f"{label} did not report expected blocker '{expected_text}'; output={combined.strip()}")
    assert_state_unchanged(before, protected_paths, label)


def first_planned_case():
    plan = read_json(PLAN_PATH)
    cases = plan.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("planned-cases must contain at least one case")
    case = cases[0]
    for field in ["id", "kind", "fixturePath", "plannedOutputPath", "parityRows"]:
        if field not in case:
            fail(f"first planned case is missing {field}")
    parity_rows = case.get("parityRows")
    if not isinstance(parity_rows, list) or not parity_rows:
        fail("first planned case parityRows must be non-empty")
    return case


def temp_android_output(case, temp_dir):
    fixture_path = ROOT / case["fixturePath"]
    fixture = read_json(fixture_path)
    if "androidExpected" not in fixture:
        fail(f"{case['id']}: fixture does not contain androidExpected")
    output_path = temp_dir / f"{case['id']}.android.json"
    write_json(output_path, {"androidOutput": fixture["androidExpected"]})
    return output_path


def register_block(case, temp_dir):
    planned_output = ROOT / case["plannedOutputPath"]
    android_output = temp_android_output(case, temp_dir)
    command = [
        str(REGISTER_SCRIPT),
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
        "--parity-row",
        case["parityRows"][0],
    ]
    run_expect_fail(
        command,
        "Android artifact/source baseline must be locked before registering Android golden outputs",
        [EVIDENCE_PATH, MANIFEST_PATH, planned_output],
        "register before artifact lock",
    )


def complete_block():
    run_expect_fail(
        [str(COMPLETE_SCRIPT), "--mark-verified"],
        "Android artifact/source baseline must be locked before complete golden verification",
        [EVIDENCE_PATH, MANIFEST_PATH],
        "complete golden before artifact lock",
    )


def promote_block(case):
    run_expect_fail(
        [str(PROMOTE_SCRIPT), "--row", case["parityRows"][0], "--enable-policy", "--dry-run"],
        "complete golden gate must pass before promotion",
        [EVIDENCE_PATH, MANIFEST_PATH, MATRIX_PATH],
        "promote behavior parity before verified golden outputs",
    )


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Verify that Android behavior claims are blocked while the Android "
            "artifact/source baseline and golden outputs are not verified."
        )
    )
    parser.parse_args()


def main():
    parse_args()
    evidence = read_json(EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    if artifact.get("artifactLocked") is True:
        print("android behavior claim block gate skipped: artifact baseline is locked")
        return

    case = first_planned_case()
    with tempfile.TemporaryDirectory(prefix="read-android-behavior-claim-block-") as temp:
        register_block(case, Path(temp))
    complete_block()
    promote_block(case)
    print(
        "android behavior claim block gate passed: "
        "register=blocked, complete=blocked, promote=blocked"
    )


if __name__ == "__main__":
    main()
