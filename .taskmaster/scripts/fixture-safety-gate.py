#!/usr/bin/env python3
import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURE_ROOT = ROOT / "Sources/ReadCompatibilitySmokeTests/Fixtures"

HTTP_URL = re.compile(r"https?://([^/\s\"')]+)", re.IGNORECASE)
SECRET_VALUE_PATTERNS = re.compile(
    r"(bearer\s+[a-z0-9._-]+|(?:token|api[_-]?key|password)\s*[:=]\s*[^,\s}\]]+)",
    re.IGNORECASE,
)
REDACTED_VALUES = {"", "<redacted>"}
MAX_TEXT_LENGTH = 5000


def fail(message):
    print(f"fixture safety gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def is_example_host(host):
    host = host.lower()
    return host == "example.invalid" or host.endswith(".example.invalid")


def is_secret_key(key):
    normalized = key.lower()
    if normalized in {"cookie", "set-cookie", "authorization", "password"}:
        return True
    if normalized in {"api-key", "api_key", "x-api-key"}:
        return True
    if normalized.endswith("token") and not normalized.endswith("count"):
        return True
    return False


def check_string(value, path, source_path):
    for match in HTTP_URL.finditer(value):
        host = match.group(1).split("@")[-1].split(":")[0]
        if not is_example_host(host):
            fail(f"{source_path.relative_to(ROOT)} contains a non-example HTTP URL at {path}: {match.group(0)}")

    if SECRET_VALUE_PATTERNS.search(value):
        fail(f"{source_path.relative_to(ROOT)} contains a secret-like string at {path}")

    if len(value) > MAX_TEXT_LENGTH:
        fail(
            f"{source_path.relative_to(ROOT)} contains an overlong fixture string at {path}; "
            "fixtures must stay synthetic and concise"
        )


def walk_json(value, path, source_path):
    if isinstance(value, dict):
        for key, child in value.items():
            child_path = f"{path}.{key}"
            if is_secret_key(key):
                if isinstance(child, str) and child in REDACTED_VALUES:
                    continue
                fail(f"{source_path.relative_to(ROOT)} contains an unredacted secret-like value at {child_path}")
            walk_json(child, child_path, source_path)
        return

    if isinstance(value, list):
        for index, child in enumerate(value):
            walk_json(child, f"{path}[{index}]", source_path)
        return

    if isinstance(value, str):
        check_string(value, path, source_path)


def scan_fixture(path):
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError as error:
        fail(f"{path.relative_to(ROOT)} must be UTF-8: {error}")

    try:
        document = json.loads(text)
    except json.JSONDecodeError as error:
        fail(f"{path.relative_to(ROOT)} is invalid JSON: {error}")

    walk_json(document, "$", path)


def parse_args():
    parser = argparse.ArgumentParser(
        description="Verify that compatibility fixtures are synthetic, sanitized, and URL-safe."
    )
    parser.add_argument(
        "--fixture-root",
        default=str(FIXTURE_ROOT),
        help="Fixture directory to scan. Defaults to Sources/ReadCompatibilitySmokeTests/Fixtures.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    root = Path(args.fixture_root).expanduser().resolve()
    if not root.is_dir():
        fail(f"fixture root does not exist or is not a directory: {root}")

    files = sorted(root.rglob("*.json"))
    if not files:
        fail(f"no JSON fixture files found under {root}")
    for path in files:
        scan_fixture(path)

    print(f"fixture safety gate passed: files={len(files)}")


if __name__ == "__main__":
    main()
