# Sacred Native — iOS

This branch builds **Sacred Native.app**, the same game runtime used on Android, as an iOS app. The iOS Simulator on a Mac launches it. A Windows PC cannot run that simulator.

The retail game is not in this repository. On first launch the app opens a fullscreen window and waits. It starts Sacred when both of these files are in the app container:

- `Documents/game/Sacred.exe` (your own Sacred Gold installation, plus the DLLs the runtime maps from that folder)
- `Documents/game-modules/libsacred_game.dylib` (the game module compiled for this iOS runtime)

## Build on macOS

```bash
# SDL2 2.32.10 and FreeType 2.13.3 extracted next to each other.
cmake -S ios -B build/ios-sim -G Xcode \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT=iphonesimulator \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DSACRED_DEPS_DIR="$PWD/deps"

cmake --build build/ios-sim --config Debug --target sacred-native
```

Launch the produced `SacredNative.app` on an iPhone simulator:

```bash
xcrun simctl boot "<device-uuid>"
xcrun simctl install "<device-uuid>" build/ios-sim/Debug-iphonesimulator/SacredNative.app
xcrun simctl launch "<device-uuid>" dev.sacredgold.ios
```

Copy a game folder into the simulator container with `xcrun simctl get_app_container booted dev.sacredgold.ios data`.

iOS OpenGL ES is 3.0. The renderer uses that profile there: bone rows are a float texture, and base-vertex draws use the extension when the simulator exposes it. Android keeps OpenGL ES 3.2.

## CI

`.github/workflows/ios-simulator.yml` configures this app on `macos-14`, builds it, installs it on an available iPhone simulator, launches `dev.sacredgold.ios`, and uploads a screenshot. Without a private game folder the screenshot is the waiting window, not a campaign.

## Legal

Players supply their own Sacred Gold files. Do not commit those files or a generated game module.
