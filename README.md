# simbox-flutter-adapter

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.16%2B-blue.svg)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Linux-x86__64-449AF7.svg)](https://www.kernel.org/)
[![iOS Simulator](https://img.shields.io/badge/iOS%20Simulator-x86sim-black.svg)](https://github.com/anshpay/simbox)

One-command Flutter iOS debugging on Linux with the x86sim simulator.

This is a **global adapter**, not a Flutter pub plugin. It installs once for your Linux user account, detects the x86sim iOS devices available on the machine, registers them with Flutter, and then lets you run **any Flutter project** from the terminal or from any IDE that understands Flutter custom devices.

No `pubspec.yaml` or `pubspec.lock` belongs to this adapter repository, and no dependency is added to your Flutter projects.

## About

Flutter does not normally provide an iOS simulator workflow on Linux. This adapter bridges that gap using Flutter's supported custom-device mechanism:

- discovers installed x86sim iOS simulators;
- registers **each detected device separately** with Flutter;
- builds the iOS simulator `Runner.app` for the selected Flutter project;
- installs and launches it through simbox/x86sim;
- finds the Dart VM service URL in the iOS `os_log`;
- mirrors Dart `print`, `debugPrint`, and Flutter error output as `flutter: ...` lines for the terminal and Debug Console; and
- keeps the session alive correctly when the x86sim launch wrapper exits before the guest app does.

The adapter was developed and verified with an iPhone 18 Pro Max simulator running iOS 27.2. Device names are discovered at install/selection time rather than hard-coded as the only supported model.

## Highlights

| Feature | Description |
|---|---|
| One global command | `simbox-flutter-debug` runs a project on the selected simulator |
| No default device | Uses an explicit selection, environment variable, interactive choice, or the sole detected device |
| All detected devices | The installer registers every x86sim device it finds |
| IDE-independent | Works from a terminal and with IDEs that use Flutter custom devices |
| Project-independent | Works with any Flutter project; project files are not modified |
| Debug output | Dart prints and errors are mirrored from `os_log` to stdout/Debug Console |
| Doctor command | `simbox-flutter-doctor` checks Flutter, x86sim, hooks, config, and devices |
| Easy refresh | Re-run `./install.sh` after creating another simulator |

## Requirements

- Linux x86_64
- Flutter SDK available as `flutter` on `PATH`, or installed at `~/flutter`
- Python 3
- simbox and an x86sim iOS simulator/AppImage already installed
- Bash and standard Linux utilities such as `timeout`, `flock`, and `pgrep`

The adapter does not install Flutter, simbox, Xcode artifacts, or simulator runtimes. Those prerequisites remain managed by your existing setup.

## Quick start

### 1. Install the adapter globally

```bash
git clone <this-repository-url> simbox-flutter-adapter
cd simbox-flutter-adapter
./install.sh
```

The installer:

1. copies the hooks to `~/.local/share/flutter-x86sim-adapter`;
2. installs `simbox-flutter-debug` and `simbox-flutter-doctor` in `~/.local/bin`;
3. detects installed x86sim devices; and
4. writes one Flutter custom-device entry per detected simulator to `~/.config/flutter/custom_devices.json`.

An existing Flutter config is backed up before it is updated. Non-adapter custom-device entries are preserved.

### 2. Verify the installation

```bash
simbox-flutter-doctor
simbox-flutter-debug --list-devices
flutter devices
```

If `~/.local/bin` is not on your `PATH`, the installer prints a warning. Add it with:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

### 3. Run a Flutter project

From the project directory:

```bash
simbox-flutter-debug
```

From anywhere else, pass the project path:

```bash
simbox-flutter-debug ~/work/my_flutter_app
```

The terminal command delegates to `flutter run` using the globally registered custom device, so normal Flutter terminal controls—including hot reload and hot restart—remain available.

## Device selection

There is deliberately **no model-specific default**.

Selection priority is:

1. `--device NAME`;
2. `FLUTTER_X86SIM_DEVICE`;
3. an interactive choice when multiple devices exist and the command runs in a terminal;
4. the only detected device, when exactly one exists.

List every detected simulator:

```bash
simbox-flutter-debug --list-devices
```

Choose one explicitly:

```bash
simbox-flutter-debug --device iphone18max ~/work/my_flutter_app
```

Or through the environment:

```bash
FLUTTER_X86SIM_DEVICE=iphone13 simbox-flutter-debug ~/work/my_flutter_app
```

When several devices exist and no choice is supplied in a non-interactive shell, the command lists them and exits with instructions instead of guessing.

> After creating a new x86sim device, run `./install.sh` again so Flutter and your IDE can see the new device entry.

## Use from an IDE

After installation, restart the IDE or reload the Flutter device list. Every detected x86sim simulator appears as a separate Flutter custom device with its model and iOS version in the label.

Select the simulator you want in the IDE and start debugging normally. The IDE does not need this repository as a pub dependency, and your project's `pubspec.yaml` does not need to change.

The same globally registered devices are used by:

- RSCode;
- VS Code with Flutter/Dart extensions;
- other IDEs that delegate device discovery and launch to the Flutter tool; and
- the plain terminal through `simbox-flutter-debug`.

## How it works

```text
Flutter / IDE
    |
    | selects a registered x86sim device
    v
Flutter custom-device hooks
    |-- ping.sh        reports whether the selected simulator is ready
    |-- post_build.sh  builds build/ios-linux-sim/Runner.app
    |-- install.sh     installs the app with simbox
    '-- run_debug.sh   launches it and bridges runtime output
                         |
                         |-- finds the Dart VM service in os_log
                         '-- forwards flutter: ... lines to stdout
```

Flutter's iOS engine sends Dart output through `os_log` rather than the simulator console. The adapter therefore polls the selected app's logs, extracts the VM service URL for Flutter's log reader, and forwards messages such as:

```text
flutter: <your print output>
flutter: <framework or error output>
```

Engine-only notices that would flood the Debug Console are filtered out.

## Repository layout

```text
simbox-flutter-adapter/
├── .github/workflows/release.yml  # creates a GitHub release for each v* tag
├── LICENSE
├── README.md
├── install.sh                 # global installer and device registration
├── uninstall.sh               # removes installed adapter files/config entries
├── adapter/
│   ├── common.sh              # paths, device detection, shared helpers
│   ├── ping.sh                # Flutter device availability hook
│   ├── post_build.sh          # Flutter postBuild hook
│   ├── install.sh             # Flutter install hook
│   ├── run_debug.sh           # launch, VM discovery, and log mirroring
│   └── uninstall.sh           # Flutter uninstall hook
└── bin/
    ├── simbox-flutter-debug   # one-command terminal launcher
    └── simbox-flutter-doctor  # installation and device checks
```

There is intentionally no adapter `pubspec.yaml`, `pubspec.lock`, Android app folder, or web folder: this repository is a host-level simulator adapter, not a Dart package.

## Useful commands

```bash
# Install or refresh device registration
./install.sh

# Check the complete setup
simbox-flutter-doctor

# Show all detected x86sim devices
simbox-flutter-debug --list-devices

# Run the current directory's Flutter project
simbox-flutter-debug

# Run a named project on a named device
simbox-flutter-debug --device iphone18max /path/to/project

# Pass extra arguments to flutter run
simbox-flutter-debug --device iphone18max /path/to/project -- --verbose

# Remove the globally installed adapter
./uninstall.sh
```

## Configuration overrides

| Variable | Purpose |
|---|---|
| `FLUTTER_X86SIM_DEVICE` | Selects the simulator when `--device` is not used |
| `FLUTTER` | Full path to the Flutter executable |
| `FLUTTER_HOME` | Flutter SDK root used to locate `flutter` |
| `SIMBOX_FLUTTER_ADAPTER_DIR` | Installed adapter-hook directory |
| `SIMBOX` | Path to the simbox executable/wrapper |
| `X86SIM_APPIMAGE` | Path to the x86sim AppImage |
| `X86SIM_QEMU_DEPS` | Path containing the QEMU runtime libraries |
| `FLUTTER_X86SIM_PROJECT` | Project root used by hooks launched outside the project |
| `FLUTTER_X86SIM_STATE_DIR` | Adapter logs/state directory |

## Troubleshooting

### No devices are listed

Create or boot a simulator with your existing simbox/x86sim setup, then run:

```bash
./install.sh
simbox-flutter-debug --list-devices
```

### A newly created device does not appear in the IDE

Flutter device entries are static configuration. Re-run `./install.sh` after creating a device, then reload the IDE's Flutter device list or restart the IDE.

### Multiple devices exist

Do not rely on a default. Select one:

```bash
simbox-flutter-debug --device <device-id> /path/to/project
```

### `simbox-flutter-debug: command not found`

Add the installation directory to `PATH`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

### Flutter or x86sim is not found

Run:

```bash
simbox-flutter-doctor
```

Set `FLUTTER`, `X86SIM_APPIMAGE`, or `SIMBOX` if your installation uses non-default paths.

## GitHub About and topics

Suggested repository description:

> One-command Flutter iOS debugging on Linux with x86sim — auto-detect simulators, run any project, and mirror Dart prints/errors to the terminal or Debug Console.

Suggested GitHub topics:

```text
flutter
ios
linux
debugging
simulator
x86sim
custom-device
rscode
vscode
cross-platform
cli
automation
mobile-development
ios-simulator
```

This adapter registers iOS simulators; it does not register Android emulators/devices, so an `android` topic is intentionally omitted.

## License

MIT — see [LICENSE](LICENSE).

## Acknowledgements

- The Flutter team for the custom-device mechanism.
- The simbox/x86sim projects for making iOS simulator workflows available on Linux.
- RSCode and other IDE communities for using Flutter's standard device/debug interfaces.
