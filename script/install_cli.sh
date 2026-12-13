#!/usr/bin/env bash
set -euo pipefail

CLI_NAME="agentcontrol"
CLI_IDENTIFIER="${CLI_IDENTIFIER:-com.agentcontrolkit.agentcontrol}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:-${IDENTITY:-}}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${INSTALL_DIR:-$ROOT_DIR/dist/bin}"
INSTALL_PATH="$INSTALL_DIR/$CLI_NAME"

swift build --product "$CLI_NAME"
BUILD_BINARY="$(swift build --show-bin-path)/$CLI_NAME"

mkdir -p "$INSTALL_DIR"
cp "$BUILD_BINARY" "$INSTALL_PATH"
chmod +x "$INSTALL_PATH"

if [[ -z "$SIGNING_IDENTITY" ]]; then
  SIGNING_IDENTITY="$(security find-identity -v -p codesigning | awk -F '"' '/Apple Development:/ { print $2; exit }')"
fi

if [[ -n "$SIGNING_IDENTITY" ]]; then
  codesign --force --sign "$SIGNING_IDENTITY" --identifier "$CLI_IDENTIFIER" --timestamp=none "$BUILD_BINARY" >/dev/null
  codesign --force --sign "$SIGNING_IDENTITY" --identifier "$CLI_IDENTIFIER" --timestamp=none "$INSTALL_PATH" >/dev/null
else
  echo "warning: no Apple Development signing identity found; using ad-hoc signing, so Keychain may ask again after rebuilds." >&2
  codesign --force --sign - --identifier "$CLI_IDENTIFIER" "$BUILD_BINARY" >/dev/null
  codesign --force --sign - --identifier "$CLI_IDENTIFIER" "$INSTALL_PATH" >/dev/null
fi

codesign --verify --strict "$INSTALL_PATH"
echo "Installed signed CLI: $INSTALL_PATH"
