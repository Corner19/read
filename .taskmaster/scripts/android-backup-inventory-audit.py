#!/usr/bin/env python3
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AUDIT_PATH = ROOT / "docs/compatibility/android-backup-inventory-audit.json"
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
BACKUP_FILE_SET_PATH = ROOT / "Sources/ReadData/AndroidBackupFileSet.swift"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
BASELINE_PATH = ROOT / "docs/compatibility/android-baseline.md"

STATIC_LET_PATTERN = re.compile(r"public static let ([A-Za-z0-9_]+) = \"([^\"]+)\"")


def fail(message):
    print(f"android backup inventory audit failed: {message}", file=sys.stderr)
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


def swift_file_constants(text):
    constants = dict(STATIC_LET_PATTERN.findall(text))
    if not constants:
        fail("no AndroidBackupFileName constants found")
    return constants


def swift_set_names(text, set_name):
    match = re.search(rf"public static let {set_name}: Set<String> = \[(.*?)\]", text, re.S)
    if not match:
        fail(f"missing Swift set {set_name}")
    names = re.findall(r"\b([A-Za-z][A-Za-z0-9_]*)\b", match.group(1))
    names = [name for name in names if name not in {"public", "static", "let", "Set", "String"}]
    if not names:
        fail(f"Swift set {set_name} is empty")
    return names


def parsed_names(text, constants, core_names, synthetic_names):
    match = re.search(r"private static func isParsedByCompatibilityCore.*?\{(.*?)\n    \}", text, re.S)
    if not match:
        fail("missing isParsedByCompatibilityCore implementation")
    body = match.group(1)
    names = set(core_names) | set(synthetic_names)
    names.update(re.findall(r"fileName == AndroidBackupFileName\.([A-Za-z0-9_]+)", body))
    unknown = sorted(name for name in names if name not in constants)
    if unknown:
        fail(f"isParsedByCompatibilityCore references unknown constants: {', '.join(unknown)}")
    return {constants[name] for name in names}


def matrix_has(row_id):
    for line in read_text(MATRIX_PATH).splitlines():
        if line.startswith(f"| {row_id} |"):
            return True
    return False


def main():
    audit = read_json(AUDIT_PATH)
    evidence = read_json(EVIDENCE_PATH)
    swift = read_text(BACKUP_FILE_SET_PATH)
    constants = swift_file_constants(swift)

    core_names = swift_set_names(swift, "coreCompatibility")
    observed_names = swift_set_names(swift, "observedAndroidBackupFiles")
    synthetic_names = swift_set_names(swift, "syntheticCompatibility")

    core_files = sorted(constants[name] for name in core_names)
    observed_files = sorted(constants[name] for name in observed_names)
    synthetic_files = sorted(constants[name] for name in synthetic_names)
    parsed_files = parsed_names(swift, constants, core_names, synthetic_names)

    if audit.get("schemaVersion") != 1:
        fail("schemaVersion must be 1")
    if audit.get("status") not in {"SyntheticCoverageOnly", "BaselineLockedPartial", "Complete"}:
        fail("unexpected audit status")
    artifact_locked = evidence.get("officialArtifact", {}).get("artifactLocked") is True
    if not artifact_locked and audit.get("status") != "SyntheticCoverageOnly":
        fail("unlocked Android artifact requires SyntheticCoverageOnly backup inventory audit status")

    if sorted(audit.get("coreCompatibilityFiles", [])) != core_files:
        fail("coreCompatibilityFiles do not match AndroidBackupFileName.coreCompatibility")
    if sorted(audit.get("syntheticCompatibilityFiles", [])) != synthetic_files:
        fail("syntheticCompatibilityFiles do not match AndroidBackupFileName.syntheticCompatibility")

    observed_entries = audit.get("observedAndroidFiles")
    if not isinstance(observed_entries, list) or not observed_entries:
        fail("observedAndroidFiles must be a non-empty array")
    audited_observed = []
    for entry in observed_entries:
        file_name = entry.get("fileName")
        if not isinstance(file_name, str) or not file_name:
            fail("observedAndroidFiles entries require fileName")
        audited_observed.append(file_name)
        parse_status = entry.get("parseStatus")
        if parse_status not in {"parsed", "preservedOnly"}:
            fail(f"{file_name}: unexpected parseStatus")
        expected_status = "parsed" if file_name in parsed_files else "preservedOnly"
        if parse_status != expected_status:
            fail(f"{file_name}: parseStatus {parse_status} does not match implementation {expected_status}")
        if not isinstance(entry.get("coverage"), str) or not entry["coverage"]:
            fail(f"{file_name}: missing coverage")
        if not isinstance(entry.get("notes"), str) or not entry["notes"]:
            fail(f"{file_name}: missing notes")

    if sorted(audited_observed) != observed_files:
        fail("observedAndroidFiles do not match AndroidBackupFileName.observedAndroidBackupFiles")
    if len(audited_observed) != len(set(audited_observed)):
        fail("observedAndroidFiles contains duplicate file names")

    baseline = read_text(BASELINE_PATH)
    for file_name in observed_files:
        if file_name not in baseline:
            fail(f"android-baseline.md does not mention observed backup file {file_name}")

    for row_id in ["BAK-004", "BAK-005", "BAK-006", "BAK-007", "BAK-008"]:
        if not matrix_has(row_id):
            fail(f"parity matrix missing {row_id}")

    print(
        "android backup inventory audit passed: "
        f"observed_files={len(observed_files)}, "
        f"core_files={len(core_files)}, "
        f"synthetic_files={len(synthetic_files)}, "
        f"status={audit.get('status')}"
    )


if __name__ == "__main__":
    main()
