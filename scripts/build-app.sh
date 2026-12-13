#!/usr/bin/env bash
# Builds RackBuilder.app — a normal Mac app with its own Dock icon.
#
#   ./scripts/build-app.sh             build build/RackBuilder.app
#   ./scripts/build-app.sh --install   ...and install it in /Applications, then open it
#   ./scripts/build-app.sh --dmg       ...and make build/RackBuilder-<version>.dmg to share
#   ./scripts/build-app.sh --native    build for this Mac's chip only (faster)
#
# Optional, for sharing outside your own Macs without Gatekeeper warnings
# (needs a paid Apple Developer account):
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE="profile-name"   # created with: xcrun notarytool store-credentials
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0; DMG=0; UNIVERSAL=1
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --dmg) DMG=1 ;;
    --native) UNIVERSAL=0 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)"; exit 1 ;;
  esac
done

APP_NAME="RackBuilder"
BUNDLE_ID="app.rackbuilder.RackBuilder"
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
OUT="build"
APP="$OUT/$APP_NAME.app"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

echo "==> Building $APP_NAME $VERSION ($BUILD_NUMBER)"
if [ "$UNIVERSAL" = 1 ] && swift build -c release --arch arm64 --arch x86_64; then
  BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
  echo "    Universal binary (Apple Silicon + Intel)"
else
  [ "$UNIVERSAL" = 1 ] && echo "    Universal build not available here; building for this Mac only."
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
fi

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

# App icon (.icns) from packaging/AppIcon.png
ICONSET="$OUT/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" packaging/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" packaging/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleExecutable</key><string>${APP_NAME}</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>RackBuilder Project</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>CFBundleTypeIconFile</key><string>AppIcon</string>
      <key>LSHandlerRank</key><string>Owner</string>
      <key>LSItemContentTypes</key><array><string>app.rackbuilder.project</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>RackBuilder Gear Library</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>CFBundleTypeIconFile</key><string>AppIcon</string>
      <key>LSHandlerRank</key><string>Owner</string>
      <key>LSItemContentTypes</key><array><string>app.rackbuilder.library</string></array>
    </dict>
  </array>
  <key>UTExportedTypeDeclarations</key>
  <array>
    <dict>
      <key>UTTypeIdentifier</key><string>app.rackbuilder.project</string>
      <key>UTTypeDescription</key><string>RackBuilder Project</string>
      <key>UTTypeConformsTo</key><array><string>public.json</string></array>
      <key>UTTypeTagSpecification</key>
      <dict><key>public.filename-extension</key><array><string>rackbuilder</string></array></dict>
    </dict>
    <dict>
      <key>UTTypeIdentifier</key><string>app.rackbuilder.library</string>
      <key>UTTypeDescription</key><string>RackBuilder Gear Library</string>
      <key>UTTypeConformsTo</key><array><string>public.json</string></array>
      <key>UTTypeTagSpecification</key>
      <dict><key>public.filename-extension</key><array><string>racklibrary</string></array></dict>
    </dict>
  </array>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> Signing"
if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --sign - "$APP"
  echo "    Ad-hoc signed (runs on this Mac; see README to share with others)"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
  echo "    Signed as: $SIGN_IDENTITY"
fi
codesign --verify --strict "$APP"
echo "    Built $APP"

if [ "$DMG" = 1 ]; then
  echo "==> Making disk image"
  STAGE="$OUT/dmg"
  DMG_PATH="$OUT/$APP_NAME-$VERSION.dmg"
  rm -rf "$STAGE" "$DMG_PATH"
  mkdir -p "$STAGE"
  ditto "$APP" "$STAGE/$APP_NAME.app"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
  rm -rf "$STAGE"
  if [ "$SIGN_IDENTITY" != "-" ]; then
    codesign --sign "$SIGN_IDENTITY" --timestamp "$DMG_PATH"
    if [ -n "${NOTARY_PROFILE:-}" ]; then
      echo "==> Notarizing (this can take a few minutes)"
      xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
      xcrun stapler staple "$DMG_PATH"
    fi
  fi
  echo "    Made $DMG_PATH"
fi

if [ "$INSTALL" = 1 ]; then
  DEST="/Applications"
  if [ ! -w "$DEST" ]; then
    DEST="$HOME/Applications"
    mkdir -p "$DEST"
  fi
  echo "==> Installing to $DEST"
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  rm -rf "$DEST/$APP_NAME.app"
  ditto "$APP" "$DEST/$APP_NAME.app"
  # Refresh Finder/Dock so the icon and .rackbuilder file association show up.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "$DEST/$APP_NAME.app" >/dev/null 2>&1 || true
  open "$DEST/$APP_NAME.app"
  echo "    Installed. Right-click its Dock icon › Options › Keep in Dock to pin it."
fi
