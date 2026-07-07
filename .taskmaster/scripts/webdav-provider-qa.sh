#!/usr/bin/env bash
set -euo pipefail

required_env=(
  READ_WEBDAV_BASE_URL
  READ_WEBDAV_USERNAME
  READ_WEBDAV_PASSWORD
)

write_evidence() {
  local status="$1"
  local evidence_path="${READ_WEBDAV_EVIDENCE_PATH:-}"
  if [[ -z "${evidence_path}" ]]; then
    return 0
  fi

  READ_WEBDAV_QA_STATUS="${status}" \
  READ_WEBDAV_QA_MISSING_ENV="${missing[*]:-}" \
  READ_WEBDAV_QA_REMOTE_PATH="${remote_path:-}" \
  READ_WEBDAV_QA_BODY_PATH="${body_path:-}" \
  READ_WEBDAV_QA_EVIDENCE_PATH="${evidence_path}" \
  python3 - <<'PY'
import hashlib
import json
import os
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlparse

status = os.environ["READ_WEBDAV_QA_STATUS"]
evidence_path = Path(os.environ["READ_WEBDAV_QA_EVIDENCE_PATH"]).expanduser()
base_url = os.environ.get("READ_WEBDAV_BASE_URL", "")
remote_path = os.environ.get("READ_WEBDAV_QA_REMOTE_PATH", "")
body_path = os.environ.get("READ_WEBDAV_QA_BODY_PATH", "")
parsed = urlparse(base_url)

def sha256_text(value):
    return hashlib.sha256(value.encode("utf-8")).hexdigest() if value else None

def sha256_file(path):
    if not path:
        return None
    candidate = Path(path)
    if not candidate.is_file():
        return None
    digest = hashlib.sha256()
    with candidate.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

body_size = None
if body_path and Path(body_path).is_file():
    body_size = Path(body_path).stat().st_size

evidence = {
    "schemaVersion": 1,
    "status": status,
    "checkedAt": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
    "providerName": os.environ.get("READ_WEBDAV_PROVIDER_NAME", "unspecified"),
    "endpoint": {
        "scheme": parsed.scheme or None,
        "hostHash": sha256_text(parsed.hostname or ""),
        "pathHash": sha256_text(parsed.path or ""),
    },
    "syntheticObject": {
        "pathHash": sha256_text(remote_path),
        "byteCount": body_size,
        "sha256": sha256_file(body_path),
    },
    "operations": ["PUT", "PROPFIND", "GET", "DELETE"] if status == "passed" else [],
    "missingEnv": os.environ.get("READ_WEBDAV_QA_MISSING_ENV", "").split(),
    "redaction": {
        "credentialsLogged": False,
        "fullURLLogged": False,
        "responseBodiesLogged": False,
    },
}

evidence_path.parent.mkdir(parents=True, exist_ok=True)
evidence_path.write_text(json.dumps(evidence, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY
}

missing=()
for name in "${required_env[@]}"; do
  if [[ -z "${!name:-}" ]]; then
    missing+=("${name}")
  fi
done

if (( ${#missing[@]} > 0 )); then
  write_evidence "skipped"
  printf 'webdav provider qa skipped: set %s to run against a real provider\n' "${missing[*]}"
  exit 0
fi

if ! command -v curl >/dev/null 2>&1; then
  printf 'webdav provider qa failed: curl is required\n' >&2
  exit 1
fi

base_url="${READ_WEBDAV_BASE_URL%/}"
timeout="${READ_WEBDAV_TIMEOUT_SECONDS:-30}"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
remote_path="${READ_WEBDAV_TEST_PATH:-read-ios-webdav-qa-${stamp}-$$.json}"
remote_path="${remote_path#/}"
target_url="${base_url}/${remote_path}"

tmpdir="$(mktemp -d)"
body_path="${tmpdir}/body.json"
get_path="${tmpdir}/get.json"
propfind_path="${tmpdir}/propfind.xml"

cleanup() {
  curl --fail --silent --show-error --location --max-time "${timeout}" \
    --user "${READ_WEBDAV_USERNAME}:${READ_WEBDAV_PASSWORD}" \
    --request DELETE "${target_url}" >/dev/null 2>&1 || true
  rm -rf "${tmpdir}"
}
trap cleanup EXIT

printf '{"fixture":"synthetic","kind":"webdav-provider-qa","createdAt":"%s"}\n' "${stamp}" >"${body_path}"

curl --fail --silent --show-error --location --max-time "${timeout}" \
  --user "${READ_WEBDAV_USERNAME}:${READ_WEBDAV_PASSWORD}" \
  --request PUT \
  --header 'Content-Type: application/json' \
  --data-binary "@${body_path}" \
  "${target_url}" >/dev/null

curl --fail --silent --show-error --location --max-time "${timeout}" \
  --user "${READ_WEBDAV_USERNAME}:${READ_WEBDAV_PASSWORD}" \
  --request PROPFIND \
  --header 'Depth: 0' \
  --header 'Content-Type: application/xml; charset=utf-8' \
  --data '<?xml version="1.0" encoding="utf-8"?><propfind xmlns="DAV:"><prop><getcontentlength/><getetag/><getlastmodified/></prop></propfind>' \
  --output "${propfind_path}" \
  "${target_url}"

if ! grep -Eiq '<[^>]*(response|getcontentlength|getetag|getlastmodified)' "${propfind_path}"; then
  printf 'webdav provider qa failed: PROPFIND response did not include expected DAV metadata\n' >&2
  exit 1
fi

curl --fail --silent --show-error --location --max-time "${timeout}" \
  --user "${READ_WEBDAV_USERNAME}:${READ_WEBDAV_PASSWORD}" \
  --request GET \
  --output "${get_path}" \
  "${target_url}"

if ! cmp -s "${body_path}" "${get_path}"; then
  printf 'webdav provider qa failed: GET body differed from uploaded synthetic body\n' >&2
  exit 1
fi

curl --fail --silent --show-error --location --max-time "${timeout}" \
  --user "${READ_WEBDAV_USERNAME}:${READ_WEBDAV_PASSWORD}" \
  --request DELETE "${target_url}" >/dev/null

write_evidence "passed"
printf 'PASS WebDAV provider QA: PUT/PROPFIND/GET/DELETE synthetic object at configured path\n'
