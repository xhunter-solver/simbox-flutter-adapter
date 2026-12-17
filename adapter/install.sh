#!/usr/bin/env bash
# Flutter custom-device install hook.
# Installs the Runner.app produced by postBuild onto the x86sim simulator.
set -uo pipefail
source "$(dirname "$0")/common.sh"

require_device || exit 1
project_dir="$(project_root)" || exit 1
app="$(app_path_for_project "$project_dir")"

if [ ! -d "$app" ] || [ ! -f "$app/Info.plist" ]; then
  log "Expected built app at $app; the postBuild step did not produce it"
  exit 1
fi

bundle_id="$(bundle_id_from_app "$app" || true)"
if [ -z "$bundle_id" ]; then
  log "Cannot read CFBundleIdentifier from $app/Info.plist"
  exit 1
fi

if ! wait_for_device_ready 600; then
  log "Emulator did not become ready for install"
  exit 1
fi

install_log="$STATE_DIR/install.log"
log "Installing $bundle_id on $DEVICE"
if ! timeout 600 "$SIMBOX" native install "$DEVICE" "$app" >"$install_log" 2>&1; then
  log "Install failed; last lines of $install_log:"
  tail -n 50 "$install_log" >&2 || true
  exit 1
fi

printf '%s\n' "$bundle_id" >"$STATE_DIR/last-bundle-id"
log "Installed $bundle_id"
