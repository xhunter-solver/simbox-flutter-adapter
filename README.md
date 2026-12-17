<div align="center">

<img src="assets/logo.svg" alt="" width="96" height="96">

# simbox-flutter-adapter

**The simbox way to run and debug Flutter iOS apps on Linux — with one command.**

[![Tests](https://github.com/xhunter-solver/simbox-flutter-adapter/actions/workflows/tests.yml/badge.svg)](https://github.com/xhunter-solver/simbox-flutter-adapter/actions/workflows/tests.yml)
[![Stars](https://img.shields.io/github/stars/xhunter-solver/simbox-flutter-adapter?style=flat)](https://github.com/xhunter-solver/simbox-flutter-adapter/stargazers)
[![Release](https://img.shields.io/github/v/release/xhunter-solver/simbox-flutter-adapter)](https://github.com/xhunter-solver/simbox-flutter-adapter/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-green)](LICENSE)
![Platform](https://img.shields.io/badge/platform-Linux%20x86__64-blue)
![Flutter](https://img.shields.io/badge/Flutter-custom%20device-02569B)

**[What you can do](#what-you-can-do-with-this-adapter)** · **[Demo](#see-it-in-action)** · **[Quick start](#quick-start)** · **[Run](#run-your-app)** · **[Build IPA](#build-an-ios-ipa)** · **[Devices](#device-selection)** · **[IDE setup](#use-from-an-ide)** · **[How it works](#how-it-works)** · **[Troubleshooting](#troubleshooting)**

<sub>Built for day-to-day Flutter development through simbox · No pub dependency · No project changes</sub>

<p align="center">
  <img src="assets/readme/hero-run-debug.gif" alt="Flutter iOS counter app running in the simbox simulator while Dart prints appear in the console" width="960">
</p>

</div>

> [!IMPORTANT]
> **If you develop Flutter apps with simbox on Linux, this adapter completes the workflow.** Simbox boots the iOS simulator; this adapter connects Flutter’s build, install, launch, debug, hot-reload, and logging pipeline to it. Install once, select a simulator, and run any Flutter project—no Mac required.

Flutter does not normally provide an iOS simulator workflow on Linux. This adapter bridges that gap with Flutter’s custom-device mechanism: it discovers your x86sim iOS simulators, registers each one with Flutter, builds and installs your app, launches it, and mirrors Dart prints and errors to the terminal or Debug Console.

Install it once for your Linux user account, then run any Flutter project from the terminal or from an IDE that uses Flutter devices.

## What you can do with this adapter

- **Develop Flutter iOS apps entirely on Linux** — build, install, launch, and debug your app in simbox without switching to a Mac.
- **Run any Flutter project** — use one global command from any project directory, with no pub dependency and no project edits.
- **Build an iOS IPA** — produce a `.ipa` through simbox, optionally sign and validate it with `--ship`.
- **Archive debug symbols** — IPA builds package the build's `.dSYM` bundles beside the IPA with a `manifest.json` (opt out with `--no-dsyms`).
- **Symbolicate a crash** — `simbox-flutter-symbolicate` turns hex addresses in an iOS crash log into function names using the packaged dSYMs.
- **Build flavored apps** — select an Xcode scheme from the Flutter project's own Xcode project for IPA or simulator builds.
- **Run a signing preflight** — check your Apple Developer and App Store Connect setup before starting a release build.
- **Build a simulator-only app** — `simbox-flutter-build-simulator` builds the app for direct install on a simulator, without packaging an IPA.
- **Install an existing IPA** — `simbox-flutter-install-ipa` installs a `.ipa` you already have, optionally launching it immediately with `--launch`.
- **Debug in your IDE** — select a simulator, launch with breakpoints, and continue execution through the normal Flutter debug adapter.
- **Use hot reload and hot restart** — iterate quickly in the terminal or IDE while developing.
- **Profile and release modes** — run with `simbox-flutter-debug --profile` or `--release` when you are not in a debug session.
- **See all output in the Debug Console** — Dart `print`, `debugPrint`, and Flutter errors are mirrored as `flutter: ...` lines.
- **Follow live logs** — `simbox-flutter-logs` streams app output from the terminal, with `--follow`, `--errors-only`, and `--raw` options.
- **Choose your simulator** — detect and register every x86sim iOS device, then launch the specific device you select.
- **Manage devices** — `simbox-flutter-device` lists, creates, boots, stops, and deletes simulators, refreshing Flutter's registry automatically so IDEs stay in sync.
- **Boot on demand** — a stopped selected simulator can be started through your existing simbox launcher while Flutter builds.
- **Run integration tests** — `simbox-flutter-test` runs Flutter integration tests on the selected simulator.
- **Verify everything quickly** — run `simbox-flutter-doctor` to check Flutter, x86sim, adapter hooks, configuration, devices, and registry consistency.

## See it in action

<p align="center">
  <img src="assets/readme/rscode-debug-console.png" alt="RSCode showing a Flutter debug session connected to the iPhone 18 Pro Max simulator, with flutter: 0 and flutter: 1 prints in the Debug Console" width="100%">
</p>
<p align="center"><sub>RSCode Debug Console connected to the VM service, with live Dart prints.</sub></p>

<table>
  <tr>
    <td width="38%" valign="top">
      <img src="assets/readme/simulator-counter.png" alt="Flutter counter app running on an iPhone simulator with the counter showing 1">
      <p align="center"><sub>The same app running on the simbox iOS simulator.</sub></p>
    </td>
    <td width="62%" valign="top">
      <img src="assets/readme/build-ipa.png" alt="Terminal output of simbox-flutter-build-ipa building and verifying an iOS IPA">
      <p align="center"><sub>One-command IPA build with structure verification and checksum.</sub></p>
    </td>
  </tr>
</table>

## Quick start

```bash
git clone https://github.com/xhunter-solver/simbox-flutter-adapter.git
cd simbox-flutter-adapter
./install.sh
```

The installer copies the adapter hooks to `~/.local/share/flutter-x86sim-adapter`, installs the commands in `~/.local/bin`, detects your x86sim devices, and registers every detected simulator in `~/.config/flutter/custom_devices.json`.

> Existing Flutter config entries are preserved; the previous file is backed up before an update.

## Verify

```bash
simbox-flutter-doctor
simbox-flutter-debug --list-devices
flutter devices
```

If `~/.local/bin` is not on your `PATH`, add it:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

## Run your app

From the Flutter project directory:

```bash
simbox-flutter-debug
```

Or specify the project and device explicitly:

```bash
simbox-flutter-debug --device iphone18max ~/work/my_flutter_app
```

The command delegates to `flutter run` with the selected registered device, so normal Flutter controls—including hot reload and hot restart—remain available.

Example startup output:

```text
[simbox-flutter-debug] Using device: iphone18max
Launching lib/main.dart on iPhone 18 Pro Max (iOS 27.2) in debug mode...
com.example.flutterApplication1: 4748
Syncing files to device iPhone 18 Pro Max (iOS 27.2)...
A Dart VM Service on iPhone 18 Pro Max (iOS 27.2) is available at: http://127.0.0.1:...
```

## Build an iOS IPA

Build an iOS `.ipa` from the same Linux/simbox setup:

```bash
# From the Flutter project directory
simbox-flutter-build-ipa

# Or pass the project path explicitly
simbox-flutter-build-ipa ~/work/my_flutter_app

# Pass Dart defines and/or copy the result to a chosen location
simbox-flutter-build-ipa ~/work/my_flutter_app --define ENV=prod --output ~/dist/
```

Default output:

```text
<project>/build/ios-linux/Runner.ipa
```

The command verifies that the output is a readable IPA containing `Payload/Runner.app/Runner`, then prints its size and SHA-256 checksum.

Use `--ship` when you want simbox to sign and validate the release using your existing signing setup:

```bash
simbox-flutter-build-ipa --ship ~/work/my_flutter_app
simbox-flutter-build-ipa --ship --upload ~/work/my_flutter_app
```

## More commands

Device management, simulator builds, installing an existing IPA, logs, and tests — all from the terminal:

```bash
# Manage x86sim devices and keep Flutter's registry in sync
simbox-flutter-device list
simbox-flutter-device create <name>
simbox-flutter-device boot <name>
simbox-flutter-device stop <name>
simbox-flutter-device delete <name>
simbox-flutter-device refresh    # re-register detected devices with Flutter

# Build a simulator-only app (no IPA packaging)
simbox-flutter-build-simulator ~/work/my_flutter_app

# Install an existing IPA, optionally launching it right away
simbox-flutter-install-ipa ~/dist/Runner.ipa
simbox-flutter-install-ipa ~/dist/Runner.ipa --launch

# Follow live logs
simbox-flutter-logs --follow
simbox-flutter-logs --follow --errors-only
simbox-flutter-logs --raw

# Run integration tests on a simulator
simbox-flutter-test ~/work/my_flutter_app

# Run in profile or release mode instead of debug
simbox-flutter-debug --profile ~/work/my_flutter_app
simbox-flutter-debug --release ~/work/my_flutter_app
```

Run any command with `--help` for its full options.

## Flavors

Use `--flavor` to select a shared Xcode scheme from the Flutter project's own Xcode project:

```bash
simbox-flutter-build-ipa --flavor dev ~/work/my_app
simbox-flutter-build-simulator --flavor dev ~/work/my_app
```

The flavor must match one of the project's Xcode schemes, which live under `ios/*.xcodeproj/xcshareddata/xcschemes/`. The adapter discovers the schemes before building; if the flavor does not match, it fails early and lists the available schemes. x86sim maps the selected scheme to Flutter's `--flavor` through the `FLAVOR` environment variable. For x86sim builds, the flavor also needs matching build configurations in the Xcode project (for example, `Debug-Dev` for simulator builds and `Release-Dev` for IPAs) — the standard Flutter flavor setup in Xcode.

`--flavor` cannot be combined with `--ship` because x86sim's ship flow does not select a scheme. Build the flavored IPA first.

## Signing

Run a signing preflight without starting a build:

```bash
simbox-flutter-build-ipa --validate-signing ~/work/my_app
simbox-flutter-doctor --signing
```

The `--ship` flow runs the same preflight first, so it stops before a long build when signing is not ready. You can also provide release signing settings explicitly:

```bash
simbox-flutter-build-ipa --ship --export-options ~/work/my_app/ios/ExportOptions.plist ~/work/my_app
simbox-flutter-build-ipa --ship --team Y4K75HG3NN ~/work/my_app
```

The preflight reads your existing Apple Developer sign-in and the `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_PATH`, and `ASC_PROFILE` environment configuration; it never prints credentials.

x86sim's local `TEST` identity is fine for local validation, but Apple rejects it for TestFlight distribution.

## Debug symbols (dSYM)

By default, `simbox-flutter-build-ipa` archives the build's `.dSYM` bundles beside the IPA as `<App>-<version>-dSYMs.zip`, together with a `manifest.json` recording the bundle ID, version/build, per-binary UUIDs and architectures, and the source IPA's SHA-256. Keep the archive with the IPA it was built from — its UUIDs are how a crash from that exact build is matched later.

```bash
simbox-flutter-build-ipa ~/work/my_app --output ~/dist/
simbox-flutter-build-ipa ~/work/my_app --no-dsyms
simbox-flutter-build-ipa ~/work/my_app --dsyms-output ~/dist/symbols/
```

Use `--no-dsyms` to skip packaging, or `--dsyms-output PATH` to choose where the archive is written and what it is named.

## Symbolicate a crash

Point `simbox-flutter-symbolicate` at a packaged dSYM archive (or an unpacked dSYMs directory) and a crash log:

```bash
simbox-flutter-symbolicate --dsyms ~/dist/Runner-1.0.0+1-dSYMs.zip --crash ~/crash.ips
simbox-flutter-symbolicate --dsyms ~/work/my_app/build/ios-linux/dSYMs --crash ~/crash.log --output symbolicated.log
```

Backends are tried in order: `simbox dev device symbolicate`, then llvm-symbolizer, then atos. Binary-image UUIDs in the crash that do not match any packaged dSYM are reported, and the command exits nonzero; the original crash log is never modified (use `--output` to choose where the symbolicated log goes).

## What you get

| | |
|---|---|
| **One global command** | `simbox-flutter-debug` runs any Flutter project on the selected simulator. |
| **IPA builds** | `simbox-flutter-build-ipa` builds an iOS `.ipa`; `--ship` signs and validates it through simbox. |
| **No default device** | Select explicitly, interactively, or by environment; a sole detected device is used automatically. |
| **All detected devices** | The installer registers every x86sim device separately with Flutter. |
| **IDE-independent** | The same devices work from a terminal and from IDEs that delegate to the Flutter tool. |
| **No project changes** | No dependency is added and no `pubspec.yaml` edit is required. |
| **Debug output** | Dart `print`, `debugPrint`, and Flutter errors are mirrored as `flutter: ...` lines. |
| **Doctor** | `simbox-flutter-doctor` checks Flutter, x86sim, hooks, config, and devices. |

<details>
<summary><strong>Requirements</strong></summary>

- Linux x86_64
- Flutter available as `flutter` on `PATH`, or installed at `~/flutter`
- Python 3
- simbox and an x86sim iOS simulator/AppImage already installed
- Bash plus standard utilities such as `timeout`, `flock`, and `pgrep`

This adapter does not install Flutter, simbox, Xcode artifacts, or simulator runtimes.

</details>

## Device selection

There is deliberately **no model-specific default**.

Selection priority:

1. `--device NAME`
2. `FLUTTER_X86SIM_DEVICE`
3. Interactive choice, when multiple devices exist in a terminal
4. The only detected device, when exactly one exists

```bash
# Show detected devices
simbox-flutter-debug --list-devices

# Select by flag
simbox-flutter-debug --device iphone18max ~/work/my_flutter_app

# Or by environment
FLUTTER_X86SIM_DEVICE=iphone13 simbox-flutter-debug ~/work/my_flutter_app
```

With multiple devices in a non-interactive shell, the command lists them and asks you to choose instead of guessing.

> Created a new simulator? Re-run `./install.sh` so Flutter and your IDE can see its device entry.

## Use from an IDE

After installation, restart the IDE or reload its Flutter device list. Each detected simulator appears separately, labelled with its model and iOS version.

Select the simulator you want and start debugging normally.

The same globally registered devices can be used by RSCode, VS Code, other Flutter-tool-based IDEs, and the plain terminal.

## How it works

```text
Flutter / IDE
    │  selects a registered x86sim device
    ▼
Flutter custom-device hooks
    ├─ ping.sh        reports simulator readiness
    ├─ post_build.sh  builds build/ios-linux-sim/Runner.app
    ├─ install.sh     installs the app with simbox
    └─ run_debug.sh   launches it and bridges runtime output
                          │
                          ├─ finds the Dart VM service in os_log
                          └─ forwards flutter: ... lines to stdout
```

Flutter’s iOS engine sends Dart output through `os_log` instead of the simulator console. The adapter polls the selected app’s logs, extracts the VM service URL for Flutter’s log reader, and forwards messages such as:

```text
flutter: <your print output>
flutter: <framework or error output>
```

Noisy engine-only notices are filtered out. The launch flow also handles the x86sim launch wrapper exiting while the guest app continues running.

<details>
<summary><strong>Configuration overrides</strong></summary>

| Variable | Purpose |
|---|---|
| `FLUTTER_X86SIM_DEVICE` | Selects the simulator when `--device` is not used |
| `FLUTTER` | Full path to the Flutter executable |
| `FLUTTER_HOME` | Flutter SDK root used to locate `flutter` |
| `SIMBOX_FLUTTER_ADAPTER_DIR` | Installed adapter-hook directory |
| `SIMBOX` | Path to the simbox executable/wrapper |
| `X86SIM_APPIMAGE` | Path to the x86sim AppImage |
| `X86SIM_QEMU_DEPS` | Path containing QEMU runtime libraries |
| `FLUTTER_X86SIM_PROJECT` | Project root used by hooks launched elsewhere |
| `FLUTTER_X86SIM_STATE_DIR` | Adapter logs/state directory |

</details>

## Repository layout

```text
simbox-flutter-adapter/
├── .github/workflows/
│   ├── release.yml            # GitHub release for every v* tag
│   └── tests.yml              # shell syntax and CLI smoke checks
├── assets/
│   ├── logo.svg
│   └── readme/
│       ├── hero-run-debug.gif
│       ├── rscode-debug-console.png
│       ├── simulator-counter.png
│       └── build-ipa.png
├── adapter/
│   ├── common.sh              # paths, device detection, shared helpers
│   ├── command-common.sh      # shared helpers for the bin/ commands
│   ├── flavor.sh              # discover and validate Xcode schemes
│   ├── signing.sh             # signing preflight and ExportOptions parsing
│   ├── dsyms.sh               # package .dSYM bundles beside the IPA, with manifest.json
│   ├── refresh-registry.sh    # sync Flutter's custom_devices.json with detected devices
│   ├── ping.sh                # device readiness hook
│   ├── post_build.sh          # iOS simulator build hook
│   ├── install.sh             # simbox install hook
│   ├── run_debug.sh           # launch, VM discovery, log mirroring
│   └── uninstall.sh           # stop previously running app
├── bin/
│   ├── simbox-flutter-debug           # one-command terminal launcher
│   ├── simbox-flutter-build-ipa       # iOS .ipa builder (optional --ship signing)
│   ├── simbox-flutter-device          # manage devices; refresh the Flutter registry
│   ├── simbox-flutter-build-simulator # simulator-only app builder
│   ├── simbox-flutter-install-ipa     # install an existing .ipa (optional --launch)
│   ├── simbox-flutter-logs            # follow live app/device logs
│   ├── simbox-flutter-test            # run integration tests on a simulator
│   ├── simbox-flutter-symbolicate     # symbolicate iOS crash logs against packaged dSYMs
│   └── simbox-flutter-doctor          # setup and device checks
├── install.sh                 # global installer
├── uninstall.sh               # removes installed adapter files/entries
├── LICENSE
└── README.md
```

There is intentionally no adapter `pubspec.yaml` or `pubspec.lock`: this is a host-level adapter, not a pub.dev package.

See [CHANGELOG.md](CHANGELOG.md) for notable changes by version.

## Troubleshooting

| Problem | Fix |
|---|---|
| No devices listed | Create or boot a simulator with simbox, then re-run `./install.sh`. |
| New device missing in the IDE | Re-run `./install.sh`, then reload Flutter devices or restart the IDE. |
| IDE does not show a newly created device | Run `simbox-flutter-device refresh`, then reload the IDE's Flutter device list (or restart the IDE). |
| Registry out of sync | Run `simbox-flutter-doctor`, then `simbox-flutter-device refresh`. |
| Multiple devices exist | Select one with `--device <name>`; the adapter does not guess. |
| No scheme for `--flavor ...` | Add an Xcode scheme named after the flavor (for example, `Dev`) in `ios/Runner.xcodeproj/xcshareddata/xcschemes/` plus matching build configurations (`Debug-Dev`, `Release-Dev`); an invalid flavor name fails early and lists the available schemes. |
| Signing preflight fails | Run `simbox-flutter-doctor --signing`; sign in with `x86sim account login` or set the `ASC_*` environment variables. |
| Crash frames stay as hex addresses | The dSYM UUID must match the crash build: check `manifest.json` in the dSYM archive and `simbox-flutter-doctor` for a symbolication backend. |
| No dSYM archive was created | Normal/ship IPA builds collect `build/ios-linux/dSYMs`; make sure `--no-dsyms` was not passed and the build actually produced dSYMs. |
| `simbox-flutter-debug: command not found` | Add `~/.local/bin` to `PATH`. |
| Flutter or x86sim not found | Run `simbox-flutter-doctor` and set `FLUTTER`, `X86SIM_APPIMAGE`, or `SIMBOX` if needed. |

## Star history

<a href="https://star-history.com/#xhunter-solver/simbox-flutter-adapter&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=xhunter-solver/simbox-flutter-adapter&type=Date&theme=dark">
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=xhunter-solver/simbox-flutter-adapter&type=Date">
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=xhunter-solver/simbox-flutter-adapter&type=Date">
  </picture>
</a>

## Contributing

Issues and pull requests are welcome. Please run the shell syntax checks before submitting:

```bash
bash -n install.sh uninstall.sh bin/* adapter/*.sh
simbox-flutter-doctor
```

## Credits

Flutter’s custom-device mechanism · [simbox](https://github.com/anshpay/simbox) and x86sim · RSCode and VS Code Flutter workflows

Made by [xhunter-solver](https://github.com/xhunter-solver) · MIT license
