#!/usr/bin/env bash
set -euo pipefail

SDK="${1:-iphonesimulator}"
CONFIGURATION="${CONFIGURATION:-Debug}"
APP_NAME="AgentControlCompanion"
BUNDLE_ID="${BUNDLE_ID:-com.agentcontrolkit.companion}"
APP_VERSION="${APP_VERSION:-1.0}"
BUNDLE_VERSION="${BUNDLE_VERSION:-9}"
MIN_IOS_VERSION="16.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA="$ROOT_DIR/DerivedData/$APP_NAME"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME-$SDK.app"
INFO_SOURCE="$ROOT_DIR/Sources/AgentControlCompanion/Info.plist"
ASSET_SOURCE="$ROOT_DIR/Sources/AgentControlCompanion/Assets.xcassets"
PARTIAL_INFO="$DERIVED_DATA/asset-info-$SDK.plist"

case "$SDK" in
  iphoneos)
    DESTINATION="generic/platform=iOS"
    PLATFORM="iphoneos"
    PRODUCTS_DIR="$DERIVED_DATA/Build/Products/$CONFIGURATION-iphoneos"
    ;;
  iphonesimulator)
    DESTINATION="generic/platform=iOS Simulator"
    PLATFORM="iphonesimulator"
    PRODUCTS_DIR="$DERIVED_DATA/Build/Products/$CONFIGURATION-iphonesimulator"
    ;;
  *)
    echo "usage: $0 [iphonesimulator|iphoneos]" >&2
    exit 2
    ;;
esac

xcodebuild \
  -scheme "$APP_NAME" \
  -configuration "$CONFIGURATION" \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  INFOPLIST_FILE=Sources/AgentControlCompanion/Info.plist \
  GENERATE_INFOPLIST_FILE=NO \
  build

mkdir -p "$APP_BUNDLE"
cp "$PRODUCTS_DIR/$APP_NAME" "$APP_BUNDLE/$APP_NAME"
chmod +x "$APP_BUNDLE/$APP_NAME"
cp "$INFO_SOURCE" "$APP_BUNDLE/Info.plist"
printf "APPL????" >"$APP_BUNDLE/PkgInfo"

/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $APP_NAME" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName Agent Control" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Agent Control" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUNDLE_VERSION" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Add :MinimumOSVersion string $MIN_IOS_VERSION" "$APP_BUNDLE/Info.plist" >/dev/null 2>&1 \
  || /usr/libexec/PlistBuddy -c "Set :MinimumOSVersion $MIN_IOS_VERSION" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP_BUNDLE/Info.plist" >/dev/null 2>&1 \
  || /usr/libexec/PlistBuddy -c "Set :CFBundleIconName AppIcon" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Add :UIDeviceFamily array" "$APP_BUNDLE/Info.plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :UIDeviceFamily:0 integer 1" "$APP_BUNDLE/Info.plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :UIDeviceFamily:1 integer 2" "$APP_BUNDLE/Info.plist" >/dev/null 2>&1 || true

xcrun actool "$ASSET_SOURCE" \
  --compile "$APP_BUNDLE" \
  --platform "$PLATFORM" \
  --minimum-deployment-target "$MIN_IOS_VERSION" \
  --target-device iphone \
  --target-device ipad \
  --app-icon AppIcon \
  --output-partial-info-plist "$PARTIAL_INFO" \
  --output-format human-readable-text >/dev/null

merge_icon_info() {
  local key="$1"
  local value

  if ! value="$(plutil -extract "$key" xml1 -o - "$PARTIAL_INFO" 2>/dev/null)"; then
    return
  fi

  plutil -remove "$key" "$APP_BUNDLE/Info.plist" >/dev/null 2>&1 || true
  plutil -insert "$key" -xml "$value" "$APP_BUNDLE/Info.plist"
}

merge_icon_info "CFBundleIcons"
merge_icon_info "CFBundleIcons~ipad"

if [[ "$SDK" == "iphonesimulator" ]]; then
  codesign --force --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
fi

echo "$APP_BUNDLE"
