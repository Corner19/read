# Android Baseline

Date: 2026-07-04

## Baseline Sources

- Official repository: https://github.com/gedoor/legado
- Official download page: https://gedoor.github.io/download
- Official getting started docs: https://gedoor.github.io/docs/GettingStarted

## Current Observations

- `gedoor/legado` describes Legado 3.0 as a customizable-source Android reader.
- The official download page lists Android 3.0 and links to GitHub releases, Coolapk, and beta download mirrors; the Google Play link is retained as a historical listing but is marked as unavailable.
- The GitHub releases latest API currently returns `404 Not Found`, so a concrete APK release hash cannot be locked from GitHub releases alone.
- The official download page states the historical iOS project has stopped and has no release.
- Getting started docs describe local `Read` folder resources, local book import, local/network source import, and `txt/json` source file handling.

## 2026-07-03 Baseline Verification

- Official repository checked: `https://github.com/gedoor/legado`.
- Official repository HEAD checked: `9bb0569269ed557753fc3866250970de6d454fcf`.
- Structured evidence file: `docs/compatibility/android-baseline-evidence.json`.
- Machine gate: `.taskmaster/scripts/android-baseline-gate.py`.
- Observation: the official repository `main` branch currently contains announcement assets only and no Android source tree, so it cannot be used by itself as a source-code baseline for schema extraction.
- Official download page checked: `https://gedoor.github.io/download`.
- Official getting-started docs checked: `https://gedoor.github.io/docs/GettingStarted`.
- Result: official pages are sufficient to identify the compatibility target as Android Legado/阅读 3.0, but not sufficient to cryptographically lock an APK artifact inside this repo.
- Baseline status: locked on 2026-07-04 to reviewed APK evidence; Android golden outputs are still pending.

## 2026-07-04 Artifact Recheck

- Official download page rechecked: `https://gedoor.github.io/download`.
- Official GitHub Releases page rechecked: `https://github.com/gedoor/legado/releases`.
- Observation: the official download page still points Android download users toward GitHub Releases and other mirrors, while the official GitHub Releases page does not expose a downloadable release artifact that can be hashed inside this repo.
- Result: artifact lock is now complete through the reviewed historical maintainer-owned APK record below. No parity row may claim `Behavior Compatible = Yes` or `Equivalent` until Android golden outputs are registered and verified against the locked artifact.
- Tooling update: `.taskmaster/scripts/lock-android-artifact.py` now supports either an APK checksum lock or a source baseline lock with repository URL, commit SHA-1, optional tag, and documented build inputs.

## 2026-07-04 Automated Discovery Snapshot

- Discovery command: `.taskmaster/scripts/discover-android-baseline.py --checked-at 2026-07-04 --write`.
- Structured evidence updated: `docs/compatibility/android-baseline-evidence.json` now includes `latestDiscovery`.
- Official repository API checked: `https://api.github.com/repos/gedoor/legado`.
- Official repository HEAD remains `9bb0569269ed557753fc3866250970de6d454fcf`.
- Official repository root entries observed by the discovery script: `README.md` and `公告链接.png`.
- Android source build signals observed in the official repository root: none.
- Official latest release API checked: `https://api.github.com/repos/gedoor/legado/releases/latest`.
- Latest release API result: `404`, with no APK assets to hash.
- Official releases list API checked: `https://api.github.com/repos/gedoor/legado/releases?per_page=20`.
- Releases list API result: `200`, `releaseCount = 0`, with no APK assets to hash.
- Official download page checked: `https://gedoor.github.io/download`.
- Download page links still include GitHub Releases, Coolapk, a struck-through Google Play historical listing, and Beta 蓝奏云.
- Discovery now records the official download-page manual artifact candidates as structured evidence:
  - `github-releases-page`: `https://github.com/gedoor/legado/releases/latest`
  - `coolapk`: `https://www.coolapk.com/apk/io.legado.app.release`
  - `lanzou-beta`: `https://kunfei.lanzoui.com/b0f810h4b`
- Discovery also records unavailable official leads separately:
  - `google-play`: `https://play.google.com/store/apps/details?id=io.legado.play.release`, marked unavailable by the official download page.
- These candidates are not auto-lockable; each requires manual APK capture and local SHA-256 evidence before `.taskmaster/scripts/lock-android-artifact.py` may lock it.
- Result: no lockable current `gedoor/legado` GitHub Releases APK artifact or buildable official source baseline was found by automated discovery. The reviewed historical maintainer-owned `gedoor/release` APK candidate was later locked as the current baseline; behavior parity still requires Android golden outputs.

## Supplemental Schema Reference

- Public source mirror checked for schema reference only: `https://github.com/LegadoTeam/legado`.
- Mirror commit checked: `4feb5b84e27116a40ad20eb75e6884ec78dff277`.
- Backup shape observed from the mirror: Android backup is a zip containing files such as `bookSource.json`, `httpTTS.json`, and `replaceRule.json`.
- Backup file inventory observed from the mirror `Backup.kt` now includes `bookshelf.json`, `bookmark.json`, `bookGroup.json`, `rssSources.json`, `rssStar.json`, `readRecord.json`, `searchHistory.json`, `sourceSub.json`, `txtTocRule.json`, `keyboardAssists.json`, `dictRule.json`, `servers.json`, `directLinkUploadRule.json`, `readConfig.json`, `shareReadConfig.json`, `themeConfig.json`, `coverRule.json`, `config.xml`, and `videoConfig.xml`.
- This mirror is not treated as the authoritative behavior baseline. It is used only to avoid guessing field names while the official artifact/hash remains unlocked.

## Compatibility Baseline Policy

Phase 0 must lock a concrete Android artifact before claiming behavioral parity:

- Preferred: official Android APK download with SHA-256.
- Acceptable fallback: source tag or commit hash plus documented build inputs.
- If neither is available from official GitHub releases, record the official mirror URL and require manual checksum capture before golden outputs are accepted.
- Until Android golden outputs are verified against the locked SHA-256 or source commit, parity matrix rows may move to `Implemented` but not `Equivalent`.
- The baseline and golden gates enforce this policy by rejecting `Behavior Compatible = Yes` and `Equivalent` rows before verified Android outputs exist.
- Manual APK/source baseline capture workflow: `docs/compatibility/android-artifact-lock.md`.
- Automated official-source discovery workflow: `.taskmaster/scripts/discover-android-baseline.py`.
- Helper script: `.taskmaster/scripts/lock-android-artifact.py`.
- Android golden output manifest: `docs/compatibility/android-golden/manifest.json`.
- Android golden output gate: `.taskmaster/scripts/android-golden-gate.py`.

## Compliance Notes

- Fixtures must be synthetic or anonymized.
- Do not include real third-party book sources, copyrighted book text, cookies, tokens, or account data.
- Compatibility tests may emulate network responses through local mock servers only.

<!-- android-artifact-lock-record:start -->
## Locked Android Artifact Record

This section is generated by `.taskmaster/scripts/lock-android-artifact.py`.

- Status: `Locked`
- Artifact type: `apk`
- SHA-256 or source-baseline fingerprint: `916200c40378598441e2fa3a72c1c91baf120455a8f633c48477d860136692b4`
- Locked at: `2026-07-04`
- Locked by: `manual-artifact-lock-script`
- Official repository HEAD: `9bb0569269ed557753fc3866250970de6d454fcf`
- Evidence note: Locked reviewed historical maintainer-owned gedoor/release APK 3.22.022719 from https://github.com/gedoor/release branch release because current gedoor/legado GitHub Releases expose no APK; SHA-256 and APK container validated locally on 2026-07-04.
- APK URL: `https://cdn.jsdelivr.net/gh/gedoor/release@release/legado_app_3.22.022719.apk`
- Local artifact name: `legado_app_3.22.022719.apk`

Behavior parity is still not proven until Android golden outputs are registered and verified.
<!-- android-artifact-lock-record:end -->
