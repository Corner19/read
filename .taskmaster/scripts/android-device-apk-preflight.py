#!/usr/bin/env python3
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE_EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
HEX64 = re.compile(r"[0-9a-f]{64}")


def fail(message):
    print(f"android device APK preflight failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def locked_apk_baseline():
    evidence = read_json(BASELINE_EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    if artifact.get("artifactLocked") is not True or artifact.get("status") != "Locked":
        fail("Android artifact baseline is not locked")
    if artifact.get("artifactType") != "apk":
        fail("device APK preflight only supports locked APK baselines")
    expected_sha = artifact.get("sha256")
    if not isinstance(expected_sha, str) or not HEX64.fullmatch(expected_sha):
        fail("locked APK baseline must have a valid 64-character SHA-256")
    return {
        "expectedSha256": expected_sha,
        "apkUrl": artifact.get("apkUrl"),
        "localArtifactName": artifact.get("localArtifactName"),
    }


def run_adb(adb, args):
    command = [adb, *args]
    result = subprocess.run(command, text=True, capture_output=True)
    if result.returncode != 0:
        output = (result.stdout + result.stderr).strip()
        fail(f"adb command failed: {' '.join(command)}\n{output}")
    return result.stdout.strip()


def installed_apk_paths(adb, package_name):
    output = run_adb(adb, ["shell", "pm", "path", package_name])
    paths = []
    for line in output.splitlines():
        line = line.strip().replace("\r", "")
        if not line:
            continue
        if not line.startswith("package:"):
            fail(f"unexpected pm path output line: {line}")
        paths.append(line[len("package:"):])
    if not paths:
        fail(f"package not found on connected Android device/emulator: {package_name}")
    return paths


def choose_base_apk(paths):
    base = [path for path in paths if path.endswith("/base.apk") or path.endswith("base.apk")]
    if len(base) == 1:
        return base[0]
    if len(paths) == 1:
        return paths[0]
    fail("installed package returned multiple APK paths and no unique base.apk")


def copy_remote_apk(adb, remote_path, output_dir):
    output_dir.mkdir(parents=True, exist_ok=True)
    local_path = output_dir / "installed-base.apk"
    run_adb(adb, ["pull", remote_path, str(local_path)])
    if not local_path.is_file():
        fail("adb pull did not create the expected local APK file")
    return local_path


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Verify that the connected Android device/emulator has the locked APK "
            "baseline installed before collecting Android golden outputs."
        )
    )
    parser.add_argument(
        "--package-name",
        default=os.environ.get("READ_ANDROID_PACKAGE_NAME", "io.legado.app.release"),
        help="Android package name to inspect. Default: io.legado.app.release.",
    )
    parser.add_argument("--adb", default=os.environ.get("ADB", "adb"), help="adb executable path.")
    parser.add_argument("--output-dir", help="Directory for the pulled APK. Defaults to a temporary directory.")
    parser.add_argument("--keep-pulled-apk", action="store_true", help="Keep the pulled APK when using a temporary directory.")
    parser.add_argument("--json", action="store_true", help="Print machine-readable JSON.")
    return parser.parse_args()


def main():
    args = parse_args()
    if not shutil.which(args.adb) and not Path(args.adb).is_file():
        fail(f"adb executable not found: {args.adb}")

    baseline = locked_apk_baseline()
    run_adb(args.adb, ["get-state"])
    paths = installed_apk_paths(args.adb, args.package_name)
    remote_path = choose_base_apk(paths)

    cleanup = None
    if args.output_dir:
        output_dir = Path(args.output_dir).expanduser().resolve()
    else:
        cleanup = tempfile.TemporaryDirectory(prefix="read-android-device-apk-")
        output_dir = Path(cleanup.name)

    try:
        local_path = copy_remote_apk(args.adb, remote_path, output_dir)
        actual_sha = sha256_file(local_path)
        matched = actual_sha == baseline["expectedSha256"]
        summary = {
            "schemaVersion": 1,
            "checkedAt": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
            "status": "passed" if matched else "failed",
            "packageName": args.package_name,
            "remoteApkPath": remote_path,
            "pulledApkPath": str(local_path) if args.keep_pulled_apk or args.output_dir else None,
            "expectedSha256": baseline["expectedSha256"],
            "actualSha256": actual_sha,
            "artifactMatched": matched,
            "lockedApkUrl": baseline["apkUrl"],
            "lockedLocalArtifactName": baseline["localArtifactName"],
        }
        if args.json:
            print(json.dumps(summary, ensure_ascii=False, indent=2))
        else:
            print(
                "android device APK preflight "
                f"{summary['status']}: package={args.package_name}, "
                f"expected={summary['expectedSha256']}, actual={actual_sha}"
            )
        if not matched:
            fail("connected device APK SHA-256 does not match the locked Android baseline")
    finally:
        if cleanup is not None and not args.keep_pulled_apk:
            cleanup.cleanup()


if __name__ == "__main__":
    main()
