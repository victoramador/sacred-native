# Windows

[Descargar el lanzador listo para usar](https://github.com/victoramador/sacred-native/releases/download/v0.15-windows/SacredGold-Windows.zip) · [Instalación](../README.md#windows)

Desde la raíz del repositorio, abre PowerShell en Windows de 64 bits con .NET Framework 4.8. El script compila `SacredGold-Launcher-PC.exe` y `SacredVoice.exe` y prepara `build/public-release/SacredGold-Windows.zip`.

```powershell
& ./windows/scripts/package.ps1
```

Para compilar la distribución con Google Drive, añade `-DriveDesktopConfig` y la ruta **local** de la configuración OAuth Desktop del responsable de la distribución. Sus usuarios se conectan con su cuenta desde el lanzador. Consulta la [guía de Google Drive](../docs/guardar-en-google-drive.md).

## SacredBild

En un equipo con Git, CMake 4.2 o posterior y Visual Studio 2026 con las herramientas de C++ para Windows x86, ejecuta:

```powershell
& ./windows/launcher/build-controller.ps1
& ./windows/scripts/sacred-bild.ps1
```

El segundo comando prepara `build/public-release/SacredBild-PC.zip`. Puedes distribuirlo aparte o pasar su ruta con `-SacredBildZip` al empaquetar el lanzador. Con el juego cerrado, conserva una copia de cualquier `ddraw.dll` que ya exista y coloca el complemento junto a `Sacred.exe`. [Configuración del mando](launcher/SacredBild-PC.md)

## Texturas HD

Instala Pillow y NumPy en tu entorno de Python. Sustituye `RUTA_DEL_JUEGO` por la carpeta de tu instalación. Genera solamente las escalas que quieras utilizar.

```powershell
python ./windows/textures/build_windows_pack.py --game "RUTA_DEL_JUEGO" --out "RUTA_DEL_JUEGO/HD-Textures" --scale 2
python ./windows/textures/build_windows_pack.py --game "RUTA_DEL_JUEGO" --out "RUTA_DEL_JUEGO/HD-Textures-4x" --scale 4
```

Con SacredBild y Direct3D 9, elige el pack en **Pantalla → Texturas HD del mundo** y reinicia el juego. Esta herramienta genera texturas a partir de tu copia local.
