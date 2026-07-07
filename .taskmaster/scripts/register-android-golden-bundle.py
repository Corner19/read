#!/usr/bin/env python3
import argparse
import json
import shlex
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AUDIT_SCRIPT = ROOT / ".taskmaster/scripts/audit-android-golden-collection.py"
REGISTER_SCRIPT = ROOT / ".taskmaster/scripts/register-android-golden-case.py"


def fail(message):
    print(f"register Android golden bundle failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path}: {error}")


def run(command):
    result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True)
    if result.returncode != 0:
        if result.stdout:
            print(result.stdout, file=sys.stderr, end="")
        if result.stderr:
            print(result.stderr, file=sys.stderr, end="")
        fail(f"command failed: {' '.join(str(part) for part in command)}")
    return result.stdout.strip()


def command_for_case(bundle_dir, case, generator, generated_at):
    output_path = (bundle_dir / case["androidOutputFile"]).resolve()
    command = [
        str(REGISTER_SCRIPT),
        "--id",
        case["id"],
        "--kind",
        case["kind"],
        "--fixture-path",
        case["repositoryFixturePath"],
        "--android-output",
        str(output_path),
        "--output-path",
        case["plannedRepositoryOutputPath"],
        "--generator",
        generator,
        "--generated-at",
        generated_at,
    ]
    for row_id in case.get("parityRows", []):
        command.extend(["--parity-row", row_id])
    return command


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Audit a completed Android golden collection bundle and register every "
            "case with register-android-golden-case.py. Defaults to dry-run."
        )
    )
    parser.add_argument("--bundle-dir", required=True, help="Directory created by export-android-golden-bundle.py.")
    parser.add_argument(
        "--register",
        action="store_true",
        help="Actually update docs/compatibility/android-golden/manifest.json and copy outputs.",
    )
    parser.add_argument(
        "--print-commands",
        action="store_true",
        help="Print the per-case registration commands, useful for manual review.",
    )
    parser.add_argument(
        "--generator",
        default="register-android-golden-bundle.py",
        help="Generator string recorded in the Android golden manifest.",
    )
    parser.add_argument(
        "--generated-at",
        default=datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        help="Generation timestamp recorded for every case. Default: current UTC time.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    bundle_dir = Path(args.bundle_dir).expanduser().resolve()
    if not bundle_dir.is_dir():
        fail(f"bundle dir does not exist or is not a directory: {bundle_dir}")

    audit_output = run([str(AUDIT_SCRIPT), "--bundle-dir", str(bundle_dir)])
    bundle = read_json(bundle_dir / "android-golden-bundle.json")
    cases = bundle.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("bundle cases must be a non-empty array")

    commands = [command_for_case(bundle_dir, case, args.generator, args.generated_at) for case in cases]
    if args.print_commands:
        for command in commands:
            print(" ".join(shlex.quote(part) for part in command))

    if not args.register:
        planned_rows = sorted({row for case in cases for row in case.get("parityRows", [])})
        print(
            "register Android golden bundle dry-run passed: "
            f"cases={len(cases)}, planned_rows={len(planned_rows)}, audit=complete"
        )
        return

    for command in commands:
        run(command)

    print(f"register Android golden bundle passed: cases={len(cases)}; {audit_output}")


if __name__ == "__main__":
    main()
