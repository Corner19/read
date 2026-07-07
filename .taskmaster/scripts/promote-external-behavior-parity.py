#!/usr/bin/env python3
import argparse
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

from parity_matrix import split_table_row

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
GOLDEN_MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
BACKLOG_PATH = ROOT / "docs/release/behavior-evidence-backlog.json"
EXTERNAL_EVIDENCE_PATH = ROOT / "docs/release/external-behavior-evidence.json"
WEBDAV_GATE = ROOT / ".taskmaster/scripts/webdav-provider-evidence-gate.py"
IOS_RELEASE_GATE = ROOT / ".taskmaster/scripts/ios-release-evidence-gate.py"
TESTFLIGHT_GATE = ROOT / ".taskmaster/scripts/testflight-gate.sh"
IOS_RELEASE_EVIDENCE_ENV = "READ_IOS_RELEASE_EVIDENCE_PATH"

BUCKET_TO_SOURCE = {
    "external-webdav-qa-needed": "webdav-provider-evidence",
    "full-xcode-device-qa-needed": "ios-release-evidence",
    "release-gate-evidence-needed": "testflight-gate",
}


def fail(message):
    print(f"promote external behavior parity failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_text(path):
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")


def read_json(path):
    try:
        return json.loads(read_text(path))
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def canonical_json(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def sha256_file(path):
    import hashlib

    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def run(command, env=None):
    result = subprocess.run(
        command,
        cwd=ROOT,
        text=True,
        capture_output=True,
        env=env or os.environ.copy(),
    )
    if result.returncode != 0:
        if result.stdout:
            print(result.stdout, file=sys.stderr, end="")
        if result.stderr:
            print(result.stderr, file=sys.stderr, end="")
        fail(f"command failed: {' '.join(str(part) for part in command)}")
    return result.stdout.strip()


def require_android_verified_policy():
    manifest = read_json(GOLDEN_MANIFEST_PATH)
    if manifest.get("status") != "Golden Outputs Verified":
        fail("Android golden outputs must be verified before external behavior rows can be promoted")

    evidence = read_json(EVIDENCE_PATH)
    policy = evidence.get("policy", {})
    if policy.get("allowBehaviorCompatible") is not True or policy.get("allowEquivalentStatus") is not True:
        fail("baseline policy must allow behavior/equivalent claims; promote Android golden rows first")


def validate_webdav_evidence(path):
    if path is None:
        return None
    if not path.is_file():
        fail(f"WebDAV provider evidence path is not a file: {path}")
    run([str(WEBDAV_GATE), "--evidence-path", str(path)])
    evidence = read_json(path)
    if evidence.get("status") != "passed":
        fail("WebDAV provider evidence must have status=passed")
    return {
        "source": "webdav-provider-evidence",
        "path": str(path),
        "status": evidence.get("status"),
        "sha256": sha256_file(path),
    }


def validate_ios_release_evidence(path):
    if path is None:
        return None
    if not path.is_file():
        fail(f"iOS release evidence path is not a file: {path}")
    env = os.environ.copy()
    env[IOS_RELEASE_EVIDENCE_ENV] = str(path)
    run([str(IOS_RELEASE_GATE)], env=env)
    evidence = read_json(path)
    if evidence.get("status") != "passed":
        fail("iOS release evidence must have status=passed")
    return {
        "source": "ios-release-evidence",
        "path": str(path),
        "status": evidence.get("status"),
        "sha256": sha256_file(path),
    }


def validate_release_gate(command):
    if not command:
        return None
    output = run(command)
    return {
        "source": "testflight-gate",
        "command": command,
        "outputSha256": __import__("hashlib").sha256(output.encode("utf-8")).hexdigest(),
    }


def requested_buckets(args):
    buckets = set()
    if args.all_external or args.webdav_evidence_path or os.environ.get("READ_WEBDAV_PROVIDER_EVIDENCE_PATH"):
        buckets.add("external-webdav-qa-needed")
    if args.all_external or args.ios_release_evidence_path or os.environ.get(IOS_RELEASE_EVIDENCE_ENV):
        buckets.add("full-xcode-device-qa-needed")
    if args.all_external or args.include_release_gate:
        buckets.add("release-gate-evidence-needed")
    if not buckets:
        fail("no external evidence bucket selected")
    return buckets


def backlog_rows_for_buckets(buckets):
    backlog = read_json(BACKLOG_PATH)
    rows = backlog.get("rows")
    if not isinstance(rows, list):
        fail("behavior evidence backlog rows must be an array")
    selected = [row for row in rows if row.get("evidenceBucket") in buckets]
    missing = sorted(bucket for bucket in buckets if not any(row.get("evidenceBucket") == bucket for row in rows))
    if missing:
        fail(f"selected external buckets do not exist in behavior backlog: {', '.join(missing)}")
    if not selected:
        fail("selected external buckets contain no rows")
    return selected


def render_table_row(cells):
    return "| " + " | ".join(cells) + " |"


def promote_matrix_rows(rows_to_promote, dry_run):
    row_ids = {row["id"] for row in rows_to_promote}
    output = []
    promoted = []
    seen = set()
    for line in read_text(MATRIX_PATH).splitlines():
        if not line.startswith("| ") or line.startswith("| ID ") or line.startswith("| ---"):
            output.append(line)
            continue
        cells = split_table_row(line)
        if len(cells) != 8:
            fail(f"malformed parity matrix row has {len(cells)} columns: {cells[0] if cells else '<empty>'}")
        row_id = cells[0]
        seen.add(row_id)
        if row_id in row_ids:
            if cells[3] not in {"Implemented", "Equivalent"}:
                fail(f"{row_id}: only Implemented or Equivalent rows can be promoted")
            if cells[4] != "Yes":
                fail(f"{row_id}: Format Compatible must be Yes before behavior promotion")
            cells[3] = "Equivalent"
            cells[5] = "Yes"
            if "External evidence" not in cells[7]:
                cells[7] = cells[7] + " + External evidence"
            promoted.append(row_id)
            line = render_table_row(cells)
        output.append(line)

    missing = sorted(row_ids - seen)
    if missing:
        fail(f"selected rows are missing from parity matrix: {', '.join(missing)}")
    if not promoted:
        fail("no external parity rows were promoted")
    if not dry_run:
        MATRIX_PATH.write_text("\n".join(output) + "\n", encoding="utf-8")
    return sorted(promoted)


def build_external_manifest(rows, source_evidence, generated_at):
    return {
        "schemaVersion": 1,
        "status": "External Evidence Verified",
        "generatedAt": generated_at,
        "sources": source_evidence,
        "rows": [
            {
                "id": row["id"],
                "androidFeature": row.get("androidFeature"),
                "evidenceBucket": row.get("evidenceBucket"),
                "evidenceGate": row.get("evidenceGate"),
                "evidenceSource": BUCKET_TO_SOURCE[row["evidenceBucket"]],
                "validation": row.get("validation"),
            }
            for row in sorted(rows, key=lambda value: value["id"])
        ],
    }


def merge_external_manifest(new_manifest):
    if not EXTERNAL_EVIDENCE_PATH.exists():
        return new_manifest
    existing = read_json(EXTERNAL_EVIDENCE_PATH)
    if existing.get("schemaVersion") != 1:
        fail("existing external behavior evidence schemaVersion must be 1")
    if existing.get("status") != "External Evidence Verified":
        fail("existing external behavior evidence status must be External Evidence Verified")

    rows_by_id = {row["id"]: row for row in existing.get("rows", []) if isinstance(row, dict) and row.get("id")}
    for row in new_manifest["rows"]:
        rows_by_id[row["id"]] = row
    sources = existing.get("sources", {})
    if not isinstance(sources, dict):
        fail("existing external behavior evidence sources must be an object")
    sources.update(new_manifest["sources"])
    return {
        **existing,
        "generatedAt": new_manifest["generatedAt"],
        "sources": sources,
        "rows": [rows_by_id[key] for key in sorted(rows_by_id)],
    }


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Promote non-Android-golden parity rows after their documented external "
            "evidence gates have passed. Android golden rows must be promoted first."
        )
    )
    parser.add_argument("--all-external", action="store_true", help="Promote every WebDAV, full-Xcode/device, and release-gate external row.")
    parser.add_argument("--include-release-gate", action="store_true", help="Run the release gate and promote release-gate rows.")
    parser.add_argument("--webdav-evidence-path", help="Sanitized WebDAV provider evidence JSON. Env fallback: READ_WEBDAV_PROVIDER_EVIDENCE_PATH.")
    parser.add_argument("--ios-release-evidence-path", help=f"Sanitized iOS release evidence JSON. Env fallback: {IOS_RELEASE_EVIDENCE_ENV}.")
    parser.add_argument(
        "--release-gate-command",
        action="append",
        default=None,
        help="Release gate command to run. Defaults to .taskmaster/scripts/testflight-gate.sh. Repeat to pass argv parts.",
    )
    parser.add_argument("--generated-at", default=datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"))
    parser.add_argument("--dry-run", action="store_true", help="Validate and print intended promotions without writing files.")
    return parser.parse_args()


def main():
    args = parse_args()
    require_android_verified_policy()
    buckets = requested_buckets(args)

    webdav_value = args.webdav_evidence_path or os.environ.get("READ_WEBDAV_PROVIDER_EVIDENCE_PATH")
    ios_value = args.ios_release_evidence_path or os.environ.get(IOS_RELEASE_EVIDENCE_ENV)
    if "external-webdav-qa-needed" in buckets and not webdav_value:
        fail("WebDAV provider evidence path is required for WebDAV external rows")
    if "full-xcode-device-qa-needed" in buckets and not ios_value:
        fail("iOS release evidence path is required for full-Xcode/device external rows")
    webdav_path = Path(webdav_value).expanduser().resolve() if "external-webdav-qa-needed" in buckets else None
    ios_path = Path(ios_value).expanduser().resolve() if "full-xcode-device-qa-needed" in buckets else None
    release_command = args.release_gate_command or [str(TESTFLIGHT_GATE)] if "release-gate-evidence-needed" in buckets else None

    source_evidence = {}
    if "external-webdav-qa-needed" in buckets:
        source_evidence["webdav-provider-evidence"] = validate_webdav_evidence(webdav_path)
    if "full-xcode-device-qa-needed" in buckets:
        source_evidence["ios-release-evidence"] = validate_ios_release_evidence(ios_path)
    if "release-gate-evidence-needed" in buckets:
        source_evidence["testflight-gate"] = validate_release_gate(release_command)

    selected_rows = backlog_rows_for_buckets(buckets)
    manifest = merge_external_manifest(build_external_manifest(selected_rows, source_evidence, args.generated_at))
    promoted = promote_matrix_rows(selected_rows, args.dry_run)
    if not args.dry_run:
        write_json(EXTERNAL_EVIDENCE_PATH, manifest)

    mode = "dry-run" if args.dry_run else "updated"
    print(f"promote external behavior parity {mode}: rows={len(promoted)}, evidence={canonical_json(sorted(source_evidence))}")


if __name__ == "__main__":
    main()
