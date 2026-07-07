#!/usr/bin/env python3
import hashlib
import json
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
INTAKE_SCRIPT = ROOT / ".taskmaster/scripts/android-artifact-intake-checklist.py"
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
BASELINE_PATH = ROOT / "docs/compatibility/android-baseline.md"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"


def fail(message):
    print(f"android artifact intake gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def file_digest(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def tracked_state():
    return {
        "evidence": file_digest(EVIDENCE_PATH),
        "baseline": file_digest(BASELINE_PATH),
        "manifest": file_digest(MANIFEST_PATH),
    }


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
    return result


def write_synthetic_apk(path, manifest=b"<manifest package='io.legado.app.release' />"):
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("AndroidManifest.xml", manifest)
        archive.writestr("classes.dex", b"dex\n035\0synthetic intake validation only")


def assert_unchanged(before, label):
    after = tracked_state()
    if after != before:
        fail(f"{label} mutated baseline evidence, baseline document, or golden manifest")


def apk_intake(temp_dir):
    apk_path = temp_dir / "synthetic-legado.apk"
    write_synthetic_apk(apk_path)
    expected_sha = file_digest(apk_path)
    before = tracked_state()
    result = run(
        [
            str(INTAKE_SCRIPT),
            "--apk-path",
            str(apk_path),
            "--apk-url",
            "https://download.example.invalid/legado.apk",
            "--expected-sha256",
            expected_sha,
            "--evidence-note",
            "Synthetic intake validation; no artifact is committed.",
            "--checked-at",
            "2026-07-04",
            "--allow-existing-lock",
            "--json",
        ]
    )
    summary = json.loads(result.stdout)
    artifact = summary.get("artifact", {})
    if artifact.get("type") != "apk":
        fail("APK intake did not report type=apk")
    if artifact.get("sha256") != expected_sha:
        fail("APK intake did not report the expected SHA-256")
    container = artifact.get("apkContainer", {})
    if container.get("hasAndroidManifest") is not True:
        fail("APK intake did not validate AndroidManifest.xml")
    if container.get("hasDex") is not True:
        fail("APK intake did not report the synthetic classes dex entry")
    expected_cases = len(json.loads((ROOT / "docs/compatibility/android-golden/planned-cases.json").read_text(encoding="utf-8"))["cases"])
    if summary.get("plannedGolden", {}).get("cases") != expected_cases:
        fail(f"APK intake did not report {expected_cases} planned golden cases")
    if "--dry-run" not in artifact.get("dryRunLockCommand", ""):
        fail("APK intake did not print a dry-run lock command")
    if "--dry-run" in artifact.get("formalLockCommand", ""):
        fail("APK intake formal lock command unexpectedly contains --dry-run")
    if "android artifact intake checklist passed" not in result.stderr:
        fail("APK intake did not print the pass marker")
    assert_unchanged(before, "APK intake")


def source_intake():
    before = tracked_state()
    result = run(
        [
            str(INTAKE_SCRIPT),
            "--source-repo",
            "https://source.example.invalid/legado.git",
            "--source-commit",
            "0123456789abcdef0123456789abcdef01234567",
            "--source-tag",
            "synthetic-intake",
            "--source-build-inputs",
            "JDK 17, Gradle synthetic, Android Gradle Plugin synthetic, release flavor synthetic",
            "--evidence-note",
            "Synthetic source intake validation; no source baseline is committed.",
            "--checked-at",
            "2026-07-04",
            "--allow-existing-lock",
            "--json",
        ]
    )
    summary = json.loads(result.stdout)
    artifact = summary.get("artifact", {})
    if artifact.get("type") != "source":
        fail("source intake did not report type=source")
    if len(artifact.get("sha256", "")) != 64:
        fail("source intake did not report a 64-character fingerprint")
    if "--source-tag synthetic-intake" not in artifact.get("formalLockCommand", ""):
        fail("source intake did not include the source tag in the lock command")
    assert_unchanged(before, "source intake")


def mismatch_intake(temp_dir):
    apk_path = temp_dir / "synthetic-mismatch.apk"
    write_synthetic_apk(apk_path)
    before = tracked_state()
    result = run(
        [
            str(INTAKE_SCRIPT),
            "--apk-path",
            str(apk_path),
            "--apk-url",
            "https://download.example.invalid/legado.apk",
            "--expected-sha256",
            "0" * 64,
            "--evidence-note",
            "Synthetic mismatch validation.",
            "--checked-at",
            "2026-07-04",
            "--allow-existing-lock",
            "--json",
        ],
        expect_success=False,
    )
    if "expected SHA-256 does not match APK" not in result.stderr:
        fail("mismatch intake did not report the expected error")
    assert_unchanged(before, "mismatch intake")


def malformed_apk_intake(temp_dir):
    apk_path = temp_dir / "synthetic-malformed.apk"
    apk_path.write_bytes(b"synthetic malformed apk bytes\n")
    before = tracked_state()
    result = run(
        [
            str(INTAKE_SCRIPT),
            "--apk-path",
            str(apk_path),
            "--apk-url",
            "https://download.example.invalid/legado.apk",
            "--evidence-note",
            "Synthetic malformed APK validation.",
            "--checked-at",
            "2026-07-04",
            "--allow-existing-lock",
            "--json",
        ],
        expect_success=False,
    )
    if "valid ZIP/APK container" not in result.stderr:
        fail("malformed APK intake did not report the expected container error")
    assert_unchanged(before, "malformed APK intake")


def repo_path_intake():
    apk_path = ROOT / ".taskmaster/synthetic-inside-repo.apk"
    apk_path.write_bytes(b"synthetic inside repo apk validation\n")
    try:
        before = tracked_state()
        result = run(
            [
                str(INTAKE_SCRIPT),
                "--apk-path",
                str(apk_path),
                "--apk-url",
                "https://download.example.invalid/legado.apk",
                "--evidence-note",
                "Synthetic repo path validation.",
                "--checked-at",
                "2026-07-04",
                "--allow-existing-lock",
                "--json",
            ],
            expect_success=False,
        )
        if "APK path is inside this repository" not in result.stderr:
            fail("repo-path intake did not report the expected error")
        assert_unchanged(before, "repo-path intake")
    finally:
        apk_path.unlink(missing_ok=True)


def main():
    with tempfile.TemporaryDirectory(prefix="read-android-intake-") as temp:
        temp_dir = Path(temp)
        apk_intake(temp_dir)
        mismatch_intake(temp_dir)
        malformed_apk_intake(temp_dir)
    source_intake()
    repo_path_intake()
    print("android artifact intake gate passed: apk=ok, source=ok, mismatch=blocked, malformed=blocked, repo_path=blocked")


if __name__ == "__main__":
    main()
