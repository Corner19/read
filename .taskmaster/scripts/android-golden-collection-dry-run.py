#!/usr/bin/env python3
import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EXPORT_SCRIPT = ROOT / ".taskmaster/scripts/export-android-golden-bundle.py"
AUDIT_SCRIPT = ROOT / ".taskmaster/scripts/audit-android-golden-collection.py"
REGISTER_BUNDLE_SCRIPT = ROOT / ".taskmaster/scripts/register-android-golden-bundle.py"


def fail(message):
    print(f"android golden collection dry run failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path}: {error}")


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def run(command, expect_success=True):
    result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True)
    if expect_success and result.returncode != 0:
        if result.stdout:
            print(result.stdout, file=sys.stderr, end="")
        if result.stderr:
            print(result.stderr, file=sys.stderr, end="")
        fail(f"command failed: {' '.join(str(part) for part in command)}")
    if not expect_success and result.returncode == 0:
        fail(f"command unexpectedly succeeded: {' '.join(str(part) for part in command)}")
    return result.stdout.strip()


def populate_outputs(bundle_dir):
    manifest = read_json(bundle_dir / "android-golden-bundle.json")
    cases = manifest.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("bundle manifest cases must be a non-empty array")

    for case in cases:
        case_id = case.get("id")
        fixture_file = case.get("fixtureFile")
        output_file = case.get("androidOutputFile")
        if not isinstance(case_id, str) or not isinstance(fixture_file, str) or not isinstance(output_file, str):
            fail("bundle case must contain id, fixtureFile, and androidOutputFile strings")

        fixture_path = (bundle_dir / fixture_file).resolve()
        output_path = (bundle_dir / output_file).resolve()
        if not fixture_path.is_relative_to(bundle_dir.resolve()):
            fail(f"{case_id}: fixtureFile must stay inside bundle")
        if not output_path.is_relative_to(bundle_dir.resolve()):
            fail(f"{case_id}: androidOutputFile must stay inside bundle")

        fixture = read_json(fixture_path)
        if "androidExpected" not in fixture:
            fail(f"{case_id}: fixture does not contain androidExpected")
        write_json(output_path, {"androidOutput": fixture["androidExpected"]})
    return manifest


def count_register_commands(bundle_dir):
    script = bundle_dir / "register-commands.sh"
    try:
        lines = script.read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        fail("bundle is missing register-commands.sh")
    return len([line for line in lines if "register-android-golden-case.py" in line])


def assert_contract_required(bundle_dir):
    contract_path = bundle_dir / "android-golden-collection-contract.json"
    if not contract_path.is_file():
        fail("bundle is missing android-golden-collection-contract.json")
    contract_text = contract_path.read_text(encoding="utf-8")
    contract_path.unlink()
    try:
        result = subprocess.run(
            [str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--allow-missing"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            fail("audit unexpectedly succeeded without android-golden-collection-contract.json")
        if "android-golden-collection-contract.json" not in result.stderr:
            fail("audit did not report the missing collection contract")
    finally:
        contract_path.write_text(contract_text, encoding="utf-8")


def assert_collector_manifest_required(bundle_dir):
    collector_path = bundle_dir / "android-golden-collector-manifest.json"
    if not collector_path.is_file():
        fail("bundle is missing android-golden-collector-manifest.json")
    collector_text = collector_path.read_text(encoding="utf-8")
    collector_path.unlink()
    try:
        result = subprocess.run(
            [str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--allow-missing"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            fail("audit unexpectedly succeeded without android-golden-collector-manifest.json")
        if "android-golden-collector-manifest.json" not in result.stderr:
            fail("audit did not report the missing collector manifest")
    finally:
        collector_path.write_text(collector_text, encoding="utf-8")


def assert_collector_worksheet_required(bundle_dir):
    worksheet_path = bundle_dir / "android-golden-collector-worksheet.md"
    if not worksheet_path.is_file():
        fail("bundle is missing android-golden-collector-worksheet.md")
    worksheet_text = worksheet_path.read_text(encoding="utf-8")
    worksheet_path.unlink()
    try:
        result = subprocess.run(
            [str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--allow-missing"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            fail("audit unexpectedly succeeded without android-golden-collector-worksheet.md")
        if "android-golden-collector-worksheet.md" not in result.stderr:
            fail("audit did not report the missing collector worksheet")
    finally:
        worksheet_path.write_text(worksheet_text, encoding="utf-8")


def assert_locked_baseline_required(bundle_dir):
    manifest_path = bundle_dir / "android-golden-bundle.json"
    manifest = read_json(manifest_path)
    original_text = manifest_path.read_text(encoding="utf-8")
    manifest.pop("lockedBaseline", None)
    write_json(manifest_path, manifest)
    try:
        result = subprocess.run(
            [str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--allow-missing"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            fail("audit unexpectedly succeeded without bundle lockedBaseline")
        if "lockedBaseline" not in result.stderr:
            fail("audit did not report the missing bundle lockedBaseline")
    finally:
        manifest_path.write_text(original_text, encoding="utf-8")


def assert_case_artifact_sha_required(bundle_dir):
    manifest_path = bundle_dir / "android-golden-bundle.json"
    manifest = read_json(manifest_path)
    original_text = manifest_path.read_text(encoding="utf-8")
    manifest["cases"][0]["artifactSha256"] = "0" * 64
    write_json(manifest_path, manifest)
    try:
        result = subprocess.run(
            [str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--allow-missing"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            fail("audit unexpectedly succeeded with a mismatched case artifactSha256")
        if "artifactSha256" not in result.stderr:
            fail("audit did not report the mismatched case artifactSha256")
    finally:
        manifest_path.write_text(original_text, encoding="utf-8")


def assert_expected_output_sha_required(bundle_dir):
    manifest_path = bundle_dir / "android-golden-bundle.json"
    collector_path = bundle_dir / "android-golden-collector-manifest.json"
    manifest = read_json(manifest_path)
    collector = read_json(collector_path)
    original_manifest_text = manifest_path.read_text(encoding="utf-8")
    original_collector_text = collector_path.read_text(encoding="utf-8")
    manifest["cases"][0].pop("androidExpectedSha256", None)
    collector["cases"][0].pop("androidExpectedSha256", None)
    write_json(manifest_path, manifest)
    write_json(collector_path, collector)
    try:
        result = subprocess.run(
            [str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--allow-missing"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            fail("audit unexpectedly succeeded without androidExpectedSha256")
        if "androidExpectedSha256" not in result.stderr:
            fail("audit did not report the missing androidExpectedSha256")
    finally:
        manifest_path.write_text(original_manifest_text, encoding="utf-8")
        collector_path.write_text(original_collector_text, encoding="utf-8")


def assert_expected_output_sha_mismatch_reported(bundle_dir):
    manifest_path = bundle_dir / "android-golden-bundle.json"
    collector_path = bundle_dir / "android-golden-collector-manifest.json"
    manifest = read_json(manifest_path)
    collector = read_json(collector_path)
    original_manifest_text = manifest_path.read_text(encoding="utf-8")
    original_collector_text = collector_path.read_text(encoding="utf-8")
    manifest["cases"][0]["androidExpectedSha256"] = "0" * 64
    collector["cases"][0]["androidExpectedSha256"] = "0" * 64
    write_json(manifest_path, manifest)
    write_json(collector_path, collector)
    try:
        result = subprocess.run(
            [str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--allow-missing"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            fail("audit unexpectedly succeeded with mismatched androidExpectedSha256")
        if "androidExpectedSha256 mismatch" not in result.stderr:
            fail("audit did not report the mismatched androidExpectedSha256")
    finally:
        manifest_path.write_text(original_manifest_text, encoding="utf-8")
        collector_path.write_text(original_collector_text, encoding="utf-8")


def assert_success_report(bundle_dir, manifest):
    report_path = bundle_dir / "successful-audit-report.json"
    audit_output = run([str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--report-path", str(report_path)])
    report = read_json(report_path)
    if report.get("status") != "complete":
        fail(f"successful audit report should be complete, got {report.get('status')}")
    summary = report.get("summary", {})
    if summary.get("passed") != manifest.get("caseCount") or summary.get("mismatched") != 0:
        fail("successful audit report summary does not match the populated bundle")
    return audit_output


def assert_incomplete_report(bundle_dir, manifest):
    output_file = manifest["cases"][0]["androidOutputFile"]
    output_path = (bundle_dir / output_file).resolve()
    output_text = output_path.read_text(encoding="utf-8")
    output_path.unlink()
    report_path = bundle_dir / "incomplete-audit-report.json"
    try:
        run([str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--allow-missing", "--report-path", str(report_path)])
        report = read_json(report_path)
        if report.get("status") != "incomplete":
            fail(f"incomplete audit report should be incomplete, got {report.get('status')}")
        if report.get("summary", {}).get("missing") != 1:
            fail("incomplete audit report should record exactly one missing output")
    finally:
        output_path.write_text(output_text, encoding="utf-8")


def assert_mismatch_report(bundle_dir, manifest):
    first_case = manifest["cases"][0]
    output_path = (bundle_dir / first_case["androidOutputFile"]).resolve()
    output_text = output_path.read_text(encoding="utf-8")
    write_json(output_path, {"androidOutput": {"mismatch": first_case["id"]}})
    report_path = bundle_dir / "mismatch-audit-report.json"
    try:
        result = subprocess.run(
            [str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir), "--report-path", str(report_path)],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            fail("audit unexpectedly succeeded with a mismatched Android output")
        if first_case["id"] not in result.stderr:
            fail("audit mismatch error did not mention the mismatched case id")
        report = read_json(report_path)
        if report.get("status") != "failed":
            fail(f"mismatch audit report should be failed, got {report.get('status')}")
        if report.get("summary", {}).get("mismatched") != 1:
            fail("mismatch audit report should record exactly one mismatched output")
        mismatched_cases = [case for case in report.get("cases", []) if case.get("status") == "mismatch"]
        if not mismatched_cases or not mismatched_cases[0].get("diffs"):
            fail("mismatch audit report should include JSON diffs")
    finally:
        output_path.write_text(output_text, encoding="utf-8")


def assert_bulk_register_dry_run(bundle_dir, manifest):
    output = run(
        [
            str(REGISTER_BUNDLE_SCRIPT),
            "--bundle-dir",
            str(bundle_dir),
            "--generator",
            "synthetic-dry-run",
            "--generated-at",
            "2026-07-04T00:00:00Z",
        ]
    )
    if f"cases={manifest.get('caseCount')}" not in output:
        fail("bulk register dry-run did not report the expected case count")


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Exercise the Android golden export/audit bundle path with synthetic "
            "androidExpected values in a temporary directory. This does not lock "
            "an artifact, register outputs, or prove Android behavior parity."
        )
    )
    parser.add_argument(
        "--keep-bundle",
        metavar="DIR",
        help="Optional directory to keep the dry-run bundle instead of deleting the temporary directory.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    if args.keep_bundle:
        bundle_dir = Path(args.keep_bundle).expanduser().resolve()
        if bundle_dir.exists() and any(bundle_dir.iterdir()):
            fail(f"--keep-bundle directory is not empty: {bundle_dir}")
        bundle_dir.mkdir(parents=True, exist_ok=True)
        cleanup = None
    else:
        cleanup = tempfile.TemporaryDirectory(prefix="read-android-golden-dry-run-")
        bundle_dir = Path(cleanup.name) / "bundle"

    try:
        run([str(EXPORT_SCRIPT), "--output-dir", str(bundle_dir)])
        manifest = populate_outputs(bundle_dir)
        audit_output = assert_success_report(bundle_dir, manifest)
        command_count = count_register_commands(bundle_dir)
        if command_count != manifest.get("caseCount"):
            fail(
                "register command count does not match bundle case count: "
                f"commands={command_count}, cases={manifest.get('caseCount')}"
            )
        assert_contract_required(bundle_dir)
        assert_collector_manifest_required(bundle_dir)
        assert_collector_worksheet_required(bundle_dir)
        assert_locked_baseline_required(bundle_dir)
        assert_case_artifact_sha_required(bundle_dir)
        assert_expected_output_sha_required(bundle_dir)
        assert_expected_output_sha_mismatch_reported(bundle_dir)
        assert_incomplete_report(bundle_dir, manifest)
        assert_mismatch_report(bundle_dir, manifest)
        assert_bulk_register_dry_run(bundle_dir, manifest)

        print(
            "android golden collection dry run passed: "
            f"cases={manifest.get('caseCount')}, planned_rows={len(manifest.get('plannedRows', []))}, "
            "audit_report=complete/incomplete/mismatch, "
            f"register_commands={command_count}, contract=required, collector_manifest=required, "
            "collector_worksheet=required, locked_baseline=required, "
            f"android_expected_sha=required, bulk_register=dry_run; {audit_output}"
        )
    finally:
        if cleanup is not None:
            cleanup.cleanup()


if __name__ == "__main__":
    main()
