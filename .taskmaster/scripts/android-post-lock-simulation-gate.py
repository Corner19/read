#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROTECTED_PATHS = [
    ROOT / "docs/compatibility/android-baseline-evidence.json",
    ROOT / "docs/compatibility/android-baseline.md",
    ROOT / "docs/compatibility/android-golden/manifest.json",
    ROOT / "docs/compatibility/parity-matrix.md",
]


def fail(message):
    print(f"android post-lock simulation gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def file_digest(path):
    if not path.exists():
        return {"exists": False, "sha256": None}
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"exists": True, "sha256": digest.hexdigest()}


def protected_state():
    return {str(path.relative_to(ROOT)): file_digest(path) for path in PROTECTED_PATHS}


def assert_original_unchanged(before):
    after = protected_state()
    if after != before:
        fail(f"simulation mutated original protected files: before={before} after={after}")


def copy_path(source, destination):
    if source.is_dir():
        shutil.copytree(source, destination)
    elif source.is_file():
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, destination)
    else:
        fail(f"missing required source path {source.relative_to(ROOT)}")


def prepare_workspace(workspace):
    copy_path(ROOT / ".taskmaster/scripts", workspace / ".taskmaster/scripts")
    copy_path(ROOT / "docs/compatibility", workspace / "docs/compatibility")
    copy_path(
        ROOT / "Sources/ReadCompatibilitySmokeTests",
        workspace / "Sources/ReadCompatibilitySmokeTests",
    )
    copy_path(
        ROOT / "docs/release/final-acceptance-audit.md",
        workspace / "docs/release/final-acceptance-audit.md",
    )


def run(workspace, command):
    result = subprocess.run(command, cwd=workspace, text=True, capture_output=True)
    if result.returncode != 0:
        if result.stdout:
            print(result.stdout, file=sys.stderr, end="")
        if result.stderr:
            print(result.stderr, file=sys.stderr, end="")
        fail(f"simulation command failed: {' '.join(str(part) for part in command)}")
    return result.stdout.strip()


def run_expect_fail(workspace, command, expected_text):
    result = subprocess.run(command, cwd=workspace, text=True, capture_output=True)
    if result.returncode == 0:
        fail(f"simulation command unexpectedly succeeded: {' '.join(str(part) for part in command)}")
    combined = f"{result.stdout}\n{result.stderr}"
    if expected_text not in combined:
        fail(
            "simulation command did not report expected blocker "
            f"'{expected_text}': {' '.join(str(part) for part in command)}\n{combined.strip()}"
        )


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing JSON file {path}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path}: {error}")


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def lock_synthetic_artifact(workspace, mode):
    if mode == "apk":
        return lock_synthetic_apk(workspace)
    if mode == "source":
        return lock_synthetic_source(workspace)
    fail(f"unknown simulation lock mode: {mode}")


def lock_synthetic_apk(workspace):
    apk_path = workspace / "synthetic-legado.apk"
    apk_path.write_bytes(b"synthetic apk bytes for post-lock simulation only\n")
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/lock-android-artifact.py"),
            "--apk-path",
            str(apk_path),
            "--apk-url",
            "https://download.example.invalid/legado.apk",
            "--evidence-note",
            "Synthetic post-lock simulation artifact; not an Android behavior baseline.",
            "--checked-at",
            "2026-07-04",
        ],
    )
    evidence = read_json(workspace / "docs/compatibility/android-baseline-evidence.json")
    artifact = evidence.get("officialArtifact", {})
    if artifact.get("artifactLocked") is not True:
        fail("simulation lock did not mark artifactLocked=true")
    sha = artifact.get("sha256")
    if not isinstance(sha, str) or len(sha) != 64:
        fail("simulation lock did not produce a 64-character sha256")
    if artifact.get("artifactType") != "apk":
        fail("simulation APK lock did not record artifactType=apk")
    return sha


def lock_synthetic_source(workspace):
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/lock-android-artifact.py"),
            "--source-repo",
            "https://source.example.invalid/legado.git",
            "--source-commit",
            "0123456789abcdef0123456789abcdef01234567",
            "--source-tag",
            "synthetic-post-lock-simulation",
            "--source-build-inputs",
            "JDK 17, Gradle synthetic, Android Gradle Plugin synthetic, release flavor synthetic",
            "--evidence-note",
            "Synthetic post-lock source simulation baseline; not an Android behavior baseline.",
            "--checked-at",
            "2026-07-04",
        ],
    )
    evidence = read_json(workspace / "docs/compatibility/android-baseline-evidence.json")
    artifact = evidence.get("officialArtifact", {})
    if artifact.get("artifactLocked") is not True:
        fail("simulation source lock did not mark artifactLocked=true")
    if artifact.get("artifactType") != "source":
        fail("simulation source lock did not record artifactType=source")
    sha = artifact.get("sha256")
    if not isinstance(sha, str) or len(sha) != 64:
        fail("simulation source lock did not produce a 64-character baseline fingerprint")
    baseline_doc = (workspace / "docs/compatibility/android-baseline.md").read_text(encoding="utf-8")
    if "Source repository" not in baseline_doc or "source-baseline fingerprint" not in baseline_doc:
        fail("simulation source lock did not write source details into android-baseline.md")
    return sha


def export_bundle(workspace):
    bundle_dir = workspace / "bundle"
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/export-android-golden-bundle.py"),
            "--output-dir",
            str(bundle_dir),
        ],
    )
    return bundle_dir


def populate_outputs(bundle_dir):
    manifest = read_json(bundle_dir / "android-golden-bundle.json")
    cases = manifest.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("simulation bundle has no cases")
    for case in cases:
        fixture = read_json(bundle_dir / case["fixtureFile"])
        if "androidExpected" not in fixture:
            fail(f"{case.get('id')}: fixture missing androidExpected")
        write_json(bundle_dir / case["androidOutputFile"], {"androidOutput": fixture["androidExpected"]})
    return manifest


def register_outputs(workspace, bundle_dir):
    run(workspace, [str(workspace / ".taskmaster/scripts/audit-android-golden-collection.py"), "--bundle-dir", str(bundle_dir)])
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/register-android-golden-bundle.py"),
            "--bundle-dir",
            str(bundle_dir),
            "--register",
            "--generator",
            "android-post-lock-simulation-gate.py",
            "--generated-at",
            "2026-07-04T00:00:00Z",
        ],
    )
    manifest = read_json(workspace / "docs/compatibility/android-golden/manifest.json")
    cases = manifest.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("simulation registration did not add Android golden cases")
    for case in cases:
        expected_sha = case.get("androidExpectedSha256")
        if not isinstance(expected_sha, str) or not re.fullmatch(r"[0-9a-f]{64}", expected_sha):
            fail(f"{case.get('id')}: simulation registration missing androidExpectedSha256")
    return len(cases)


def assert_registered_expected_sha_guard(workspace):
    manifest_path = workspace / "docs/compatibility/android-golden/manifest.json"
    original_text = manifest_path.read_text(encoding="utf-8")
    try:
        manifest = json.loads(original_text)
        manifest["cases"][0].pop("androidExpectedSha256", None)
        write_json(manifest_path, manifest)
        run_expect_fail(
            workspace,
            [str(workspace / ".taskmaster/scripts/android-golden-gate.py")],
            "androidExpectedSha256",
        )
        run_expect_fail(
            workspace,
            [str(workspace / ".taskmaster/scripts/android-golden-complete-gate.py")],
            "androidExpectedSha256",
        )

        manifest = json.loads(original_text)
        manifest["cases"][0]["androidExpectedSha256"] = "0" * 64
        write_json(manifest_path, manifest)
        run_expect_fail(
            workspace,
            [str(workspace / ".taskmaster/scripts/android-golden-gate.py")],
            "androidExpectedSha256 mismatch",
        )
        run_expect_fail(
            workspace,
            [str(workspace / ".taskmaster/scripts/android-golden-complete-gate.py")],
            "androidExpectedSha256 mismatch",
        )
    finally:
        manifest_path.write_text(original_text, encoding="utf-8")


def assert_verified_status_requires_complete_plan(workspace):
    manifest_path = workspace / "docs/compatibility/android-golden/manifest.json"
    original_text = manifest_path.read_text(encoding="utf-8")
    try:
        manifest = json.loads(original_text)
        manifest["status"] = "Golden Outputs Verified"
        manifest["cases"] = manifest.get("cases", [])[:-1]
        write_json(manifest_path, manifest)
        run_expect_fail(
            workspace,
            [str(workspace / ".taskmaster/scripts/android-golden-gate.py")],
            "Golden Outputs Verified status is missing planned cases",
        )
    finally:
        manifest_path.write_text(original_text, encoding="utf-8")


def complete_and_promote(workspace):
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/android-golden-complete-gate.py"),
            "--mark-verified",
            "--generated-at",
            "2026-07-04T00:00:00Z",
        ],
    )
    manifest = read_json(workspace / "docs/compatibility/android-golden/manifest.json")
    if manifest.get("status") != "Golden Outputs Verified":
        fail("simulation complete gate did not mark Golden Outputs Verified")
    promotion = run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/promote-android-behavior-parity.py"),
            "--all-verified",
            "--enable-policy",
        ],
    )
    if "promote android behavior parity updated" not in promotion:
        fail(f"simulation promotion produced unexpected output: {promotion}")
    evidence = read_json(workspace / "docs/compatibility/android-baseline-evidence.json")
    policy = evidence.get("policy", {})
    if policy.get("allowBehaviorCompatible") is not True or policy.get("allowEquivalentStatus") is not True:
        fail("simulation promotion did not enable behavior/equivalent policy")
    matrix = (workspace / "docs/compatibility/parity-matrix.md").read_text(encoding="utf-8")
    behavior_rows = [
        line for line in matrix.splitlines()
        if line.startswith("| ") and not line.startswith("| ID ") and not line.startswith("| ---")
        and re.search(r"\| Equivalent \| Yes \| Yes \|", line)
    ]
    manifest = read_json(workspace / "docs/compatibility/android-golden/manifest.json")
    expected_rows = len({row_id for case in manifest.get("cases", []) for row_id in case.get("parityRows", [])})
    if len(behavior_rows) != expected_rows:
        fail(f"simulation promotion expected {expected_rows} verified behavior rows, got {len(behavior_rows)}")
    return expected_rows


def run_final_checks(workspace):
    run(workspace, [str(workspace / ".taskmaster/scripts/android-baseline-gate.py")])
    run(workspace, [str(workspace / ".taskmaster/scripts/android-artifact-evidence-gate.py")])
    run(workspace, [str(workspace / ".taskmaster/scripts/android-golden-gate.py")])
    run(workspace, [str(workspace / ".taskmaster/scripts/android-golden-complete-gate.py")])
    run(workspace, [str(workspace / ".taskmaster/scripts/parity-regression.py")])


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Simulate the positive Android artifact lock -> golden registration -> "
            "complete gate -> parity promotion path in a temporary workspace. "
            "Runs both synthetic APK and source lock modes. This uses synthetic "
            "outputs and does not prove Android behavior parity."
        )
    )
    parser.parse_args()


def run_mode(mode):
    with tempfile.TemporaryDirectory(prefix=f"read-android-post-lock-{mode}-simulation-") as temp:
        workspace = Path(temp) / "workspace"
        workspace.mkdir(parents=True)
        prepare_workspace(workspace)
        artifact_sha = lock_synthetic_artifact(workspace, mode)
        bundle_dir = export_bundle(workspace)
        bundle = populate_outputs(bundle_dir)
        registered = register_outputs(workspace, bundle_dir)
        assert_registered_expected_sha_guard(workspace)
        assert_verified_status_requires_complete_plan(workspace)
        promoted = complete_and_promote(workspace)
        run_final_checks(workspace)
    return {
        "mode": mode,
        "artifactSha": artifact_sha,
        "cases": bundle.get("caseCount"),
        "plannedRows": len(bundle.get("plannedRows", [])),
        "registered": registered,
        "promoted": promoted,
    }


def main():
    parse_args()
    before = protected_state()
    results = [run_mode("apk"), run_mode("source")]
    assert_original_unchanged(before)
    rendered = "; ".join(
        (
            f"{result['mode']}:artifact_sha={result['artifactSha']},"
            f"cases={result['cases']},planned_rows={result['plannedRows']},"
            f"registered={result['registered']},promoted={result['promoted']}"
        )
        for result in results
    )
    print(
        "android post-lock simulation gate passed: "
        + rendered
    )


if __name__ == "__main__":
    main()
