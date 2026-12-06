# Reconstruir Sacred Native para Android

Este repositorio permite reconstruir el lanzador y el runtime para teléfonos ARM64. Los archivos del juego se aportan por separado y sus módulos se generan localmente. Para compilar solo el runtime no hace falta instalar Sacred Gold en el equipo de compilación.

## Herramientas y dependencias

- Android SDK con `platforms;android-36` y `build-tools;36.0.0`, Android NDK r30 (`30.0.16248370`), JDK 17, CMake 4.5.1, Ninja y Python 3.13 fueron los insumos de esta compilación en Windows.
- Extrae Gradle 9.1.0 bajo `build/android-tools`, de forma que exista `build/android-tools/gradle-9.1.0/bin/gradle.bat`. El primer empaquetado descarga Android Gradle Plugin 9.0.0 y las dependencias de autorización de Google. [Distribución oficial de Gradle](https://services.gradle.org/distributions/)
- Extrae las dos dependencias en un mismo directorio. Se esperan `SDL2-2.32.10` y `freetype-2.13.3` en el primer nivel. También puedes obtener los archivos de los proyectos que los publicaron y comprobar su SHA-256. [SDL2 2.32.10](https://github.com/libsdl-org/SDL/releases/tag/release-2.32.10), [FreeType 2.13.3](https://download.savannah.gnu.org/releases/freetype/freetype-2.13.3.tar.xz)

```text
5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165  SDL2-2.32.10.tar.gz
0550350666d427c74daeb85d5ac7bb353acba5f76956395995311a9c6f063289  freetype-2.13.3.tar.xz
```

## Preparación en el teléfono

Al empaquetar el APK de distribución, incluye el preparador local. Se ejecuta en Android cuando el jugador selecciona la carpeta original y guarda el módulo resultante en el almacenamiento privado de la app. El generador, Python y el compilador están dentro del APK. No se envían archivos a un servidor.

Desde la carpeta `android/`, prepara las herramientas con Python 3.11 o posterior. El script descarga los archivos fijados en `device-toolchain.json` y verifica su SHA-256. Usa un directorio con espacio para el NDK y las herramientas.

```powershell
python -B ./tools/release/prepare-device-toolchain.py --ndk "$ndk" `
    --cache "./build/preparer-downloads" --out "./build/on-device-preparer"
```

Pasa `-OnDevicePreparer './build/on-device-preparer'` a `android-runtime.ps1`. Consulta las [licencias](../THIRD_PARTY_NOTICES.md) para reconstruir o sustituir los componentes del preparador.

## Compilar y firmar el runtime

Abre PowerShell en la carpeta `android/` del repositorio. Define `$sdk`, `$jdk`, `$ndk`, `$dependencies`, `$cmake` y `$ninja` con rutas absolutas locales. Las primeras cuatro son los directorios de las herramientas y dependencias. Las dos últimas apuntan a `cmake.exe` y `ninja.exe`.

```powershell
$source = (Get-Location).Path
$sdlSource = Join-Path $dependencies 'SDL2-2.32.10'
$sdlBuild = Join-Path $source 'build/android-sdl'
& (Join-Path $ndk 'ndk-build.cmd') "NDK_PROJECT_PATH=$source" `
    "APP_BUILD_SCRIPT=$source/app/SDL-Android.mk" `
    "NDK_APPLICATION_MK=$source/app/SDL-Application.mk" "SACRED_SDL_ROOT=$sdlSource" `
    "NDK_OUT=$sdlBuild/obj" "NDK_LIBS_OUT=$sdlBuild/libs" -j8
if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación de SDL2.' }
$sdlLibrary = Join-Path $sdlBuild 'libs/arm64-v8a/libSDL2.so'
& ./tools/release/android-runtime.ps1 -Sdk $sdk -Jdk $jdk -Ndk $ndk `
    -Dependencies $dependencies -CMake $cmake -Ninja $ninja -SdlLibrary $sdlLibrary `
    -OnDevicePreparer "./build/on-device-preparer" -VersionName "0.15" -VersionCode 15
```

El script compila el runtime, el adaptador de servidor y SoftFloat en `build/android-runtime-release`. Usa `-BuildDirectory` para elegir otra carpeta y `-VersionName` y `-VersionCode` para fijar la versión. Los módulos de juego no forman parte del resultado público.

Para instalar tu propia compilación, firma el APK con una clave local. Añade `-CreateLocalKey` solo al crear tu clave por primera vez y conserva el almacén para las actualizaciones de ese APK.

```powershell
& ./tools/release/sign-android.ps1 -Sdk $sdk -Jdk $jdk `
    -UnsignedApk './build/android-runtime-release/SacredNative-Android-unsigned.apk' `
    -SignedApk './build/android-runtime-release/SacredNative-Android.apk' -CreateLocalKey
```

Para probar cambios en `libsacred_softfloat.so`, modifica los archivos correspondientes de `third_party/bochs`, reconstruye el runtime y vuelve a firmar el APK con tu clave. El script de empaquetado incorpora las licencias desde las rutas de compilación. Consulta [los avisos de terceros](../THIRD_PARTY_NOTICES.md) para el inventario de licencias.

## Generar tu módulo manualmente para desarrollo

Los APK de desarrollo construidos sin `-OnDevicePreparer` siguen admitiendo la importación manual de módulos. Desde la carpeta `android/`, usa [build_android_user_modules.py](../android/tools/release/build_android_user_modules.py) con tu instalación compatible de GOG en Windows. Define `$game` con la ruta de esa instalación y `$apk` con la del APK público que vas a usar. Crea la salida en una carpeta privada y selecciona el ZIP generado en la opción de módulos del lanzador Android. La app solicita también los datos instalados del juego.

```powershell
python -B ./tools/release/build_android_user_modules.py --assets "$game" --ndk "$ndk" `
    --runtime-apk "$apk" --out './build/private/SacredNative-modulos.zip'
```

Para montar partidas desde el móvil, añade `--host` y ten el ejecutable `GameServer.exe` original en tu instalación. El script incorpora al ZIP privado el módulo de servidor generado desde él.

Después de actualizar el APK, puedes reemplazar tus módulos desde **Ajustes → Juego → Importar módulos generados en tu PC**. Genera el ZIP con el APK que usarás en el móvil.

El traductor usa direcciones relativas, longitudes de instrucciones y hashes de archivos recogidos en `data/recipe.json.gz`. Los bytes de cada instrucción se leen de la copia local del jugador. Conserva los archivos del juego, los módulos generados y los almacenes de firma fuera de la distribución.
