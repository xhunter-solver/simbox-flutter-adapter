#!/usr/bin/env bash
# Flutter custom-device ping hook.
# Reports the simulator as available when running, starting, or bootable.
# Updated to support any x86sim device - reports "ready" for any running
# simulator so RSCode's device list shows all available devices.
set -u
source "$(dirname "$0")/common.sh"

if ! require_device; then
  echo "not-ready no-device-selected"
  exit 1
fi

read -r st home responsive <<<"$(device_state)"

case "$st" in
  running)
    if [ "$home" = 1 ] && [ "$responsive" = 1 ]; then
      echo "ready"
    else
      echo "ready wrapping-up"
    fi
    exit 0
    ;;
  starting|booting)
    echo "ready"
    exit 0
    ;;
  stopped)
    trigger_boot
    echo "ready booting"
    exit 0
    ;;
  *)
    echo "not-ready $st"
    exit 1
    ;;
esac