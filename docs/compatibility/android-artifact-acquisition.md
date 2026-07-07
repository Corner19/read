# Android Artifact Acquisition Plan

Date: 2026-07-04

## Current State

- Artifact locked: `True`
- Artifact status: `Locked`
- Release evidence: Locked reviewed historical maintainer-owned gedoor/release APK 3.22.022719 from https://github.com/gedoor/release branch release because current gedoor/legado GitHub Releases expose no APK; SHA-256 and APK container validated locally on 2026-07-04.
- Official repository HEAD: `9bb0569269ed557753fc3866250970de6d454fcf`
- GitHub latest release status: `404`
- GitHub releases count: `0`
- Manual acquisition candidates: `3`
- Historical maintainer APK candidates: `2`
- Unavailable official leads: `1`

This plan does not lock behavior parity. It records the current artifact acquisition state and the evidence needed before Android golden outputs may be promoted.

## API-Discovered APK Candidates

| Name | URL | Size | Content Type | Source |
| --- | --- | --- | --- | --- |
| None | - | - | - | No API-discovered APK candidate |

## Historical Maintainer-Owned APK Candidates

These candidates come from the same maintainer account but are not the current `gedoor/legado` GitHub Releases asset. Treat them as reviewable fallback evidence only.

| Name | Version | URL | SHA-256 | Size | Use |
| --- | --- | --- | --- | --- | --- |
| legado_app_3.22.022719.apk | 3.22.022719 | https://cdn.jsdelivr.net/gh/gedoor/release@release/legado_app_3.22.022719.apk | 916200c40378598441e2fa3a72c1c91baf120455a8f633c48477d860136692b4 | 16419982 | Maintainer-owned historical release repository candidate. It is not the current download-page GitHub Releases asset; download locally, validate the APK container, and review before lock. |
| legado_google_3.22.022719.apk | 3.22.022719 | https://cdn.jsdelivr.net/gh/gedoor/release@release/legado_google_3.22.022719.apk | 03e34d07b7316b228fcb047f8ecd77ae52cedb5ccf10bd2ab8bbbe4fcc73c3f4 | 16419853 | Maintainer-owned historical release repository candidate. It is not the current download-page GitHub Releases asset; download locally, validate the APK container, and review before lock. |

## Manual Acquisition Candidates

| Channel | Source Text | URL | Use | Lockable |
| --- | --- | --- | --- | --- |
| github-releases-page | Github - Releases | https://github.com/gedoor/legado/releases/latest | Official download page link; API discovery currently found no APK assets to hash automatically. | No |
| coolapk | Coolapk - 酷安 | https://www.coolapk.com/apk/io.legado.app.release | Official download page link; requires manual APK capture and local SHA-256 verification. | No |
| lanzou-beta | Beta - 蓝奏云 | https://kunfei.lanzoui.com/b0f810h4b | Official download page beta mirror link; requires manual APK capture and local SHA-256 verification. | No |

## Unavailable Official Leads

| Channel | Source Text | URL | Reason |
| --- | --- | --- | --- |
| google-play | Google play - $1.99 | https://play.google.com/store/apps/details?id=io.legado.play.release | Official download page marks this link as unavailable with strikethrough text. |

## Locked Baseline Follow-up

- Locked artifact type: `apk`
- Locked SHA-256 or fingerprint: `87c27df3602c94f8c527253ba647919602da62e7bfaaa10b2ce65897e38c3d6e`
- Locked APK URL: `https://cdn.jsdelivr.net/gh/gedoor/release@release/legado_app_3.22.022719.apk`

The acquisition step is complete. Continue with Android golden output collection from the locked baseline:

```bash
bundle_dir="$(mktemp -d)"
.taskmaster/scripts/export-android-golden-bundle.py --output-dir "$bundle_dir"
.taskmaster/scripts/android-golden-collection-dry-run.py
# Run the exported bundle on the locked Android APK, then:
.taskmaster/scripts/audit-android-golden-collection.py --bundle-dir "$bundle_dir" --report-path "$bundle_dir/audit-report.json"
.taskmaster/scripts/register-android-golden-bundle.py --bundle-dir "$bundle_dir" --register
.taskmaster/scripts/android-golden-complete-gate.py --mark-verified
.taskmaster/scripts/promote-android-behavior-parity.py --all-verified --enable-policy
.taskmaster/scripts/checkpoint-compatibility.sh
.taskmaster/scripts/testflight-gate.sh
```

Do not promote any parity row before Android outputs are collected from this locked baseline and verified.

## Safety Rules

- Do not commit APK files into this repository.
- Do not lock files that are not valid APK/ZIP containers with a root `AndroidManifest.xml`.
- Do not lock a mirror, APK, or source tree without approval and checksum/fingerprint evidence.
- Do not mark parity rows `Equivalent` or `Behavior Compatible = Yes` from this plan alone.
- Keep real book sources, copyrighted content, cookies, tokens, paid-content bypasses, DRM bypasses, and captcha bypasses out of fixtures.
