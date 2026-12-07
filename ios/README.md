# Sacred Native — iOS

This branch builds **SacredNative.app**, the same game runtime used on Android, for the iOS Simulator.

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

## Test from Windows

1. Open a successful run of [the iOS simulator workflow](https://github.com/victoramador/sacred-native/actions/workflows/ios-simulator.yml).
2. Download the **SacredNative-iOS-Simulator** artifact and extract the GitHub download once. Inside is `SacredNative-iOS-Simulator.zip`.
3. Keep the inner ZIP intact and upload it in the [Appetize dashboard](https://appetize.io/). Launch the iPhone session in your browser. [Appetize's supported iOS build format](https://docs.appetize.io/platform/app-management/uploading-apps/ios)

GitHub Actions uses a standard `macos-15` arm64 runner. Pushing to `ios/bootstrap-xcode` or updating a pull request that changes iOS sources starts the workflow. It installs and launches the app, checks that SDL initializes a renderer, then saves a screenshot and logs under **ios-simulator-diagnostics**.

The public ZIP contains the runtime alone. Its waiting screen can be tested without commercial files. Playing a campaign requires a separate private configuration with game data and an iOS game module. Browser-based gameplay, importing through Files, and physical-device behavior need separate verification.

## Legal

Players supply their own Sacred Gold files. Do not commit those files or a generated game module.
