#!/bin/bash
# Build MilYan Admin IPA (Swift + UIKit) for iOS 12.2+ (arm64):
#   dist/MilYanAdmin_<version>.ipa  -> sideload (unsigned: sign with ESign / Sideloadly / AltStore)
# Chạy trên macOS có Xcode (GitHub Actions: macos-latest). Cần: ldid.
# Biến môi trường giống build.sh (BUILD_NUMBER, BUILD_COMMIT, BUILD_CHANNEL, APP_VERSION).
# Retrigger CI: previous run for this tree was skipped (empty commit).
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd)"

APP="MilYanAdmin"
BUNDLE_ID="com.milyan.admin"
VERSION="$(tr -d '[:space:]' < VERSION)"
APP_VERSION="${APP_VERSION:-$VERSION}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
BUILD_COMMIT="${BUILD_COMMIT:-local}"
BUILD_CHANNEL="${BUILD_CHANNEL:-dev}"
if [ "$BUILD_CHANNEL" = "stable" ]; then
  PKG_VERSION="$VERSION"
else
  PKG_VERSION="$APP_VERSION"
fi
OUT="build-admin"
DIST="dist"
APPDIR="$OUT/pkg/Applications/$APP.app"

echo "Admin version $APP_VERSION, package version $PKG_VERSION, build $BUILD_NUMBER, channel $BUILD_CHANNEL"

rm -rf "$OUT"
mkdir -p "$APPDIR" "$DIST"

DEVELOPER_DIR_PATH="$(xcode-select -p)"
if xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
  SWIFTC() { xcrun --sdk iphoneos swiftc "$@"; }
  IBTOOL() { xcrun ibtool "$@"; }
else
  TOOLCHAIN="$DEVELOPER_DIR_PATH/Toolchains/XcodeDefault.xctoolchain/usr/bin"
  SDK="$DEVELOPER_DIR_PATH/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk"
  SWIFTC() { "$TOOLCHAIN/swiftc" "$@"; }
  IBTOOL() { "$TOOLCHAIN/ibtool" "$@"; }
fi
echo "SDK: $SDK"
SWIFTC --version

echo "==> Compiling Swift (arm64, iOS 12.2+)"
SWIFTC \
  -target arm64-apple-ios12.2 \
  -sdk "$SDK" \
  -swift-version 5 \
  -O -whole-module-optimization \
  -enforce-exclusivity=unchecked \
  -module-name MilYanAdmin \
  -Xlinker -weak_framework -Xlinker CoreHaptics \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  admin/Sources/*.swift \
  -o "$APPDIR/$APP"

echo "==> Binary info"
file "$APPDIR/$APP" || true

# Nhúng toàn bộ Swift runtime (giống build.sh — toolchain mới link overlay dylib
# không có trên iOS cũ -> dyld kill app khi mở).
echo "==> Embedding Swift runtime"
SWIFT_LIB_DIR="$DEVELOPER_DIR_PATH/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-5.0/iphoneos"
APPBIN="$APPDIR/$APP"
mkdir -p "$APPDIR/Frameworks"
for f in "$SWIFT_LIB_DIR"/libswift*.dylib; do
  [ -f "$f" ] || continue
  base="$(basename "$f")"
  cp "$f" "$APPDIR/Frameworks/$base"
done
for f in "$APPDIR/Frameworks"/*.dylib; do
  base="$(basename "$f")"
  install_name_tool -id "@rpath/$base" "$f" 2>/dev/null || true
done
rewrite_swift_refs() {
  local target="$1"
  otool -L "$target" | awk 'NR>1 {print $1}' | { grep '^/usr/lib/swift/.*\.dylib$' || true; } | sort -u | while read -r dep; do
    base="$(basename "$dep")"
    install_name_tool -change "$dep" "@rpath/$base" "$target" 2>/dev/null || true
  done
}
rewrite_swift_refs "$APPBIN"
for f in "$APPDIR/Frameworks"/*.dylib; do
  rewrite_swift_refs "$f"
done
find "$APPDIR/Frameworks" -name '*.dylib' -exec ldid -S {} + 2>/dev/null || true
echo "Embedded $(ls "$APPDIR/Frameworks" | wc -l | tr -d ' ') dylibs"

echo "==> Assembling bundle"
cp admin/Info.plist "$APPDIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$APPDIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APPDIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APPDIR/Info.plist"
cp -R app/Resources/. "$APPDIR/"
printf 'APPL????' > "$APPDIR/PkgInfo"

echo "==> Compiling launch screen"
if IBTOOL --errors --warnings --notices \
     --minimum-deployment-target 12.0 --target-device iphone \
     --output-format human-readable-text \
     --compile "$APPDIR/LaunchScreen.storyboardc" app/LaunchScreen.storyboard; then
  echo "LaunchScreen.storyboardc OK"
else
  echo "WARNING: ibtool failed, falling back to the PNG launch images"
  rm -rf "$APPDIR/LaunchScreen.storyboardc"
  /usr/libexec/PlistBuddy -c "Delete :UILaunchStoryboardName" "$APPDIR/Info.plist" || true
fi
find "$OUT" -name '.DS_Store' -delete

echo "==> Packaging .ipa"
IPA_ROOT="$OUT/ipa"
mkdir -p "$IPA_ROOT/Payload"
cp -R "$APPDIR" "$IPA_ROOT/Payload/$APP.app"
ldid -S "$IPA_ROOT/Payload/$APP.app/$APP"
find "$IPA_ROOT/Payload" -type d -exec chmod 755 {} +
find "$IPA_ROOT/Payload" -type f -exec chmod 644 {} +
chmod 755 "$IPA_ROOT/Payload/$APP.app/$APP"
export COPYFILE_DISABLE=1
(cd "$IPA_ROOT" && zip -qry "$ROOT/$DIST/${APP}_${PKG_VERSION}.ipa" Payload)

echo "==> Done"
ls -l "$DIST"
