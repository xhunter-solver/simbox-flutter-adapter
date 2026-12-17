#!/usr/bin/env bash
# Shared helpers for the Flutter x86sim custom-device adapter.
# Sourced by the hook scripts; not executed directly.

set -u

# The x86sim AppImage cannot FUSE-mount inside some sandboxed IDEs (including
# bubblewrapped editors). Extract-and-run avoids FUSE entirely.
export APPIMAGE_EXTRACT_AND_RUN="${APPIMAGE_EXTRACT_AND_RUN:-1}"

SIMBOX="${SIMBOX:-$HOME/.local/bin/simbox}"
X86SIM_APPIMAGE="${X86SIM_APPIMAGE:-$HOME/.local/share/x86sim/x86sim.AppImage}"
STATE_DIR="${FLUTTER_X86SIM_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/flutter-x86sim-adapter}"
QEMU_DEPS="${X86SIM_QEMU_DEPS:-$HOME/.local/lib/qemu-deps}"
FLUTTER_HOME="${FLUTTER_HOME:-$HOME/flutter}"

export PATH="$HOME/.local/bin:$FLUTTER_HOME/bin:/usr/local/bin:/usr/bin:/bin${PATH:+:$PATH}"

if [ -z "${FLUTTER:-}" ]; then
  if command -v flutter >/dev/null 2>&1; then
    FLUTTER="$(command -v flutter)"
  elif [ -x "$FLUTTER_HOME/bin/flutter" ]; then
    FLUTTER="$FLUTTER_HOME/bin/flutter"
  fi
fi
export FLUTTER="${FLUTTER:-}"

if [ -d "$QEMU_DEPS" ]; then
  export LD_LIBRARY_PATH="$QEMU_DEPS"
fi

mkdir -p "$STATE_DIR"

log() {
  printf '[flutter-x86sim %s] %s\n' "$(date +%H:%M:%S)" "$*" >&2
}

# Names of all x86sim devices currently known to the simulator runtime.
DETECTED_DEVICES=()
detect_devices() {
  DETECTED_DEVICES=()
  [ -x "$X86SIM_APPIMAGE" ] || return 0

  local output name
  output="$(
    timeout 8 "$X86SIM_APPIMAGE" x86sim device list --json 2>/dev/null \
      | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    raise SystemExit(0)
for phone in data.get("phones", []):
    name = phone.get("name") or ""
    if name:
        print(name)
' 2>/dev/null || true
  )"

  while IFS= read -r name; do
    [ -n "$name" ] && DETECTED_DEVICES+=("$name")
  done <<< "$output"
}

# Resolve DEVICE without imposing a model-specific default:
#   1. $FLUTTER_X86SIM_DEVICE, when set (IDE wrappers set this per device)
#   2. the only detected device, when exactly one exists
# Otherwise DEVICE stays empty and require_device reports the choices.
DEVICE="${FLUTTER_X86SIM_DEVICE:-}"
if [ -z "$DEVICE" ]; then
  detect_devices
  if [ "${#DETECTED_DEVICES[@]}" -eq 1 ]; then
    DEVICE="${DETECTED_DEVICES[0]}"
  fi
fi
export FLUTTER_X86SIM_DEVICE="$DEVICE"

require_device() {
  if [ -z "${DEVICE:-}" ]; then
    detect_devices
    if [ "${#DETECTED_DEVICES[@]}" -eq 1 ]; then
      DEVICE="${DETECTED_DEVICES[0]}"
      export FLUTTER_X86SIM_DEVICE="$DEVICE"
    fi
  fi

  if [ -z "${DEVICE:-}" ]; then
    log "No x86sim device selected."
    if [ "${#DETECTED_DEVICES[@]}" -gt 0 ]; then
      log "Available devices: ${DETECTED_DEVICES[*]}"
    else
      log "No x86sim devices were detected."
    fi
    log "Select one with: simbox-flutter-debug --device <name> [project]"
    log "Or set FLUTTER_X86SIM_DEVICE=<name>."
    return 1
  fi
}

# Print: "<state> <home 0|1> <responsive 0|1>" for DEVICE, or "missing 0 0".
device_state() {
  if [ -z "${DEVICE:-}" ]; then
    printf 'missing 0 0\n'
    return 0
  fi

  timeout 8 "$X86SIM_APPIMAGE" x86sim device list --json 2>/dev/null | python3 -c '
import json, sys
name = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    print("unknown 0 0")
    raise SystemExit(0)
for phone in data.get("phones", []):
    if phone.get("name") == name:
        state = phone.get("state") or "unknown"
        home = 1 if phone.get("home") else 0
        responsive = 1 if phone.get("responsive") else 0
        print(state, home, responsive)
        break
else:
    print("missing 0 0")
' "$DEVICE" || printf 'unknown 0 0\n'
}

# Start the selected emulator in the background, guarded so repeated
# pings/builds cannot spawn duplicate boot attempts.
trigger_boot() {
  local lock="$STATE_DIR/autoboot.lock"
  (
    flock -n 9 || exit 0
    local st
    read -r st _ _ <<<"$(device_state)"
    case "$st" in
      running|starting|booting|missing) exit 0 ;;
    esac

    local launcher="$HOME/.local/bin/run-$DEVICE.sh"
    if [ -x "$launcher" ]; then
      log "Starting $DEVICE via $launcher"
      nohup "$launcher" >"$STATE_DIR/autoboot.log" 2>&1 &
    else
      log "Starting $DEVICE via simbox"
      nohup "$SIMBOX" native boot "$DEVICE" --gpu auto --timeout 600 \
        >"$STATE_DIR/autoboot.log" 2>&1 &
    fi

    # Give the launcher a moment to put the device into "starting" before the
    # lock is released, so the next poll does not start a second boot.
    local i
    for i in $(seq 1 20); do
      sleep 0.5
      read -r st _ _ <<<"$(device_state)"
      [ "$st" = starting ] || [ "$st" = booting ] || [ "$st" = running ] && break
    done
  ) 9>"$lock"
}

# Block until the simulator is booted and SpringBoard is answering.
wait_for_device_ready() {
  local timeout_s="${1:-600}"
  local deadline=$((SECONDS + timeout_s))
  local st home responsive
  local last_msg=""
  while :; do
    read -r st home responsive <<<"$(device_state)"
    if [ "$st" = running ] && [ "$home" = 1 ] && [ "$responsive" = 1 ]; then
      return 0
    fi
    case "$st" in
      missing)
        log "Device $DEVICE does not exist in x86sim"
        return 1
        ;;
      stopped)
        trigger_boot
        ;;
    esac
    local msg="$st home=$home responsive=$responsive"
    if [ "$msg" != "$last_msg" ]; then
      log "Waiting for $DEVICE: $msg"
      last_msg="$msg"
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      log "Timed out waiting for $DEVICE ($msg)"
      return 1
    fi
    sleep 3
  done
}

project_root() {
  local dir="${FLUTTER_X86SIM_PROJECT:-$PWD}"
  if [ ! -f "$dir/pubspec.yaml" ]; then
    log "Current directory is not a Flutter project root: $dir"
    log "Run from the Flutter project folder, pass it to simbox-flutter-debug, or set FLUTTER_X86SIM_PROJECT."
    return 1
  fi
  printf '%s\n' "$dir"
}

app_path_for_project() {
  printf '%s/build/ios-linux-sim/Runner.app\n' "$1"
}

bundle_id_from_app() {
  local app="$1"
  python3 - "$app/Info.plist" <<'PY'
import plistlib
import sys

try:
    with open(sys.argv[1], "rb") as handle:
        info = plistlib.load(handle)
except Exception:
    raise SystemExit(1)
bundle_id = info.get("CFBundleIdentifier") or ""
if not isinstance(bundle_id, str) or not bundle_id:
    raise SystemExit(1)
print(bundle_id)
PY
}
