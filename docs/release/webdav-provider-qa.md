# WebDAV Provider QA

This repository has an always-on localhost WebDAV interoperability gate:

- `swift run ReadWebDAVInteropTests`

That proves the URLSession transport and backup sync service can perform `PUT`, `PROPFIND`, `GET`, and `DELETE` against a WebDAV-compatible endpoint without using real accounts.

External provider QA is intentionally opt-in because credentials must not be committed, logged, or added to fixtures.

## Opt-in Script

Run this only with a disposable test account or a dedicated empty folder:

```bash
READ_WEBDAV_BASE_URL="https://provider.example.invalid/remote.php/dav/files/test-user" \
READ_WEBDAV_USERNAME="test-user" \
READ_WEBDAV_PASSWORD="app-password" \
READ_WEBDAV_PROVIDER_NAME="Provider Name" \
READ_WEBDAV_EVIDENCE_PATH="$PWD/docs/release/webdav-provider-evidence.local.json" \
.taskmaster/scripts/webdav-provider-qa.sh
```

Optional environment variables:

- `READ_WEBDAV_TEST_PATH`: remote synthetic object path. Defaults to a generated JSON filename.
- `READ_WEBDAV_TIMEOUT_SECONDS`: per-request timeout. Defaults to `30`.
- `READ_WEBDAV_PROVIDER_NAME`: non-sensitive provider label to store in the optional evidence JSON.
- `READ_WEBDAV_EVIDENCE_PATH`: optional local path for a sanitized evidence JSON report.

When the required environment variables are missing, the script exits successfully with a `skipped` message. This keeps CI and local package gates deterministic.

## What It Verifies

- Uploads one synthetic JSON object with `PUT`.
- Reads DAV metadata for that object with `PROPFIND`.
- Downloads the object with `GET` and compares the body byte-for-byte.
- Deletes the object with `DELETE`.

## Evidence JSON

When `READ_WEBDAV_EVIDENCE_PATH` is set, the script writes a sanitized JSON report for either `skipped` or `passed` runs. The report contains status, checked timestamp, provider label, endpoint hashes, synthetic object hash/byte count, operation names, missing environment variables for skipped runs, and redaction flags.

The evidence JSON must not contain username, password, cookies, full endpoint URL, remote object path, request bodies, or response bodies. The local evidence schema and redaction behavior are guarded by:

```bash
.taskmaster/scripts/webdav-provider-evidence-gate.py
```

To validate a real provider evidence file produced by the opt-in script:

```bash
.taskmaster/scripts/webdav-provider-evidence-gate.py \
  --evidence-path "$PWD/docs/release/webdav-provider-evidence.local.json"
```

or:

```bash
READ_WEBDAV_PROVIDER_EVIDENCE_PATH="$PWD/docs/release/webdav-provider-evidence.local.json" \
  .taskmaster/scripts/webdav-provider-evidence-gate.py
```

For `passed` evidence, the gate requires sanitized endpoint hashes, synthetic object hash/byte count, `PUT`, `PROPFIND`, `GET`, and `DELETE` operations, empty `missingEnv`, and redaction flags proving that credentials, full URLs, and response bodies were not logged. It rejects full URLs, emails, tokens, cookies, passwords, bearer strings, and other secret-like text in the evidence file.

Local evidence files matching `docs/release/*.local.json` are ignored by Git to reduce accidental provider-data commits.

## Safety Rules

- Do not use a personal production WebDAV folder for QA.
- Do not paste credentials into docs, fixtures, issue comments, or logs.
- Use an app password or disposable credential where the provider supports it.
- The script never prints username, password, full URL, cookies, tokens, or response bodies.
- The optional evidence JSON stores endpoint/path hashes instead of full URLs or remote paths.
- Uploaded content is synthetic and contains no book source, copyrighted text, or account data.

## Acceptance Status

Provider-level WebDAV compatibility should remain `Not Yet Proven Complete` until at least one real provider run is recorded with sanitized evidence from a disposable real provider account. Do not commit provider credentials or raw server responses as evidence.
