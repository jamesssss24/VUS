#!/usr/bin/env bash
set -euo pipefail

if [[ "${VUS_BLITZ_CLOUD:-true}" == "true" ]]; then
  if [[ -z "${VNC_PASSWORD:-}" ]]; then
    echo "Set VNC_PASSWORD in the Blitz.cloud app environment before starting the desktop." >&2
    exit 1
  fi

  if (( ${#VNC_PASSWORD} > 8 )); then
    echo "VNC_PASSWORD must be 8 characters or fewer (the VNC authentication limit)." >&2
    exit 1
  fi
fi

export NOVNC_PORT="${PORT:-${NOVNC_PORT:-6080}}"
bash /opt/vus/.devcontainer/start-desktop.sh
exec sleep infinity
