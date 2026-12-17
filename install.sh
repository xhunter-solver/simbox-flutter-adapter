#!/usr/bin/env bash
# Install the simbox Flutter/x86sim adapter globally for the current user.
#
# What this does:
#   1. Copies the adapter hooks to ~/.local/share/flutter-x86sim-adapter
#   2. Installs simbox-flutter-debug and simbox-flutter-doctor to ~/.local/bin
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

for file in "$ADAPTER_SRC/common.sh" "$ADAPTER_SRC/ping.sh" "$ADAPTER_SRC/post_build.sh" \
            "$ADAPTER_SRC/install.sh" "$ADAPTER_SRC/uninstall.sh" "$ADAPTER_SRC/run_debug.sh" \
            "$BIN_SRC/simbox-flutter-debug" "$BIN_SRC/simbox-flutter-doctor" \
            "$BIN_SRC/simbox-flutter-build-ipa"; do
  [ -f "$file" ] || { printf 'Missing source file: %s\n' "$file" >&2; exit 1; }
done

command -v python3 >/dev/null 2>&1 || { printf 'python3 is required.\n' >&2; exit 1; }

printf 'Installing adapter hooks to %s\n' "$ADAPTER_DIR"
mkdir -p "$ADAPTER_DIR" "$BIN_DIR" "$(dirname "$CONFIG_FILE")" "$STATE_DIR"
cp "$ADAPTER_SRC"/*.sh "$ADAPTER_DIR/"
chmod +x "$ADAPTER_DIR"/*.sh

printf 'Installing global commands to %s\n' "$BIN_DIR"
cp "$BIN_SRC/simbox-flutter-debug" "$BIN_DIR/simbox-flutter-debug"
cp "$BIN_SRC/simbox-flutter-doctor" "$BIN_DIR/simbox-flutter-doctor"
cp "$BIN_SRC/simbox-flutter-build-ipa" "$BIN_DIR/simbox-flutter-build-ipa"
chmod +x "$BIN_DIR/simbox-flutter-debug" "$BIN_DIR/simbox-flutter-doctor" "$BIN_DIR/simbox-flutter-build-ipa"

export APPIMAGE_EXTRACT_AND_RUN="${APPIMAGE_EXTRACT_AND_RUN:-1}"
QEMU_DEPS="${X86SIM_QEMU_DEPS:-$HOME/.local/lib/qemu-deps}"
if [ -d "$QEMU_DEPS" ]; then
  export LD_LIBRARY_PATH="$QEMU_DEPS"
fi

DEVICE_ROWS=''
if [ -x "$X86SIM_APPIMAGE" ]; then
  DEVICE_ROWS="$(
    timeout 15 "$X86SIM_APPIMAGE" x86sim device list --json 2>/dev/null \
      | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    raise SystemExit(0)
for phone in data.get("phones", []):
    name = phone.get("name") or ""
    if name:
        print("\t".join([name, phone.get("model") or "", phone.get("os") or ""]))
' 2>/dev/null || true
  )"
else
  printf 'WARNING: x86sim AppImage not found at %s\n' "$X86SIM_APPIMAGE" >&2
fi

DEVICE_ROWS="$DEVICE_ROWS" \
ADAPTER_DIR="$ADAPTER_DIR" \
CONFIG_FILE="$CONFIG_FILE" \
ENV_BIN="$(command -v env || printf '/usr/bin/env')" \
python3 <<'PY'
import json
import os
import re
import shutil
import time

adapter_dir = os.environ["ADAPTER_DIR"]
config_file = os.environ["CONFIG_FILE"]
env_bin = os.environ["ENV_BIN"]
rows = [line.split("\t") for line in os.environ.get("DEVICE_ROWS", "").splitlines() if line.strip()]

devices = []
seen_ids = set()
for row in rows:
    name = row[0].strip()
    model = row[1].strip() if len(row) > 1 else ""
    os_name = row[2].strip() if len(row) > 2 else ""
    device_id = re.sub(r"[^A-Za-z0-9._-]", "-", name).strip("-") or "x86sim-device"
    base_id = device_id
    suffix = 2
    while device_id in seen_ids:
        device_id = f"{base_id}-{suffix}"
        suffix += 1
    seen_ids.add(device_id)

    def hook(script, *extra):
        return [env_bin, f"FLUTTER_X86SIM_DEVICE={name}", os.path.join(adapter_dir, script), *extra]

    label = model or name
    if os_name:
        label = f"{label} ({os_name})"
    sdk_name = f"x86sim {os_name} Simulator" if os_name else "x86sim iOS Simulator"
    devices.append({
        "id": device_id,
        "label": label,
        "sdkNameAndVersion": sdk_name,
        "enabled": True,
        "platform": "linux-x64",
        "ping": hook("ping.sh"),
        "pingSuccessRegex": "^ready",
        "postBuild": hook("post_build.sh"),
        "install": hook("install.sh"),
        "uninstall": hook("uninstall.sh"),
        "runDebug": hook("run_debug.sh", "${appName}", "${engineOptions}"),
    })

def contains_adapter(value):
    if isinstance(value, str):
        return adapter_dir in value
    if isinstance(value, list):
        return any(contains_adapter(item) for item in value)
    if isinstance(value, dict):
        return any(contains_adapter(item) for item in value.values())
    return False

data = {"custom-devices": []}
if os.path.exists(config_file):
    try:
        with open(config_file, encoding="utf-8") as handle:
            loaded = json.load(handle)
        if isinstance(loaded, dict) and isinstance(loaded.get("custom-devices"), list):
            data = loaded
    except Exception:
        backup = f"{config_file}.bak-invalid-{int(time.time())}"
        shutil.copy2(config_file, backup)
        print(f"Existing invalid config backed up to {backup}")

existing = [entry for entry in data.get("custom-devices", []) if not contains_adapter(entry)]
data["custom-devices"] = existing + devices

if os.path.exists(config_file):
    backup = f"{config_file}.bak-{int(time.time())}"
    shutil.copy2(config_file, backup)
    print(f"Existing Flutter config backed up to {backup}")

tmp_file = f"{config_file}.tmp"
os.makedirs(os.path.dirname(config_file), exist_ok=True)
with open(tmp_file, "w", encoding="utf-8") as handle:
    json.dump(data, handle, indent=2, ensure_ascii=False)
    handle.write("\n")
os.replace(tmp_file, config_file)

if devices:
    print("Registered Flutter custom devices:")
    for device in devices:
        print(f"  - {device['id']}: {device['label']}")
else:
    print("No x86sim devices detected; no device entries were added.")
    print("Create/boot a simulator with simbox, then re-run ./install.sh.")
PY

printf '\nInstalled:\n'
printf '  %s/simbox-flutter-debug\n' "$BIN_DIR"
printf '  %s/simbox-flutter-doctor\n' "$BIN_DIR"
printf '  %s/simbox-flutter-build-ipa\n' "$BIN_DIR"
printf '  %s\n' "$ADAPTER_DIR"
printf '  %s\n' "$CONFIG_FILE"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) printf '\nNOTE: %s is not in PATH. Add it to use the bare command names.\n' "$BIN_DIR" ;;
esac

printf '\nVerify with:\n'
printf '  simbox-flutter-debug --list-devices\n'
printf '  simbox-flutter-doctor\n'
printf '  flutter devices\n'
