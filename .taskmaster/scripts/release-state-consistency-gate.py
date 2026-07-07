#!/usr/bin/env python3
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BLOCKERS_PATH = ROOT / "docs/release/remaining-blockers.json"
READINESS_PATH = ROOT / "docs/release/external-evidence-readiness.json"

READINESS_TO_BLOCKER = {
    "android-golden-verified": "android-golden-outputs-unverified",
    "android-device-apk-preflight-evidence": "android-device-apk-preflight-evidence-missing",
    "parity-behavior-promoted": "parity-matrix-behavior-not-complete",
    "webdav-provider-evidence": "external-webdav-provider-qa",
    "ios-release-evidence": "full-xcode-signing-and-device-qa",
}


def fail(message):
    print(f"release state consistency gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def main():
    blockers = read_json(BLOCKERS_PATH)
    readiness = read_json(READINESS_PATH)

    blocker_ids = {item.get("id") for item in blockers.get("activeBlockers", [])}
    incomplete_ids = set(readiness.get("summary", {}).get("incomplete", []))
    expected_blockers = {READINESS_TO_BLOCKER[item] for item in incomplete_ids if item in READINESS_TO_BLOCKER}

    missing = sorted(expected_blockers - blocker_ids)
    if missing:
        fail(f"remaining blockers is missing readiness-backed blockers: {', '.join(missing)}")

    stale = sorted(
        blocker_id for readiness_id, blocker_id in READINESS_TO_BLOCKER.items()
        if blocker_id in blocker_ids and readiness_id not in incomplete_ids
    )
    if stale:
        fail(f"remaining blockers contains stale readiness-backed blockers: {', '.join(stale)}")

    summary = readiness.get("summary", {})
    if summary.get("incompleteChecks") != len(incomplete_ids):
        fail("external readiness incompleteChecks does not match the incomplete id list")
    if blockers.get("summary", {}).get("canClaimCompleteAndroidBehaviorParity") is True and incomplete_ids:
        fail("cannot claim complete Android behavior parity while external readiness is incomplete")

    print(
        "release state consistency gate passed: "
        f"blockers={len(blocker_ids)}, readiness_incomplete={len(incomplete_ids)}"
    )


if __name__ == "__main__":
    main()
