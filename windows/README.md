# Windows

[Download the ready-to-use launcher](https://github.com/victoramador/sacred-native/releases/download/v0.16-windows/SacredGold-Windows.zip) · [Installation](../README.md#windows)

Open PowerShell at the repository root on 64-bit Windows with .NET Framework 4.8. The script builds `SacredGold-Launcher-PC.exe` and `SacredVoice.exe` and writes `build/public-release/SacredGold-Windows.zip`.

```powershell
& ./windows/scripts/package.ps1
```

The build requires the established desktop OAuth client. The command above uses `build/drive-config/oauth-desktop.json` by default. You can also set `SACRED_WINDOWS_DRIVE_DESKTOP_CONFIG` or pass `-DriveDesktopConfig`. Players sign in with their own accounts from the launcher. [Google Drive guide](../docs/guardar-en-google-drive.md)

## SacredBild

On a machine with Git, CMake 4.2 or later, and Visual Studio 2026 with the Windows x86 C++ tools, run the following commands.

```powershell
& ./windows/launcher/build-controller.ps1
& ./windows/scripts/sacred-bild.ps1
```

The second command produces `build/public-release/SacredBild-PC.zip`. Distribute it separately or pass its path via `-SacredBildZip` when packaging the launcher. With the game closed, back up any existing `ddraw.dll` and place the add-on next to `Sacred.exe`. [Controller setup](launcher/SacredBild-PC.md)

## HD textures

Install Pillow and NumPy in your Python environment. Replace `GAME_FOLDER` with the path to your game installation. Generate the scales you plan to use.

```powershell
python ./windows/textures/build_windows_pack.py --game "GAME_FOLDER" --out "GAME_FOLDER/HD-Textures" --scale 2
python ./windows/textures/build_windows_pack.py --game "GAME_FOLDER" --out "GAME_FOLDER/HD-Textures-4x" --scale 4
```

With SacredBild and Direct3D 9, select a pack under **Display → HD world textures** and restart the game. The tool builds the textures from your local copy.
