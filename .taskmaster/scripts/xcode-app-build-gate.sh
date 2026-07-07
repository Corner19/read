#!/usr/bin/env bash
set -euo pipefail

.taskmaster/scripts/ios-app-scaffold-gate.sh >/dev/null

project_path="Apps/ReadIOS/ReadIOS.xcodeproj"
target_name="ReadIOS"
configuration="${READ_XCODE_CONFIGURATION:-Debug}"
destination="${READ_XCODE_DESTINATION:-generic/platform=iOS}"
require_full_xcode="${READ_REQUIRE_FULL_XCODE:-0}"

fail() {
  printf 'xcode app build gate failed: %s\n' "$1" >&2
  exit 1
}

skip() {
  if [ "$require_full_xcode" = "1" ]; then
    fail "$1"
  fi
  printf 'xcode app build gate skipped: %s\n' "$1"
  exit 0
}

xcode_path="$(xcode-select -p 2>/dev/null || true)"
if [ -z "$xcode_path" ]; then
  skip "xcode-select has no active developer directory"
fi

case "$xcode_path" in
  */CommandLineTools)
    skip "full Xcode is not selected; active developer directory is $xcode_path"
    ;;
esac

xcode_version="$(xcodebuild -version 2>/dev/null || true)"
if ! printf '%s\n' "$xcode_version" | rg -q '^Xcode [0-9]'; then
  skip "xcodebuild did not report a full Xcode version"
fi

if [ ! -d "$project_path" ]; then
  fail "missing Xcode project $project_path"
fi

xcodebuild \
  -project "$project_path" \
  -target "$target_name" \
  -configuration "$configuration" \
  -destination "$destination" \
  CODE_SIGNING_ALLOWED=NO \
  build

printf 'xcode app build gate passed: %s %s\n' "$target_name" "$configuration"
