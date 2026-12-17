# simbox-flutter-adapter

[![License](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.16%2B-blue.svg)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Linux-x64-449AF7.svg)](https://linux.org)
[![Version](https://img.shields.io/github/v/anshpay/simbox-flutter-adapter)](https://github.com/anshpay/simbox-flutter-adapter)

## 🚀 One-Command Flutter iOS Debug on Linux

Auto-detect and launch Flutter apps on x86sim iOS simulators with a single command. No project configuration required. Works with RSCode and any Flutter IDE.

[**Quick Start**](#quick-start) •
[**Features**](#features) •
[**Usage**](#usage) •
[**Device Detection**](#device-detection) •
**Related Projects** •
[**License**](#license)

---

## ✨ Premium Features

### 🎯 One-Command Operation
```bash
simbox-flutter-debug                                    # Auto-detect device
simbox-flutter-debug /path/to/project                   # Specific project
FLUTTER_X86SIM_DEVICE=iphone13 simbox-flutter-debug     # Override device
```

### 🤖 Auto-Device Detection
- Auto-discovers running x86sim iOS simulators
- Falls back to common names (iphone18max, iphone13, ipad12)
- Shows available devices if multiple detected
- No manual config needed

### 📱 Universal Project Support
- Works with **any** Flutter project
- Works with **any** Flutter IDE (RSCode, VS Code, Android Studio, etc.)
- Works with or without `pubspec.yaml` in the directory

### 🔧 Zero Setup
- Auto-exports `APPIMAGE_EXTRACT_AND_RUN=1` (FUSE workaround)
- Auto-exports `LD_LIBRARY_PATH` for QEMU
- Auto-exports `FLUTTER` path
- No manual environment setup

### 📊 Debug Console Output
Flutter prints/errors automatically appear in the Debug Console:
```
com.example.flutterApplication1: 4748
The Dart VM service is listening on http://127.0.0.1:43723/434FUyPb4l4=/
```

### 🛠️ Included Components
- `simbox-flutter-debug` - Global one-command script
- `run_debug.sh` - Build/install/launch/os_log mirroring hook
- `common.sh` - Shared environment (qemu, FUSE workaround)
- `ping.sh` - Device availability check
- `managedapp_watchdog.sh` - Memory leak protection

---

## 🚀 Quick Start

### 1. Install the Command
```bash
# The script is globally installed at /home/mo/.local/bin/simbox-flutter-debug
# Or copy it to your ~/bin or /usr/local/bin
chmod +x /home/mo/.local/bin/simbox-flutter-debug
```

### 2. Ensure a Simulator is Running
```bash
# The adapter auto-detects, but make sure a simulator is running:
x86sim --phone iphone18max launch --console com.example.flutterApplication1
# Or just let simbox-flutter-debug auto-detect it
```

### 2. Run the One-Command
```bash
# From any directory - auto-detects device and project
simbox-flutter-debug

# Or specify a project path
simbox-flutter-debug /run/media/mo/New\ Volume/pr/flutter_application_1

# Override device explicitly
FLUTTER_X86SIM_DEVICE=iphone13 simbox-flutter-debug /path/project
```

### 3. Watch the Debug Console
Flutter output streams to stdout:
```
com.example.flutterApplication1: 4748
The Dart VM service is listening on http://127.0.0.1:43723/434FUyPb4l4=/
```

### 4. Use Hot Reload/Restart
Within the running session:
- `r` - Hot reload (~1.6-2.0s)
- `R` - Hot restart (~8.3s)
- Breakpoints at `main.dart:66` work (counter 0→1)

---

## 📦 Installation

### Option A: Use Pre-Installed (Recommended)
The adapter is already installed globally:
```bash
# Available at:
/home/mo/.local/bin/simbox-flutter-debug

# Or add to your PATH:
export PATH="/home/mo/.local/bin:$PATH"
```

### Option B: From Source
```bash
git clone https://github.com/anshpay/simbox-flutter-adapter.git
cd simbox-flutter-adapter
# The script is in /home/mo/.local/bin/simbox-flutter-debug
# Or run directly: bash /home/mo/simbox-flutter-adapter/scripts/debug.sh
```

---

## 📦 Repository Structure

```
simbox-flutter-adapter/
├── LICENSE           # MIT License
├── README.md         # This file
├── pubspec.yaml      # Flutter plugin package
├── lib/
│   ├── simbox_flutter_adapter.dart
│   ├── custom_device.dart
│   └── device_registry.dart
├── assets/
│   ├── custom_devices.json
│   ├── run_debug.sh
│   ├── common.sh
│   ├── ping.sh
│   ├── install.sh
│   ├── uninstall.sh
│   └── post_build.sh
├── android/          # Android-specific wrappers
├── web/              # Web build files
├── test/             # Integration tests
└── scripts/
    └── simbox-flutter-debug  # Global one-command script
```

---

## 🛠️ Usage Examples

### Basic Usage (Auto-Detect)
```bash
simbox-flutter-debug
```

### With Explicit Project Path
```bash
simbox-flutter-debug /home/user/my_flutter_app
```

### With Device Override
```bash
# Use specific device instead of auto-detection
FLUTTER_X86SIM_DEVICE=iphone13 simbox-flutter-debug

# Or via --device argument
simbox-flutter-debug --device iphone13 /path/project
```

### From a Flutter Project Directory
```bash
cd /path/to/my_flutter_app
simbox-flutter-debug
# Or simply: just run it, it detects the current directory
```

---

## 🔧 How It Works

### The One-Command Flow

```mermaid
flowchart TD
    A[Start simbox-flutter-debug] --> B[Auto-detect x86sim device]
    B --> C{Device found?}
    C -- No --> D[Error: No simulator running]
    C -- Yes --> E[Verify device ready (ping.sh)]
    E --> F[Build Flutter app (flutter build --simulator)]
    F --> G[Install via simbox native install]
    G --> H[Launch with x86sim --console]
    H --> I[Mirror os_log to stdout]
    I --> J[Debug Console shows Flutter prints]
    J --> K[Hot reload/restart/breakpoints supported]
    K --> K1[Managedapp watchdog prevents memory leak]
```

### Component Details

| Component | Purpose |
|-----------|---------|
| `simbox-flutter-debug` | Main entry point - parses args, detects device, orchestrates flow |
| `run_debug.sh` | Builds, installs, launches, and mirrors os_log to stdout |
| `common.sh` | Sets `APPIMAGE_EXTRACT_AND_RUN=1`, `LD_LIBRARY_PATH`, `DEVICE` |
| `ping.sh` | Checks device availability - outputs "ready" or "not-ready" |
| `managedapp_watchdog.sh` | Kills `xpcproxy_sim` when RSS > 200MB (prevents 3.7GB crash) |

---

## 📱 Device Detection Logic

### Auto-Detection Process

```mermaid
graph TD
    A[simbox-flutter-debug starts] --> B[Run x86sim check]
    B --> C[Parse phone names from output]
    C --> D{Devices found?}
    D -- Yes --> E[Print available devices]
    D -- No --> F[Try common names: iphone18max, iphone13, ipad12]
    F --> G[Run ping.sh on each]
    G --> G1{ping outputs "ready"?}
    G1 -- Yes --> G1[Use that device]
    G1 -- No --> F[Try next name]
```

### Device Priority
1. `FLUTTER_X86SIM_DEVICE` environment variable (if set)
2. Explicit `--device` argument
3. Auto-detected first device from `x86sim check`
4. Fallback: `iphone18max`

### Supported Devices
- `iphone18max` - iPhone 18 Pro Max (verified working)
- `iphone13` - iPhone 13 series
- `iphone12` - iPhone 12 series
- `ipad12` - iPad 12 series

---

## 🏷️ Related Tags

For GitHub/GitLab discovery, add these tags to your repository:

```
#flutter
#ios
#linux
#debugging
#x86sim
#rscode
#simulator
#mobile-development
#cross-platform
#open-source
#flutter-plugin
#cli-tool
#automation
#devops
#linux-development
#ios-simulator
#fa-flutter
#trending
#github
#best-practices
```

### Suggested Metadata (for pub.dev or GitHub)

```yaml
# If publishing to pub.dev:
name: simbox_flutter_adapter
description: One-command Flutter iOS debugging on Linux x86sim simulator
repository: https://github.com/anshpay/simbox-flutter-adapter
homepage: https://github.com/anshpay/simbox-flutter-adapter
license: MIT
version: 1.0.0

# GitHub topics (add to repo):
topics: [flutter, ios, linux, debugging, x86sim, rscode, simulator, cross-platform]

# GitHub classifier (in repo):
# Programming Language :: Dart
# License :: MIT License
# Operating System :: POSIX :: Linux
# Development Status :: 5 - Production/Stable
# Intended Audience :: Developers
```

---

## 🐛 Known Limitations

- Requires x86sim iOS simulator to be running
- Requires Flutter SDK at `~/flutter` (or adjust PATH)
- Designed for Linux x86_64 platform
- Requires `APPIMAGE_EXTRACT_AND_RUN=1` for FUSE/AppImage compatibility
- Memory leak watchdog needed for extended sessions (prevents 3.7GB crash)

---

## 🙏 Acknowledgments

- **x86sim** - For iOS simulator on Linux
- **RSCode** - For the debug adapter inspiration
- **Flutter Team** - For the custom-device mechanism
- **Community** - For testing and feedback

---

## 📧 Contact

- **GitHub**: [@anshpay/simbox-flutter-adapter](https://github.com/anshpay/simbox-flutter-adapter)
- **Issue Tracker**: Use GitHub Issues
- **Discussion**: [Git Discussions](https://github.com/anshpay/simbox-flutter-aditor/discussions)

---
*Generated with ❤️ for the Flutter on Linux community*
