# ReadIOS App Scaffold

This directory contains the iOS app project scaffold for the compatibility package.

## Generate Xcode Project

The repository includes a deterministic generated project at `ReadIOS.xcodeproj`.
Regenerate it after scaffold changes:

```bash
.taskmaster/scripts/generate-xcode-project.py
```

You can also use XcodeGen on a machine with full Xcode:

```bash
cd Apps/ReadIOS
xcodegen generate
open ReadIOS.xcodeproj
```

The generated app target depends on the root Swift package product `ReadAppShell`.
The generated share extension target depends on `ReadShareImport`.

## Current Boundary

- The scaffold does not bundle book sources or copyrighted content.
- Signing team, bundle identifier ownership, App Store metadata, screenshots, final brand review, and archive upload still need to be supplied before TestFlight upload.
- The app and share extension both declare the app group `group.com.huan.read`; enable that capability for both bundle identifiers before device/TestFlight builds.
- The share extension accepts one text, web URL, or file item. Web URLs open `read://addBook?...` for a compliance-gated Bookshelf add flow; file/text payloads use `read://import?sharedImportID=...` so the main app can prepare an import preview.
- `PrivacyInfo.xcprivacy` is included with no tracking and no collected-data declarations for the current scaffold. `.taskmaster/scripts/privacy-manifest-audit.py` scans first-party release sources for required-reason API categories and keeps the manifest aligned.
- ATS arbitrary loads are enabled for user-imported Android-compatible source URLs and documented in `docs/compliance/app-review-notes.md`.
- This repository can validate the scaffold structure without Xcode through `.taskmaster/scripts/ios-app-scaffold-gate.sh`.
- Full Xcode build validation is available through `.taskmaster/scripts/xcode-app-build-gate.sh`.
  - On machines with only Command Line Tools selected, the gate records a skip reason.
  - On a full Xcode machine, it builds the `ReadIOS` target with `CODE_SIGNING_ALLOWED=NO`.
  - Set `READ_REQUIRE_FULL_XCODE=1` on release machines to fail instead of skipping when full Xcode is unavailable.
- Full release validation evidence is checked by `.taskmaster/scripts/ios-release-evidence-gate.py`.
  - Use `docs/release/ios-release-qa.md` for the sanitized evidence schema.
  - Set `READ_IOS_RELEASE_EVIDENCE_PATH` to the local evidence JSON on the release machine.
