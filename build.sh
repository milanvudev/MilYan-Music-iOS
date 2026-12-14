#!/bin/bash
# Build MilYan iOS (Swift + UIKit, port of Mochy iOS) for iOS 12.2+ (arm64), then package:
#   dist/com.milyan.music_<version>_iphoneos-arm.deb   -> jailbreak (rootful, Chimera/Sileo)
#   dist/MilYan_<version>.ipa                          -> sideload (unsigned: sign with ESign / Sideloadly / AltStore)
# Runs on a macOS machine with Xcode (GitHub Actions: macos-latest). Needs: ldid, dpkg (brew install ldid dpkg).
#
# Environment (set by the workflow, all optional):
#   BUILD_NUMBER   monotonically increasing build number (CFBundleVersion), default 1
#   BUILD_COMMIT   git commit of the build, default "local"
#   BUILD_CHANNEL  "stable" or "dev" (dev builds get the version suffix .<build>), default dev
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd)"

APP="MilYan"
BUNDLE_ID="com.milyan.music"
VERSION="$(tr -d '[:space:]' < VERSION)"
# Dev build: APP_VERSION do workflow tính theo số commit (1.0, 1.1, 1.2...). Stable dùng VERSION.
APP_VERSION="${APP_VERSION:-$VERSION}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
BUILD_COMMIT="${BUILD_COMMIT:-local}"
BUILD_CHANNEL="${BUILD_CHANNEL:-dev}"
if [ "$BUILD_CHANNEL" = "stable" ]; then
  PKG_VERSION="$VERSION"
else
  PKG_VERSION="$APP_VERSION"
fi
OUT="build"
DIST="dist"
APPDIR="$OUT/pkg/Applications/$APP.app"

echo "Version $APP_VERSION (base $VERSION), package version $PKG_VERSION, build $BUILD_NUMBER, channel $BUILD_CHANNEL, commit ${BUILD_COMMIT:0:7}"

rm -rf "$OUT" "$DIST"
mkdir -p "$APPDIR" "$DIST"

# xcrun cần Xcode license đã được chấp nhận; nếu chưa thì gọi thẳng toolchain.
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

echo "==> Building Rust core (aarch64-apple-ios)"
rustup target add aarch64-apple-ios >/dev/null 2>&1 || true
cargo build --release --manifest-path "$ROOT/milyan-core/Cargo.toml" --target aarch64-apple-ios
RUSTLIB="$ROOT/milyan-core/target/aarch64-apple-ios/release"

echo "==> Compiling Swift (arm64, iOS 12.2+)"
SWIFTC \
  -target arm64-apple-ios12.2 \
  -sdk "$SDK" \
  -swift-version 5 \
  -O -whole-module-optimization \
  -enforce-exclusivity=unchecked \
  -parse-as-library \
  -module-name MilYan \
  -Xcc -fmodules -Xcc -fmodule-map-file="$ROOT/milyan-core/module.modulemap" \
  -L "$RUSTLIB" -l milyan_core \
  -Xlinker -weak_framework -Xlinker CoreHaptics \
  -Xlinker -weak_framework -Xlinker ActivityKit \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  Sources/*.swift \
  "$RUSTLIB/libmilyan_core.a" \
  -o "$APPDIR/$APP"

echo "==> Binary info"
file "$APPDIR/$APP" || true
xcrun vtool -show-build "$APPDIR/$APP" 2>/dev/null | head -n 12 || true
otool -L "$APPDIR/$APP" | head -n 30 || true
otool -l "$APPDIR/$APP" | grep -A2 LC_RPATH || true

# Nhúng toàn bộ Swift runtime vào .app/Frameworks: toolchain mới link các overlay
# lib (/usr/lib/swift/libswift*.dylib) không có trên iOS cũ -> dyld kill app ngay khi mở.
# Chép hết dylib từ toolchain, trỏ mọi tham chiếu /usr/lib/swift/* về @rpath/*.
echo "==> Embedding Swift runtime"
SWIFT_LIB_DIR="$DEVELOPER_DIR_PATH/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-5.0/iphoneos"
APPBIN="$APPDIR/$APP"
mkdir -p "$APPDIR/Frameworks"
for f in "$SWIFT_LIB_DIR"/libswift*.dylib; do
  [ -f "$f" ] || continue
  base="$(basename "$f")"
  cp "$f" "$APPDIR/Frameworks/$base"
done
# Chuẩn hoá install name của các dylib nhúng.
for f in "$APPDIR/Frameworks"/*.dylib; do
  base="$(basename "$f")"
  install_name_tool -id "@rpath/$base" "$f" 2>/dev/null || true
done
# Trỏ mọi load command /usr/lib/swift/* (trong binary lẫn trong các dylib nhúng) về @rpath/*.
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
# Ký ad-hoc NGAY sau khi sửa load command (install_name_tool xoá chữ ký):
# dylib không chữ ký trong gói sẽ khiến dyld/amfid kill app khi mở.
find "$APPDIR/Frameworks" -name '*.dylib' -exec ldid -S {} + 2>/dev/null || true
echo "Embedded $(ls "$APPDIR/Frameworks" | wc -l | tr -d ' ') dylibs"

# === Widget extension (Live Activity / Dynamic Island), iOS 16.1+ ===
echo "==> Building widget extension"
WIDGET="MilYanWidget"
WIDGET_BUNDLE_ID="$BUNDLE_ID.$WIDGET"
WIDGETSRC="$OUT/widget-src/$WIDGET.appex"
WIDGETAPP="$OUT/pkg/Extensions/$WIDGET.appex"
mkdir -p "$WIDGETSRC/Frameworks" "$WIDGETAPP"
SWIFTC \
  -target arm64-apple-ios16.1 \
  -sdk "$SDK" \
  -swift-version 5 \
  -O -whole-module-optimization \
  -enforce-exclusivity=unchecked \
  -parse-as-library \
  -module-name MilYanWidget \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  widget/Sources/*.swift Sources/LiveActivityAttributes.swift \
  -o "$WIDGETSRC/$WIDGET"
# Nhúng Swift runtime vào appex (cùng cách với app chính).
for f in "$SWIFT_LIB_DIR"/libswift*.dylib; do
  [ -f "$f" ] || continue
  base="$(basename "$f")"
  cp "$f" "$WIDGETSRC/Frameworks/$base"
done
for f in "$WIDGETSRC/Frameworks"/*.dylib; do
  base="$(basename "$f")"
  install_name_tool -id "@rpath/$base" "$f" 2>/dev/null || true
done
rewrite_swift_refs "$WIDGETSRC/$WIDGET"
for f in "$WIDGETSRC/Frameworks"/*.dylib; do
  rewrite_swift_refs "$f"
done
find "$WIDGETSRC/Frameworks" -name '*.dylib' -exec ldid -S {} + 2>/dev/null || true
cp widget/Info.plist "$WIDGETSRC/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$WIDGETSRC/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$WIDGETSRC/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $WIDGET_BUNDLE_ID" "$WIDGETSRC/Info.plist"
ldid -S "$WIDGETSRC/$WIDGET"
# Nhúng appex vào .app/PlugIns — bước "Assembling bundle" copy nguyên APPDIR.
mkdir -p "$APPDIR/PlugIns"
cp -R "$WIDGETSRC" "$APPDIR/PlugIns/$WIDGET.appex"

echo "==> Assembling bundle"
cp app/Info.plist "$APPDIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$APPDIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APPDIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APPDIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :MochyBuildCommit ${BUILD_COMMIT:0:7}" "$APPDIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :MochyChannel $BUILD_CHANNEL" "$APPDIR/Info.plist"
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

echo "==> Preparing the .ipa payload (before the jailbreak entitlements are applied)"
IPA_ROOT="$OUT/ipa"
mkdir -p "$IPA_ROOT/Payload"
cp -R "$APPDIR" "$IPA_ROOT/Payload/$APP.app"
# Pseudo-sign without private entitlements: ESign / Sideloadly / AltStore re-sign it with the user's certificate.
ldid -S "$IPA_ROOT/Payload/$APP.app/$APP"

echo "==> Pseudo-signing the .deb binary with ldid (jailbreak entitlements)"
ldid -Sapp/entitlements.plist "$APPDIR/$APP"

echo "==> Packaging .deb"
mkdir -p "$OUT/pkg/DEBIAN"
cp deb/DEBIAN/postinst deb/DEBIAN/postrm "$OUT/pkg/DEBIAN/"
sed "s/@VERSION@/$PKG_VERSION/" deb/DEBIAN/control > "$OUT/pkg/DEBIAN/control"
chmod 755 "$OUT/pkg/DEBIAN/postinst" "$OUT/pkg/DEBIAN/postrm"
find "$OUT/pkg/Applications" -type d -exec chmod 755 {} +
find "$OUT/pkg/Applications" -type f -exec chmod 644 {} +
find "$APPDIR/Frameworks" -name '*.dylib' -exec chmod 755 {} +
# Ký ad-hoc các dylib Swift nhúng cho bản jailbreak.
find "$APPDIR/Frameworks" -name '*.dylib' -exec ldid -S {} + 2>/dev/null || true
chmod 755 "$APPDIR/$APP"
chmod 755 "$APPDIR/PlugIns/$WIDGET.appex/$WIDGET" 2>/dev/null || true
find "$APPDIR/PlugIns" -name '*.dylib' -exec chmod 755 {} + 2>/dev/null || true

export COPYFILE_DISABLE=1
DEB="$DIST/${BUNDLE_ID}_${PKG_VERSION}_iphoneos-arm.deb"
dpkg-deb --root-owner-group -Zgzip -b "$OUT/pkg" "$DEB"

echo "==> Packaging .ipa"
find "$IPA_ROOT/Payload" -type d -exec chmod 755 {} +
find "$IPA_ROOT/Payload" -type f -exec chmod 644 {} +
chmod 755 "$IPA_ROOT/Payload/$APP.app/$APP"
# appex + dylibs của widget cũng phải executable.
chmod 755 "$IPA_ROOT/Payload/$APP.app/PlugIns/$WIDGET.appex/$WIDGET" 2>/dev/null || true
find "$IPA_ROOT/Payload/$APP.app/PlugIns" -name '*.dylib' -exec chmod 755 {} + 2>/dev/null || true
(cd "$IPA_ROOT" && zip -qry "$ROOT/$DIST/${APP}_${PKG_VERSION}.ipa" Payload)

echo "==> Done"
ls -l "$DIST"
dpkg-deb -I "$DEB" | head -n 15
