#!/usr/bin/env python3
import argparse
import json
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from parity_matrix import split_table_row

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
COMPLETE_GATE = ROOT / ".taskmaster/scripts/android-golden-complete-gate.py"


def fail(message):
    print(f"promote android behavior parity failed: {message}", file=sys.stderr)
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
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def render_table_row(cells):
    return "| " + " | ".join(cells) + " |"


def run_complete_gate():
    result = subprocess.run(
        [sys.executable, str(COMPLETE_GATE)],
        cwd=ROOT,
        text=True,
        capture_output=True,
        check=False,
    )
    if result.returncode != 0:
        message = (result.stderr or result.stdout).strip()
        fail(f"complete golden gate must pass before promotion: {message}")


def verified_rows_from_manifest():
    manifest = read_json(MANIFEST_PATH)
    if manifest.get("status") != "Golden Outputs Verified":
        fail("manifest status must be Golden Outputs Verified before promotion")

    cases = manifest.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("manifest must contain verified Android golden cases before promotion")

    rows = set()
    for case in cases:
        for row_id in case.get("parityRows", []):
            if isinstance(row_id, str) and row_id:
                rows.add(row_id)
    if not rows:
        fail("verified manifest does not cover any parity rows")
    return rows


def select_rows(args, verified_rows):
    if args.all_verified == bool(args.row):
        fail("choose exactly one of --all-verified or one or more --row values")

    if args.all_verified:
        return verified_rows

    requested = set(args.row or [])
    unknown = sorted(requested - verified_rows)
    if unknown:
        fail(f"requested rows are not covered by verified Android golden outputs: {', '.join(unknown)}")
    return requested


def update_policy(dry_run):
    evidence = read_json(EVIDENCE_PATH)
    policy = evidence.setdefault("policy", {})
    policy["allowBehaviorCompatible"] = True
    policy["allowEquivalentStatus"] = True
    policy["reason"] = (
        "Android artifact/source baseline is locked and the planned Android golden output set "
        "has been verified; promote-android-behavior-parity.py enabled behavior parity claims."
    )
    policy["updatedAt"] = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    if not dry_run:
        write_json(EVIDENCE_PATH, evidence)


def promote_matrix_rows(rows_to_promote, dry_run):
    lines = read_text(MATRIX_PATH).splitlines()
    promoted = []
    output = []
    seen_rows = set()

    for line in lines:
        if not line.startswith("| ") or line.startswith("| ID ") or line.startswith("| ---"):
            output.append(line)
            continue

        cells = split_table_row(line)
        if len(cells) != 8:
            fail(f"malformed parity matrix row has {len(cells)} columns: {cells[0] if cells else '<empty>'}")

        row_id = cells[0]
        seen_rows.add(row_id)
        if row_id in rows_to_promote:
            if cells[3] not in {"Implemented", "Equivalent"}:
                fail(f"{row_id}: only Implemented or Equivalent rows can be promoted")
            if cells[4] != "Yes":
                fail(f"{row_id}: Format Compatible must be Yes before behavior promotion")
            cells[3] = "Equivalent"
            cells[5] = "Yes"
            if "Android golden output" not in cells[7]:
                cells[7] = cells[7] + " + Android golden output"
            promoted.append(row_id)
            line = render_table_row(cells)
        output.append(line)

    missing = sorted(rows_to_promote - seen_rows)
    if missing:
        fail(f"requested rows are missing from parity matrix: {', '.join(missing)}")

    if not promoted:
        fail("no parity rows were promoted")

    if not dry_run:
        MATRIX_PATH.write_text("\n".join(output) + "\n", encoding="utf-8")
    return sorted(promoted)


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Promote parity matrix rows to Behavior Compatible=Yes and Equivalent only after "
            "the complete Android golden gate has passed."
        )
    )
    parser.add_argument("--row", action="append", help="Promote a verified parity row. Repeat for multiple rows.")
    parser.add_argument("--all-verified", action="store_true", help="Promote every row covered by verified Android golden outputs.")
    parser.add_argument(
        "--enable-policy",
        action="store_true",
        help="Enable behavior/equivalent claims in android-baseline-evidence.json as part of promotion.",
    )
    parser.add_argument("--dry-run", action="store_true", help="Validate and print intended promotions without writing files.")
    return parser.parse_args()


def main():
    args = parse_args()
    run_complete_gate()
    verified_rows = verified_rows_from_manifest()
    rows_to_promote = select_rows(args, verified_rows)

    evidence = read_json(EVIDENCE_PATH)
    policy = evidence.get("policy", {})
    if not args.enable_policy and (
        policy.get("allowBehaviorCompatible") is not True
        or policy.get("allowEquivalentStatus") is not True
    ):
        fail("baseline policy does not allow behavior/equivalent claims; rerun with --enable-policy after review")

    promoted = promote_matrix_rows(rows_to_promote, args.dry_run)
    if args.enable_policy:
        update_policy(args.dry_run)

    mode = "dry-run" if args.dry_run else "updated"
    print(f"promote android behavior parity {mode}: rows={len(promoted)} [{', '.join(promoted)}]")


if __name__ == "__main__":
    main()
