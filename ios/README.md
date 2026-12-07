# Sacred Native — iOS port (work in progress)

This tree documents a reproducible path to an Xcode build. There is no App Store release from this branch, and nothing here runs the game yet.

## Prerequisites

- macOS with Xcode 15+ and Command Line Tools
- CMake 3.22+

## Source layout

| Piece | Reference in repo |
|-------|-------------------|
| Portable game runtime | `android/CMakeLists.txt`, `android/runtime/` |
| Platform hooks | `android/platform/` (to be split into `ios/platform/`) |
| Game module entry | `android/runtime/modules/game_module.cpp` |

## Reproducible local build (simulator)

The only target is `sacred-ios`, a static library built from `ios/stub.cpp`. CMake generates the Xcode project; there is no checked-in `.xcodeproj` and no app or scheme to run yet.

```bash
git clone https://github.com/victoramador/sacred-native.git
cd sacred-native
git checkout ios/bootstrap-xcode

cmake -S ios -B build/ios-sim -G Xcode \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT=iphonesimulator \
  -DCMAKE_OSX_ARCHITECTURES=arm64

cmake --build build/ios-sim --config Debug --target sacred-ios
find build/ios-sim -name libsacred-ios.a -exec lipo -info {} \;
open build/ios-sim/sacred_ios_bootstrap.xcodeproj
```

`lipo` should report `arm64`. In Xcode the generated project contains the `sacred-ios` library target only; building it is the current success criterion. Running on a simulator needs an app target, which comes with the runtime port.

## CI (GitHub Actions)

The workflow `.github/workflows/ios-simulator.yml` runs the same configure and build commands on `macos-14`, then checks the library architecture. It runs on pushes to `ios/bootstrap-xcode`, on pull requests that touch `ios/`, and on demand, so Windows/Linux developers can verify compilation without a local Mac.

## Legal and store constraints

- Players must supply their own Sacred Gold / Underworld installation assets; the app does not ship original game data.
- App Store / guideline 2.5.2 (executing downloaded code) requires a product review strategy before submission; do not enable billing or production signing without explicit approval.

## Status

Bootstrap only: CMake stub, documentation, and CI build check. Runtime porting follows the Android `HostService` model.
