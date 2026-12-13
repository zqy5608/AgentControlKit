#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="AgentControlCompanion"
BUNDLE_ID="${BUNDLE_ID:-com.agentcontrolkit.companion}"
DEVICE="${DEVICE:-}"
IDENTITY="${IDENTITY:-}"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME-iphoneos.app"
ENTITLEMENTS="$ROOT_DIR/dist/$APP_NAME.entitlements"

run_devicectl() {
  local output
  local status

  set +e
  output="$(xcrun devicectl "$@" 2>&1)"
  status=$?
  set -e

  printf '%s\n' "$output" \
    | sed \
      -e '/Failed to load provisioning paramter list due to error:.*No provider was found\./d' \
      -e '/`devicectl manage create` may support a reduced set of arguments\./d'

  return "$status"
}

if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning | awk -F '"' '/Apple Development:/ { print $2; exit }')"
fi

if [[ -z "$IDENTITY" ]]; then
  echo "No Apple Development signing identity found." >&2
  exit 1
fi

if [[ -z "$DEVICE" ]]; then
  echo "DEVICE is required. Pass a CoreDevice identifier from 'xcrun devicectl list devices'." >&2
  exit 1
fi

"$ROOT_DIR/script/build_companion_app.sh" iphoneos

codesign --force --sign "$IDENTITY" --timestamp=none "$APP_BUNDLE" >/dev/null
TEAM_IDENTIFIER="$(codesign -dv --verbose=4 "$APP_BUNDLE" 2>&1 | awk -F= '/TeamIdentifier=/ { print $2; exit }')"

if [[ -z "$TEAM_IDENTIFIER" ]]; then
  echo "Could not resolve TeamIdentifier from signing identity: $IDENTITY" >&2
  exit 1
fi

touch "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Clear dict" "$ENTITLEMENTS" >/dev/null 2>&1 \
  || plutil -create xml1 "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :application-identifier string $TEAM_IDENTIFIER.$BUNDLE_ID" "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $TEAM_IDENTIFIER" "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :get-task-allow bool true" "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :keychain-access-groups array" "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :keychain-access-groups:0 string $TEAM_IDENTIFIER.$BUNDLE_ID" "$ENTITLEMENTS"

codesign \
  --force \
  --sign "$IDENTITY" \
  --entitlements "$ENTITLEMENTS" \
  --timestamp=none \
  "$APP_BUNDLE"

run_devicectl device install app --device "$DEVICE" "$APP_BUNDLE"

if [[ "${LAUNCH_AFTER_INSTALL:-1}" == "1" ]]; then
  run_devicectl device process launch --device "$DEVICE" "$BUNDLE_ID"
fi

echo "$APP_BUNDLE"
