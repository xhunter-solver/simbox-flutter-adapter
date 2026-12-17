#!/usr/bin/env bash
# Flutter custom-device postBuild hook.
# Flutter has just built build/flutter_assets for its custom-device flow; build
# the actual iOS simulator Runner.app with x86sim.
set -uo pipefail
source "$(dirname "$0")/common.sh"

require_device || exit 1
project_dir="$(project_root)" || exit 1
cd "$project_dir" || exit 1

# Start an off emulator now so booting overlaps with the build.
read -r st _ _ <<<"$(device_state)"
if [ "$st" = stopped ]; then
  trigger_boot
fi

build_log="$STATE_DIR/build.log"
log "Building iOS simulator app for $project_dir"

if ! timeout 1800 "$SIMBOX" dev flutter build --simulator "$project_dir" >"$build_log" 2>&1; then
  log "Flutter simulator build failed; last lines of $build_log:"
  tail -n 75 "$build_log" >&2 || true
  exit 1
fi

app="$(app_path_for_project "$project_dir")"
if [ ! -d "$app" ] || [ ! -f "$app/Info.plist" ]; then
  log "Build finished but $app is missing"
  tail -n 75 "$build_log" >&2 || true
  exit 1
fi

bundle_id="$(bundle_id_from_app "$app" || true)"
if [ -z "$bundle_id" ]; then
  log "Built app has no CFBundleIdentifier in $app/Info.plist"
  exit 1
fi

log "Built $app ($bundle_id)"
printf '%s\n' "$bundle_id" >"$STATE_DIR/last-bundle-id"
