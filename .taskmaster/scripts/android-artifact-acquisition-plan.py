#!/usr/bin/env python3
import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
PLAN_PATH = ROOT / "docs/compatibility/android-artifact-acquisition.md"


def fail(message):
    print(f"android artifact acquisition plan failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def row(cells):
    return "| " + " | ".join(str(cell).replace("\n", " ") for cell in cells) + " |"


def candidate_rows(candidates):
    rows = [
        row(["Channel", "Source Text", "URL", "Use", "Lockable"]),
        row(["---", "---", "---", "---", "---"]),
    ]
    if not candidates:
        rows.append(row(["None", "-", "-", "No manual acquisition lead recorded", "No"]))
        return rows

    for candidate in candidates:
        rows.append(
            row(
                [
                    candidate.get("channel", "-"),
                    candidate.get("text", "-"),
                    candidate.get("href", "-"),
                    candidate.get("note", "-"),
                    "No" if candidate.get("autoLockable") is False else "Review",
                ]
            )
        )
    return rows


def unavailable_candidate_rows(candidates):
    rows = [
        row(["Channel", "Source Text", "URL", "Reason"]),
        row(["---", "---", "---", "---"]),
    ]
    if not candidates:
        rows.append(row(["None", "-", "-", "No unavailable official lead recorded"]))
        return rows

    for candidate in candidates:
        rows.append(
            row(
                [
                    candidate.get("channel", "-"),
                    candidate.get("text", "-"),
                    candidate.get("href", "-"),
                    candidate.get("unavailableReason", candidate.get("note", "-")),
                ]
            )
        )
    return rows


def github_apk_rows(candidates):
    rows = [
        row(["Name", "URL", "Size", "Content Type", "Source"]),
        row(["---", "---", "---", "---", "---"]),
    ]
    if not candidates:
        rows.append(row(["None", "-", "-", "-", "No API-discovered APK candidate"]))
        return rows

    for candidate in candidates:
        rows.append(
            row(
                [
                    candidate.get("name", "-"),
                    candidate.get("browserDownloadUrl", "-"),
                    candidate.get("size", "-"),
                    candidate.get("contentType", "-"),
                    candidate.get("source", "-"),
                ]
            )
        )
    return rows


def historical_apk_rows(candidates):
    rows = [
        row(["Name", "Version", "URL", "SHA-256", "Size", "Use"]),
        row(["---", "---", "---", "---", "---", "---"]),
    ]
    if not candidates:
        rows.append(row(["None", "-", "-", "-", "-", "No historical maintainer-owned candidate recorded"]))
        return rows

    for candidate in candidates:
        rows.append(
            row(
                [
                    candidate.get("name", "-"),
                    candidate.get("version", "-"),
                    candidate.get("href", "-"),
                    candidate.get("sha256", "-"),
                    candidate.get("size", "-"),
                    candidate.get("note", "-"),
                ]
            )
        )
    return rows


def build_plan(evidence):
    artifact = evidence.get("officialArtifact", {})
    discovery = evidence.get("latestDiscovery", {})
    manual_candidates = discovery.get("manualArtifactCandidates", [])
    unavailable_candidates = discovery.get("unavailableManualArtifactLeads", [])
    github_apks = discovery.get("lockableOfficialApkCandidates", [])
    historical_apks = discovery.get("historicalMaintainerApkCandidates", [])
    if not isinstance(manual_candidates, list):
        fail("latestDiscovery.manualArtifactCandidates must be an array")
    if not isinstance(unavailable_candidates, list):
        fail("latestDiscovery.unavailableManualArtifactLeads must be an array when present")
    if not isinstance(github_apks, list):
        fail("latestDiscovery.lockableOfficialApkCandidates must be an array")
    if not isinstance(historical_apks, list):
        fail("latestDiscovery.historicalMaintainerApkCandidates must be an array when present")
    artifact_locked = artifact.get("artifactLocked") is True

    if artifact_locked:
        workflow_lines = [
            "## Locked Baseline Follow-up",
            "",
            f"- Locked artifact type: `{artifact.get('artifactType', '-')}`",
            f"- Locked SHA-256 or fingerprint: `{artifact.get('sha256', '-')}`",
            f"- Locked APK URL: `{artifact.get('apkUrl', '-')}`",
            "",
            "The acquisition step is complete. Continue with Android golden output collection from the locked baseline:",
            "",
            "```bash",
            "bundle_dir=\"$(mktemp -d)\"",
            ".taskmaster/scripts/export-android-golden-bundle.py --output-dir \"$bundle_dir\"",
            ".taskmaster/scripts/android-golden-collection-dry-run.py",
            "# Run the exported bundle on the locked Android APK, then:",
            ".taskmaster/scripts/audit-android-golden-collection.py --bundle-dir \"$bundle_dir\" --report-path \"$bundle_dir/audit-report.json\"",
            ".taskmaster/scripts/register-android-golden-bundle.py --bundle-dir \"$bundle_dir\" --register",
            ".taskmaster/scripts/android-golden-complete-gate.py --mark-verified",
            ".taskmaster/scripts/promote-android-behavior-parity.py --all-verified --enable-policy",
            ".taskmaster/scripts/checkpoint-compatibility.sh",
            ".taskmaster/scripts/testflight-gate.sh",
            "```",
            "",
            "Do not promote any parity row before Android outputs are collected from this locked baseline and verified.",
        ]
    else:
        workflow_lines = [
            "## Required Lock Steps",
            "",
            "1. Refresh evidence:",
            "",
            "   ```bash",
            "   .taskmaster/scripts/discover-android-baseline.py --write",
            "   ```",
            "",
            "2. Obtain an APK/source only through an official or approved workflow.",
            "",
            "3. Compute a local SHA-256 for an APK:",
            "",
            "   ```bash",
            "   shasum -a 256 /path/to/legado.apk",
            "   ```",
            "",
            "4. Run the intake checklist before mutating repository evidence:",
            "",
            "   ```bash",
            "   .taskmaster/scripts/android-artifact-intake-checklist.py \\",
            "     --apk-path /path/to/legado.apk \\",
            "     --apk-url \"<approved-source-url>\" \\",
            "     --expected-sha256 \"<reviewed-local-sha256>\" \\",
            "     --evidence-note \"Downloaded from the approved source on YYYY-MM-DD; SHA-256 captured locally.\"",
            "   ```",
            "",
            "   The checklist validates that the local APK is outside the repository, is a valid APK/ZIP container with a root `AndroidManifest.xml`, the reviewed SHA-256 matches, and the next lock/golden commands are ready. It does not write repository evidence.",
            "",
            "5. Dry-run the lock before mutating repository evidence:",
            "",
            "   ```bash",
            "   .taskmaster/scripts/lock-android-artifact.py \\",
            "     --apk-path /path/to/legado.apk \\",
            "     --apk-url \"<approved-source-url>\" \\",
            "     --evidence-note \"Downloaded from the approved source on YYYY-MM-DD; SHA-256 captured locally.\" \\",
            "     --dry-run",
            "   ```",
            "",
            "6. Lock the baseline only after the intake checklist and dry-run match the reviewed SHA-256:",
            "",
            "   ```bash",
            "   .taskmaster/scripts/lock-android-artifact.py \\",
            "     --apk-path /path/to/legado.apk \\",
            "     --apk-url \"<approved-source-url>\" \\",
            "     --evidence-note \"Downloaded from the approved source on YYYY-MM-DD; SHA-256 captured locally.\"",
            "   ```",
            "",
            "7. Continue with Android golden output collection:",
            "",
           "   ```bash",
           "   .taskmaster/scripts/export-android-golden-bundle.py --output-dir /tmp/read-android-golden",
            "   .taskmaster/scripts/register-android-golden-bundle.py --bundle-dir /tmp/read-android-golden --register",
           "   ```",
        ]

    lines = [
        "# Android Artifact Acquisition Plan",
        "",
        f"Date: {evidence.get('checkedAt', '-')}",
        "",
        "## Current State",
        "",
        f"- Artifact locked: `{artifact.get('artifactLocked')}`",
        f"- Artifact status: `{artifact.get('status', '-')}`",
        f"- Release evidence: {artifact.get('releaseEvidence', '-')}",
        f"- Official repository HEAD: `{evidence.get('officialRepository', {}).get('head', '-')}`",
        f"- GitHub latest release status: `{discovery.get('githubLatestRelease', {}).get('statusCode', '-')}`",
        f"- GitHub releases count: `{discovery.get('githubReleases', {}).get('releaseCount', '-')}`",
        f"- Manual acquisition candidates: `{len(manual_candidates)}`",
        f"- Historical maintainer APK candidates: `{len(historical_apks)}`",
        f"- Unavailable official leads: `{len(unavailable_candidates)}`",
        "",
        "This plan does not lock behavior parity. It records the current artifact acquisition state and the evidence needed before Android golden outputs may be promoted.",
        "",
        "## API-Discovered APK Candidates",
        "",
        *github_apk_rows(github_apks),
        "",
        "## Historical Maintainer-Owned APK Candidates",
        "",
        "These candidates come from the same maintainer account but are not the current `gedoor/legado` GitHub Releases asset. Treat them as reviewable fallback evidence only.",
        "",
        *historical_apk_rows(historical_apks),
        "",
        "## Manual Acquisition Candidates",
        "",
        *candidate_rows(manual_candidates),
        "",
        "## Unavailable Official Leads",
        "",
        *unavailable_candidate_rows(unavailable_candidates),
        "",
        *workflow_lines,
        "",
        "## Safety Rules",
        "",
        "- Do not commit APK files into this repository.",
        "- Do not lock files that are not valid APK/ZIP containers with a root `AndroidManifest.xml`.",
        "- Do not lock a mirror, APK, or source tree without approval and checksum/fingerprint evidence.",
        "- Do not mark parity rows `Equivalent` or `Behavior Compatible = Yes` from this plan alone.",
        "- Keep real book sources, copyrighted content, cookies, tokens, paid-content bypasses, DRM bypasses, and captcha bypasses out of fixtures.",
        "",
    ]
    return "\n".join(lines)


def parse_args():
    parser = argparse.ArgumentParser(
        description="Generate or verify the Android artifact acquisition plan from baseline evidence."
    )
    parser.add_argument("--write", action="store_true", help=f"Write {PLAN_PATH.relative_to(ROOT)}.")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Fail when the acquisition plan is missing or stale.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    evidence = read_json(EVIDENCE_PATH)
    output = build_plan(evidence)

    if args.write:
        PLAN_PATH.write_text(output, encoding="utf-8")
        print(f"android artifact acquisition plan written: {PLAN_PATH.relative_to(ROOT)}")
        return

    if args.check:
        try:
            existing = PLAN_PATH.read_text(encoding="utf-8")
        except FileNotFoundError:
            fail(f"missing plan {PLAN_PATH.relative_to(ROOT)}; run android-artifact-acquisition-plan.py --write")
        if existing != output:
            fail(f"stale plan {PLAN_PATH.relative_to(ROOT)}; run android-artifact-acquisition-plan.py --write")
        print(
            "android artifact acquisition plan passed: "
            f"manual_candidates={len(evidence.get('latestDiscovery', {}).get('manualArtifactCandidates', []))}, "
            f"unavailable={len(evidence.get('latestDiscovery', {}).get('unavailableManualArtifactLeads', []))}"
        )
        return

    print(output, end="")


if __name__ == "__main__":
    main()
