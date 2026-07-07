#!/usr/bin/env python3
import argparse
import hashlib
import json
import plistlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACKAGE_RESOLVED = ROOT / "Package.resolved"
CHECKOUT_ROOT = ROOT / ".build/checkouts"
NOTICE_PATH = ROOT / "docs/compliance/third-party-notices.md"


def fail(message):
    print(f"third-party compliance audit failed: {message}", file=sys.stderr)
    sys.exit(1)


def rel(path):
    return path.relative_to(ROOT).as_posix()


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {rel(path)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {rel(path)}: {error}")


def checkout_name(location):
    name = location.rstrip("/").split("/")[-1]
    if name.endswith(".git"):
        name = name[:-4]
    if not name:
        fail(f"unable to infer checkout name from {location}")
    return name


def package_pins():
    resolved = read_json(PACKAGE_RESOLVED)
    pins = resolved.get("pins")
    if not isinstance(pins, list) or not pins:
        fail("Package.resolved must contain pins")

    packages = []
    for pin in pins:
        identity = pin.get("identity")
        location = pin.get("location")
        state = pin.get("state", {})
        version = state.get("version")
        revision = state.get("revision")
        if not all(isinstance(value, str) and value for value in [identity, location, version, revision]):
            fail(f"invalid package pin: {pin}")
        packages.append(
            {
                "identity": identity,
                "name": checkout_name(location),
                "location": location,
                "version": version,
                "revision": revision,
                "checkout": CHECKOUT_ROOT / checkout_name(location),
            }
        )
    return sorted(packages, key=lambda package: package["identity"])


def license_info(package):
    path = package["checkout"] / "LICENSE"
    if not path.is_file():
        fail(f"{package['name']} is missing LICENSE at {rel(path)}")
    data = path.read_bytes()
    try:
        text = data.decode("utf-8").strip()
    except UnicodeDecodeError:
        fail(f"{package['name']} LICENSE is not UTF-8")
    if "Permission is hereby granted" not in text or "THE SOFTWARE IS PROVIDED" not in text:
        fail(f"{package['name']} LICENSE does not look like an MIT-style license")
    return {"text": text, "sha256": hashlib.sha256(data).hexdigest()}


def privacy_manifests(package):
    manifests = sorted(package["checkout"].rglob("PrivacyInfo.xcprivacy"))
    if not manifests:
        fail(f"{package['name']} does not include a PrivacyInfo.xcprivacy manifest")

    summaries = []
    for path in manifests:
        try:
            manifest = plistlib.loads(path.read_bytes())
        except Exception as error:
            fail(f"invalid privacy manifest {rel(path)}: {error}")
        if manifest.get("NSPrivacyTracking") is not False:
            fail(f"{rel(path)} must not enable tracking")
        if manifest.get("NSPrivacyCollectedDataTypes", []) != []:
            fail(f"{rel(path)} declares collected data; review and update notices before release")
        accessed = []
        for item in manifest.get("NSPrivacyAccessedAPITypes", []):
            if not isinstance(item, dict):
                fail(f"{rel(path)} has an invalid NSPrivacyAccessedAPITypes item")
            category = item.get("NSPrivacyAccessedAPIType")
            reasons = item.get("NSPrivacyAccessedAPITypeReasons")
            if not isinstance(category, str) or not isinstance(reasons, list):
                fail(f"{rel(path)} has an incomplete accessed API declaration")
            accessed.append({"category": category, "reasons": reasons})
        summaries.append(
            {
                "path": rel(path),
                "tracking": False,
                "collectedDataTypes": 0,
                "accessedAPITypes": accessed,
            }
        )
    return summaries


def validate_notice(package, license_record, privacy):
    try:
        notice = NOTICE_PATH.read_text(encoding="utf-8")
    except FileNotFoundError:
        fail(f"missing third-party notices document {rel(NOTICE_PATH)}")

    required_fragments = [
        package["name"],
        package["version"],
        package["revision"],
        package["location"],
        license_record["sha256"],
        license_record["text"],
    ]
    for manifest in privacy:
        required_fragments.append(f"`{manifest['path']}`")
        for accessed in manifest["accessedAPITypes"]:
            required_fragments.append(accessed["category"])
            required_fragments.extend(accessed["reasons"])

    for fragment in required_fragments:
        if fragment not in notice:
            fail(f"{package['name']} notice is missing fragment: {fragment[:80]}")


def audit():
    packages = package_pins()
    summaries = []
    for package in packages:
        if not package["checkout"].is_dir():
            fail(f"missing checkout for {package['name']} at {rel(package['checkout'])}; run swift build first")
        license_record = license_info(package)
        privacy = privacy_manifests(package)
        validate_notice(package, license_record, privacy)
        summaries.append(
            {
                "name": package["name"],
                "identity": package["identity"],
                "version": package["version"],
                "revision": package["revision"],
                "location": package["location"],
                "license": "MIT",
                "licenseSha256": license_record["sha256"],
                "privacyManifests": privacy,
            }
        )
    return summaries


def parse_args():
    parser = argparse.ArgumentParser(
        description="Audit SwiftPM third-party notices, license text, and dependency privacy manifests."
    )
    parser.add_argument("--json", action="store_true", help="Print a machine-readable summary.")
    return parser.parse_args()


def main():
    args = parse_args()
    summaries = audit()
    if args.json:
        print(json.dumps({"packages": summaries}, ensure_ascii=False, indent=2, sort_keys=True))
    else:
        manifest_count = sum(len(package["privacyManifests"]) for package in summaries)
        print(
            "third-party compliance audit passed: "
            f"packages={len(summaries)}, privacy_manifests={manifest_count}"
        )


if __name__ == "__main__":
    main()
