#!/usr/bin/env python3
import argparse
import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PRIVACY_MANIFEST = ROOT / "Apps/ReadIOS/Resources/PrivacyInfo.xcprivacy"

SOURCE_ROOTS = [
    "Sources/ReadCompatibility",
    "Sources/ReadSourceEngine",
    "Sources/ReadSpeech",
    "Sources/ReadPurify",
    "Sources/ReadData",
    "Sources/ReadShareImport",
    "Sources/ReadUI",
    "Sources/ReadAppShell",
    "Sources/ReadIOSApp",
    "Apps/ReadIOS/ReadIOSApp",
    "Apps/ReadIOS/ReadShareExtension",
]

SOURCE_SUFFIXES = {".swift", ".m", ".mm", ".c", ".cc", ".cpp", ".h", ".hpp"}

CATEGORY_PATTERNS = {
    "NSPrivacyAccessedAPICategoryUserDefaults": [
        r"\bUserDefaults\b",
        r"\bNSUserDefaults\b",
        r"\bCFPreferences\b",
    ],
    "NSPrivacyAccessedAPICategoryFileTimestamp": [
        r"\battributesOfItem\b",
        r"\bsetAttributes\b",
        r"\bFileAttributeKey\.(?:creationDate|modificationDate)\b",
        r"\bURLResourceKey\.(?:creationDateKey|contentModificationDateKey|contentAccessDateKey)\b",
        r"\b(?:creationDateKey|contentModificationDateKey|contentAccessDateKey)\b",
        r"\b(?:fileCreationDate|fileModificationDate)\b",
    ],
    "NSPrivacyAccessedAPICategoryDiskSpace": [
        r"\battributesOfFileSystem\b",
        r"\b(?:volumeAvailableCapacity|volumeTotalCapacity)(?:ForImportantUsage|ForOpportunisticUsage)?Key\b",
        r"\b(?:systemFreeSize|systemSize)\b",
    ],
    "NSPrivacyAccessedAPICategorySystemBootTime": [
        r"\bsystemUptime\b",
        r"\bmach_(?:absolute|continuous)_time\b",
        r"\bKERN_BOOTTIME\b",
        r"\bhost_statistics\b",
    ],
    "NSPrivacyAccessedAPICategoryActiveKeyboards": [
        r"\bactiveInputModes\b",
        r"\bUITextInputMode\b",
        r"\b(?:textInputMode|keyboardInputMode)\b",
    ],
}


def fail(message):
    print(f"privacy manifest audit failed: {message}", file=sys.stderr)
    sys.exit(1)


def source_files():
    files = []
    for relative_root in SOURCE_ROOTS:
        root = ROOT / relative_root
        if not root.exists():
            continue
        if root.is_file() and root.suffix in SOURCE_SUFFIXES:
            files.append(root)
            continue
        files.extend(path for path in root.rglob("*") if path.is_file() and path.suffix in SOURCE_SUFFIXES)
    return sorted(files)


def rel(path):
    return path.relative_to(ROOT).as_posix()


def load_manifest():
    try:
        return plistlib.loads(PRIVACY_MANIFEST.read_bytes())
    except FileNotFoundError:
        fail(f"missing privacy manifest {rel(PRIVACY_MANIFEST)}")
    except Exception as error:
        fail(f"invalid privacy manifest plist: {error}")


def scan_required_reason_api_uses():
    compiled = {
        category: [re.compile(pattern) for pattern in patterns]
        for category, patterns in CATEGORY_PATTERNS.items()
    }
    matches = {category: [] for category in CATEGORY_PATTERNS}

    for path in source_files():
        try:
            lines = path.read_text(encoding="utf-8").splitlines()
        except UnicodeDecodeError:
            fail(f"source file is not UTF-8: {rel(path)}")
        for line_number, line in enumerate(lines, start=1):
            for category, patterns in compiled.items():
                if any(pattern.search(line) for pattern in patterns):
                    matches[category].append({"path": rel(path), "line": line_number})

    return {category: hits for category, hits in matches.items() if hits}


def declared_accessed_api_types(manifest):
    raw_items = manifest.get("NSPrivacyAccessedAPITypes", [])
    if not isinstance(raw_items, list):
        fail("NSPrivacyAccessedAPITypes must be an array")

    declared = {}
    for index, item in enumerate(raw_items):
        if not isinstance(item, dict):
            fail(f"NSPrivacyAccessedAPITypes[{index}] must be a dictionary")
        category = item.get("NSPrivacyAccessedAPIType")
        reasons = item.get("NSPrivacyAccessedAPITypeReasons")
        if not isinstance(category, str) or not category:
            fail(f"NSPrivacyAccessedAPITypes[{index}] is missing NSPrivacyAccessedAPIType")
        if not isinstance(reasons, list) or not reasons or not all(isinstance(reason, str) and reason for reason in reasons):
            fail(f"{category} must declare at least one NSPrivacyAccessedAPITypeReasons entry")
        if category in declared:
            fail(f"duplicate NSPrivacyAccessedAPIType declaration: {category}")
        declared[category] = reasons
    return declared


def validate_tracking_and_collection(manifest):
    if manifest.get("NSPrivacyTracking") is not False:
        fail("NSPrivacyTracking must be false for the current no-tracking scaffold")
    if manifest.get("NSPrivacyTrackingDomains") != []:
        fail("NSPrivacyTrackingDomains must be empty for the current no-tracking scaffold")
    if manifest.get("NSPrivacyCollectedDataTypes") != []:
        fail("NSPrivacyCollectedDataTypes must stay empty until product/data collection evidence is reviewed")


def validate_manifest_against_sources(manifest, source_matches):
    validate_tracking_and_collection(manifest)
    declared = declared_accessed_api_types(manifest)
    required = set(source_matches)
    declared_set = set(declared)

    missing = sorted(required - declared_set)
    extra = sorted(declared_set - required)
    if missing:
        details = []
        for category in missing:
            first = source_matches[category][0]
            details.append(f"{category} first detected at {first['path']}:{first['line']}")
        fail("privacy manifest is missing required-reason API declarations: " + "; ".join(details))
    if extra:
        fail(
            "privacy manifest declares required-reason API categories not detected in first-party release sources: "
            + ", ".join(extra)
        )

    unknown = sorted(declared_set - set(CATEGORY_PATTERNS))
    if unknown:
        fail("privacy manifest declares categories this audit does not understand: " + ", ".join(unknown))

    return declared


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Audit the iOS PrivacyInfo.xcprivacy manifest against first-party release "
            "sources for Apple required-reason API categories."
        )
    )
    parser.add_argument("--json", action="store_true", help="Print a machine-readable summary.")
    return parser.parse_args()


def main():
    args = parse_args()
    manifest = load_manifest()
    source_matches = scan_required_reason_api_uses()
    declared = validate_manifest_against_sources(manifest, source_matches)

    summary = {
        "manifest": rel(PRIVACY_MANIFEST),
        "sourceRoots": SOURCE_ROOTS,
        "scannedFiles": len(source_files()),
        "detectedCategories": {
            category: {"matches": len(matches), "first": matches[0]}
            for category, matches in sorted(source_matches.items())
        },
        "declaredCategories": declared,
        "tracking": bool(manifest.get("NSPrivacyTracking")),
        "collectedDataTypes": len(manifest.get("NSPrivacyCollectedDataTypes", [])),
    }
    if args.json:
        print(json.dumps(summary, ensure_ascii=False, indent=2, sort_keys=True))
    else:
        print(
            "privacy manifest audit passed: "
            f"scanned_files={summary['scannedFiles']}, "
            f"detected_categories={len(summary['detectedCategories'])}, "
            f"declared_categories={len(summary['declaredCategories'])}"
        )


if __name__ == "__main__":
    main()
