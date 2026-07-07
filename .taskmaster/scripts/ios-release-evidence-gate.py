#!/usr/bin/env python3
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_ENV = "READ_IOS_RELEASE_EVIDENCE_PATH"

REQUIRED_DEVICE_CHECKS = {
    "iphone-smoke",
    "ipad-split-view",
    "voiceover",
    "dynamic-type",
    "url-scheme-import",
    "share-extension-import",
    "offline-reading-cache",
}
REQUIRED_APP_STORE_KEYS = {
    "metadataPrepared",
    "privacyNutritionCompleted",
    "exportComplianceAnswered",
    "testflightUploadCompleted",
}
SECRET_TEXT = re.compile(
    r"("
    r"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}|"
    r"(?:password|token|secret|cookie|authorization)\s*[:=]\s*[^,\s}\]]+|"
    r"-----BEGIN [A-Z ]+PRIVATE KEY-----"
    r")",
    re.IGNORECASE,
)
HEX_SHA256 = re.compile(r"[0-9a-f]{64}")


def fail(message):
    print(f"ios release evidence gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing evidence file {path}")
    except json.JSONDecodeError as error:
        fail(f"invalid evidence JSON {path}: {error}")


def assert_no_secret_text(path):
    text = path.read_text(encoding="utf-8")
    match = SECRET_TEXT.search(text)
    if match:
        fail(f"evidence contains secret-like text near: {match.group(0)[:48]}")


def require_object(value, path):
    if not isinstance(value, dict):
        fail(f"{path} must be an object")
    return value


def require_bool(value, path, expected=True):
    if value is not expected:
        fail(f"{path} must be {str(expected).lower()}")


def require_non_empty_string(value, path):
    if not isinstance(value, str) or not value.strip():
        fail(f"{path} must be a non-empty string")


def validate_hash(value, path):
    if not isinstance(value, str) or not HEX_SHA256.fullmatch(value):
        fail(f"{path} must be a lowercase SHA-256 hash")


def validate_skipped(evidence):
    require_non_empty_string(evidence.get("reason"), "reason")
    missing = evidence.get("missingExternalInputs")
    if not isinstance(missing, list) or not missing:
        fail("skipped evidence must list missingExternalInputs")


def validate_passed(evidence):
    xcode = require_object(evidence.get("xcode"), "xcode")
    require_bool(xcode.get("fullXcode"), "xcode.fullXcode")
    require_bool(xcode.get("projectBuilt"), "xcode.projectBuilt")
    require_non_empty_string(xcode.get("xcodeVersion"), "xcode.xcodeVersion")
    if not str(xcode.get("xcodeVersion")).startswith("Xcode "):
        fail("xcode.xcodeVersion must start with 'Xcode '")
    if xcode.get("target") != "ReadIOS":
        fail("xcode.target must be ReadIOS")
    require_non_empty_string(xcode.get("configuration"), "xcode.configuration")
    require_non_empty_string(xcode.get("destination"), "xcode.destination")
    signing = require_object(xcode.get("signing"), "xcode.signing")
    require_bool(signing.get("configured"), "xcode.signing.configured")
    validate_hash(signing.get("teamIdHash"), "xcode.signing.teamIdHash")

    archive = require_object(evidence.get("archive"), "archive")
    require_bool(archive.get("created"), "archive.created")
    require_bool(archive.get("validated"), "archive.validated")
    validate_hash(archive.get("xcarchiveHash"), "archive.xcarchiveHash")

    device_checks = evidence.get("deviceQA")
    if not isinstance(device_checks, list):
        fail("deviceQA must be an array")
    seen_checks = set()
    for index, check in enumerate(device_checks):
        check = require_object(check, f"deviceQA[{index}]")
        check_id = check.get("id")
        require_non_empty_string(check_id, f"deviceQA[{index}].id")
        if check.get("status") != "passed":
            fail(f"deviceQA[{index}].status must be passed")
        seen_checks.add(check_id)
        if "evidenceHash" in check:
            validate_hash(check["evidenceHash"], f"deviceQA[{index}].evidenceHash")
    missing_checks = sorted(REQUIRED_DEVICE_CHECKS - seen_checks)
    if missing_checks:
        fail(f"missing required device QA checks: {', '.join(missing_checks)}")

    screenshots = require_object(evidence.get("screenshots"), "screenshots")
    require_bool(screenshots.get("captured"), "screenshots.captured")
    count = screenshots.get("count")
    if not isinstance(count, int) or count < 5:
        fail("screenshots.count must be at least 5")
    hashes = screenshots.get("hashes")
    if not isinstance(hashes, list) or len(hashes) != count:
        fail("screenshots.hashes must contain one hash per screenshot")
    for index, value in enumerate(hashes):
        validate_hash(value, f"screenshots.hashes[{index}]")

    app_store = require_object(evidence.get("appStoreConnect"), "appStoreConnect")
    for key in sorted(REQUIRED_APP_STORE_KEYS):
        require_bool(app_store.get(key), f"appStoreConnect.{key}")
    validate_hash(app_store.get("buildNumberHash"), "appStoreConnect.buildNumberHash")
    validate_hash(app_store.get("supportURLHash"), "appStoreConnect.supportURLHash")

    redaction = require_object(evidence.get("redaction"), "redaction")
    require_bool(redaction.get("credentialsLogged"), "redaction.credentialsLogged", expected=False)
    require_bool(redaction.get("rawScreenshotsIncluded"), "redaction.rawScreenshotsIncluded", expected=False)
    require_bool(redaction.get("appleAccountLogged"), "redaction.appleAccountLogged", expected=False)


def validate_evidence(path):
    assert_no_secret_text(path)
    evidence = read_json(path)
    if evidence.get("schemaVersion") != 1:
        fail("schemaVersion must be 1")
    status = evidence.get("status")
    if status not in {"skipped", "passed"}:
        fail("status must be skipped or passed")
    require_non_empty_string(evidence.get("checkedAt"), "checkedAt")
    if status == "skipped":
        validate_skipped(evidence)
    else:
        validate_passed(evidence)
    return status


def main():
    evidence_path = os.environ.get(DEFAULT_ENV)
    if not evidence_path:
        print("ios release evidence gate passed: skipped=no evidence path")
        return

    path = Path(evidence_path).expanduser().resolve()
    status = validate_evidence(path)
    print(f"ios release evidence gate passed: status={status}, path={path}")


if __name__ == "__main__":
    main()
