#!/usr/bin/env bash
# Signing helpers for the global simbox-flutter-* commands.
# Sourced by bin/simbox-flutter-* scripts; not executed directly.
#
# This file only defines functions. Sourcing it has no side effects and is
# safe under `set -u`, even when x86sim, simbox, or Flutter are missing.

simbox_flutter_parse_export_options() {
  local path="${1:-}"

  if [ -z "$path" ]; then
    printf 'ExportOptions plist path is required\n' >&2
    return 1
  fi
  if [ ! -e "$path" ]; then
    printf 'ExportOptions plist does not exist: %s\n' "$path" >&2
    return 1
  fi
  if [ ! -f "$path" ] || [ ! -r "$path" ]; then
    printf 'cannot read ExportOptions plist: %s: not a readable file\n' "$path" >&2
    return 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    printf 'cannot parse ExportOptions plist: %s: python3 is not available\n' "$path" >&2
    return 1
  fi

  python3 - "$path" <<'PY'
import plistlib
import re
import sys

path = sys.argv[1]
allowed_methods = {
    "app-store",
    "app-store-connect",
    "development",
    "ad-hoc",
    "enterprise",
    "release-testing",
    "debugging",
    "mac-application",
}

try:
    with open(path, "rb") as handle:
        options = plistlib.load(handle)
except FileNotFoundError:
    print(f"ExportOptions plist does not exist: {path}", file=sys.stderr)
    raise SystemExit(1)
except OSError as exc:
    print(f"cannot read ExportOptions plist: {path}: {exc}", file=sys.stderr)
    raise SystemExit(1)
except Exception as exc:
    print(f"cannot parse ExportOptions plist: {path}: {exc}", file=sys.stderr)
    raise SystemExit(1)

if not isinstance(options, dict):
    print(
        f"cannot parse ExportOptions plist: {path}: top-level value is not a dictionary",
        file=sys.stderr,
    )
    raise SystemExit(1)

if "teamID" in options:
    team_id = options["teamID"]
    if not isinstance(team_id, str) or re.fullmatch(r"[A-Z0-9]{10}", team_id) is None:
        print(
            f"invalid teamID in {path} (expected 10 uppercase letters/digits): {team_id}",
            file=sys.stderr,
        )
        raise SystemExit(1)

if "method" in options:
    method = options["method"]
    if not isinstance(method, str) or method not in allowed_methods:
        print(f"invalid export method in {path}: {method}", file=sys.stderr)
        raise SystemExit(1)

if "signingStyle" in options:
    signing_style = options["signingStyle"]
    if not isinstance(signing_style, str) or signing_style not in {"manual", "automatic"}:
        print(f"invalid signingStyle in {path}: {signing_style}", file=sys.stderr)
        raise SystemExit(1)

if "provisioningProfiles" in options:
    profiles = options["provisioningProfiles"]
    if not isinstance(profiles, dict):
        print(
            f"invalid provisioningProfiles in {path} (expected a dictionary)",
            file=sys.stderr,
        )
        raise SystemExit(1)

if "teamID" in options:
    print(f"teamID={options['teamID']}")
if "method" in options:
    print(f"method={options['method']}")
if "signingStyle" in options:
    print(f"signingStyle={options['signingStyle']}")
if "provisioningProfiles" in options:
    print(f"provisioningProfiles={len(options['provisioningProfiles'])}")
PY
}

simbox_flutter_signing_preflight() {
  local project_dir="${1:-}"
  local export_options_path="${2:-}"
  local errors=0
  local warnings=0
  local auth_ok=0
  local auth_output=''
  local auth_rc=0
  local appimage
  local team=''
  local token_expiry=''
  local expiry_state='unknown'
  local expiry_result=''
  local mode='none'
  local missing_vars=''
  local options_to_check=''
  local options_result=''
  local options_team=''
  local options_method=''
  local options_style=''
  local options_profile_count=''

  appimage="${X86SIM_APPIMAGE:-${HOME:-}/.local/share/x86sim/x86sim.AppImage}"

  printf '  signing: Apple Developer account\n'
  if [ ! -x "$appimage" ]; then
    printf '  [WARN] cannot read Apple Developer auth status (x86sim AppImage not found at %s)\n' "$appimage"
    warnings=$((warnings + 1))
  elif ! command -v timeout >/dev/null 2>&1; then
    printf '  [WARN] cannot read Apple Developer auth status (timeout command not found)\n'
    warnings=$((warnings + 1))
  else
    if auth_output="$(timeout 30 "$appimage" dev auth status 2>&1)"; then
      auth_rc=0
    else
      auth_rc=$?
    fi

    if printf '%s\n' "$auth_output" | grep -Fq 'Logged in.'; then
      auth_ok=1
      team="$(
        printf '%s\n' "$auth_output" \
          | sed -nE 's/^[[:space:]]*(-[[:space:]]*)?Team ID:[[:space:]]*([^[:space:]]+).*$/\2/p' \
          | head -n 1
      )"
      token_expiry="$(
        printf '%s\n' "$auth_output" \
          | sed -nE 's/^[[:space:]]*(-[[:space:]]*)?Token expiry:[[:space:]]*(.*)$/\2/p' \
          | head -n 1
      )"
      team="${team%$'\r'}"
      token_expiry="${token_expiry%$'\r'}"

      printf '  [OK] signed in to Apple Developer'
      if [ -n "$team" ]; then
        printf ' (team %s)' "$team"
      fi
      printf '\n'
    elif printf '%s\n' "$auth_output" | grep -Eiq 'not[[:space:]]+logged[[:space:]]+in|logged[[:space:]]+out'; then
      printf "  [ERROR] not signed in to Apple Developer; run 'x86sim account login'\n"
      errors=$((errors + 1))
    else
      printf '  [WARN] cannot read Apple Developer auth status (x86sim dev auth status failed with status %s)\n' "$auth_rc"
      warnings=$((warnings + 1))
    fi
  fi

  if [ "$auth_ok" -eq 1 ]; then
    if [ -n "$token_expiry" ]; then
      if command -v python3 >/dev/null 2>&1; then
        expiry_result="$(
          python3 - "$token_expiry" <<'PY'
from datetime import datetime, timedelta
import re
import sys

value = re.sub(r"\s+", " ", sys.argv[1].strip())
match = re.fullmatch(
    r"(\d{1,2})/(\d{1,2})/(\d{4})(?:\s*,\s*(\d{1,2}):(\d{2})\s*([AP]M)?)?",
    value,
    re.IGNORECASE,
)
if not match:
    print(f"{value}\tunknown")
    raise SystemExit(0)

day, month, year, hour, minute, meridiem = match.groups()
hour = int(hour) if hour is not None else 0
minute = int(minute) if minute is not None else 0
if meridiem:
    meridiem = meridiem.upper()
    if meridiem == "PM" and hour < 12:
        hour += 12
    elif meridiem == "AM" and hour == 12:
        hour = 0

try:
    expiry = datetime(int(year), int(month), int(day), hour, minute)
except ValueError:
    print(f"{value}\tunknown")
    raise SystemExit(0)

now = datetime.now()
if expiry < now:
    state = "past"
elif expiry <= now + timedelta(days=30):
    state = "soon"
else:
    state = "ok"
print(f"{value}\t{state}")
PY
        )" || expiry_result=''
        case "$expiry_result" in
          *$'\t'*)
            token_expiry="${expiry_result%%$'\t'*}"
            expiry_state="${expiry_result#*$'\t'}"
            ;;
          *)
            expiry_state='unknown'
            ;;
        esac
      fi

      case "$expiry_state" in
        past)
          printf "  [ERROR] Apple Developer token expired on %s; run 'x86sim account login'\n" "$token_expiry"
          errors=$((errors + 1))
          ;;
        soon)
          printf '  [WARN] Apple Developer token expires on %s\n' "$token_expiry"
          warnings=$((warnings + 1))
          ;;
        ok)
          printf '  [OK] Apple Developer token expiry: %s\n' "$token_expiry"
          ;;
        *)
          printf '  [WARN] cannot determine Apple Developer token expiry from: %s\n' "$token_expiry"
          warnings=$((warnings + 1))
          ;;
      esac
    else
      printf '  [WARN] Apple Developer token expiry was not reported\n'
      warnings=$((warnings + 1))
    fi
  fi

  printf '  signing: configuration\n'
  if [ -n "${ASC_KEY_ID:-}" ]; then
    mode='api-key'
    printf '  [OK] App Store Connect API key signing selected\n'

    missing_vars=''
    if [ -z "${ASC_ISSUER_ID:-}" ]; then
      missing_vars="${missing_vars}${missing_vars:+, }ASC_ISSUER_ID"
    fi
    if [ -z "${ASC_KEY_PATH:-}" ]; then
      missing_vars="${missing_vars}${missing_vars:+, }ASC_KEY_PATH"
    fi
    if [ -n "$missing_vars" ]; then
      printf '  [ERROR] missing required signing environment variable(s): %s\n' "$missing_vars"
      errors=$((errors + 1))
    fi

    if [ -n "${ASC_KEY_PATH:-}" ]; then
      if [ ! -e "${ASC_KEY_PATH}" ]; then
        printf '  [ERROR] ASC_KEY_PATH does not exist: %s\n' "${ASC_KEY_PATH}"
        errors=$((errors + 1))
      elif [ ! -f "${ASC_KEY_PATH}" ] || [ ! -r "${ASC_KEY_PATH}" ]; then
        printf '  [ERROR] ASC_KEY_PATH is not a readable file: %s\n' "${ASC_KEY_PATH}"
        errors=$((errors + 1))
      else
        printf '  [OK] ASC_KEY_PATH is a readable file\n'
      fi
    fi
  elif [ -n "${ASC_PROFILE:-}" ]; then
    mode='profile'
    printf '  [OK] externally supplied signing profile selected\n'
    if [ ! -e "${ASC_PROFILE}" ]; then
      printf '  [ERROR] ASC_PROFILE does not exist: %s\n' "${ASC_PROFILE}"
      errors=$((errors + 1))
    fi
  elif [ "$auth_ok" -eq 1 ]; then
    mode='test-identity'
    printf "  [WARN] signing uses x86sim's local TEST identity; Apple rejects it for App Store/TestFlight distribution. Set ASC_KEY_ID/ASC_ISSUER_ID/ASC_KEY_PATH (or ASC_PROFILE) for distribution signing.\n"
    warnings=$((warnings + 1))
  else
    mode='none'
    printf '  [ERROR] no usable signing configuration\n'
    errors=$((errors + 1))
  fi

  if [ -n "$export_options_path" ]; then
    options_to_check="$export_options_path"
  elif [ -n "$project_dir" ]; then
    if [ -e "$project_dir/ios/ExportOptions.plist" ]; then
      options_to_check="$project_dir/ios/ExportOptions.plist"
    fi
  fi

  if [ -n "$options_to_check" ]; then
    printf '  signing: ExportOptions %s\n' "$options_to_check"
    if options_result="$(simbox_flutter_parse_export_options "$options_to_check" 2>&1)"; then
      while IFS='=' read -r options_key options_value; do
        case "$options_key" in
          teamID) options_team="$options_value" ;;
          method) options_method="$options_value" ;;
          signingStyle) options_style="$options_value" ;;
          provisioningProfiles) options_profile_count="$options_value" ;;
        esac
      done <<< "$options_result"

      printf '  [OK] ExportOptions plist is valid\n'
      if [ "$options_style" = 'manual' ] && { [ -z "$options_profile_count" ] || [ "$options_profile_count" -eq 0 ]; }; then
        printf '  [WARN] manual signingStyle but no provisioningProfiles mapping in %s\n' "$options_to_check"
        warnings=$((warnings + 1))
      fi
      if [ -n "$options_team" ] && [ -n "$team" ] && [ "$options_team" != "$team" ]; then
        printf '  [ERROR] team mismatch: ExportOptions teamID %s differs from the signed-in team %s\n' "$options_team" "$team"
        errors=$((errors + 1))
      fi
    else
      printf '  [ERROR] %s\n' "$options_result"
      errors=$((errors + 1))
    fi
  fi

  printf '  signing: team=%s mode=%s\n' "${team:-unknown}" "$mode"

  if [ "$errors" -gt 0 ]; then
    SIMBOX_FLUTTER_SIGNING_STATUS='error'
  elif [ "$warnings" -gt 0 ]; then
    SIMBOX_FLUTTER_SIGNING_STATUS='warn'
  else
    SIMBOX_FLUTTER_SIGNING_STATUS='ok'
  fi
  SIMBOX_FLUTTER_SIGNING_MODE="$mode"
  SIMBOX_FLUTTER_SIGNING_TEAM="$team"
  SIMBOX_FLUTTER_SIGNING_ERROR_COUNT="$errors"
  export SIMBOX_FLUTTER_SIGNING_STATUS SIMBOX_FLUTTER_SIGNING_MODE SIMBOX_FLUTTER_SIGNING_TEAM

  if [ "$errors" -gt 0 ]; then
    return 1
  fi
  return 0
}
