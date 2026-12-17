# Changelog

All notable changes to the simbox Flutter adapter are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/versioning/1.0.0/).

## [1.3.0] - 2026-12-18

### Added

- dSYM packaging: `simbox-flutter-build-ipa` now archives the build's `.dSYM` bundles beside the IPA (`<App>-<version>-dSYMs.zip`) with a `manifest.json` (bundle ID, version/build, per-binary UUIDs + architectures, source IPA SHA-256). Opt out with `--no-dsyms`; choose the location/name with `--dsyms-output`. (`adapter/dsyms.sh`)
- `simbox-flutter-symbolicate`: symbolicate iOS crash logs against packaged dSYMs (`--dsyms <dir-or-zip> --crash <log> [--output <file>]`). Backends tried in order: `simbox dev device symbolicate`, llvm-symbolizer, atos; unmatched binary-image UUIDs are reported with a nonzero exit.
- Doctor: crash-symbolication backend check (simbox / llvm-symbolizer / atos / ipsw) and `dsyms.sh` hook check.

### Changed

- Release workflow now publishes the matching CHANGELOG.md section as the GitHub release notes (falling back to generated notes when a section is missing).

## [1.2.0] - 2026-12-17

### Added

- Flavor builds: `--flavor` on `simbox-flutter-build-ipa` and `simbox-flutter-build-simulator`, validated early against the project's Xcode schemes (`adapter/flavor.sh`); flavored IPAs are copied as `Runner-<flavor>.ipa`. `--flavor` cannot be combined with `--ship` (x86sim's ship flow does not select a scheme).
- Signing preflight: `simbox-flutter-build-ipa --validate-signing`, `--team`, and `--export-options` (`ASC_EXPORT_OPTIONS`); `--ship` runs the preflight first (`adapter/signing.sh`); `simbox-flutter-doctor --signing`.
- README Flavors + Signing sections; signing doctor checks.

## [1.1.0] - 2026-12-17

### Added

- Device manager `simbox-flutter-device` (list/create/boot/stop/open/delete/refresh/path) with automatic Flutter registry refresh.
- `simbox-flutter-build-simulator`, `simbox-flutter-install-ipa`, `simbox-flutter-logs`, `simbox-flutter-test`.
- `simbox-flutter-debug --debug/--profile/--release` modes.
- Shared foundation: `adapter/command-common.sh` + `adapter/refresh-registry.sh`; doctor registry-consistency check; CI coverage for all commands.

## [1.0.3] - 2026-12-17

### Added

- README demo GIF and screenshots (hero, RSCode console, simulator counter, IPA build card).

## [1.0.2] - 2026-12-17

### Added

- One-command IPA building: `simbox-flutter-build-ipa` (normal, `--ship`, `--upload` to TestFlight).

## [1.0.1] - 2026-12-17

### Added

- README polish and GitHub smoke-test workflow.

## [1.0.0] - 2026-12-17

### Added

- Initial simbox Flutter adapter: global `./install.sh`, `simbox-flutter-debug` + `simbox-flutter-doctor`, automatic x86sim device detection and Flutter custom-device registration, hot reload and Debug Console mirroring from iOS os_log, MIT license, automated GitHub release workflow.
