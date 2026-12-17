#!/usr/bin/env bash
# Shared flavor helpers for the simbox-flutter-* commands.
# Sourced by bin/simbox-flutter-* scripts; not executed directly.
# This library has no top-level side effects and never exits the caller.

# Prints the Xcode scheme names available to a Flutter project, one per line.
# Both shared schemes and per-user schemes are included.
simbox_flutter_flavor_schemes() {
  local project_dir="${1:-}"
  local ios_dir scheme_path scheme_name

  [ -n "$project_dir" ] || return 0
  ios_dir="$project_dir/ios"
  [ -d "$ios_dir" ] || return 0

  while IFS= read -r -d '' scheme_path; do
    scheme_name="${scheme_path##*/}"
    printf '%s\n' "${scheme_name%.xcscheme}"
  done < <(
    find "$ios_dir" -type f \
      \( -path "$ios_dir/*.xcodeproj/xcshareddata/xcschemes/*.xcscheme" \
      -o -path "$ios_dir/*.xcuserdata/*/xcschemes/*.xcscheme" \) \
      -print0 2>/dev/null || true
  ) | LC_ALL=C sort -u

  return 0
}

# Prints the Xcode scheme name Flutter derives from a flavor name.
simbox_flutter_flavor_expected_scheme() {
  local flavor="${1:-}"

  if [ -z "$flavor" ]; then
    printf '\n'
    return 0
  fi
  printf '%s\n' "${flavor^}"
}

# Verifies that a flavor resolves to one of the project's Xcode schemes.
simbox_flutter_validate_flavor() {
  local project_dir="${1:-}"
  local flavor="${2:-}"
  local expected_scheme schemes scheme scheme_list

  [ -n "$flavor" ] || return 0

  if [ ! -d "$project_dir/ios" ]; then
    printf 'not an iOS project: %s/ios is missing (flavors need an Xcode project with schemes)\n' \
      "$project_dir" >&2
    return 1
  fi

  expected_scheme="$(simbox_flutter_flavor_expected_scheme "$flavor")"
  schemes="$(simbox_flutter_flavor_schemes "$project_dir")"

  while IFS= read -r scheme; do
    if [ "${scheme,,}" = "${expected_scheme,,}" ]; then
      return 0
    fi
  done <<EOF
$schemes
EOF

  scheme_list="${schemes//$'\n'/, }"
  [ -n "$scheme_list" ] || scheme_list='none'
  printf "no scheme for --flavor %s (Flutter looks for '%s', ignoring case); the Xcode project defines schemes: %s\n" \
    "$flavor" "$expected_scheme" "$scheme_list" >&2
  return 1
}

# Prints a flavor name reduced to characters that are safe in a filename.
simbox_flutter_flavor_filename_suffix() {
  local flavor="${1:-}"
  local token

  if [ -z "$flavor" ]; then
    printf '\n'
    return 0
  fi

  token="${flavor//[^a-zA-Z0-9._-]/}"
  printf '%s\n' "$token"
  return 0
}
