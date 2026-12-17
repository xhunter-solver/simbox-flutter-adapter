#!/usr/bin/env bash
# Shared library for the global simbox-flutter-* commands.
# Sourced by bin/simbox-flutter-* scripts; not executed directly.
# Sourcing only sets variables/functions: it must not exit or fail when
# x86sim, simbox, or Flutter are missing.

export APPIMAGE_EXTRACT_AND_RUN="${APPIMAGE_EXTRACT_AND_RUN:-1}"

ADAPTER_DIR="${SIMBOX_FLUTTER_ADAPTER_DIR:-$HOME/.local/share/flutter-x86sim-adapter}"
export ADAPTER_DIR
SIMBOX="${SIMBOX:-$HOME/.local/bin/simbox}"
export SIMBOX
X86SIM_APPIMAGE="${X86SIM_APPIMAGE:-$HOME/.local/share/x86sim/x86sim.AppImage}"
export X86SIM_APPIMAGE
FLUTTER_HOME="${FLUTTER_HOME:-$HOME/flutter}"
export FLUTTER_HOME
QEMU_DEPS="${X86SIM_QEMU_DEPS:-$HOME/.local/lib/qemu-deps}"
export QEMU_DEPS

export PATH="$HOME/.local/bin:$FLUTTER_HOME/bin${PATH:+:$PATH}"

if [ -z "${FLUTTER:-}" ]; then
  if command -v flutter >/dev/null 2>&1; then
    FLUTTER="$(command -v flutter)"
  else
    FLUTTER="$FLUTTER_HOME/bin/flutter"
  fi
fi
export FLUTTER

if [ -d "$QEMU_DEPS" ]; then
  export LD_LIBRARY_PATH="$QEMU_DEPS"
fi

simbox_flutter_log() {
  printf '[simbox-flutter] %s\n' "$*" >&2
}

simbox_flutter_warn() {
  printf '[simbox-flutter] WARNING: %s\n' "$*" >&2
}

simbox_flutter_die() {
  printf '[simbox-flutter] ERROR: %s\n' "$*" >&2
  exit 1
}

# Prints one TSV row per device:
#   name<TAB>model<TAB>os<TAB>state<TAB>home<TAB>responsive<TAB>path
# Prints nothing (and returns 0) when x86sim/python3 are unavailable.
simbox_flutter_list_device_rows() {
  if [ -z "${X86SIM_APPIMAGE:-}" ] || [ ! -x "$X86SIM_APPIMAGE" ]; then
    return 0
  fi
  command -v python3 >/dev/null 2>&1 || return 0

  timeout 15 "$X86SIM_APPIMAGE" x86sim device list --json 2>/dev/null \
    | python3 -c '
import json, sys

def clean(value):
    return str(value or "").replace("\t", " ").replace("\r", " ").replace("\n", " ")

def bool_str(value):
    return "true" if value else "false"

try:
    data = json.load(sys.stdin)
except Exception:
    raise SystemExit(0)

phones = data.get("phones", []) if isinstance(data, dict) else []
for phone in phones:
    if not isinstance(phone, dict):
        continue
    name = phone.get("name") or ""
    if not name:
        continue
    print("\t".join([
        clean(name),
        clean(phone.get("model")),
        clean(phone.get("os")),
        clean(phone.get("state") or "unknown"),
        bool_str(phone.get("home")),
        bool_str(phone.get("responsive")),
        clean(phone.get("path")),
    ]))
' 2>/dev/null || true
  return 0
}

# Human-readable NAME MODEL OS STATE table from the device rows.
# Optional argument: name of the selected device (marked with an arrow).
# Returns 1 (with a message on stderr) when no devices are detected.
simbox_flutter_print_devices() {
  local selected="${1:-}"
  local rows name model os state home responsive path marker
  rows="$(simbox_flutter_list_device_rows)"
  if [ -z "$rows" ]; then
    printf '[simbox-flutter] No x86sim iOS devices detected.\n' >&2
    printf '[simbox-flutter] Create or boot one with simbox, then run: ./install.sh\n' >&2
    return 1
  fi

  printf '%-24s %-24s %-12s %s\n' 'NAME' 'MODEL' 'OS' 'STATE'
  while IFS=$'\t' read -r name model os state home responsive path; do
    [ -n "$name" ] || continue
    marker=''
    if [ "$name" = "$selected" ]; then
      marker='  <-- selected'
    fi
    printf '%-24s %-24s %-12s %s%s\n' "$name" "$model" "$os" "$state" "$marker"
  done <<< "$rows"
  return 0
}

simbox_flutter_device_exists() {
  local wanted="${1:-}"
  local rows name rest
  [ -n "$wanted" ] || return 1
  rows="$(simbox_flutter_list_device_rows)"
  [ -n "$rows" ] || return 1
  while IFS=$'\t' read -r name rest; do
    if [ "$name" = "$wanted" ]; then
      return 0
    fi
  done <<< "$rows"
  return 1
}

# True when an interactive terminal is available (stdin is a tty, or
# /dev/tty can be opened). Safe to use inside $(...) captures, where
# stdout is a pipe but stdin may still be a terminal.
simbox_flutter_has_tty() {
  if [ -t 0 ]; then
    return 0
  fi
  ( exec 3</dev/tty ) 2>/dev/null
}

simbox_flutter_select_device_interactively() {
  local rows name model os state home responsive path
  local -a names=()
  rows="$(simbox_flutter_list_device_rows)"
  while IFS=$'\t' read -r name model os state home responsive path; do
    [ -n "$name" ] && names+=("$name")
  done <<< "$rows"

  if [ "${#names[@]}" -eq 0 ]; then
    printf '[simbox-flutter] No x86sim iOS devices detected.\n' >&2
    exit 1
  fi

  printf 'Available x86sim devices:\n' >&2
  local i=1
  for name in "${names[@]}"; do
    printf '  %d) %s\n' "$i" "$name" >&2
    i=$((i + 1))
  done

  local choice=''
  if ! read -r -p 'Select device number: ' choice < /dev/tty; then
    printf '\n[simbox-flutter] ERROR: No device selected.\n' >&2
    exit 1
  fi
  case "$choice" in
    ''|*[!0-9]*)
      printf '[simbox-flutter] ERROR: Invalid selection: %s\n' "$choice" >&2
      exit 1
      ;;
  esac
  if [ "$choice" -lt 1 ] || [ "$choice" -gt "${#names[@]}" ]; then
    printf '[simbox-flutter] ERROR: Selection out of range: %s\n' "$choice" >&2
    exit 1
  fi
  printf '%s\n' "${names[$((choice - 1))]}"
}

# Print the chosen device name to stdout only; all diagnostics go to stderr.
# Order: explicit argument > $FLUTTER_X86SIM_DEVICE > interactive /dev/tty
# selection (when a tty is available and more than one device exists) >
# the sole detected device.
# Exits 1 when no device exists / a named device is not found, and 2 when
# multiple devices exist, there is no tty, and no device was named.
# Safe under DEVICE=$(simbox_flutter_resolve_device ...).
simbox_flutter_resolve_device() {
  local explicit="${1:-}"
  local rows count first
  rows="$(simbox_flutter_list_device_rows)"
  if [ -z "$rows" ]; then
    printf '[simbox-flutter] ERROR: No x86sim iOS devices detected.\n' >&2
    printf '[simbox-flutter] Create or boot a simulator, then run ./install.sh to register it with Flutter.\n' >&2
    exit 1
  fi

  count="$(printf '%s\n' "$rows" | grep -c . || true)"
  first="$(printf '%s\n' "$rows" | head -n 1 | cut -f1)"

  if [ -n "$explicit" ]; then
    if ! simbox_flutter_device_exists "$explicit"; then
      printf '[simbox-flutter] ERROR: Device not found: %s\n\n' "$explicit" >&2
      simbox_flutter_print_devices >&2 || true
      exit 1
    fi
    printf '%s\n' "$explicit"
    return 0
  fi

  if [ -n "${FLUTTER_X86SIM_DEVICE:-}" ]; then
    if ! simbox_flutter_device_exists "$FLUTTER_X86SIM_DEVICE"; then
      printf '[simbox-flutter] ERROR: FLUTTER_X86SIM_DEVICE device not found: %s\n\n' "$FLUTTER_X86SIM_DEVICE" >&2
      simbox_flutter_print_devices "${FLUTTER_X86SIM_DEVICE}" >&2 || true
      exit 1
    fi
    printf '%s\n' "$FLUTTER_X86SIM_DEVICE"
    return 0
  fi

  if [ "$count" -eq 1 ]; then
    printf '%s\n' "$first"
    return 0
  fi

  if simbox_flutter_has_tty; then
    simbox_flutter_select_device_interactively
    return 0
  fi

  printf '[simbox-flutter] Multiple x86sim devices found; choose one:\n\n' >&2
  simbox_flutter_print_devices >&2 || true
  printf '\n[simbox-flutter] Pass a device explicitly or set FLUTTER_X86SIM_DEVICE=<name>.\n' >&2
  exit 2
}

simbox_flutter_validate_project() {
  local dir="${1:-$PWD}"
  if [ ! -f "$dir/pubspec.yaml" ]; then
    printf '[simbox-flutter] ERROR: Not a Flutter project (pubspec.yaml missing): %s\n' "$dir" >&2
    return 1
  fi
  return 0
}
