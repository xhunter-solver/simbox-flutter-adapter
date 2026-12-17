#!/usr/bin/env bash
# Install the simbox Flutter/x86sim adapter globally for the current user.
#
# What this does:
#   1. Copies the adapter hooks to ~/.local/share/flutter-x86sim-adapter
#   2. Installs the simbox-flutter-* global commands to ~/.local/bin
#   3. Detects every installed x86sim device and registers each one as a
#      Flutter custom device in ~/.config/flutter/custom_devices.json
#
# It does not add a pubspec dependency to any Flutter project. Your projects
# stay untouched; IDEs and the terminal use the globally registered devices.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADAPTER_SRC="$SCRIPT_DIR/adapter"
BIN_SRC="$SCRIPT_DIR/bin"

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
ADAPTER_DIR="${SIMBOX_FLUTTER_ADAPTER_DIR:-$DATA_HOME/flutter-x86sim-adapter}"
STATE_DIR="${FLUTTER_X86SIM_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/flutter-x86sim-adapter}"
CONFIG_FILE="$CONFIG_HOME/flutter/custom_devices.json"
X86SIM_APPIMAGE="${X86SIM_APPIMAGE:-$HOME/.local/share/x86sim/x86sim.AppImage}"

usage() {
  cat <<'EOF'
Usage: ./install.sh [--help]

Installs the adapter globally and registers every currently detected
x86sim iOS device with Flutter. Re-run this after creating a new x86sim
device. No Flutter project is modified.
EOF
}

case "${1:-}" in
  --help|-h) usage; exit 0 ;;
  '') ;;
  *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac

for file in "$ADAPTER_SRC/common.sh" "$ADAPTER_SRC/command-common.sh" "$ADAPTER_SRC/refresh-registry.sh" \
            "$ADAPTER_SRC/flavor.sh" "$ADAPTER_SRC/signing.sh" "$ADAPTER_SRC/dsyms.sh" \
            "$ADAPTER_SRC/ping.sh" "$ADAPTER_SRC/post_build.sh" \
            "$ADAPTER_SRC/install.sh" "$ADAPTER_SRC/uninstall.sh" "$ADAPTER_SRC/run_debug.sh" \
            "$BIN_SRC/simbox-flutter-debug" "$BIN_SRC/simbox-flutter-doctor" \
            "$BIN_SRC/simbox-flutter-build-ipa" "$BIN_SRC/simbox-flutter-device" \
            "$BIN_SRC/simbox-flutter-build-simulator" "$BIN_SRC/simbox-flutter-install-ipa" \
            "$BIN_SRC/simbox-flutter-logs" "$BIN_SRC/simbox-flutter-test" \
            "$BIN_SRC/simbox-flutter-symbolicate"; do
  [ -f "$file" ] || { printf 'Missing source file: %s\n' "$file" >&2; exit 1; }
done

command -v python3 >/dev/null 2>&1 || { printf 'python3 is required.\n' >&2; exit 1; }

printf 'Installing adapter hooks to %s\n' "$ADAPTER_DIR"
mkdir -p "$ADAPTER_DIR" "$BIN_DIR" "$(dirname "$CONFIG_FILE")" "$STATE_DIR"
cp "$ADAPTER_SRC"/*.sh "$ADAPTER_DIR/"
chmod +x "$ADAPTER_DIR"/*.sh

printf 'Installing global commands to %s\n' "$BIN_DIR"
for cmd in simbox-flutter-debug simbox-flutter-doctor simbox-flutter-build-ipa \
           simbox-flutter-device simbox-flutter-build-simulator simbox-flutter-install-ipa \
           simbox-flutter-logs simbox-flutter-test simbox-flutter-symbolicate; do
  cp "$BIN_SRC/$cmd" "$BIN_DIR/$cmd"
  chmod +x "$BIN_DIR/$cmd"
done

export APPIMAGE_EXTRACT_AND_RUN="${APPIMAGE_EXTRACT_AND_RUN:-1}"
QEMU_DEPS="${X86SIM_QEMU_DEPS:-$HOME/.local/lib/qemu-deps}"
if [ -d "$QEMU_DEPS" ]; then
  export LD_LIBRARY_PATH="$QEMU_DEPS"
fi

ADAPTER_DIR="$ADAPTER_DIR" \
CONFIG_FILE="$CONFIG_FILE" \
X86SIM_APPIMAGE="$X86SIM_APPIMAGE" \
"$ADAPTER_DIR/refresh-registry.sh"

printf '\nInstalled:\n'
printf '  %s/simbox-flutter-debug\n' "$BIN_DIR"
printf '  %s/simbox-flutter-doctor\n' "$BIN_DIR"
printf '  %s/simbox-flutter-build-ipa\n' "$BIN_DIR"
printf '  %s/simbox-flutter-device\n' "$BIN_DIR"
printf '  %s/simbox-flutter-build-simulator\n' "$BIN_DIR"
printf '  %s/simbox-flutter-install-ipa\n' "$BIN_DIR"
printf '  %s/simbox-flutter-logs\n' "$BIN_DIR"
printf '  %s/simbox-flutter-test\n' "$BIN_DIR"
printf '  %s/simbox-flutter-symbolicate\n' "$BIN_DIR"
printf '  %s\n' "$ADAPTER_DIR"
printf '  %s\n' "$CONFIG_FILE"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) printf '\nNOTE: %s is not in PATH. Add it to use the bare command names.\n' "$BIN_DIR" ;;
esac

printf '\nVerify with:\n'
printf '  simbox-flutter-debug --list-devices\n'
printf '  simbox-flutter-device list\n'
printf '  simbox-flutter-doctor\n'
printf '  flutter devices\n'
