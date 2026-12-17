#!/usr/bin/env bash
# Remove the globally installed adapter commands/hooks and its Flutter
# custom-device entries. Simulators and Flutter projects are not touched.
set -euo pipefail

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
ADAPTER_DIR="${SIMBOX_FLUTTER_ADAPTER_DIR:-$DATA_HOME/flutter-x86sim-adapter}"
CONFIG_FILE="$CONFIG_HOME/flutter/custom_devices.json"

case "${1:-}" in
  --help|-h)
    printf 'Usage: ./uninstall.sh\n\nRemoves the installed adapter and its entries from %s.\n' "$CONFIG_FILE"
    exit 0
    ;;
  '') ;;
  *) printf 'Unknown option: %s\n' "$1" >&2; exit 2 ;;
esac

case "$ADAPTER_DIR" in
  "$HOME"/.local/share/flutter-x86sim-adapter|*/flutter-x86sim-adapter)
    rm -rf "$ADAPTER_DIR"
    ;;
  *)
    printf 'Refusing to remove unexpected adapter directory: %s\n' "$ADAPTER_DIR" >&2
    exit 1
    ;;
esac

rm -f "$BIN_DIR/simbox-flutter-debug" "$BIN_DIR/simbox-flutter-doctor" "$BIN_DIR/simbox-flutter-build-ipa" \
      "$BIN_DIR/simbox-flutter-device" "$BIN_DIR/simbox-flutter-build-simulator" \
      "$BIN_DIR/simbox-flutter-install-ipa" "$BIN_DIR/simbox-flutter-logs" "$BIN_DIR/simbox-flutter-test" \
      "$BIN_DIR/simbox-flutter-symbolicate"

if [ -f "$CONFIG_FILE" ]; then
  ADAPTER_DIR="$ADAPTER_DIR" CONFIG_FILE="$CONFIG_FILE" python3 <<'PY'
import json, os, shutil, time

adapter_dir = os.environ["ADAPTER_DIR"]
config_file = os.environ["CONFIG_FILE"]

def contains_adapter(value):
    if isinstance(value, str):
        return adapter_dir in value
    if isinstance(value, list):
        return any(contains_adapter(item) for item in value)
    if isinstance(value, dict):
        return any(contains_adapter(item) for item in value.values())
    return False

with open(config_file, encoding="utf-8") as handle:
    data = json.load(handle)
entries = data.get("custom-devices", []) if isinstance(data, dict) else []
data["custom-devices"] = [entry for entry in entries if not contains_adapter(entry)]

backup = f"{config_file}.bak-{int(time.time())}"
shutil.copy2(config_file, backup)
tmp_file = f"{config_file}.tmp"
with open(tmp_file, "w", encoding="utf-8") as handle:
    json.dump(data, handle, indent=2, ensure_ascii=False)
    handle.write("\n")
os.replace(tmp_file, config_file)
print(f"Removed adapter entries; previous config backed up to {backup}")
PY
fi

printf 'Adapter uninstalled. Restart your IDE or run flutter devices to refresh the device list.\n'
