#!/usr/bin/env bash
set -euo pipefail

test -s Apps/ReadIOS/project.yml
test -s Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj
test -s Apps/ReadIOS/ReadIOSApp/ReadIOSApp.swift
test -s Apps/ReadIOS/ReadIOSApp/Info.plist
test -s Apps/ReadIOS/ReadIOSApp/ReadIOS.entitlements
test -s Apps/ReadIOS/ReadShareExtension/ShareViewController.swift
test -s Apps/ReadIOS/ReadShareExtension/Info.plist
test -s Apps/ReadIOS/ReadShareExtension/ReadShareExtension.entitlements
test -s Apps/ReadIOS/Resources/Assets.xcassets/Contents.json
test -s Apps/ReadIOS/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json
test -s Apps/ReadIOS/Resources/Assets.xcassets/AppIcon.appiconset/ReadAppIcon.png
test -s Apps/ReadIOS/Resources/PrivacyInfo.xcprivacy
test -s Apps/ReadIOS/README.md

.taskmaster/scripts/generate-xcode-project.py --check >/dev/null

plutil -lint Apps/ReadIOS/ReadIOSApp/Info.plist >/dev/null
plutil -lint Apps/ReadIOS/ReadIOSApp/ReadIOS.entitlements >/dev/null
plutil -lint Apps/ReadIOS/ReadShareExtension/Info.plist >/dev/null
plutil -lint Apps/ReadIOS/ReadShareExtension/ReadShareExtension.entitlements >/dev/null
plutil -lint Apps/ReadIOS/Resources/PrivacyInfo.xcprivacy >/dev/null
.taskmaster/scripts/privacy-manifest-audit.py >/dev/null
python3 -m json.tool Apps/ReadIOS/Resources/Assets.xcassets/Contents.json >/dev/null
python3 -m json.tool Apps/ReadIOS/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json >/dev/null

rg -n "ReadAppShell" Package.swift Apps/ReadIOS/project.yml Apps/ReadIOS/ReadIOSApp/ReadIOSApp.swift >/dev/null
rg -n "ReadShareImport" Package.swift Apps/ReadIOS/project.yml Apps/ReadIOS/ReadShareExtension/ShareViewController.swift >/dev/null
rg -n "addBookURL\\(for:" Sources/ReadShareImport/ShareImportPayloadStore.swift Apps/ReadIOS/ReadShareExtension/ShareViewController.swift >/dev/null
rg -n "PRODUCT_BUNDLE_IDENTIFIER: com\\.huan\\.read" Apps/ReadIOS/project.yml >/dev/null
rg -n "PRODUCT_BUNDLE_IDENTIFIER: com\\.huan\\.read\\.share" Apps/ReadIOS/project.yml >/dev/null
rg -n "deploymentTarget: \"16\\.0\"" Apps/ReadIOS/project.yml >/dev/null
rg -n "TARGETED_DEVICE_FAMILY: \"1,2\"" Apps/ReadIOS/project.yml >/dev/null
rg -n "PrivacyInfo\\.xcprivacy" Apps/ReadIOS/project.yml >/dev/null
rg -n "INFOPLIST_FILE: ReadIOSApp/Info\\.plist" Apps/ReadIOS/project.yml >/dev/null
rg -n "INFOPLIST_FILE: ReadShareExtension/Info\\.plist" Apps/ReadIOS/project.yml >/dev/null
rg -n "CODE_SIGN_ENTITLEMENTS: ReadIOSApp/ReadIOS\\.entitlements" Apps/ReadIOS/project.yml >/dev/null
rg -n "CODE_SIGN_ENTITLEMENTS: ReadShareExtension/ReadShareExtension\\.entitlements" Apps/ReadIOS/project.yml >/dev/null
rg -n "XCLocalSwiftPackageReference" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null
rg -n "productName = ReadAppShell" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null
rg -n "productName = ReadShareImport" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null
rg -n "ReadShareExtension\\.appex in Embed App Extensions" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null
rg -n "PrivacyInfo\\.xcprivacy in Resources" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null
rg -n "INFOPLIST_FILE = ReadIOSApp/Info\\.plist" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null
rg -n "INFOPLIST_FILE = ReadShareExtension/Info\\.plist" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null
rg -n "CODE_SIGN_ENTITLEMENTS = ReadIOSApp/ReadIOS\\.entitlements" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null
rg -n "CODE_SIGN_ENTITLEMENTS = ReadShareExtension/ReadShareExtension\\.entitlements" Apps/ReadIOS/ReadIOS.xcodeproj/project.pbxproj >/dev/null

python3 - <<'PY'
import json
import plistlib
import struct
import sys
from pathlib import Path

root = Path("Apps/ReadIOS")
info = plistlib.loads((root / "ReadIOSApp/Info.plist").read_bytes())
app_entitlements = plistlib.loads((root / "ReadIOSApp/ReadIOS.entitlements").read_bytes())
share_info = plistlib.loads((root / "ReadShareExtension/Info.plist").read_bytes())
share_entitlements = plistlib.loads((root / "ReadShareExtension/ReadShareExtension.entitlements").read_bytes())
privacy = plistlib.loads((root / "Resources/PrivacyInfo.xcprivacy").read_bytes())
icons = json.loads((root / "Resources/Assets.xcassets/AppIcon.appiconset/Contents.json").read_text(encoding="utf-8"))

failures = []

def expect(condition, message):
    if not condition:
        failures.append(message)

expect(info.get("CFBundleDisplayName") == "Read", "CFBundleDisplayName must be Read")
expect(info.get("CFBundleShortVersionString"), "CFBundleShortVersionString is required")
expect(info.get("CFBundleVersion"), "CFBundleVersion is required")
expect(info.get("ITSAppUsesNonExemptEncryption") is False, "ITSAppUsesNonExemptEncryption must be false")
expect(info.get("LSSupportsOpeningDocumentsInPlace") is True, "document import must support opening in place")
expect(info.get("UIFileSharingEnabled") is False, "UIFileSharingEnabled must stay false")
ats = info.get("NSAppTransportSecurity", {})
expect(ats.get("NSAllowsArbitraryLoads") is True, "ATS arbitrary loads must be enabled for user-imported source URLs")
url_schemes = sorted(
    scheme
    for item in info.get("CFBundleURLTypes", [])
    for scheme in item.get("CFBundleURLSchemes", [])
)
expect(url_schemes == ["legado-ios", "read", "readios"], "URL schemes must register read, readios, and legado-ios")
app_groups = ["group.com.huan.read"]
expect(app_entitlements.get("com.apple.security.application-groups") == app_groups, "app entitlements must include the Read app group")
expect(share_entitlements.get("com.apple.security.application-groups") == app_groups, "share extension entitlements must include the Read app group")

extension = share_info.get("NSExtension", {})
expect(extension.get("NSExtensionPointIdentifier") == "com.apple.share-services", "share extension point id mismatch")
expect(extension.get("NSExtensionPrincipalClass") == "$(PRODUCT_MODULE_NAME).ShareViewController", "share extension principal class mismatch")
activation = extension.get("NSExtensionAttributes", {}).get("NSExtensionActivationRule", {})
expect(activation.get("NSExtensionActivationSupportsText") is True, "share extension must accept text")
expect(activation.get("NSExtensionActivationSupportsWebURLWithMaxCount") == 1, "share extension must accept one web URL")
expect(activation.get("NSExtensionActivationSupportsFileWithMaxCount") == 1, "share extension must accept one file")

expect(privacy.get("NSPrivacyTracking") is False, "privacy manifest must disable tracking")
expect(privacy.get("NSPrivacyTrackingDomains") == [], "privacy tracking domains must be empty")
expect(privacy.get("NSPrivacyCollectedDataTypes") == [], "privacy collected data types must be empty")
expect(isinstance(privacy.get("NSPrivacyAccessedAPITypes"), list), "privacy accessed API types must be an array")

images = icons.get("images", [])
expect(len(images) == 1, "AppIcon catalog should use one universal 1024 icon")
if images:
    image = images[0]
    expect(image.get("filename") == "ReadAppIcon.png", "AppIcon filename must be ReadAppIcon.png")
    expect(image.get("idiom") == "universal", "AppIcon idiom must be universal")
    expect(image.get("platform") == "ios", "AppIcon platform must be ios")
    expect(image.get("size") == "1024x1024", "AppIcon size must be 1024x1024")

icon_path = root / "Resources/Assets.xcassets/AppIcon.appiconset/ReadAppIcon.png"
data = icon_path.read_bytes()
expect(data.startswith(b"\x89PNG\r\n\x1a\n"), "AppIcon must be a PNG")
if len(data) >= 33 and data.startswith(b"\x89PNG\r\n\x1a\n"):
    width, height, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
    expect((width, height) == (1024, 1024), "AppIcon PNG must be 1024x1024")
    expect(bit_depth == 8, "AppIcon PNG bit depth must be 8")
    expect(color_type in {2, 6}, "AppIcon PNG must be RGB or RGBA")
expect(len(data) > 10_000, "AppIcon PNG looks too small to be a real raster asset")

if failures:
    print("ios app scaffold gate failed:", file=sys.stderr)
    for failure in failures:
        print(f"- {failure}", file=sys.stderr)
    sys.exit(1)
PY

if rg -n "bookSourceUrl|searchUrl|httpTTS|replaceRule|copyrighted" Apps/ReadIOS/ReadIOSApp Apps/ReadIOS/ReadShareExtension Apps/ReadIOS/Resources; then
  printf 'ios app scaffold gate failed: app scaffold must not bundle source/content fixtures\n' >&2
  exit 1
fi

printf 'ios app scaffold gate passed\n'
