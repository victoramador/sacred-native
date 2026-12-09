# Build Sacred Native for Android

This repository can rebuild the launcher and runtime for ARM64 phones. Players provide the original game files separately, and the game modules are generated locally. Building the runtime itself needs only the tools and dependencies below.

## Tools and dependencies

- The Windows build used Android SDK packages `platforms;android-36` and `build-tools;36.0.0`, Android NDK r30 (`30.0.16248370`), JDK 17, CMake 4.5.1, Ninja, and Python 3.13.
- Extract Gradle 9.1.0 under `build/android-tools` so that `build/android-tools/gradle-9.1.0/bin/gradle.bat` exists. The first build downloads Android Gradle Plugin 9.0.0 and the Google authentication dependencies. [Official Gradle distributions](https://services.gradle.org/distributions/)
- Extract both dependencies into the same directory. It must contain `SDL2-2.32.10` and `freetype-2.13.3` at the top level. Verify the SHA-256 hashes against the values below. [SDL2 2.32.10](https://github.com/libsdl-org/SDL/releases/tag/release-2.32.10) · [FreeType 2.13.3](https://download.savannah.gnu.org/releases/freetype/freetype-2.13.3.tar.xz)

```text
5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165  SDL2-2.32.10.tar.gz
0550350666d427c74daeb85d5ac7bb353acba5f76956395995311a9c6f063289  freetype-2.13.3.tar.xz
```

## On-device setup

Include the setup tools when packaging the release APK. When a player selects the original game folder, the APK generates the module and saves it in the app's private storage. The generator, Python, and the compiler are bundled in the APK. Game files stay on the device.

In `android/`, prepare the tools with Python 3.11 or later. Set `$ndk` to the absolute path of your Android NDK. The script downloads the versions pinned in `device-toolchain.json` and verifies their SHA-256 hashes. Use a directory with enough space for the NDK and the tools.

```powershell
python -B ./tools/release/prepare-device-toolchain.py --ndk "$ndk" `
    --cache "./build/preparer-downloads" --out "./build/on-device-preparer"
```

Pass `-OnDevicePreparer './build/on-device-preparer'` to `android-runtime.ps1`. See the [third-party notices](../THIRD_PARTY_NOTICES.md) when rebuilding or replacing components of the on-device setup tools.

## Build and sign the runtime

Open PowerShell in the repository's `android/` directory. Set `$sdk`, `$jdk`, `$ndk`, `$dependencies`, `$cmake`, and `$ninja` to absolute local paths. The first four are directories. The last two point to `cmake.exe` and `ninja.exe`.

```powershell
$source = (Get-Location).Path
$sdlSource = Join-Path $dependencies 'SDL2-2.32.10'
$sdlBuild = Join-Path $source 'build/android-sdl'
& (Join-Path $ndk 'ndk-build.cmd') "NDK_PROJECT_PATH=$source" `
    "APP_BUILD_SCRIPT=$source/app/SDL-Android.mk" `
    "NDK_APPLICATION_MK=$source/app/SDL-Application.mk" "SACRED_SDL_ROOT=$sdlSource" `
    "NDK_OUT=$sdlBuild/obj" "NDK_LIBS_OUT=$sdlBuild/libs" -j8
if ($LASTEXITCODE -ne 0) { throw 'SDL2 build failed.' }
$sdlLibrary = Join-Path $sdlBuild 'libs/arm64-v8a/libSDL2.so'
& ./tools/release/android-runtime.ps1 -Sdk $sdk -Jdk $jdk -Ndk $ndk `
    -Dependencies $dependencies -CMake $cmake -Ninja $ninja -SdlLibrary $sdlLibrary `
    -OnDevicePreparer "./build/on-device-preparer" -VersionName "0.15" -VersionCode 15
```

The script builds the runtime, server adapter, and SoftFloat under `build/android-runtime-release`. Use `-BuildDirectory` to choose another folder. Set the version with `-VersionName` and `-VersionCode`. Game modules are generated separately from the release APK.

Before packaging, register the release or QA package and signing SHA-1 in the shared Google Cloud project and record it in `build/drive-config/android-registrations.json`. If you need a release key for the first time, run `sign-android.ps1 -Sdk $sdk -Jdk $jdk -CreateLocalKey` without APK paths. It prints the SHA-1 to register. Keep the keystore for future updates. [Required Drive configuration](guardar-en-google-drive.md#required-configuration-for-every-build)

To install your own build, sign the APK with the registered local key.

```powershell
& ./tools/release/sign-android.ps1 -Sdk $sdk -Jdk $jdk `
    -UnsignedApk './build/android-runtime-release/SacredNative-Android-unsigned.apk' `
    -SignedApk './build/android-runtime-release/SacredNative-Android.apk'
```

To test changes to `libsacred_softfloat.so`, modify the relevant files in `third_party/bochs`, rebuild the runtime, and sign the APK again. The packaging script collects notices from the build inputs. [Third-party notices](../THIRD_PARTY_NOTICES.md)

## Generate a module manually for development

Development APKs built without `-OnDevicePreparer` still accept manually built modules. From `android/` on Windows, run [build_android_user_modules.py](../android/tools/release/build_android_user_modules.py) with your compatible GOG installation. Set `$game` to the installation path and `$apk` to the APK you plan to use. Write the ZIP to a private folder and select it in the Android launcher's module import screen. The app also asks for the original game data.

```powershell
python -B ./tools/release/build_android_user_modules.py --assets "$game" --ndk "$ndk" `
    --runtime-apk "$apk" --out './build/private/SacredNative-modulos.zip'
```

To host games from the phone, add `--host` and make sure your original `GameServer.exe` is in the game installation. The script generates a server module from that file and adds it to the private ZIP.

After updating a development APK, replace your modules from **Settings → Game → Import your locally built modules**. Generate the ZIP using the same APK you will install on the phone.

The translator uses relative addresses, instruction lengths, and hashes from `data/recipe.json.gz`. It reads the actual instruction bytes from the player's files. Keep those files, generated modules, and signing keystores private.
