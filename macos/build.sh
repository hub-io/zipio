#!/bin/zsh
# Builds "ZIPio.app" (universal arm64 + x86_64, ad-hoc signed) and
# embeds the Finder Quick Action in its Resources (the app installs itself on
# first launch).
#
#   macos/build.sh <version> <output-dir>
#
# Needs only the Xcode command line tools (zlib and Cocoa ship with macOS).
set -euo pipefail

VERSION="${1:-0.0.0}"
OUT="${2:-build}"
OUT="${OUT:A}"          # absolute path, resolved before we change directory
cd "${0:A:h}"
APP="$OUT/ZIPio.app"

# Keep component versions increasing for local PKG reinstall tests.
PREVIOUS_BUILD=0
if [ -f "$APP/Contents/Info.plist" ]; then
  PREVIOUS_BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist" 2>/dev/null || echo 0)
fi
CURRENT_BUILD=${BUILD_NUMBER:-1}
if [ "$CURRENT_BUILD" -le "$PREVIOUS_BUILD" ]; then
  CURRENT_BUILD=$((PREVIOUS_BUILD + 1))
fi
BUILD_NUMBER="$CURRENT_BUILD"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

clang -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter \
  -mmacosx-version-min=12.0 -arch arm64 -arch x86_64 \
  -DAPP_VERSION="\"$VERSION\"" \
  src/main.m src/zipwriter.c -framework Cocoa -lz \
  -o "$APP/Contents/MacOS/SecureZip"

SHORT_VERSION="${VERSION%%-*}"  # Info.plist wants digits only (1.2.3), not 1.2.3-rc1
sed -e "s/@VERSION@/$SHORT_VERSION/g" -e "s/@BUILD@/$BUILD_NUMBER/g" Info.plist > "$APP/Contents/Info.plist"
cp Resources/Lock.icns "$APP/Contents/Resources/Lock.icns"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

cp -R "workflow/ZIPio.workflow" "$APP/Contents/Resources/"
plutil -lint "$APP/Contents/Resources/ZIPio.workflow/Contents/Info.plist" \
            "$APP/Contents/Resources/ZIPio.workflow/Contents/document.wflow" >/dev/null

# Strip Finder/iCloud extended attributes: codesign refuses "detritus".
xattr -cr "$APP"

# Ad-hoc signature: there is no Apple Developer ID, but macOS requires some
# signature for arm64 binaries.
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"

echo "Built: $APP ($VERSION)"
