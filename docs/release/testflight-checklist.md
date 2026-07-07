# TestFlight Checklist

## Required Before External Testing

- PRD validation passes with no warnings.
- Swift package builds.
- `ReadCompatibilitySmokeTests` passes.
- Compatibility checkpoint script passes.
- Full parity matrix regression passes.
- iOS app scaffold gate passes.
- Privacy manifest audit passes, so first-party release sources and `PrivacyInfo.xcprivacy` stay aligned for required-reason API declarations.
- Xcode app build gate passes on a full Xcode machine, or records a Command Line Tools-only skip in local compatibility-core environments.
- iOS release evidence gate exists and can validate sanitized full-Xcode, signing, device QA, screenshot, App Store Connect, and TestFlight upload evidence from `READ_IOS_RELEASE_EVIDENCE_PATH`.
- Android artifact lock workflow exists and keeps behavior parity claims disabled until a real APK/source baseline plus golden outputs are available.
- Android artifact acquisition plan exists and is generated from baseline evidence, so manual APK/source leads are reviewable without treating them as locked evidence.
- Android artifact intake checklist and gate pass, so a local APK/source candidate can be validated as an external APK/ZIP container with root `AndroidManifest.xml` and converted into exact lock/golden follow-up commands without committing artifact files or mutating evidence.
- Android artifact lock dry-run gate passes, proving APK/source dry-runs validate inputs and leave baseline evidence plus golden manifest unchanged.
- Android backup inventory audit workflow exists and checks current core/observed/synthetic backup file classification against implementation and baseline evidence.
- Android baseline discovery workflow exists and records the current official repository, GitHub latest-release, and download-page evidence without enabling behavior parity claims.
- Android settings key audit workflow exists and checks current synthetic settings catalog/XML key coverage while keeping real Android settings completeness unproven until a locked backup artifact exists.
- Android golden registration/gate workflow exists and blocks `Behavior Compatible = Yes`/`Equivalent` rows until output files are bound to the locked Android artifact/source baseline SHA-256 and match fixture `androidExpected` values.
- Android golden planned-case workflow exists for 47 synthetic fixtures and 182 parity rows, so artifact-bound Android output collection has a checked registration plan and a pre-registration collection audit/report.
- Behavior evidence backlog exists at `docs/release/behavior-evidence-backlog.json`, so every parity row has a tracked evidence bucket before any row can honestly become `Equivalent`.
- External evidence readiness report exists at `docs/release/external-evidence-readiness.json`, and `.taskmaster/scripts/external-evidence-readiness-gate.py` can aggregate Android artifact lock, Android APK preflight evidence, Android golden verification, behavior backlog, WebDAV provider evidence, and full Xcode/TestFlight release evidence; use `--require-complete` only on a release machine after external evidence files are supplied.
- External behavior promotion helper exists at `.taskmaster/scripts/promote-external-behavior-parity.py`, so the 37 non-Android-golden rows can only move to `Equivalent` after WebDAV provider, full-Xcode/device, and release-gate evidence paths pass.
- External evidence complete simulation gate passes, proving the temporary positive path for Android golden verification, Android APK preflight evidence, WebDAV evidence, iOS release evidence, external behavior promotion, and aggregate `--require-complete` readiness without mutating repository evidence.
- External evidence packet helper exists at `.taskmaster/scripts/external-evidence-packet.py` and can generate a locked-baseline-bound Android golden bundle plus local command templates and schema-valid skipped evidence examples for Android APK preflight, Android golden, WebDAV, and iOS evidence machines.
- Android golden collection dry-run passes, proving the export/audit/register-command path and machine-readable collection contract are mechanically ready before real Android outputs exist.
- Android behavior claim block gate passes, proving registration, final verification, and parity promotion remain blocked before a locked Android baseline and verified golden outputs exist.
- Android post-lock simulation gate passes, proving positive APK/source lock/register/complete/promotion update script paths work in temporary workspaces without mutating repository evidence.
- Android golden complete-plan gate exists and must pass before broad Android behavior parity claims or `Golden Outputs Verified` manifest status.
- Remaining blocker report exists at `docs/release/remaining-blockers.json` and is checked by the release gates, so synthetic compatibility success cannot be confused with proven Android behavior equivalence or App Store readiness.
- Next phase handoff exists at `docs/release/next-phase-handoff.md` and preserves the runbook for artifact-bound Android golden collection and promotion.
- iOS release QA runbook exists at `docs/release/ios-release-qa.md` and preserves the evidence schema for final full-Xcode/device/TestFlight validation.
- WebDAV external provider QA script exists, skips cleanly without credentials, can write sanitized evidence JSON, and the evidence file can be validated with `webdav-provider-evidence-gate.py --evidence-path`.
- Sensitive scan finds no real source URLs, copyrighted text, cookies, tokens, account data, or credentials.
- Privacy policy, disclaimer, copyright/contact route, and App Review notes are present.
- Third-party notices are present and audited against `Package.resolved`, local SwiftPM checkout license files, and dependency privacy manifests.

## Current Scope

This repository currently provides the compatibility core package, SwiftUI app shell module, a buildable SwiftPM `ReadIOSApp` executable shell, XcodeGen app scaffold, and synthetic verification gates. A full App Store upload still requires full Xcode generation/build on a machine with Xcode, signing configuration, bundle identifier ownership, final icons, screenshots, and App Store Connect credentials.
