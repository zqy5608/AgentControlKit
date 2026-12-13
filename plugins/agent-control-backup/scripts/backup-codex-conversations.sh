#!/usr/bin/env bash
set -euo pipefail

if [[ -n "${AGENT_CONTROLKIT_REPO:-}" ]]; then
  repo_root="$AGENT_CONTROLKIT_REPO"
else
  repo_root="$(git rev-parse --show-toplevel)"
fi

if command -v agentcontrol >/dev/null 2>&1; then
  exec agentcontrol backup "$@"
fi

exec swift run --package-path "$repo_root" agentcontrol backup "$@"
