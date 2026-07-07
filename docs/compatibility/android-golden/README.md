# Android Golden Outputs

This directory is the evidence handoff point for Android behavioral parity.

The Swift smoke fixtures contain `androidExpected` values so the iOS implementation can be tested deterministically. Those values are not enough to prove Android behavior by themselves. To claim `Behavior Compatible = Yes` or `Equivalent` in the parity matrix, each claim must be backed by Android outputs generated from a locked Android artifact/source baseline.

## Manifest

`manifest.json` records:

- `schemaVersion`: manifest schema version. Current value: `1`.
- `status`: one of `Awaiting Android Artifact`, `Awaiting Android Golden Outputs`, `Collecting Android Golden Outputs`, or `Golden Outputs Verified`.
- `baseline.repositoryHead`: official repository HEAD recorded in `docs/compatibility/android-baseline-evidence.json`.
- `baseline.artifactSha256`: locked APK SHA-256 or deterministic source-baseline fingerprint when available.
- `baseline.artifactType`: `apk` or `source` when a baseline has been locked.
- `generatedAt`: date/time the Android output run was generated.
- `generator`: tool or manual workflow used to collect outputs.
- `cases`: Android output files and the parity matrix rows they prove.

## Case Shape

Each case must use this shape before it can support behavior parity:

```json
{
  "id": "source-search.seed",
  "kind": "source",
  "fixturePath": "Sources/ReadCompatibilitySmokeTests/Fixtures/golden/source-search.seed.json",
  "outputPath": "docs/compatibility/android-golden/outputs/source-search.seed.android.json",
  "sha256": "<64-character-output-file-sha256>",
  "artifactSha256": "<64-character-locked-android-artifact-or-source-baseline-sha256>",
  "androidExpectedSha256": "<64-character-fixture-androidExpected-sha256>",
  "parityRows": ["SRC-002"]
}
```

The output file must be synthetic or sanitized. Do not commit real book sources, copyrighted book text, cookies, tokens, account data, or raw provider responses.

The output JSON can either be the exact normalized Android output:

```json
{
  "results": [
    {
      "name": "Synthetic Book",
      "author": "Fixture Author"
    }
  ]
}
```

or a wrapper containing `androidOutput`:

```json
{
  "androidOutput": {
    "results": [
      {
        "name": "Synthetic Book",
        "author": "Fixture Author"
      }
    ]
  }
}
```

In both cases the gate compares the output value to the fixture's `androidExpected`.

## Planned Cases

`planned-cases.json` records the synthetic fixture set that should be executed on Android after an artifact/source baseline is locked. It does not prove behavior by itself and is intentionally separate from `manifest.json`, because `manifest.json` may only contain real Android outputs bound to a locked APK SHA-256 or source-baseline fingerprint.

Validate the plan:

```bash
.taskmaster/scripts/android-golden-plan.py
```

Export a portable collection bundle for the Android-side fixture run:

```bash
.taskmaster/scripts/export-android-golden-bundle.py --output-dir ~/Downloads/read-android-golden-bundle --force
```

The bundle contains:

- `fixtures/`: copied synthetic fixtures from this repository.
- `outputs/`: the destination for normalized Android output JSON files.
- `android-golden-bundle.json`: locked baseline metadata, case ids, fixture files, planned output files, and parity rows.
- `android-golden-collection-contract.json`: machine-readable locked-baseline identity, output shape, safety, and required workflow contract for the Android-side collector.
- `android-golden-collector-manifest.json`: Android-side execution checklist with one entry per case, including locked artifact SHA-256, fixture SHA-256, `androidExpected` input field, `androidExpectedSha256`, accepted output shapes, destination output file, and parity row set.
- `android-golden-collector-worksheet.md`: human checklist for the Android evidence machine, derived from the collector manifest and intended for tracking locked-baseline and per-case output collection.
- `register-commands.sh`: registration commands to run from the repository root after Android outputs are collected.

Before Android has produced every output, audit only the bundle structure and any present output files:

```bash
.taskmaster/scripts/audit-android-golden-collection.py \
  --bundle-dir ~/Downloads/read-android-golden-bundle \
  --allow-missing \
  --report-path ~/Downloads/read-android-golden-bundle/audit-report.json
```

On the Android evidence device/emulator, verify that the installed APK matches the locked baseline before collecting outputs:

```bash
.taskmaster/scripts/android-device-apk-preflight.py \
  --package-name "${READ_ANDROID_PACKAGE_NAME:-io.legado.app.release}" \
  --json > "$PWD/docs/release/android-device-apk-preflight.local.json"

.taskmaster/scripts/android-device-apk-preflight-evidence-gate.py \
  --evidence-path "$PWD/docs/release/android-device-apk-preflight.local.json"
```

The preflight uses `adb shell pm path`, pulls the installed base APK, computes SHA-256, and refuses to continue when the device APK does not match `docs/compatibility/android-baseline-evidence.json`.
The evidence gate verifies the saved JSON is sanitized, has no retained pulled APK path, and matches the locked baseline SHA-256.

After Android has produced all output files, run the same audit without `--allow-missing`:

```bash
.taskmaster/scripts/audit-android-golden-collection.py \
  --bundle-dir ~/Downloads/read-android-golden-bundle \
  --report-path ~/Downloads/read-android-golden-bundle/audit-report.json
```

The audit verifies that the bundle matches `planned-cases.json`, the bundle/contract/collector manifest/cases are bound to the current locked artifact SHA-256 or source fingerprint, the collection contract, collector manifest, and collector worksheet are present and consistent with the bundle, every copied fixture SHA-256 and every canonical `androidExpectedSha256` matches the manifest, every fixture is synthetic, present Android output files are sanitized, and collected outputs equal each fixture's `androidExpected` value.

When `--report-path` is provided, the audit writes a machine-readable report with per-case `passed`, `missing`, or `mismatch` status. Mismatched outputs include JSON-path diffs between Android output and fixture `androidExpected`, so a full Android collection run can be corrected without rerunning one case at a time.

After collecting Android output files into a local directory, print the registration commands:

```bash
.taskmaster/scripts/android-golden-plan.py --print-register-commands ~/Downloads/android-golden
```

If the outputs are inside an exported `android-golden-bundle/`, prefer the bulk registrar after the audit passes:

```bash
.taskmaster/scripts/register-android-golden-bundle.py \
  --bundle-dir ~/Downloads/read-android-golden-bundle \
  --register
```

The bulk registrar first runs `audit-android-golden-collection.py` without `--allow-missing`, then delegates every case to `register-android-golden-case.py`. Without `--register`, it is a dry-run.

The plan check verifies that every planned case points to an existing synthetic fixture with `androidExpected`, writes future outputs under `docs/compatibility/android-golden/outputs/`, references existing parity matrix rows, has no unplanned `Fixtures/golden/*.json` peers, and is exercised by `ReadCompatibilitySmokeTests`.

## Registering A Case

After the Android artifact/source baseline is locked, register an individual Android-generated output:

```bash
.taskmaster/scripts/register-android-golden-case.py \
  --id source-search.seed \
  --kind source \
  --fixture-path Sources/ReadCompatibilitySmokeTests/Fixtures/golden/source-search.seed.json \
  --android-output ~/Downloads/android-golden/source-search.seed.android.json \
  --parity-row SRC-002 \
  --generator "manual Android fixture run on YYYY-MM-DD"
```

The script validates the output, compares it with `androidExpected`, copies it under `docs/compatibility/android-golden/outputs/`, computes output SHA-256 plus `androidExpectedSha256`, and updates `manifest.json`.

## Completing The Planned Set

After every case in `planned-cases.json` has been generated on the locked Android baseline and registered, run the complete-plan gate:

```bash
.taskmaster/scripts/android-golden-complete-gate.py
```

The complete-plan gate verifies that:

- the Android APK or source baseline is locked,
- every planned case is registered,
- there are no registered cases outside the plan,
- each registered output path, fixture path, kind, artifact SHA-256, and parity row set matches `planned-cases.json`,
- each registered output file exists, has the recorded SHA-256, and equals the fixture `androidExpected`.

Once the complete-plan gate passes, mark the manifest as fully verified:

```bash
.taskmaster/scripts/android-golden-complete-gate.py --mark-verified
```

Only this complete planned set can support broad Android behavior parity claims. Individual row claims still need the normal gate and parity matrix update discipline below.

After review, promote only rows covered by verified Android outputs through the promotion helper:

```bash
.taskmaster/scripts/promote-android-behavior-parity.py \
  --all-verified \
  --enable-policy
```

For a smaller rollout, repeat `--row <PARITY-ID>` instead of `--all-verified`. The promotion helper calls the complete-plan gate first, refuses rows not covered by verified Android outputs, enables the behavior/equivalent policy only with `--enable-policy`, and then updates the parity matrix. Use `--dry-run` to preview without writing.

## Gate

Run:

```bash
.taskmaster/scripts/android-golden-gate.py
```

The gate currently allows an empty manifest while the Android artifact/source baseline is unlocked. If any parity row is marked `Behavior Compatible = Yes` or `Equivalent`, the gate requires:

- locked Android artifact SHA-256 or source-baseline fingerprint evidence,
- policy permission in `android-baseline-evidence.json`,
- `Golden Outputs Verified` manifest status,
- matching artifact/source baseline SHA-256 on each Android golden case,
- existing output files whose SHA-256 matches the manifest,
- Android output JSON matching the fixture's `androidExpected`,
- parity row coverage from `cases[].parityRows`.
