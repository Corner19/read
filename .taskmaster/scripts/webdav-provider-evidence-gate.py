#!/usr/bin/env python3
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

ROOT = Path(__file__).resolve().parents[2]
QA_SCRIPT = ROOT / ".taskmaster/scripts/webdav-provider-qa.sh"
EVIDENCE_ENV = "READ_WEBDAV_PROVIDER_EVIDENCE_PATH"
EXPECTED_OPERATIONS = ["PUT", "PROPFIND", "GET", "DELETE"]
HEX_SHA256 = re.compile(r"[0-9a-f]{64}")
SECRET_TEXT = re.compile(
    r"("
    r"https?://|"
    r"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}|"
    r"(?:bearer\s+[a-z0-9._-]+)|"
    r"(?:password|token|secret|cookie|authorization)\s*[:=]\s*[^,\s}\]]+"
    r")",
    re.IGNORECASE,
)


def fail(message):
    print(f"webdav provider evidence gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing evidence file {path}")
    except json.JSONDecodeError as error:
        fail(f"invalid evidence JSON {path}: {error}")


def assert_no_secret_text(path, forbidden=None):
    text = path.read_text(encoding="utf-8")
    for value in forbidden or []:
        if value and value in text:
            fail(f"evidence leaked forbidden value: {value}")
    match = SECRET_TEXT.search(text)
    if match:
        fail(f"evidence contains secret-like text near: {match.group(0)[:48]}")


def require_object(value, path):
    if not isinstance(value, dict):
        fail(f"{path} must be an object")
    return value


def require_non_empty_string(value, path):
    if not isinstance(value, str) or not value.strip():
        fail(f"{path} must be a non-empty string")


def require_hash(value, path, allow_null=False):
    if allow_null and value is None:
        return
    if not isinstance(value, str) or not HEX_SHA256.fullmatch(value):
        fail(f"{path} must be a lowercase SHA-256 hash")


def require_false(value, path):
    if value is not False:
        fail(f"{path} must be false")


def validate_evidence_file(path):
    assert_no_secret_text(path)
    evidence = read_json(path)
    if evidence.get("schemaVersion") != 1:
        fail("schemaVersion must be 1")
    status = evidence.get("status")
    if status not in {"skipped", "passed"}:
        fail("status must be skipped or passed")
    require_non_empty_string(evidence.get("checkedAt"), "checkedAt")
    require_non_empty_string(evidence.get("providerName"), "providerName")

    endpoint = require_object(evidence.get("endpoint"), "endpoint")
    scheme = endpoint.get("scheme")
    if status == "passed" and scheme not in {"http", "https"}:
        fail("endpoint.scheme must be http or https for passed evidence")
    if status == "skipped" and scheme not in {None, "http", "https"}:
        fail("endpoint.scheme must be null, http, or https")
    require_hash(endpoint.get("hostHash"), "endpoint.hostHash", allow_null=status == "skipped")
    require_hash(endpoint.get("pathHash"), "endpoint.pathHash", allow_null=True)

    synthetic = require_object(evidence.get("syntheticObject"), "syntheticObject")
    if status == "passed":
        require_hash(synthetic.get("pathHash"), "syntheticObject.pathHash")
        byte_count = synthetic.get("byteCount")
        if not isinstance(byte_count, int) or byte_count <= 0:
            fail("syntheticObject.byteCount must be a positive integer")
        require_hash(synthetic.get("sha256"), "syntheticObject.sha256")
        if evidence.get("operations") != EXPECTED_OPERATIONS:
            fail("operations must be PUT, PROPFIND, GET, DELETE for passed evidence")
        if evidence.get("missingEnv") != []:
            fail("passed evidence must have empty missingEnv")
    else:
        missing = evidence.get("missingEnv")
        if not isinstance(missing, list) or not missing:
            fail("skipped evidence must list missingEnv")
        if evidence.get("operations") != []:
            fail("skipped evidence must not claim operations")
        require_hash(synthetic.get("pathHash"), "syntheticObject.pathHash", allow_null=True)
        if synthetic.get("byteCount") is not None:
            fail("skipped evidence syntheticObject.byteCount must be null")
        require_hash(synthetic.get("sha256"), "syntheticObject.sha256", allow_null=True)

    redaction = require_object(evidence.get("redaction"), "redaction")
    require_false(redaction.get("credentialsLogged"), "redaction.credentialsLogged")
    require_false(redaction.get("fullURLLogged"), "redaction.fullURLLogged")
    require_false(redaction.get("responseBodiesLogged"), "redaction.responseBodiesLogged")
    return status


class WebDAVHandler(BaseHTTPRequestHandler):
    store = {}
    last_modified = "Fri, 03 Jul 2026 10:00:00 GMT"

    def log_message(self, format, *args):
        return

    def send_body(self, status, body=b"", content_type="application/octet-stream"):
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Content-Type", content_type)
        self.end_headers()
        if body:
            self.wfile.write(body)

    def do_PUT(self):
        length = int(self.headers.get("Content-Length", "0"))
        self.store[self.path] = self.rfile.read(length)
        self.send_body(201)

    def do_GET(self):
        if self.path not in self.store:
            self.send_body(404)
            return
        self.send_body(200, self.store[self.path])

    def do_DELETE(self):
        self.store.pop(self.path, None)
        self.send_body(204)

    def do_PROPFIND(self):
        if self.path not in self.store:
            self.send_body(404)
            return
        data = self.store[self.path]
        body = f"""<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">
  <d:response>
    <d:href>{self.path}</d:href>
    <d:propstat><d:prop>
      <d:getcontentlength>{len(data)}</d:getcontentlength>
      <d:getlastmodified>{self.last_modified}</d:getlastmodified>
      <d:getetag>synthetic-etag</d:getetag>
    </d:prop></d:propstat>
  </d:response>
</d:multistatus>""".encode("utf-8")
        self.send_body(207, body, "application/xml; charset=utf-8")


def start_server():
    WebDAVHandler.store = {}
    server = ThreadingHTTPServer(("127.0.0.1", 0), WebDAVHandler)
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def run_script(env):
    result = subprocess.run(
        [str(QA_SCRIPT)],
        cwd=ROOT,
        text=True,
        capture_output=True,
        env=env,
    )
    if result.returncode != 0:
        if result.stdout:
            print(result.stdout, file=sys.stderr, end="")
        if result.stderr:
            print(result.stderr, file=sys.stderr, end="")
        fail("webdav-provider-qa.sh failed")
    return result


def validate_skipped(temp_dir):
    evidence_path = temp_dir / "webdav-skipped.json"
    env = os.environ.copy()
    for key in ["READ_WEBDAV_BASE_URL", "READ_WEBDAV_USERNAME", "READ_WEBDAV_PASSWORD"]:
        env.pop(key, None)
    env["READ_WEBDAV_EVIDENCE_PATH"] = str(evidence_path)
    result = run_script(env)
    if "skipped" not in result.stdout:
        fail("skip run did not print skipped")
    evidence = read_json(evidence_path)
    if evidence.get("status") != "skipped":
        fail("skip evidence status mismatch")
    expected_missing = {"READ_WEBDAV_BASE_URL", "READ_WEBDAV_USERNAME", "READ_WEBDAV_PASSWORD"}
    if set(evidence.get("missingEnv", [])) != expected_missing:
        fail("skip evidence missingEnv mismatch")
    if evidence.get("operations") != []:
        fail("skip evidence must not claim operations")
    validate_evidence_file(evidence_path)


def validate_passed(temp_dir):
    server = start_server()
    try:
        evidence_path = temp_dir / "webdav-passed.json"
        username = "synthetic-user"
        password = "synthetic-password"
        base_url = f"http://127.0.0.1:{server.server_address[1]}/root"
        env = os.environ.copy()
        env.update(
            {
                "READ_WEBDAV_BASE_URL": base_url,
                "READ_WEBDAV_USERNAME": username,
                "READ_WEBDAV_PASSWORD": password,
                "READ_WEBDAV_PROVIDER_NAME": "Synthetic Local Provider",
                "READ_WEBDAV_EVIDENCE_PATH": str(evidence_path),
                "READ_WEBDAV_TEST_PATH": "qa/synthetic-provider-evidence.json",
                "READ_WEBDAV_TIMEOUT_SECONDS": "5",
            }
        )
        result = run_script(env)
        if "PASS WebDAV provider QA" not in result.stdout:
            fail("pass run did not print PASS")
        evidence = read_json(evidence_path)
        if evidence.get("status") != "passed":
            fail("pass evidence status mismatch")
        if evidence.get("operations") != ["PUT", "PROPFIND", "GET", "DELETE"]:
            fail("pass evidence operations mismatch")
        redaction = evidence.get("redaction", {})
        if redaction.get("credentialsLogged") is not False:
            fail("pass evidence must report credentialsLogged=false")
        if evidence.get("syntheticObject", {}).get("byteCount", 0) <= 0:
            fail("pass evidence must record a synthetic object byte count")
        assert_no_secret_text(evidence_path, [username, password, base_url, "qa/synthetic-provider-evidence.json"])
        validate_evidence_file(evidence_path)
    finally:
        server.shutdown()
        server.server_close()


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Validate WebDAV provider QA evidence. Without an evidence path this "
            "runs the local self-test for skipped/passed evidence generation and redaction."
        )
    )
    parser.add_argument(
        "--evidence-path",
        help=f"Sanitized provider evidence JSON to validate. Env fallback: {EVIDENCE_ENV}.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    evidence_path = args.evidence_path or os.environ.get(EVIDENCE_ENV)
    if evidence_path:
        path = Path(evidence_path).expanduser().resolve()
        status = validate_evidence_file(path)
        print(f"webdav provider evidence gate passed: status={status}, path={path}")
        return

    with tempfile.TemporaryDirectory(prefix="read-webdav-provider-evidence-") as temp:
        temp_dir = Path(temp)
        validate_skipped(temp_dir)
        validate_passed(temp_dir)
    print("webdav provider evidence gate passed: skipped=ok, passed=ok, redaction=ok")


if __name__ == "__main__":
    main()
