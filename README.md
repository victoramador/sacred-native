<p align="center"><img src="assets/sacred-native-256.png" width="100" alt="Sacred Native emblem"></p>

# Sacred Native

Play your own copy of **Sacred Gold 2.28** on Windows or ARM64 Android. Sacred Native adds display and control settings, local and private multiplayer, proximity voice chat, and optional cross-device save sync.

[Download for Windows](https://github.com/victoramador/sacred-native/releases/download/v0.16-windows/SacredGold-Windows.zip) · [Download Android 1.3](https://github.com/victoramador/sacred-native/releases/download/v1.3/SacredNative-Android-arm64.apk) · [Download iOS Simulator preview](https://github.com/victoramador/sacred-native/releases/download/v0.1.0-ios-simulator/SacredNative-iOS-Simulator.zip) · [Installation](#installation) · [Multiplayer](#multiplayer) · [Proximity voice chat](#proximity-voice-chat) · [Google Drive](#google-drive-save-sync) · [Display and controls](#display-textures-and-controls) · [Source and builds](#source-and-builds)

## Installation

Each player needs their own compatible installation. Use the folder that contains `Sacred.exe`, `granny.dll`, `tincat2.dll`, and the game data. The downloads contain the launcher and its components. Game files and HD texture packs come from each player's copy.

### Windows

![Windows setup. Extract the ZIP, select your original installation, and click Play.](docs/img/instalacion.svg)

1. [Download SacredGold-Windows.zip](https://github.com/victoramador/sacred-native/releases/download/v0.16-windows/SacredGold-Windows.zip) and extract all files.
2. Open **SacredGold-Launcher-PC.exe**. It requires 64-bit Windows with .NET Framework 4.8.
3. In **Game**, select your original Sacred Gold 2.28 installation and click **Play**. The launcher starts your game's executable. Use your edition's normal disc or store client if it requires one.
4. For additional resolutions, HD textures, or controller remapping, install the optional add-on from **SacredBild-PC.zip**. [Add-on instructions](windows/launcher/SacredBild-PC.md)

The launcher accepts the verified executable and original executables with matching Sacred Gold 2.28 version metadata. Proximity voice chat requires the verified English executable. Additional SacredBild features depend on your edition.

### Android

You can install and prepare the game entirely on your phone. The APK includes the launcher and setup tools. Bring the files from your own compatible copy of Sacred Gold. Setup requires no PC, GOG Galaxy, or store sign-in.

1. On your phone, [download the signed ARM64 APK](https://github.com/victoramador/sacred-native/releases/download/v1.3/SacredNative-Android-arm64.apk). Open the downloaded file to install it. If Android asks, allow installs from the browser or file manager you opened it with. The app requires an ARM64 phone with Android 8 or later and OpenGL ES 3.2.
2. Keep the game files in a folder your phone can access, such as a subfolder in **Downloads**. The folder should directly contain `Sacred.exe`, `granny.dll`, `tincat2.dll`, and the game data folders. A ZIP with those files at its root also works.
3. Open **Sacred Native** and tap **Import your copy of the game → Choose folder**. Open your game folder, tap **Use this folder**, and allow access. If you're importing a ZIP, tap **Choose ZIP**.
4. Keep Sacred Native open while it prepares the game on the phone. The progress bar shows the compilation percentage once it can be measured. Setup took about 13 minutes on the test phone and can take longer on other devices. Tap **Play** when it appears. Later launches reuse the prepared module.

**Updating an existing Android installation.** If the launcher asks you to **Prepare the game on this device** again, let it rebuild the game module from your existing import. Your installed game data, saves, and settings are kept.

**Starting Underworld.** In the launcher, open **Settings → Game → Import heroes** and select `HERO06.PAX` and `HERO07.PAX` from the `save` folder of your original game. You can also select a `HEROxx.PAX` export for a hero eligible for Underworld. Existing hero slots are kept. Tap **Play**, then select **Underworld** in the game and choose the imported hero.

**Compatibility.** Android supports the verified English Sacred Gold 2.28 files and the tested **SCRED1** executable (internal version **2.0.2.58**) with the matching DLLs. On SCRED1, starting, saving, and reloading both Ancaria and Underworld were tested on Android. Version 1.0 fixes an SCRED1 crash during combat. SCRED1 uses the original 1024 × 768 game layout. The display, gameplay, and multiplayer extensions described below depend on the executable.

### iOS Simulator preview

Use the ARM64 iPhone Simulator to run the preview. Import a compatible original Sacred Gold folder and a matching private module generated from your own copy. SCRED1 2.0.2.58 was tested by starting Ancaria and moving the Gladiator around the starting area. [Download the simulator ZIP](https://github.com/victoramador/sacred-native/releases/download/v0.1.0-ios-simulator/SacredNative-iOS-Simulator.zip) · [iOS setup guide](https://github.com/victoramador/sacred-native/blob/v0.1.0-ios-simulator/ios/README.md)

Multiplayer hosting, live Google Drive transfers, and physical iPhone installation still need verification.

## Multiplayer

![Android and Windows players connect to a private Android-hosted game over TCP 2006. Voice uses UDP 24606 and the room code.](docs/img/multijugador.svg)

- **Same Wi-Fi or local network.** Host on Android or use **Multiplayer → Local Network** on Windows. Guests can use the LAN list or **Join by address** in their launcher. For Android-hosted games, use the phone's local IP address, TCP port **2006**, and the host's difficulty setting.
- **Different networks or mobile data.** Connect everyone to the same private Tailscale network or share the host device. Host the game on Android and share its Tailscale IPv4 address, port **2006**, and difficulty. Guests choose **Join by address** and then **Private game** under **Multiplayer → Local Network** in Sacred.
- **Up to four players** can join an Android-hosted game, including the host. Keep it running until everyone is done. To close it, use **Host a game → Stop server**.
- **Invite through WhatsApp.** After hosting on Android, select **Share invitation** and choose WhatsApp. A guest with the updated Android launcher can tap the invitation to load the match. If it opens in a browser, choose **Open in Sacred Native** on the card. Windows guests can enable invitation links once in **Online**, then use the same button on the web card. **Paste invitation** also accepts the new links. The invitation includes the address, port, difficulty, and voice code when enabled. Guests on different networks still need access to the host's private network.

The [multiplayer guide](docs/guia-multijugador-sacred-gold.md) covers connection examples, mobile data, and troubleshooting.

## Proximity voice chat

On Android, the host chooses a voice mode under **Settings → Sound**, starts the private game, and shares the **voice code** with guests. Voice runs over **UDP 24606** inside Tailscale. What you can hear depends on the distance between characters.

- **Off.** Voice chat is disabled.
- **Push to talk.** Hold **Talk** on Android or **F10** on Windows. You can change the key in the Windows voice companion.
- **Microphone always on.** Grant microphone permission and keep the game in the foreground.

On Android, enter the code under **Join by address**. On Windows, open **Sound → Open proximity voice**, enter the host's IP and voice code, choose a mode, and click **Activar voz** (Enable voice). Players can hear each other when their characters are close in the same game. Voice cuts out as they move apart.

## Google Drive save sync

In both launchers, open **Game → Google Drive → Connect Google Drive** and sign in to the same account. Save in-game, return to the launcher, and wait for sync to finish before switching devices. You can also use **Sync now** while the game is closed.

Campaign saves and exported heroes appear in **My Drive → Sacred Native → Guardados**. If both devices change the same slot before syncing, the launcher keeps both versions. The published Windows build is configured for sign-in. Custom builds need their own OAuth configuration. [Save sync guide](docs/guardar-en-google-drive.md) · [Privacy policy](https://victoramador.github.io/sacred-native-drive/privacidad.html#english)

## Display, textures, and controls

- **Android display.** Adjust resolution, UI scale, and textures in **Display**. In the game settings, you can enable continuous attacks on a selected target or automatic defence while idle. Player commands take priority.
- **Android touch controls.** Open **Controls → Customize controls** and choose **Gameplay**, **Inventory** or **Menus** to edit that layout. Add a movement joystick, a mouse joystick, buttons for PC keys and mouse clicks, or a button that combines two inputs such as Ctrl and right click. The touch mouse joystick and the right stick on a connected controller move the cursor slowly near the centre and faster as you push farther. Enable **Touch only moves the cursor** to aim and click separately.
- **Targeted combat on Android.** Add **Targeted normal attack** to use a basic attack or **Use selected ability** to cast the equipped combat art. Both aim at a visible enemy attacking your character first, then at the nearest visible enemy if none is attacking.
- **Windows with SacredBild.** **Display** offers 21:9 and 32:9 presets, including **5120 × 1440**, window modes, and 2× and 4× textures. [Windows HD packs](windows/README.md#hd-textures) use your own installation to improve terrain, objects, and character and enemy materials.
- **Gamepad.** In dual-stick mode, the left stick moves the character, the right stick moves the cursor, and **R3** is left-click by default. You can assign actions such as potions, mouse clicks, inventory, and map. The launcher offers Xbox and PlayStation button labels.

## Android game languages

Open **Language → Game language** in the launcher with the game closed. **Original game language** uses the language of your current copy. English, French, German, Italian, and Spanish are available when you provide the matching original text table.

Tap **Import game language**, select the correct language, then choose `Sacred.exe` from your own localized copy. You can also choose a `global.res` that contains the language you selected. This changes in-game menus and text. Voices come from your original import.

## Source and builds

- [**android/**](android/) contains the Java app, the C/C++ ARM64 runtime, and the local module generator. [Build Android](docs/compilar-android.md)
- [**windows/**](windows/) contains the .NET launcher, voice companion, texture tools, and SacredBild patch. [Build Windows](windows/README.md)
- [**docs/**](docs/) contains the shared guides. [**assets/**](assets/) contains the logo used by both launchers.

This project builds on [Drashi's Sacred Native](https://github.com/Drashi/sacred-native) at revision [62a7447](https://github.com/Drashi/sacred-native/commit/62a7447). It is independent of the Sacred Gold rights holders. Project code is licensed under GPL-3.0-or-later. [License](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
