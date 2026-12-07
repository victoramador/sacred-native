# Sacred Native — iOS port (work in progress)

This tree documents a reproducible path to an Xcode build. There is no App Store release from this branch.

## Prerequisites

- macOS with Xcode 15+ and Command Line Tools
- CMake 3.22+
- Python 3 (same `tools/` helpers as Android/Windows)

## Source layout

| Piece | Reference in repo |
|-------|-------------------|
| Portable game runtime | `android/CMakeLists.txt`, `android/runtime/` |
| Platform hooks | `android/platform/` (to be split into `ios/platform/`) |
| Game module entry | `android/runtime/modules/game_module.cpp` |

## Reproducible local build (simulator)

```bash
git clone https://github.com/victoramador/sacred-native.git
cd sacred-native
git checkout ios/bootstrap-xcode

cmake -S ios -B build/ios-sim \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT=iphonesimulator \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_BUILD_TYPE=Debug

cmake --build build/ios-sim --target sacred-ios
open ios/SacredNative.xcodeproj
```

In Xcode, select the **SacredNative (Simulator)** scheme and run on an iPhone 15 simulator.

## CI (GitHub Actions)

The workflow `.github/workflows/ios-simulator.yml` (on `ios/bootstrap-xcode`) builds the simulator target on `macos-14` runners so Windows/Linux developers can verify compilation without a local Mac.

## Legal and store constraints

- Players must supply their own Sacred Gold / Underworld installation assets; the app does not ship original game data.
- App Store / guideline 2.5.2 (executing downloaded code) requires a product review strategy before submission; do not enable billing or production signing without explicit approval.

## Status

Bootstrap only: CMake stub, documentation, and CI skeleton. Runtime porting follows the Android `HostService` model.