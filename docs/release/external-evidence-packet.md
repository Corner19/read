# External Evidence Packet

This helper creates a local packet for the machines that can supply the remaining external evidence:

- Android APK/source artifact acquisition and intake.
- Locked-baseline Android golden output collection.
- External WebDAV provider QA.
- Full Xcode/signing/device/screenshot/App Store/TestFlight QA.
- External behavior parity promotion for rows whose evidence route is WebDAV, full-Xcode/device, or release-gate evidence.
- Final aggregate readiness verification.

It does not create passing evidence by itself and must not be treated as Android behavior parity proof.

## Generate A Local Packet

```bash
.taskmaster/scripts/external-evidence-packet.py \
  --output-dir "$PWD/docs/release/external-evidence-packet.local"
```

The output directory is intentionally local. Do not commit filled evidence files, APK files, credentials, screenshots, archives, or provider details.

Generated files:

- `README.md`: current gate state, Android manual artifact leads, and collection sequence.
- `android-artifact-intake.example.sh`: placeholder command for replacing the current locked baseline with a newer approved APK/source candidate.
- `android-golden-bundle/`: locked-baseline-bound Android golden collection bundle with 47 synthetic cases, 182 planned parity rows, collector contract, collector manifest, worksheet, initial missing-output audit report, fixtures, and registration commands.
- `android-golden-collection.example.sh`: command to verify the connected Android device APK SHA, write and validate `android-device-apk-preflight.local.json`, run the dry-run, audit the included Android golden bundle, use the collector worksheet, and continue with bulk registration after outputs are filled.
- `android-device-apk-preflight.skipped.example.json`: schema-valid skipped APK preflight evidence sample.
- `webdav-provider-qa.example.sh`: placeholder command for disposable-provider QA.
- `verify-external-evidence.example.sh`: placeholder command for the final aggregate gate.
- `webdav-provider-evidence.skipped.example.json`: schema-valid skipped WebDAV evidence sample.
- `ios-release-evidence.skipped.example.json`: schema-valid skipped iOS release evidence sample.

## Self-Test

```bash
.taskmaster/scripts/external-evidence-packet.py --check
```

The self-test generates a temporary packet, validates the included Android golden bundle, and validates the skipped examples with:

```bash
.taskmaster/scripts/audit-android-golden-collection.py --bundle-dir <packet>/android-golden-bundle --allow-missing
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py --evidence-path <packet>/android-device-apk-preflight.skipped.example.json
.taskmaster/scripts/webdav-provider-evidence-gate.py --evidence-path <packet>/webdav-provider-evidence.skipped.example.json
READ_IOS_RELEASE_EVIDENCE_PATH=<packet>/ios-release-evidence.skipped.example.json \
  .taskmaster/scripts/ios-release-evidence-gate.py
```

The Android bundle self-test requires `lockedBaseline` to match the current locked APK/source baseline, `caseCount=47`, `plannedRows=182`, and an initial audit status of `incomplete` with all outputs missing. Local gate coverage also includes a fake-adb APK preflight so SHA match and mismatch paths are checked without requiring a real Android device.
Skipped examples prove only schema/redaction handling. They intentionally keep the external evidence readiness gate incomplete.

On the Android evidence machine, `android-golden-collection.example.sh` starts with:

```bash
.taskmaster/scripts/android-device-apk-preflight.py \
  --package-name "${READ_ANDROID_PACKAGE_NAME:-io.legado.app.release}" \
  --json > "$PWD/docs/release/android-device-apk-preflight.local.json"

.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py \
  --evidence-path "$PWD/docs/release/android-device-apk-preflight.local.json"
```

This pulls the installed base APK through `adb`, computes SHA-256, and blocks collection if it does not match `docs/compatibility/android-baseline-evidence.json`.
The generated script writes the JSON report to `docs/release/android-device-apk-preflight.local.json` by default, then validates it with `.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py`.
After all outputs are filled and audited, run `.taskmaster/scripts/register-android-golden-bundle.py --bundle-dir <packet>/android-golden-bundle --register` from the repository root.
After Android golden outputs are verified, promote Android-golden rows first, then promote external evidence rows only after WebDAV and iOS release evidence files pass their gates.

## Final Verification

After real external evidence is supplied, run:

```bash
ANDROID_PREFLIGHT_EVIDENCE_PATH="${READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH:-$PWD/docs/release/android-device-apk-preflight.local.json}"
.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py \
  --evidence-path "$ANDROID_PREFLIGHT_EVIDENCE_PATH"

.taskmaster/scripts/promote-android-behavior-parity.py --all-verified --enable-policy

.taskmaster/scripts/promote-external-behavior-parity.py \
  --all-external \
  --webdav-evidence-path "$PWD/docs/release/webdav-provider-evidence.local.json" \
  --ios-release-evidence-path "$PWD/docs/release/ios-release-evidence.local.json"

READ_WEBDAV_PROVIDER_EVIDENCE_PATH="$PWD/docs/release/webdav-provider-evidence.local.json" \
READ_ANDROID_DEVICE_PREFLIGHT_EVIDENCE_PATH="$ANDROID_PREFLIGHT_EVIDENCE_PATH" \
READ_IOS_RELEASE_EVIDENCE_PATH="$PWD/docs/release/ios-release-evidence.local.json" \
.taskmaster/scripts/external-evidence-readiness-gate.py --require-complete
```

This can pass only after the Android artifact is locked, Android APK preflight evidence is `passed`, Android golden outputs are verified, Android-golden rows are promoted through `promote-android-behavior-parity.py`, external rows are promoted through `promote-external-behavior-parity.py`, WebDAV provider evidence is `passed`, and iOS release evidence is `passed`.
For iOS release evidence, the passed evidence must include `appStoreConnect.supportURLHash` so the release support URL/contact is proven without committing the real value.
