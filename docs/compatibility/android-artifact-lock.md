# Android Artifact Lock Workflow

Behavior parity with Android Legado/阅读 cannot be claimed until a concrete Android artifact or authoritative source baseline is locked and Android golden outputs are generated.

The current repository state deliberately keeps `Behavior Compatible = No` and avoids `Equivalent` parity rows while `docs/compatibility/android-baseline-evidence.json` reports `artifactLocked: false`.

## Locking An APK

Before locking, refresh official-source evidence:

```bash
.taskmaster/scripts/discover-android-baseline.py --write
```

This records the current official repository HEAD, official GitHub latest-release API result, GitHub releases-list APK candidates, download-page links, and whether the official source tree appears buildable. Discovery never marks behavior parity as proven.

When GitHub release APIs expose no APK, the discovery evidence also records manual artifact candidates from the official download page. Current usable candidate channels are GitHub Releases page, Coolapk, and Beta 蓝奏云; Google Play is recorded separately as unavailable because the official download page marks it as unavailable. Treat usable candidates as acquisition leads only: do not lock a candidate until an APK or source baseline is obtained through an approved workflow and its SHA-256 or source-baseline fingerprint is captured locally.

Use the helper script after manually obtaining an official or otherwise approved APK artifact:

```bash
.taskmaster/scripts/android-artifact-intake-checklist.py \
  --apk-path ~/Downloads/legado-official.apk \
  --apk-url "https://official-download.example.invalid/legado.apk" \
  --expected-sha256 "<reviewed-local-sha256>" \
  --evidence-note "Downloaded from the official download page on YYYY-MM-DD and checksum captured locally."
```

The intake checklist is read-only. It validates the local APK path, rejects APK files stored inside this repository, checks the reviewed checksum when provided, and prints the dry-run/formal lock commands plus the Android golden follow-up commands.

```bash
.taskmaster/scripts/lock-android-artifact.py \
  --apk-path ~/Downloads/legado-official.apk \
  --apk-url "https://official-download.example.invalid/legado.apk" \
  --evidence-note "Downloaded from the official download page on YYYY-MM-DD and checksum captured locally."
```

For a URL-only record, provide the checksum explicitly:

```bash
.taskmaster/scripts/lock-android-artifact.py \
  --apk-url "https://official-download.example.invalid/legado.apk" \
  --sha256 "<64-character-sha256>" \
  --evidence-note "Checksum published by the official source on YYYY-MM-DD."
```

The script updates `docs/compatibility/android-baseline-evidence.json` and keeps behavior-equivalence claims disabled. A locked APK is necessary but not sufficient: Android golden outputs must still be produced and compared before any matrix row can become `Equivalent`.

When `docs/compatibility/android-golden/manifest.json` exists, the script also updates its baseline SHA-256 and moves its status to `Awaiting Android Golden Outputs`.

## Locking An Authoritative Source Baseline

If an APK cannot be hashed from an official/approved channel, lock an authoritative source baseline only when the source tree can actually build the Android behavior under test. The source lock must include a repository URL, commit SHA-1, optional tag, and build inputs:

```bash
.taskmaster/scripts/lock-android-artifact.py \
  --source-repo "https://official-source.example.invalid/legado.git" \
  --source-commit "<40-character-source-commit>" \
  --source-tag "<optional-tag>" \
  --source-build-inputs "JDK <version>, Gradle <version>, Android Gradle Plugin <version>, build flavor <name>" \
  --evidence-note "Source baseline approved on YYYY-MM-DD; build inputs captured from the release notes."
```

For source locks, `sha256` in `android-baseline-evidence.json` and `manifest.json` is a deterministic baseline fingerprint derived from the source repository, commit, tag, and build inputs. It is not an APK checksum.

Do not use the current official `gedoor/legado` announcement-only tree as a behavior source baseline unless it is later replaced by a buildable Android source tree or paired with approved build inputs.

Use `--dry-run` with either mode to validate inputs and print the computed SHA-256/fingerprint without updating repository evidence files.

The dry-run behavior is guarded by:

```bash
.taskmaster/scripts/android-artifact-lock-dry-run-gate.py
```

This gate validates synthetic APK and source lock inputs, checks that invalid SHA-256 values are rejected, and confirms `docs/compatibility/android-baseline-evidence.json`, `docs/compatibility/android-baseline.md`, and `docs/compatibility/android-golden/manifest.json` remain unchanged during dry-runs.

## Required Follow-up

- Run `.taskmaster/scripts/android-baseline-gate.py`.
- Run `.taskmaster/scripts/android-artifact-evidence-gate.py`.
- Run `.taskmaster/scripts/discover-android-baseline.py --write` to refresh source evidence before locking.
- Run `.taskmaster/scripts/android-golden-gate.py`.
- Generate Android golden outputs for the synthetic fixture suite.
- Register the completed bundle with `.taskmaster/scripts/register-android-golden-bundle.py --bundle-dir <bundle> --register`, or register individual outputs with `.taskmaster/scripts/register-android-golden-case.py`.
- Run `.taskmaster/scripts/android-golden-complete-gate.py --mark-verified` after every planned case is registered.
- Promote verified rows through `.taskmaster/scripts/promote-android-behavior-parity.py --row <ID> --enable-policy` or `--all-verified --enable-policy` after review.
- Compare Android outputs with iOS normalized outputs.
- Update parity rows only where behavior actually matches.
- Keep copyrighted content, real book sources, cookies, tokens, and account data out of fixtures.
