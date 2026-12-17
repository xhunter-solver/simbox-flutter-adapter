#!/usr/bin/env bash
# Flutter custom-device uninstall hook.
# x86sim replaces apps in place on install, so just stop any previously
# running instance. App data is intentionally kept.
set -u
source "$(dirname "$0")/common.sh"

require_device || exit 0
project_dir="$(project_root 2>/dev/null)" || exit 0
app="$(app_path_for_project "$project_dir")"
if [ -f "$app/Info.plist" ]; then
  bundle_id="$(bundle_id_from_app "$app" || true)"
  if [ -n "$bundle_id" ]; then
    timeout 20 "$X86SIM_APPIMAGE" x86sim --phone "$DEVICE" terminate "$bundle_id" >/dev/null 2>&1 || true
  fi
fi
exit 0
