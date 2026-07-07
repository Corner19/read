#!/usr/bin/env python3
import argparse
import hashlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCK_SCRIPT = ROOT / ".taskmaster/scripts/lock-android-artifact.py"
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
BASELINE_PATH = ROOT / "docs/compatibility/android-baseline.md"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
HEX64 = re.compile(r"[0-9a-f]{64}")


def fail(message):
    print(f"android artifact lock dry-run gate failed: {message}", file=sys.stderr)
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


def assert_unchanged(before, label):
    after = tracked_state()
    if after != before:
        fail(f"{label} mutated baseline evidence, baseline document, or golden manifest during dry-run")


def parse_sha(output, expected_type):
    match = re.search(rf"type={expected_type}, sha256=([0-9a-f]{{64}})", output)
    if not match:
        fail(f"{expected_type} dry-run output did not contain a 64-character sha256: {output.strip()}")
    sha = match.group(1)
    if not HEX64.fullmatch(sha):
        fail(f"{expected_type} dry-run sha256 is invalid")
    return sha


def apk_dry_run(temp_dir):
    apk_path = temp_dir / "synthetic-legado.apk"
    apk_path.write_bytes(b"synthetic apk bytes for lock dry-run only\n")
    expected_sha = file_digest(apk_path)
    before = tracked_state()
    result = run(
        [
            str(LOCK_SCRIPT),
            "--apk-path",
            str(apk_path),
            "--apk-url",
            "https://download.example.invalid/legado.apk",
            "--evidence-note",
            "Synthetic dry-run APK lock validation; no artifact is committed.",
            "--checked-at",
            "2026-07-04",
            "--dry-run",
        ]
    )
    actual_sha = parse_sha(result.stdout, "apk")
    if actual_sha != expected_sha:
        fail(f"APK dry-run sha256 mismatch: expected={expected_sha}, actual={actual_sha}")
    assert_unchanged(before, "APK dry-run")


def source_dry_run():
    before = tracked_state()
    result = run(
        [
            str(LOCK_SCRIPT),
            "--source-repo",
            "https://source.example.invalid/legado.git",
            "--source-commit",
            "0123456789abcdef0123456789abcdef01234567",
            "--source-tag",
            "synthetic-lock-dry-run",
            "--source-build-inputs",
            "JDK 17, Gradle synthetic, Android Gradle Plugin synthetic, release flavor synthetic",
            "--evidence-note",
            "Synthetic dry-run source lock validation; no source baseline is committed.",
            "--checked-at",
            "2026-07-04",
            "--dry-run",
        ]
    )
    parse_sha(result.stdout, "source")
    assert_unchanged(before, "source dry-run")


def failure_dry_run():
    before = tracked_state()
    result = run(
        [
            str(LOCK_SCRIPT),
            "--apk-url",
            "https://download.example.invalid/legado.apk",
            "--sha256",
            "not-a-sha",
            "--evidence-note",
            "Synthetic dry-run failure validation.",
            "--checked-at",
            "2026-07-04",
            "--dry-run",
        ],
        expect_success=False,
    )
    if "sha256 must be a 64-character hex digest" not in result.stderr:
        fail("invalid-sha dry-run did not report the expected validation error")
    assert_unchanged(before, "invalid-sha dry-run")


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Verify that lock-android-artifact.py --dry-run validates APK and "
            "source locks without mutating repository evidence, baseline docs, or the golden manifest."
        )
    )
    parser.parse_args()


def main():
    parse_args()
    with tempfile.TemporaryDirectory(prefix="read-android-lock-dry-run-") as temp:
        apk_dry_run(Path(temp))
    source_dry_run()
    failure_dry_run()
    print("android artifact lock dry-run gate passed: apk=ok, source=ok, invalid_sha=blocked")


if __name__ == "__main__":
    main()
