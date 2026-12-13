#!/usr/bin/env bash
set -euo pipefail

if [[ -n "${AGENT_CONTROLKIT_REPO:-}" ]]; then
  repo_root="$AGENT_CONTROLKIT_REPO"
else
  repo_root="$(git rev-parse --show-toplevel)"
fi

exec "$repo_root/script/agentcontrol-install-companion.sh" "$@"
