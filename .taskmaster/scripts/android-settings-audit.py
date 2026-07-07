#!/usr/bin/env python3
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AUDIT_PATH = ROOT / "docs/compatibility/android-settings-key-audit.json"
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
APP_SETTINGS_PATH = ROOT / "Sources/ReadData/AppSettings.swift"
SMOKE_TEST_ROOT = ROOT / "Sources/ReadCompatibilitySmokeTests"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"

CATALOG_KEY_PATTERN = re.compile(r'androidKey:\s*"([^"]+)"')
PREFERENCE_KEY_PATTERN = re.compile(r"<(?:string|int|long|float|boolean|set)\s+[^>]*name=\"([^\"]+)\"")


def fail(message):
    print(f"android settings audit failed: {message}", file=sys.stderr)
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


def read_smoke_test_text():
    if not SMOKE_TEST_ROOT.is_dir():
        fail(f"missing smoke test directory {SMOKE_TEST_ROOT.relative_to(ROOT)}")
    swift_files = sorted(SMOKE_TEST_ROOT.glob("*.swift"))
    if not swift_files:
        fail(f"no Swift smoke test files found in {SMOKE_TEST_ROOT.relative_to(ROOT)}")
    return "\n".join(read_text(path) for path in swift_files)


def required_catalog_keys():
    keys = set(CATALOG_KEY_PATTERN.findall(read_text(APP_SETTINGS_PATH)))
    if not keys:
        fail("no AppSettingsCatalog androidKey values found")
    return keys


def required_synthetic_preference_keys():
    keys = set(PREFERENCE_KEY_PATTERN.findall(read_smoke_test_text()))
    ignored = {"cover"}
    keys -= ignored
    if not keys:
        fail("no synthetic Android SharedPreferences XML keys found in smoke tests")
    return keys


def matrix_has(row_id):
    for line in read_text(MATRIX_PATH).splitlines():
        if line.startswith(f"| {row_id} |"):
            return True
    return False


def main():
    audit = read_json(AUDIT_PATH)
    evidence = read_json(EVIDENCE_PATH)

    if audit.get("schemaVersion") != 1:
        fail("schemaVersion must be 1")
    if audit.get("status") not in {"SyntheticCoverageOnly", "BaselineLockedPartial", "Complete"}:
        fail("unexpected audit status")

    artifact_locked = evidence.get("officialArtifact", {}).get("artifactLocked") is True
    if not artifact_locked and audit.get("status") != "SyntheticCoverageOnly":
        fail("unlocked Android artifact requires SyntheticCoverageOnly settings audit status")
    if artifact_locked and audit.get("status") == "Complete":
        if evidence.get("policy", {}).get("allowBehaviorCompatible") is not True:
            fail("Complete settings audit requires behavior-compatible policy to be explicitly enabled")

    catalog_entries = audit.get("catalogKeys")
    if not isinstance(catalog_entries, list) or not catalog_entries:
        fail("catalogKeys must be a non-empty array")
    audited_catalog_keys = set()
    for entry in catalog_entries:
        key = entry.get("androidKey")
        if not isinstance(key, str) or not key:
            fail("catalogKeys entries require androidKey")
        if key in audited_catalog_keys:
            fail(f"duplicate catalog androidKey: {key}")
        audited_catalog_keys.add(key)
        if entry.get("disposition") not in {"mapped", "androidOnly", "blocked", "rawPreserved"}:
            fail(f"{key}: unexpected disposition")
        if not isinstance(entry.get("iosKey"), str) or not entry["iosKey"]:
            fail(f"{key}: missing iosKey")
        if entry.get("disposition") in {"androidOnly", "blocked"} and not entry.get("migrationNote"):
            fail(f"{key}: androidOnly/blocked settings require migrationNote")

    missing_catalog = sorted(required_catalog_keys() - audited_catalog_keys)
    if missing_catalog:
        fail(f"settings audit missing AppSettingsCatalog androidKey values: {', '.join(missing_catalog)}")

    preference_files = audit.get("sharedPreferenceFiles")
    if not isinstance(preference_files, list) or not preference_files:
        fail("sharedPreferenceFiles must be a non-empty array")
    audited_preference_keys = set()
    seen_files = set()
    for file_entry in preference_files:
        file_name = file_entry.get("fileName")
        if file_name not in {"config.xml", "videoConfig.xml"}:
            fail(f"unexpected preference fileName: {file_name}")
        if file_name in seen_files:
            fail(f"duplicate preference fileName: {file_name}")
        seen_files.add(file_name)
        keys = file_entry.get("keys")
        if not isinstance(keys, list) or not keys:
            fail(f"{file_name}: keys must be a non-empty array")
        file_keys = set()
        for key_entry in keys:
            key = key_entry.get("key")
            if not isinstance(key, str) or not key:
                fail(f"{file_name}: preference key entries require key")
            if key in file_keys:
                fail(f"{file_name}: duplicate key {key}")
            file_keys.add(key)
            audited_preference_keys.add(key)
            value_types = key_entry.get("valueTypes")
            if not isinstance(value_types, list) or not value_types:
                fail(f"{file_name}:{key}: valueTypes must be non-empty")
            if key_entry.get("disposition") not in {"mapped", "androidOnly", "blocked", "rawPreserved"}:
                fail(f"{file_name}:{key}: unexpected disposition")

    missing_preference_keys = sorted(required_synthetic_preference_keys() - audited_preference_keys)
    if missing_preference_keys:
        fail(f"settings audit missing synthetic SharedPreferences keys: {', '.join(missing_preference_keys)}")

    for row_id in ["SET-001", "SET-003", "SET-005", "VIDEO-001"]:
        if not matrix_has(row_id):
            fail(f"parity matrix missing {row_id}")

    print(
        "android settings audit passed: "
        f"catalog_keys={len(audited_catalog_keys)}, "
        f"shared_preference_keys={len(audited_preference_keys)}, "
        f"status={audit.get('status')}"
    )


if __name__ == "__main__":
    main()
