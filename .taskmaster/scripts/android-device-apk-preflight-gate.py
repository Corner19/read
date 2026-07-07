#!/usr/bin/env python3
import hashlib
import json
import os
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PREFLIGHT = ROOT / ".taskmaster/scripts/android-device-apk-preflight.py"
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"


def fail(message):
    print(f"android device APK preflight gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception as error:
        fail(f"failed to read JSON {path}: {error}")


def write_text_atomic(path, text):
    temp_path = None
    try:
        with tempfile.NamedTemporaryFile(
            "w",
            encoding="utf-8",
            dir=path.parent,
            prefix=f".{path.name}.",
            delete=False,
        ) as handle:
            temp_path = Path(handle.name)
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp_path, path)
    except Exception:
        if temp_path is not None and temp_path.exists():
            temp_path.unlink()
        raise


def sha256_bytes(value):
    return hashlib.sha256(value).hexdigest()


def write_fake_adb(path, apk_bytes, mismatch=False):
    apk_literal = repr(apk_bytes if not mismatch else b"wrong installed apk bytes")
    script = f"""#!/usr/bin/env python3
import pathlib
import sys

args = sys.argv[1:]
if args == ["get-state"]:
    print("device")
    sys.exit(0)
if args == ["shell", "pm", "path", "io.legado.app.release"]:
    print("package:/data/app/io.legado.app.release/base.apk")
    sys.exit(0)
if len(args) == 3 and args[0] == "pull":
    pathlib.Path(args[2]).write_bytes({apk_literal})
    print(args[0] + " ok")
    sys.exit(0)
print("unexpected fake adb args: " + " ".join(args), file=sys.stderr)
sys.exit(2)
"""
    path.write_text(script, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR)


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


def main():
    evidence = read_json(EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    if artifact.get("artifactType") != "apk":
        print("android device APK preflight gate skipped: locked baseline is not an APK")
        return

    apk_bytes = b"synthetic installed locked apk bytes for preflight gate\n"
    expected_sha = sha256_bytes(apk_bytes)
    artifact["sha256"] = expected_sha
    before = EVIDENCE_PATH.read_text(encoding="utf-8")
    write_text_atomic(EVIDENCE_PATH, json.dumps(evidence, ensure_ascii=False, indent=2) + "\n")
    try:
        with tempfile.TemporaryDirectory(prefix="read-fake-adb-") as temp:
            temp_dir = Path(temp)
            fake_adb = temp_dir / "adb"
            write_fake_adb(fake_adb, apk_bytes)
            result = run([str(PREFLIGHT), "--adb", str(fake_adb), "--json"])
            summary = json.loads(result.stdout)
            if summary.get("status") != "passed":
                fail("preflight did not report passed for matching fake adb APK")
            if summary.get("actualSha256") != expected_sha:
                fail("preflight did not compute the expected fake APK SHA-256")

            write_fake_adb(fake_adb, apk_bytes, mismatch=True)
            mismatch = run([str(PREFLIGHT), "--adb", str(fake_adb), "--json"], expect_success=False)
            if "does not match the locked Android baseline" not in mismatch.stderr:
                fail("preflight mismatch did not report the expected SHA error")
    finally:
        write_text_atomic(EVIDENCE_PATH, before)

    print("android device APK preflight gate passed: match=ok, mismatch=blocked")


if __name__ == "__main__":
    main()
