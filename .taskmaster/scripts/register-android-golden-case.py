#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import shutil
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"
OUTPUT_ROOT = ROOT / "docs/compatibility/android-golden/outputs"

ALLOWED_KINDS = {"source", "web", "tts", "replace", "backup", "settings", "reader", "webdav", "app", "upload", "search"}
HEX64 = re.compile(r"[0-9a-f]{64}")
SECRET_VALUE_PATTERNS = re.compile(
    r"(bearer\s+[a-z0-9._-]+|(?:token|api[_-]?key|password)\s*[:=]\s*[^,\s}\]]+)",
    re.IGNORECASE,
)
NON_EXAMPLE_URL = re.compile(r"https?://(?!(?:[^/\s]+\.)?example\.invalid\b)", re.IGNORECASE)
REDACTED_VALUES = {"<redacted>", ""}


def fail(message):
    print(f"register android golden case failed: {message}", file=sys.stderr)
    sys.exit(1)


def rel(path):
    return path.relative_to(ROOT).as_posix()


def read_text(path):
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        fail(f"missing required file {rel(path)}")


def read_json(path):
    try:
        return json.loads(read_text(path))
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path}: {error}")


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_json(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def sha256_json_value(value):
    return hashlib.sha256(canonical_json(value).encode("utf-8")).hexdigest()


def android_output_value(document):
    if isinstance(document, dict) and "androidOutput" in document:
        return document["androidOutput"]
    return document


def is_secret_key(key):
    normalized = key.lower()
    if normalized in {"cookie", "set-cookie", "authorization", "password"}:
        return True
    if normalized in {"api-key", "api_key", "x-api-key"}:
        return True
    if normalized.endswith("token") and not normalized.endswith("count"):
        return True
    return False


def validate_sanitized_value(value, path="$"):
    if isinstance(value, dict):
        for key, child in value.items():
            child_path = f"{path}.{key}"
            if is_secret_key(key):
                if isinstance(child, str) and child in REDACTED_VALUES:
                    continue
                fail(f"Android output contains an unredacted secret-like value at {child_path}")
            validate_sanitized_value(child, child_path)
        return

    if isinstance(value, list):
        for index, child in enumerate(value):
            validate_sanitized_value(child, f"{path}[{index}]")
        return

    if isinstance(value, str) and SECRET_VALUE_PATTERNS.search(value):
        fail(f"Android output contains a secret-like string at {path}")


def validate_sanitized(path, output_value):
    text = read_text(path)
    if NON_EXAMPLE_URL.search(text):
        fail(f"{path} contains a non-example URL")
    validate_sanitized_value(output_value)


def default_output_path(case_id):
    safe_id = re.sub(r"[^A-Za-z0-9_.-]+", "-", case_id).strip("-")
    if not safe_id:
        fail("case id does not produce a safe output file name")
    return OUTPUT_ROOT / f"{safe_id}.android.json"


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Validate and register an Android-generated golden output against "
            "a Swift synthetic fixture's androidExpected value."
        )
    )
    parser.add_argument("--id", required=True, help="Stable case id, e.g. source-search.seed")
    parser.add_argument("--kind", required=True, choices=sorted(ALLOWED_KINDS))
    parser.add_argument("--fixture-path", required=True, help="Fixture JSON path containing androidExpected")
    parser.add_argument("--android-output", required=True, help="Android-generated JSON output path")
    parser.add_argument(
        "--output-path",
        help="Repository-relative destination under docs/compatibility/android-golden/outputs",
    )
    parser.add_argument(
        "--parity-row",
        action="append",
        required=True,
        help="Parity matrix row proved by this output. Repeat for multiple rows.",
    )
    parser.add_argument(
        "--generator",
        default="manual-register-android-golden-case.py",
        help="Tool or workflow that generated the Android output.",
    )
    parser.add_argument(
        "--generated-at",
        default=datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        help="Generation timestamp, default: current UTC time.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    evidence = read_json(EVIDENCE_PATH)
    artifact = evidence.get("officialArtifact", {})
    artifact_sha = artifact.get("sha256")
    artifact_type = artifact.get("artifactType", "apk")
    if artifact.get("artifactLocked") is not True:
        fail("Android artifact/source baseline must be locked before registering Android golden outputs")
    if not isinstance(artifact_sha, str) or not HEX64.fullmatch(artifact_sha):
        fail("locked Android artifact/source baseline must have a valid sha256 or baseline fingerprint")
    if artifact_type not in {"apk", "source"}:
        fail("locked Android artifact/source baseline must have artifactType apk or source")

    fixture_path = (ROOT / args.fixture_path).resolve()
    android_output_path = Path(args.android_output).expanduser().resolve()
    if not fixture_path.is_file():
        fail(f"fixture path does not exist: {args.fixture_path}")
    if not android_output_path.is_file():
        fail(f"android output path does not exist: {args.android_output}")

    fixture = read_json(fixture_path)
    if "androidExpected" not in fixture:
        fail("fixture must contain androidExpected")
    expected_sha = sha256_json_value(fixture["androidExpected"])

    output_document = read_json(android_output_path)
    output_value = android_output_value(output_document)
    if output_value != fixture["androidExpected"]:
        expected = json.dumps(fixture["androidExpected"], ensure_ascii=False, sort_keys=True)
        actual = json.dumps(output_value, ensure_ascii=False, sort_keys=True)
        fail(f"Android output does not match fixture androidExpected\nexpected: {expected}\nactual: {actual}")

    validate_sanitized(android_output_path, output_value)

    if args.output_path:
        destination = (ROOT / args.output_path).resolve()
    else:
        destination = default_output_path(args.id).resolve()

    output_root = OUTPUT_ROOT.resolve()
    if not destination.is_relative_to(output_root):
        fail("output path must stay under docs/compatibility/android-golden/outputs")

    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination != android_output_path:
        shutil.copyfile(android_output_path, destination)

    output_sha = sha256_file(destination)
    manifest = read_json(MANIFEST_PATH)
    manifest["status"] = "Collecting Android Golden Outputs"
    manifest["generatedAt"] = args.generated_at
    manifest["generator"] = args.generator
    manifest.setdefault("baseline", {})["repositoryHead"] = evidence.get("officialRepository", {}).get("head")
    manifest["baseline"]["artifactSha256"] = artifact_sha
    manifest["baseline"]["artifactType"] = artifact_type

    case = {
        "id": args.id,
        "kind": args.kind,
        "fixturePath": rel(fixture_path),
        "outputPath": rel(destination),
        "sha256": output_sha,
        "artifactSha256": artifact_sha,
        "androidExpectedSha256": expected_sha,
        "parityRows": sorted(set(args.parity_row)),
    }

    cases = [existing for existing in manifest.get("cases", []) if existing.get("id") != args.id]
    cases.append(case)
    manifest["cases"] = sorted(cases, key=lambda item: item["id"])
    write_json(MANIFEST_PATH, manifest)

    print(
        "registered Android golden case: "
        f"id={args.id}, output={rel(destination)}, sha256={output_sha}"
    )


if __name__ == "__main__":
    main()
