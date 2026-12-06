<p align="center"><img src="assets/sacred-native-256.png" width="100" alt="Sacred Native emblem"></p>

# Sacred Native for Android and Windows

Play your own copy of **Sacred Gold 2.28** on Windows or ARM64 Android. Sacred Native adds display and control settings, local and private multiplayer, proximity voice chat, and optional cross-device save sync.

[Download for Windows](https://github.com/victoramador/sacred-native/releases/download/v0.15-windows/SacredGold-Windows.zip) Â· [Download for Android](https://github.com/victoramador/sacred-native/releases/download/v0.15-android/SacredNative-Android-arm64.apk) Â· [Installation](#installation) Â· [Multiplayer](#multiplayer) Â· [Proximity voice chat](#proximity-voice-chat) Â· [Google Drive](#google-drive-save-sync) Â· [Display and controls](#display-textures-and-controls) Â· [Source and builds](#source-and-builds)

## Installation

Each player needs their own compatible installation. Use the folder that contains `Sacred.exe`, `granny.dll`, `tincat2.dll`, and the game data. The downloads contain the launcher and its components. Game files and HD texture packs come from each player's copy.

### Windows

![Windows setup. Extract the ZIP, select your original installation, and click Play.](docs/img/instalacion.svg)

1. [Download SacredGold-Windows.zip](https://github.com/victoramador/sacred-native/releases/download/v0.15-windows/SacredGold-Windows.zip) and extract all files.
2. Open **SacredGold-Launcher-PC.exe**. It requires 64-bit Windows with .NET Framework 4.8.
3. In **Game**, select your original Sacred Gold 2.28 installation and click **Play**. The launcher starts your game's executable. Use your edition's normal disc or store client if it requires one.
4. For additional resolutions, HD textures, or controller remapping, install the optional add-on from **SacredBild-PC.zip**. [Add-on instructions](windows/launcher/SacredBild-PC.md)

The launcher accepts the verified executable and original executables with matching Sacred Gold 2.28 version metadata. Proximity voice chat requires the verified English executable. Additional SacredBild features depend on your edition.

### Android

1. [Download and install the signed APK](https://github.com/victoramador/sacred-native/releases/download/v0.15-android/SacredNative-Android-arm64.apk). It requires an ARM64 phone with Android 8 or later and OpenGL ES 3.2.
2. Open Sacred Native and tap **Import your copy of the game**. Select the folder containing your original copy on the phone. You can also select a ZIP with the game files at its root.
3. Keep the app open while it prepares the game. The initial setup can take more than half an hour, depending on the phone. Tap **Play** when it appears. Later launches reuse the prepared module.

The entire setup runs on Android. Your original files and the generated modules stay on the device. To host a game, select your compatible `GameServer.exe` if it is missing from the imported folder.

**Compatibility.** This release needs the English Sacred Gold 2.28 executables that match the engine's translation recipe. The GOG reference files were used to verify module generation and loading. Select a local folder to get started. The APK requires neither GOG Galaxy nor a store sign-in. Other executables, including internal version 2.0.2.58, need separate support.

## Multiplayer

![Android and Windows players connect to a private Android-hosted game over TCP 2006. Voice uses UDP 24606 and the room code.](docs/img/multijugador.svg)

- **Same Wi-Fi or local network.** Host on Android or use **Multiplayer â†’ Local Network** on Windows. Guests can use the LAN list or **Join by address** in their launcher. For Android-hosted games, use the phone's local IP address, TCP port **2006**, and the host's difficulty setting.
- **Different networks or mobile data.** Connect everyone to the same private Tailscale network or share the host device. Host the game on Android and share its Tailscale IPv4 address, port **2006**, and difficulty. Guests choose **Join by address** and then **Private game** under **Multiplayer â†’ Local Network** in Sacred.
- **Up to four players** can join an Android-hosted game, including the host. Keep it running until everyone is done. To close it, use **Host a game â†’ Stop server**.

The [multiplayer guide](docs/guia-multijugador-sacred-gold.md) covers connection examples, mobile data, and troubleshooting.

## Proximity voice chat

On Android, the host chooses a voice mode under **Settings â†’ Sound**, starts the private game, and shares the **voice code** with guests. Voice runs over **UDP 24606** inside Tailscale. What you can hear depends on the distance between characters.

- **Off.** Voice chat is disabled.
- **Push to talk.** Hold **Talk** on Android or **F10** on Windows. You can change the key in the Windows voice companion.
- **Microphone always on.** Grant microphone permission and keep the game in the foreground.

On Android, enter the code under **Join by address**. On Windows, open **Sound â†’ Open proximity voice**, enter the host's IP and voice code, choose a mode, and click **Activar voz** (Enable voice). Players can hear each other when their characters are close in the same game. Voice cuts out as they move apart.

## Google Drive save sync

In both launchers, open **Game â†’ Google Drive â†’ Connect Google Drive** and sign in to the same account. Save in-game, return to the launcher, and wait for sync to finish before switching devices. You can also use **Sync now** while the game is closed.

Campaign saves and exported heroes appear in **My Drive â†’ Sacred Native â†’ Guardados**. If both devices change the same slot before syncing, the launcher keeps both versions. The published Windows build is configured for sign-in. Custom builds need their own OAuth configuration. [Save sync guide](docs/guardar-en-google-drive.md) Â· [Privacy policy](https://victoramador.github.io/sacred-native-drive/privacidad.html#english)

## Display, textures, and controls

- **Android.** Adjust resolution, UI scale, and textures in **Display**. Rearrange touch buttons and map gamepad actions in **Controls**. The game settings let you enable continuous attacks on a selected target or automatic defence while idle. Player commands take priority.
- **Windows with SacredBild.** **Display** offers 21:9 and 32:9 presets, including **5120 Ã— 1440**, window modes, and 2Ã— and 4Ã— textures. [Windows HD packs](windows/README.md#hd-textures) use your own installation to improve terrain, objects, and character and enemy materials.
- **Gamepad.** In dual-stick mode, the left stick moves the character, the right stick moves the cursor, and **R3** is left-click by default. You can assign actions such as potions, mouse clicks, inventory, and map. The launcher offers Xbox and PlayStation button labels.

## Source and builds

- [**android/**](android/) contains the Java app, the C/C++ ARM64 runtime, and the local module generator. [Build Android](docs/compilar-android.md)
- [**windows/**](windows/) contains the .NET launcher, voice companion, texture tools, and SacredBild patch. [Build Windows](windows/README.md)
- [**docs/**](docs/) contains the shared guides. [**assets/**](assets/) contains the logo used by both launchers.

This project builds on [Drashi's Sacred Native](https://github.com/Drashi/sacred-native) at revision [62a7447](https://github.com/Drashi/sacred-native/commit/62a7447). It is independent of the Sacred Gold rights holders. Project code is licensed under GPL-3.0-or-later. [License](LICENSE) Â· [Third-party notices](THIRD_PARTY_NOTICES.md)
