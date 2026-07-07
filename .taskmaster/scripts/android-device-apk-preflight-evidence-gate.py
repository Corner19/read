#!/usr/bin/env python3
import argparse
import contextlib
import io
import json
import os
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE_EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
DEFAULT_ENV = "READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH"
HEX64 = re.compile(r"[0-9a-f]{64}")
SECRET_TEXT = re.compile(
    r"("
    r"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}|"
    r"(?:password|token|secret|cookie|authorization)\s*[:=]\s*[^,\s}\]]+|"
    r"-----BEGIN [A-Z ]+PRIVATE KEY-----"
    r")",
    re.IGNORECASE,
)


def fail(message):
    print(f"android device APK preflight evidence gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing evidence file {path}")
    except json.JSONDecodeError as error:
        fail(f"invalid evidence JSON {path}: {error}")


def baseline():
    evidence = read_json(BASELINE_EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    return {
        "artifactLocked": artifact.get("artifactLocked"),
        "status": artifact.get("status"),
        "artifactType": artifact.get("artifactType"),
        "sha256": artifact.get("sha256"),
        "apkUrl": artifact.get("apkUrl"),
        "localArtifactName": artifact.get("localArtifactName"),
    }


def assert_no_secret_text(path):
    text = path.read_text(encoding="utf-8")
    match = SECRET_TEXT.search(text)
    if match:
        fail(f"evidence contains secret-like text near: {match.group(0)[:48]}")


def require_non_empty_string(value, path):
    if not isinstance(value, str) or not value.strip():
        fail(f"{path} must be a non-empty string")


def require_sha256(value, path):
    if not isinstance(value, str) or not HEX64.fullmatch(value):
        fail(f"{path} must be a lowercase SHA-256 hash")


def validate_skipped(evidence):
    require_non_empty_string(evidence.get("checkedAt"), "checkedAt")
    require_non_empty_string(evidence.get("reason"), "reason")
    missing = evidence.get("missingExternalInputs")
    if not isinstance(missing, list) or not missing:
        fail("skipped evidence must list missingExternalInputs")


def validate_passed(evidence, locked):
    if locked["artifactLocked"] is not True or locked["status"] != "Locked":
        fail("Android artifact baseline is not locked")
    if locked["artifactType"] != "apk":
        fail("device APK preflight evidence only applies to APK baselines")
    require_sha256(locked["sha256"], "locked baseline sha256")

    require_non_empty_string(evidence.get("checkedAt"), "checkedAt")
    require_non_empty_string(evidence.get("packageName"), "packageName")
    require_non_empty_string(evidence.get("remoteApkPath"), "remoteApkPath")
    if evidence.get("pulledApkPath") is not None:
        fail("pulledApkPath must be null in committed/sanitized evidence")

    require_sha256(evidence.get("expectedSha256"), "expectedSha256")
    require_sha256(evidence.get("actualSha256"), "actualSha256")
    if evidence.get("expectedSha256") != locked["sha256"]:
        fail("expectedSha256 does not match the locked Android baseline")
    if evidence.get("actualSha256") != locked["sha256"]:
        fail("actualSha256 does not match the locked Android baseline")
    if evidence.get("artifactMatched") is not True:
        fail("artifactMatched must be true")
    if evidence.get("status") != "passed":
        fail("status must be passed for matched APK evidence")

    if evidence.get("lockedApkUrl") != locked["apkUrl"]:
        fail("lockedApkUrl does not match baseline evidence")
    if evidence.get("lockedLocalArtifactName") != locked["localArtifactName"]:
        fail("lockedLocalArtifactName does not match baseline evidence")


def validate_evidence(path):
    assert_no_secret_text(path)
    evidence = read_json(path)
    if evidence.get("schemaVersion") != 1:
        fail("schemaVersion must be 1")
    status = evidence.get("status")
    if status == "skipped":
        validate_skipped(evidence)
    elif status == "passed":
        validate_passed(evidence, baseline())
    else:
        fail("status must be skipped or passed")
    return status


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def run_self_test():
    locked = baseline()
    if locked["artifactType"] != "apk":
        print("android device APK preflight evidence gate skipped: locked baseline is not an APK")
        return

    good = {
        "schemaVersion": 1,
        "checkedAt": "2026-07-04T00:00:00Z",
        "status": "passed",
        "packageName": "io.legado.app.release",
        "remoteApkPath": "/data/app/io.legado.app.release/base.apk",
        "pulledApkPath": None,
        "expectedSha256": locked["sha256"],
        "actualSha256": locked["sha256"],
        "artifactMatched": True,
        "lockedApkUrl": locked["apkUrl"],
        "lockedLocalArtifactName": locked["localArtifactName"],
    }
    skipped = {
        "schemaVersion": 1,
        "checkedAt": "2026-07-04T00:00:00Z",
        "status": "skipped",
        "reason": "Template only. adb and Android evidence device were not supplied.",
        "missingExternalInputs": ["adb", "android-device"],
    }
    bad_sha = dict(good)
    bad_sha["actualSha256"] = "0" * 64
    leaked_path = dict(good)
    leaked_path["pulledApkPath"] = "/tmp/installed-base.apk"

    def expect_failure(path):
        error_output = io.StringIO()
        try:
            with contextlib.redirect_stderr(error_output):
                validate_evidence(path)
        except SystemExit as error:
            if error.code != 0:
                return
        fail(f"{path.name} unexpectedly passed")

    with tempfile.TemporaryDirectory(prefix="read-apk-preflight-evidence-") as temp:
        temp_dir = Path(temp)
        for name, value in [("good.json", good), ("skipped.json", skipped)]:
            path = temp_dir / name
            write_json(path, value)
            validate_evidence(path)

        for name, value in [("bad-sha.json", bad_sha), ("leaked-path.json", leaked_path)]:
            path = temp_dir / name
            write_json(path, value)
            expect_failure(path)

    print("android device APK preflight evidence gate passed: passed=ok, skipped=ok, mismatch=blocked, pulled_path=blocked")


def parse_args():
    parser = argparse.ArgumentParser(
        description="Validate sanitized JSON evidence produced by android-device-apk-preflight.py --json."
    )
    parser.add_argument("--evidence-path", help=f"Evidence JSON path. Env fallback: {DEFAULT_ENV}.")
    parser.add_argument("--self-test", action="store_true", help="Run local synthetic evidence validation tests.")
    return parser.parse_args()


def main():
    args = parse_args()
    if args.self_test:
        run_self_test()
        return

    evidence_path = args.evidence_path or os.environ.get(DEFAULT_ENV)
    if not evidence_path:
        print("android device APK preflight evidence gate passed: skipped=no evidence path")
        return

    path = Path(evidence_path).expanduser().resolve()
    status = validate_evidence(path)
    print(f"android device APK preflight evidence gate passed: status={status}, path={path}")


if __name__ == "__main__":
    main()
