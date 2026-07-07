#!/usr/bin/env python3
import hashlib
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROTECTED_PATHS = [
    ROOT / "docs/compatibility/android-baseline-evidence.json",
    ROOT / "docs/compatibility/android-golden/manifest.json",
    ROOT / "docs/compatibility/parity-matrix.md",
    ROOT / "docs/release/external-evidence-readiness.json",
    ROOT / "docs/release/remaining-blockers.json",
]


def fail(message):
    print(f"external evidence readiness complete simulation gate failed: {message}", file=sys.stderr)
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
    copy_path(ROOT / "docs/release/behavior-evidence-backlog.json", workspace / "docs/release/behavior-evidence-backlog.json")
    copy_path(ROOT / "Sources/ReadCompatibilitySmokeTests", workspace / "Sources/ReadCompatibilitySmokeTests")


def run(workspace, command, env=None):
    result = subprocess.run(
        command,
        cwd=workspace,
        text=True,
        capture_output=True,
        env=env or os.environ.copy(),
    )
    if result.returncode != 0:
        if result.stdout:
            print(result.stdout, file=sys.stderr, end="")
        if result.stderr:
            print(result.stderr, file=sys.stderr, end="")
        fail(f"simulation command failed: {' '.join(str(part) for part in command)}")
    return result.stdout.strip()


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing JSON file {path}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path}: {error}")


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def hash_value(label):
    return hashlib.sha256(label.encode("utf-8")).hexdigest()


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


def populate_android_outputs(bundle_dir):
    bundle = read_json(bundle_dir / "android-golden-bundle.json")
    cases = bundle.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("simulation Android golden bundle has no cases")
    for case in cases:
        fixture = read_json(bundle_dir / case["fixtureFile"])
        if "androidExpected" not in fixture:
            fail(f"{case.get('id')}: fixture missing androidExpected")
        write_json(bundle_dir / case["androidOutputFile"], {"androidOutput": fixture["androidExpected"]})
    return bundle


def register_and_promote_android(workspace, bundle_dir):
    run(workspace, [str(workspace / ".taskmaster/scripts/audit-android-golden-collection.py"), "--bundle-dir", str(bundle_dir)])
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/register-android-golden-bundle.py"),
            "--bundle-dir",
            str(bundle_dir),
            "--register",
            "--generator",
            "external-evidence-readiness-complete-simulation-gate.py",
            "--generated-at",
            "2026-07-04T00:00:00Z",
        ],
    )
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/android-golden-complete-gate.py"),
            "--mark-verified",
            "--generated-at",
            "2026-07-04T00:00:00Z",
        ],
    )
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/promote-android-behavior-parity.py"),
            "--all-verified",
            "--enable-policy",
        ],
    )


def write_android_preflight_evidence(workspace):
    baseline = read_json(workspace / "docs/compatibility/android-baseline-evidence.json")
    artifact = baseline.get("officialArtifact", {})
    path = workspace / "evidence/android-device-apk-preflight.passed.json"
    write_json(
        path,
        {
            "schemaVersion": 1,
            "checkedAt": "2026-07-04T00:00:00Z",
            "status": "passed",
            "packageName": "io.legado.app.release",
            "remoteApkPath": "/data/app/io.legado.app.release/base.apk",
            "pulledApkPath": None,
            "expectedSha256": artifact.get("sha256"),
            "actualSha256": artifact.get("sha256"),
            "artifactMatched": True,
            "lockedApkUrl": artifact.get("apkUrl"),
            "lockedLocalArtifactName": artifact.get("localArtifactName"),
        },
    )
    return path


def write_webdav_evidence(workspace):
    path = workspace / "evidence/webdav-provider.passed.json"
    write_json(
        path,
        {
            "schemaVersion": 1,
            "status": "passed",
            "checkedAt": "2026-07-04T00:00:00Z",
            "providerName": "Synthetic Provider Evidence",
            "endpoint": {
                "scheme": "https",
                "hostHash": hash_value("webdav-host"),
                "pathHash": hash_value("webdav-root"),
            },
            "syntheticObject": {
                "pathHash": hash_value("webdav-object"),
                "byteCount": 42,
                "sha256": hash_value("webdav-object-body"),
            },
            "operations": ["PUT", "PROPFIND", "GET", "DELETE"],
            "missingEnv": [],
            "redaction": {
                "credentialsLogged": False,
                "fullURLLogged": False,
                "responseBodiesLogged": False,
            },
        },
    )
    return path


def write_ios_release_evidence(workspace):
    path = workspace / "evidence/ios-release.passed.json"
    device_ids = [
        "iphone-smoke",
        "ipad-split-view",
        "voiceover",
        "dynamic-type",
        "url-scheme-import",
        "share-extension-import",
        "offline-reading-cache",
    ]
    write_json(
        path,
        {
            "schemaVersion": 1,
            "status": "passed",
            "checkedAt": "2026-07-04T00:00:00Z",
            "xcode": {
                "fullXcode": True,
                "projectBuilt": True,
                "xcodeVersion": "Xcode 16.0",
                "target": "ReadIOS",
                "configuration": "Release",
                "destination": "generic/platform=iOS",
                "signing": {
                    "configured": True,
                    "teamIdHash": hash_value("apple-team"),
                },
            },
            "archive": {
                "created": True,
                "validated": True,
                "xcarchiveHash": hash_value("readios-xcarchive"),
            },
            "deviceQA": [
                {
                    "id": check_id,
                    "status": "passed",
                    "evidenceHash": hash_value(f"device-qa-{check_id}"),
                }
                for check_id in device_ids
            ],
            "screenshots": {
                "captured": True,
                "count": 5,
                "hashes": [hash_value(f"screenshot-{index}") for index in range(5)],
            },
            "appStoreConnect": {
                "metadataPrepared": True,
                "privacyNutritionCompleted": True,
                "exportComplianceAnswered": True,
                "testflightUploadCompleted": True,
                "buildNumberHash": hash_value("build-number"),
                "supportURLHash": hash_value("support-url"),
            },
            "redaction": {
                "credentialsLogged": False,
                "rawScreenshotsIncluded": False,
                "appleAccountLogged": False,
            },
        },
    )
    return path


def write_synthetic_release_gate(workspace):
    path = workspace / "synthetic-release-gate.py"
    path.write_text(
        "#!/usr/bin/env python3\n"
        "print('testflight readiness gate passed')\n",
        encoding="utf-8",
    )
    path.chmod(0o755)
    return path


def promote_external_rows(workspace, webdav_path, ios_path, release_gate):
    run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/promote-external-behavior-parity.py"),
            "--all-external",
            "--webdav-evidence-path",
            str(webdav_path),
            "--ios-release-evidence-path",
            str(ios_path),
            "--release-gate-command",
            sys.executable,
            "--release-gate-command",
            str(release_gate),
            "--generated-at",
            "2026-07-04T00:00:00Z",
        ],
    )


def require_complete_readiness(workspace, preflight_path, webdav_path, ios_path):
    output = run(
        workspace,
        [
            str(workspace / ".taskmaster/scripts/external-evidence-readiness-gate.py"),
            "--require-complete",
            "--android-preflight-evidence-path",
            str(preflight_path),
            "--webdav-evidence-path",
            str(webdav_path),
            "--ios-release-evidence-path",
            str(ios_path),
        ],
    )
    report = json.loads(output)
    if report.get("complete") is not True or report.get("status") != "complete":
        fail(f"readiness report was not complete: {output}")
    if report.get("summary", {}).get("incompleteChecks") != 0:
        fail(f"readiness report still has incomplete checks: {output}")
    return report


def run_simulation():
    with tempfile.TemporaryDirectory(prefix="read-external-readiness-complete-simulation-") as temp:
        workspace = Path(temp) / "workspace"
        workspace.mkdir(parents=True)
        prepare_workspace(workspace)
        bundle_dir = export_bundle(workspace)
        bundle = populate_android_outputs(bundle_dir)
        register_and_promote_android(workspace, bundle_dir)
        preflight_path = write_android_preflight_evidence(workspace)
        webdav_path = write_webdav_evidence(workspace)
        ios_path = write_ios_release_evidence(workspace)
        release_gate = write_synthetic_release_gate(workspace)
        promote_external_rows(workspace, webdav_path, ios_path, release_gate)
        run(workspace, [str(workspace / ".taskmaster/scripts/android-golden-gate.py")])
        run(workspace, [str(workspace / ".taskmaster/scripts/parity-regression.py")])
        report = require_complete_readiness(workspace, preflight_path, webdav_path, ios_path)
        return {
            "cases": bundle.get("caseCount"),
            "plannedRows": len(bundle.get("plannedRows", [])),
            "checks": report.get("summary", {}).get("checks"),
            "completeChecks": report.get("summary", {}).get("completeChecks"),
        }


def main():
    parser = argparse.ArgumentParser(
        description=(
            "Simulate a complete external-evidence readiness release-machine path "
            "in a temporary workspace using synthetic, schema-valid evidence. "
            "This proves gate mechanics only and does not claim real parity."
        )
    )
    parser.parse_args()
    before = protected_state()
    result = run_simulation()
    assert_original_unchanged(before)
    print(
        "external evidence readiness complete simulation gate passed: "
        f"android_cases={result['cases']}, android_rows={result['plannedRows']}, "
        f"checks={result['checks']}, complete_checks={result['completeChecks']}"
    )


if __name__ == "__main__":
    main()
