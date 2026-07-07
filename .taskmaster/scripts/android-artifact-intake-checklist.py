#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import shlex
import sys
import zipfile
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
PLANNED_CASES_PATH = ROOT / "docs/compatibility/android-golden/planned-cases.json"
LOCK_SCRIPT = ".taskmaster/scripts/lock-android-artifact.py"

HEX40 = re.compile(r"[0-9a-f]{40}")
HEX64 = re.compile(r"[0-9a-f]{64}")


def fail(message):
    print(f"android artifact intake checklist failed: {message}", file=sys.stderr)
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


def validate_apk_container(path):
    if not zipfile.is_zipfile(path):
        fail("APK file must be a valid ZIP/APK container")
    try:
        with zipfile.ZipFile(path) as archive:
            infos = archive.infolist()
            names = [info.filename for info in infos]
            manifest_infos = [info for info in infos if info.filename == "AndroidManifest.xml"]
            if not manifest_infos:
                fail("APK file is missing root AndroidManifest.xml")
            manifest_info = manifest_infos[0]
            if manifest_info.file_size <= 0:
                fail("APK AndroidManifest.xml entry is empty")
            return {
                "entryCount": len(infos),
                "hasAndroidManifest": True,
                "androidManifestSize": manifest_info.file_size,
                "hasDex": any(re.fullmatch(r"classes(\d*)\.dex", name) for name in names),
            }
    except zipfile.BadZipFile:
        fail("APK file must be a valid ZIP/APK container")


def normalize_sha256(value):
    normalized = value.lower()
    if not HEX64.fullmatch(normalized):
        fail("expected SHA-256 must be a 64-character lowercase hex digest")
    return normalized


def normalize_commit(value):
    normalized = value.lower()
    if not HEX40.fullmatch(normalized):
        fail("source commit must be a 40-character lowercase SHA-1")
    return normalized


def is_under_root(path):
    try:
        path.resolve().relative_to(ROOT.resolve())
        return True
    except ValueError:
        return False


def require_note(value):
    if not isinstance(value, str) or not value.strip():
        fail("--evidence-note is required and must describe the approved acquisition path")
    return value.strip()


def source_baseline_fingerprint(source_lock):
    payload = json.dumps(source_lock, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def planned_summary():
    planned = read_json(PLANNED_CASES_PATH)
    cases = planned.get("cases")
    if not isinstance(cases, list):
        fail("planned-cases.json must contain a cases array")
    rows = set()
    for case in cases:
        for row in case.get("parityRows", []):
            rows.add(row)
    return {"cases": len(cases), "rows": len(rows)}


def discovered_urls(evidence):
    discovery = evidence.get("latestDiscovery", {})
    urls = {}
    for candidate in discovery.get("manualArtifactCandidates", []):
        href = candidate.get("href")
        if isinstance(href, str) and href:
            urls[href] = candidate.get("channel", "manual-candidate")
    for candidate in discovery.get("historicalMaintainerApkCandidates", []):
        href = candidate.get("href")
        if isinstance(href, str) and href:
            urls[href] = candidate.get("channel", "historical-maintainer-release")
    for candidate in discovery.get("lockableOfficialApkCandidates", []):
        href = candidate.get("browserDownloadUrl")
        if isinstance(href, str) and href:
            urls[href] = candidate.get("source", "github-release")
    return urls


def command(parts):
    return shlex.join([str(part) for part in parts if part is not None])


def build_apk_summary(args, evidence):
    path = Path(args.apk_path).expanduser()
    if not path.is_file():
        fail(f"APK path does not exist or is not a file: {path}")
    if path.suffix.lower() != ".apk":
        fail("APK path must end with .apk")
    if is_under_root(path):
        fail("APK path is inside this repository; keep APK artifacts outside the repo")
    if not args.apk_url:
        fail("--apk-url is required so the artifact has reviewable provenance")

    container = validate_apk_container(path)
    actual_sha = sha256_file(path)
    expected_sha = normalize_sha256(args.expected_sha256) if args.expected_sha256 else None
    if expected_sha and expected_sha != actual_sha:
        fail(f"expected SHA-256 does not match APK: expected={expected_sha}, actual={actual_sha}")

    urls = discovered_urls(evidence)
    url_status = "discovered-candidate" if args.apk_url in urls else "requires-review"
    url_channel = urls.get(args.apk_url)

    lock_base = [
        LOCK_SCRIPT,
        "--apk-path",
        str(path),
        "--apk-url",
        args.apk_url,
        "--evidence-note",
        args.evidence_note,
        "--checked-at",
        args.checked_at,
    ]
    return {
        "type": "apk",
        "sha256": actual_sha,
        "localArtifactName": path.name,
        "apkUrl": args.apk_url,
        "urlStatus": url_status,
        "urlChannel": url_channel,
        "apkContainer": container,
        "dryRunLockCommand": command([*lock_base, "--dry-run"]),
        "formalLockCommand": command(lock_base),
    }


def build_source_summary(args):
    if not args.source_repo:
        fail("--source-repo is required for source intake")
    if not args.source_build_inputs:
        fail("--source-build-inputs is required for source intake")
    if not args.source_repo.startswith("https://"):
        fail("--source-repo must be an https URL")

    source_lock = {
        "sourceRepository": args.source_repo,
        "sourceCommit": normalize_commit(args.source_commit),
        "sourceTag": args.source_tag,
        "sourceBuildInputs": args.source_build_inputs,
    }
    fingerprint = source_baseline_fingerprint(source_lock)
    lock_base = [
        LOCK_SCRIPT,
        "--source-repo",
        args.source_repo,
        "--source-commit",
        source_lock["sourceCommit"],
        "--source-build-inputs",
        args.source_build_inputs,
        "--evidence-note",
        args.evidence_note,
        "--checked-at",
        args.checked_at,
    ]
    if args.source_tag:
        lock_base.insert(5, "--source-tag")
        lock_base.insert(6, args.source_tag)
    return {
        "type": "source",
        "sha256": fingerprint,
        **source_lock,
        "dryRunLockCommand": command([*lock_base, "--dry-run"]),
        "formalLockCommand": command(lock_base),
    }


def build_summary(args):
    evidence = read_json(EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    if artifact.get("artifactLocked") is True and not args.allow_existing_lock:
        fail("Android artifact is already locked; pass --allow-existing-lock only for review")

    args.evidence_note = require_note(args.evidence_note)
    apk_mode = bool(args.apk_path)
    source_mode = bool(args.source_repo or args.source_commit or args.source_tag or args.source_build_inputs)
    if apk_mode == source_mode:
        fail("choose exactly one intake mode: --apk-path or --source-repo/--source-commit")

    if apk_mode:
        artifact_summary = build_apk_summary(args, evidence)
    else:
        if not args.source_commit:
            fail("--source-commit is required for source intake")
        artifact_summary = build_source_summary(args)

    planned = planned_summary()
    return {
        "schemaVersion": 1,
        "checkedAt": args.checked_at,
        "baselineState": {
            "artifactLocked": bool(artifact.get("artifactLocked")),
            "artifactStatus": artifact.get("status"),
            "officialRepositoryHead": evidence.get("officialRepository", {}).get("head"),
        },
        "artifact": artifact_summary,
        "plannedGolden": planned,
        "nextCommands": {
            "refreshDiscovery": ".taskmaster/scripts/discover-android-baseline.py --write",
            "baselineGate": ".taskmaster/scripts/android-baseline-gate.py",
            "artifactEvidenceGate": ".taskmaster/scripts/android-artifact-evidence-gate.py",
            "exportBundle": ".taskmaster/scripts/export-android-golden-bundle.py --output-dir <bundle_dir>",
            "auditBundle": ".taskmaster/scripts/audit-android-golden-collection.py --bundle-dir <bundle_dir>",
            "registerBundle": ".taskmaster/scripts/register-android-golden-bundle.py --bundle-dir <bundle_dir> --register",
            "completeGolden": ".taskmaster/scripts/android-golden-complete-gate.py --mark-verified",
            "promoteVerifiedRows": ".taskmaster/scripts/promote-android-behavior-parity.py --all-verified --enable-policy",
            "checkpoint": ".taskmaster/scripts/checkpoint-compatibility.sh",
            "testflight": ".taskmaster/scripts/testflight-gate.sh",
        },
    }


def print_markdown(summary):
    artifact = summary["artifact"]
    lines = [
        "# Android Artifact Intake Checklist",
        "",
        "This checklist validates local intake inputs only. It does not write evidence, copy APK files, register Android golden outputs, or promote parity rows.",
        "",
        "## Baseline State",
        "",
        f"- Artifact locked: `{summary['baselineState']['artifactLocked']}`",
        f"- Artifact status: `{summary['baselineState']['artifactStatus']}`",
        f"- Official repository HEAD: `{summary['baselineState']['officialRepositoryHead']}`",
        "",
        "## Intake Candidate",
        "",
        f"- Type: `{artifact['type']}`",
        f"- SHA-256 or source-baseline fingerprint: `{artifact['sha256']}`",
    ]
    if artifact["type"] == "apk":
        container = artifact["apkContainer"]
        lines.extend(
            [
                f"- Local artifact name: `{artifact['localArtifactName']}`",
                f"- APK URL: `{artifact['apkUrl']}`",
                f"- URL status: `{artifact['urlStatus']}`",
                f"- APK entries: `{container['entryCount']}`",
                f"- AndroidManifest.xml size: `{container['androidManifestSize']}` bytes",
                f"- Has classes dex: `{container['hasDex']}`",
            ]
        )
        if artifact.get("urlChannel"):
            lines.append(f"- Discovery channel: `{artifact['urlChannel']}`")
    else:
        lines.extend(
            [
                f"- Source repository: `{artifact['sourceRepository']}`",
                f"- Source commit: `{artifact['sourceCommit']}`",
                f"- Source tag: `{artifact.get('sourceTag')}`",
                f"- Source build inputs: {artifact['sourceBuildInputs']}",
            ]
        )
    lines.extend(
        [
            "",
            "## Lock Commands",
            "",
            "Dry-run first:",
            "",
            "```bash",
            artifact["dryRunLockCommand"],
            "```",
            "",
            "Formal lock after review:",
            "",
            "```bash",
            artifact["formalLockCommand"],
            "```",
            "",
            "## Golden Collection Scope",
            "",
            f"- Planned cases: `{summary['plannedGolden']['cases']}`",
            f"- Planned parity rows: `{summary['plannedGolden']['rows']}`",
            "",
            "## Required Follow-up",
            "",
            "```bash",
            summary["nextCommands"]["baselineGate"],
            summary["nextCommands"]["artifactEvidenceGate"],
            'bundle_dir="$(mktemp -d)"',
            summary["nextCommands"]["exportBundle"].replace("<bundle_dir>", '"$bundle_dir"'),
            summary["nextCommands"]["auditBundle"].replace("<bundle_dir>", '"$bundle_dir"'),
            summary["nextCommands"]["registerBundle"].replace("<bundle_dir>", '"$bundle_dir"'),
            summary["nextCommands"]["completeGolden"],
            summary["nextCommands"]["promoteVerifiedRows"],
            summary["nextCommands"]["checkpoint"],
            summary["nextCommands"]["testflight"],
            "```",
            "",
            "Do not commit APK files, real book sources, copyrighted text, cookies, tokens, paid-content bypasses, DRM bypasses, or captcha bypasses.",
        ]
    )
    print("\n".join(lines))


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Validate a local Android APK/source candidate and print the exact lock "
            "and golden collection commands for the next compatibility phase."
        )
    )
    parser.add_argument("--apk-path", help="Local APK path to validate. Must live outside the repository.")
    parser.add_argument("--apk-url", help="Official or approved artifact URL to record during the lock.")
    parser.add_argument("--expected-sha256", help="Optional expected APK SHA-256 to compare with the local file.")
    parser.add_argument("--source-repo", help="Authoritative source repository URL for source-baseline intake.")
    parser.add_argument("--source-commit", help="Authoritative source commit SHA-1 for source-baseline intake.")
    parser.add_argument("--source-tag", help="Optional source tag for source-baseline intake.")
    parser.add_argument("--source-build-inputs", help="Source build inputs, such as JDK, Gradle, AGP, and flavor.")
    parser.add_argument("--evidence-note", required=True, help="Short note describing where/how the artifact was obtained.")
    parser.add_argument("--checked-at", default=date.today().isoformat(), help="Evidence date, default: today.")
    parser.add_argument("--allow-existing-lock", action="store_true", help="Allow checklist review even if a baseline is already locked.")
    parser.add_argument("--json", action="store_true", help="Print machine-readable JSON instead of Markdown.")
    return parser.parse_args()


def main():
    args = parse_args()
    summary = build_summary(args)
    if args.json:
        print(json.dumps(summary, ensure_ascii=False, indent=2))
    else:
        print_markdown(summary)
    print(
        "android artifact intake checklist passed: "
        f"type={summary['artifact']['type']}, "
        f"sha256={summary['artifact']['sha256']}, "
        f"planned_cases={summary['plannedGolden']['cases']}, "
        f"planned_rows={summary['plannedGolden']['rows']}",
        file=sys.stderr if args.json else sys.stdout,
    )


if __name__ == "__main__":
    main()
