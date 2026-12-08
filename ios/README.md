# Sacred Native — iOS

This branch builds **SacredNative.app**, the same game runtime used on Android, for the iOS Simulator.

On the home screen, choose **Import your copy of the game** and select the complete SCRED1 2.0.2.58 or supported English Sacred Gold folder. The percentage bar shows progress while the app copies the folder. Then select **Import your locally built modules** and open the matching `libsacred_game.dylib`. **Play** becomes available when both are ready. You can place both source items in **Files → On My iPhone → Sacred Native** before opening the picker.

## Build your private game module on Windows

Install LLVM with Clang, LLD and LLVM nm available on PATH, plus Python and the Darwin C headers supplied with Zig. Use the same Sacred Native revision as the simulator app.

```powershell
python ios/build_scred1_module.py --assets "D:\Games\Sacred Gold" `
  --darwin-headers "D:\Tools\zig\lib\libc\include\any-macos-any" `
  --out "D:\Private\SacredNative"
```

The script checks your original files and writes `libsacred_game.dylib` for the ARM64 iOS Simulator. It uses the appropriate recipe for SCRED1 or the supported English Sacred Gold edition. Keep it with your own copy. The app archive is built independently and contains only the runtime.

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

Use Files in the simulator to select the original game folder and private module from a document provider accessible to that simulator.

iOS OpenGL ES is 3.0. The renderer uses that profile there: bone rows are a float texture, and base-vertex draws use the extension when the simulator exposes it. Android keeps OpenGL ES 3.2.

## Settings and saves

The home and settings screens share Android's six categories, colors, button layout and text. After import, the launcher uses the title font, body font and menu icons from the selected copy. Before import, it uses Android's open Noto Serif and Roboto fonts.

The touch editor has independent Gameplay, Inventory and Menus layouts. You can assign key combinations, movement, the mouse pointer, normal attack and combat arts. Import your own hashed PNG texture ZIP in Display and your localized text or exported heroes in Language or Gameplay.

To host on iOS, choose **Host a game** in the launcher. In Sacred, open **Multiplayer → Local Network**, select a character, and create the game with the difficulty you want. Copy the invitation once the game is listening. Keep Sacred in the foreground while hosting and end the session from Sacred's LAN menu.

Guests can use **Join by address** with the host's IPv4 address, TCP port and chosen difficulty. The launcher feeds Sacred's LAN browser with that information. For guest proximity voice, use a private Tailscale game with a voice relay, select the voice mode in Sound, and enter the host's session code when joining.

The iOS build maintainer configures `SACRED_IOS_GOOGLE_CLIENT_ID` in CMake or as a GitHub Actions repository variable. Use an iOS client for `dev.sacredgold.ios` in the same Google Cloud project as the Android and Windows clients. The launcher then offers **Connect Google Drive** in Gameplay. The version history lives in the existing **Sacred Native / Guardados** folder and tracks save contents by SHA-256. Use **Resolve save conflicts** to choose which version becomes active after changes on two devices.

## Test from Windows

1. Open a successful run of [the iOS simulator workflow](https://github.com/victoramador/sacred-native/actions/workflows/ios-simulator.yml).
2. Download the **SacredNative-iOS-Simulator** artifact and extract the GitHub download once. Inside is `SacredNative-iOS-Simulator.zip`.
3. Keep the inner ZIP intact and upload it in the [Appetize dashboard](https://appetize.io/). Launch the iPhone session in your browser. [Appetize's supported iOS build format](https://docs.appetize.io/platform/app-management/uploading-apps/ios)

GitHub Actions uses a standard `macos-26` arm64 runner. Pushing to `ios/bootstrap-xcode` or updating a pull request that changes iOS sources starts the workflow. It installs and launches the app, checks that the import screen opens, then saves a screenshot and logs under **ios-simulator-diagnostics**.

Appetize can open the import screen. Its device toolbar accepts media, so gameplay requires a separate document provider or a private simulator session with the files already available in Files. The development module builder targets the simulator.

## Legal

Players supply their own Sacred Gold files. Do not commit those files or a generated game module.
