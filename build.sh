#!/bin/bash
# Đóng gói dist/TypeFinder.app, ký ad-hoc để dùng trên máy này.
set -euo pipefail
cd "$(dirname "$0")"
APP=dist/TypeFinder.app
swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/TypeFinder" "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
xcrun actool AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 26.0 --output-partial-info-plist .build/icon.plist --errors --warnings >/dev/null
xcrun xcstringstool compile Localizable.xcstrings --output-directory "$APP/Contents/Resources"
codesign --force --sign - "$APP"
echo "Xong: $PWD/$APP"
