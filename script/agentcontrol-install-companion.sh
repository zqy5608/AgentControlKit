#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_SCRIPT="$ROOT_DIR/script/sign_and_install_companion_app.sh"
APP_BUNDLE="$ROOT_DIR/dist/AgentControlCompanion-iphoneos.app"
UUID_PATTERN='[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}'

device_query="${DEVICE:-}"
launch_after_install="${LAUNCH_AFTER_INSTALL:-1}"
list_only=0
dry_run=0

usage() {
  cat <<'USAGE'
Usage:
  script/agentcontrol-install-companion.sh [options]

Options:
  --device <id-or-name>  Install to a specific paired physical device.
                         Accepts a CoreDevice UUID or a visible device name substring.
  --list-devices         Print the devices visible to xcrun devicectl and exit.
  --no-launch            Install only; do not launch the app after install.
  --dry-run              Print the resolved install command without running it.
  -h, --help             Show this help.

Environment overrides passed through to the installer:
  DEVICE, IDENTITY, BUNDLE_ID, APP_VERSION, BUNDLE_VERSION, CONFIGURATION,
  LAUNCH_AFTER_INSTALL

Examples:
  script/agentcontrol-install-companion.sh
  script/agentcontrol-install-companion.sh --device "iPhone"
  script/agentcontrol-install-companion.sh --device 11111111-2222-4333-8444-555555555555 --no-launch
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "error: --device requires a device identifier or name." >&2
        exit 2
      fi
      device_query="$2"
      shift 2
      ;;
    --device=*)
      device_query="${1#*=}"
      shift
      ;;
    --list-devices)
      list_only=1
      shift
      ;;
    --no-launch)
      launch_after_install=0
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

extract_uuid() {
  sed -nE "s/.*($UUID_PATTERN).*/\\1/p" | head -n 1
}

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

list_devices() {
  run_devicectl list devices
}

resolve_device_id() {
  local query="$1"
  local devices_output="$2"

  if [[ -n "$query" && "$query" =~ ^$UUID_PATTERN$ ]]; then
    printf '%s\n' "$query"
    return
  fi

  if [[ -n "$query" ]]; then
    printf '%s\n' "$devices_output" \
      | awk -v query="$query" 'index($0, query) > 0 && index($0, "available") > 0 { print; exit }' \
      | extract_uuid
    return
  fi

  printf '%s\n' "$devices_output" \
    | awk 'index($0, "available (paired)") > 0 { print; exit }' \
    | extract_uuid
}

devices_output="$(list_devices)"

if [[ "$list_only" == "1" ]]; then
  printf '%s\n' "$devices_output"
  exit 0
fi

device_id="$(resolve_device_id "$device_query" "$devices_output")"

if [[ -z "$device_id" ]]; then
  echo "error: no available paired physical device matched." >&2
  if [[ -n "$device_query" ]]; then
    echo "requested device: $device_query" >&2
  fi
  echo >&2
  printf '%s\n' "$devices_output" >&2
  exit 1
fi

echo "Selected device: $device_id"
echo "Launch after install: $launch_after_install"

if [[ "$dry_run" == "1" ]]; then
  echo "DRY RUN:"
  echo "  DEVICE=$device_id LAUNCH_AFTER_INSTALL=$launch_after_install $INSTALL_SCRIPT"
  exit 0
fi

DEVICE="$device_id" LAUNCH_AFTER_INSTALL="$launch_after_install" "$INSTALL_SCRIPT"

if [[ -f "$APP_BUNDLE/Info.plist" ]]; then
  bundle_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$APP_BUNDLE/Info.plist" 2>/dev/null || true)"
  bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Info.plist" 2>/dev/null || true)"
  bundle_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_BUNDLE/Info.plist" 2>/dev/null || true)"
  echo "Installed app: ${bundle_name:-Agent Control} (${bundle_id:-unknown}), build ${bundle_version:-unknown}"
fi
