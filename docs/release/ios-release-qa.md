# iOS Release QA Evidence

This repository can validate the compatibility core and app scaffold locally, but final release readiness needs a full Xcode machine, signing assets, real devices or simulators, screenshots, App Store Connect metadata, and a TestFlight upload check.

Use this document to collect sanitized evidence without committing Apple account details, signing identities, raw screenshots, provisioning profiles, logs, or archive files.

## Local Gate

Without evidence, the gate exits successfully with an explicit skip:

```bash
.taskmaster/scripts/ios-release-evidence-gate.py
```

With evidence, point the gate at a local JSON file:

```bash
READ_IOS_RELEASE_EVIDENCE_PATH="$PWD/docs/release/ios-release-evidence.local.json" \
  .taskmaster/scripts/ios-release-evidence-gate.py
```

Local files matching `docs/release/*.local.json` are ignored by Git.

## Required Full-Xcode Checks

Run these on the release machine:

```bash
READ_REQUIRE_FULL_XCODE=1 .taskmaster/scripts/xcode-app-build-gate.sh
```

Then complete device QA and App Store Connect checks:

- Build `ReadIOS` with full Xcode selected.
- Verify signing is configured for the owned bundle id.
- Create and validate an archive.
- Exercise iPhone launch/import/reader flows.
- Exercise iPad split view.
- Exercise VoiceOver.
- Exercise Dynamic Type.
- Exercise URL Scheme import.
- Exercise Share Extension import.
- Exercise offline reading/cache behavior.
- Capture final screenshots.
- Complete App Store Connect metadata, support URL/contact, privacy nutrition, export compliance, and TestFlight upload checks.

## Evidence Shape

Use hashes for sensitive or bulky artifacts. Do not include Apple IDs, team IDs, certificate names, provisioning profile contents, raw screenshots, raw logs, archive paths, cookies, tokens, passwords, or full device UDIDs.
For the release support URL/contact, record only `supportURLHash`; keep the real value in App Store Connect or the release owner's private evidence store.

```json
{
  "schemaVersion": 1,
  "status": "passed",
  "checkedAt": "2026-07-04T00:00:00Z",
  "xcode": {
    "fullXcode": true,
    "xcodeVersion": "Xcode 16.0",
    "projectBuilt": true,
    "target": "ReadIOS",
    "configuration": "Release",
    "destination": "generic/platform=iOS",
    "signing": {
      "configured": true,
      "teamIdHash": "<sha256-of-team-id-or-redacted-token>"
    }
  },
  "archive": {
    "created": true,
    "validated": true,
    "xcarchiveHash": "<sha256-of-archive-or-exported-summary>"
  },
  "deviceQA": [
    { "id": "iphone-smoke", "status": "passed", "evidenceHash": "<sha256>" },
    { "id": "ipad-split-view", "status": "passed", "evidenceHash": "<sha256>" },
    { "id": "voiceover", "status": "passed", "evidenceHash": "<sha256>" },
    { "id": "dynamic-type", "status": "passed", "evidenceHash": "<sha256>" },
    { "id": "url-scheme-import", "status": "passed", "evidenceHash": "<sha256>" },
    { "id": "share-extension-import", "status": "passed", "evidenceHash": "<sha256>" },
    { "id": "offline-reading-cache", "status": "passed", "evidenceHash": "<sha256>" }
  ],
  "screenshots": {
    "captured": true,
    "count": 5,
    "hashes": ["<sha256>", "<sha256>", "<sha256>", "<sha256>", "<sha256>"]
  },
  "appStoreConnect": {
    "metadataPrepared": true,
    "privacyNutritionCompleted": true,
    "exportComplianceAnswered": true,
    "testflightUploadCompleted": true,
    "buildNumberHash": "<sha256-of-build-number-or-redacted-token>",
    "supportURLHash": "<sha256-of-release-support-url-or-contact>"
  },
  "redaction": {
    "credentialsLogged": false,
    "rawScreenshotsIncluded": false,
    "appleAccountLogged": false
  }
}
```

For a deliberate skip on a release machine, use:

```json
{
  "schemaVersion": 1,
  "status": "skipped",
  "checkedAt": "2026-07-04T00:00:00Z",
  "reason": "Full Xcode signing assets are not available on this machine.",
  "missingExternalInputs": ["full-xcode", "signing-assets", "app-store-connect"]
}
```

## Acceptance Status

The `full-xcode-signing-and-device-qa` blocker remains active until a `passed` evidence file is produced by the release machine and reviewed together with Android artifact-bound behavior evidence. This gate only validates evidence shape and redaction; it does not replace Xcode, real device QA, or App Store Connect.
