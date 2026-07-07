#!/usr/bin/env python3
import sys
from pathlib import Path
from parity_matrix import parse_matrix_rows

matrix_path = Path("docs/compatibility/parity-matrix.md")


def fail(message):
    print(f"parity regression failed: {message}", file=sys.stderr)
    sys.exit(1)


rows = parse_matrix_rows(matrix_path, fail)
failures = []
for cells in rows:
    item_id, _, _, status, fmt, behavior, round_trip, validation = cells[:8]
    if status not in {"Implemented", "Equivalent", "Blocked", "Needs Review"}:
        failures.append(f"{item_id}: unexpected status {status}")
    if fmt not in {"Yes", "No"}:
        failures.append(f"{item_id}: invalid Format Compatible value {fmt}")
    if behavior not in {"Yes", "No"}:
        failures.append(f"{item_id}: invalid Behavior Compatible value {behavior}")
    if round_trip not in {"Yes", "No"}:
        failures.append(f"{item_id}: invalid Round-trip Compatible value {round_trip}")
    if not validation or validation == "-":
        failures.append(f"{item_id}: missing validation evidence")
    if behavior == "Yes" and status != "Equivalent":
        failures.append(f"{item_id}: behavior compatible requires Equivalent status")

required_prefixes = [
    "SRC", "RULE", "NET", "TTS", "PUR", "BAK", "SHELF", "READER",
    "LOCAL", "COMIC", "SUB", "WEBDAV", "SET", "IPAD", "A11Y", "PERF", "REL", "APP"
]
seen_prefixes = {row[0].split("-")[0] for row in rows}
for prefix in required_prefixes:
    if prefix not in seen_prefixes:
        failures.append(f"missing {prefix} parity rows")

if failures:
    print("parity regression failed:", file=sys.stderr)
    for failure in failures:
        print(f"- {failure}", file=sys.stderr)
    sys.exit(1)

print(f"parity regression passed: {len(rows)} rows checked")
