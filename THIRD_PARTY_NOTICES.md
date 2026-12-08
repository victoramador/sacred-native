# Third-party notices

The project's own code is licensed under the GNU General Public License, version 3 or later (`LICENSE`). It grants
nothing in Sacred Gold: no game code or data is part of this repository or of any release. Vendored sources keep
their license next to the code; all of them are compatible with GPL-3.0.

| Component | Path | License |
|---|---|---|
| recomp-kit (instruction translator and runtime headers) | `android/third_party/recomp-kit` | MIT (`LICENSE`, `NOTICE`) |
| Berkeley SoftFloat 3e (as shipped inside Bochs) | `android/third_party/bochs/softfloat3e` | BSD 3-clause (`softfloat3e/COPYING.txt`) |
| Bochs x87/FPU numerics | `android/third_party/bochs/fpu` | LGPL-2.1-or-later (`android/third_party/bochs/COPYING`) |
| minimp3 | `android/third_party/minimp3` | CC0 |
| dr_libs (dr_wav) | `android/third_party/dr_libs` | public domain / MIT-0 |
| stb_image, stb_image_write | `android/third_party/stb` | public domain / MIT |

The Android build uses SDL2 (zlib) and FreeType (FTL).
Every bundle carries their license texts under `licenses/`; the bundle scripts fail if one is missing.

The iOS launcher includes Noto Serif (SIL Open Font License 1.1) and Roboto
(Apache License 2.0) from Android Open Source Project revision `android-16.0.0_r1`.
The original license files accompany the fonts in `ios/launcher_fonts/` and in the app bundle.
[Noto Serif source](https://android.googlesource.com/platform/external/noto-fonts/+/refs/tags/android-16.0.0_r1/notoserif/)
· [Roboto source](https://android.googlesource.com/platform/external/roboto-fonts/+/refs/tags/android-16.0.0_r1/).

The Android launcher uses the Google Play services authorization client
(`com.google.android.gms:play-services-auth:22.0.0`). Gradle resolves it and its AndroidX
dependencies from [Google Maven](https://maven.google.com/) and Maven Central. The APK includes
the notices supplied with those libraries in `assets/licenses/google-play-services/` and
`META-INF/`. The dependency declaration is in `android/app/gradle-package/build.gradle`.

`android/third_party/recomp-kit/NOTICE` is upstream's file, kept verbatim. It also names components of the complete kit (Lua,
TinySoundFont, stb_truetype, Open Sans, GeneralUser GS, miniz, SDL3, FFmpeg 7.1.1, volk, the Vulkan headers) that are
not part of the subset vendored here: none of them is in this repository or in a release bundle
(`android/third_party/recomp-kit/ADMISSION.md`).

## Bochs numerics: LGPL relinking

The Bochs FPU sources and SoftFloat are built as the separate shared library `libsacred_softfloat` (`.so` on Android), not linked statically into `sacred-native`. It can be rebuilt from `android/third_party/bochs`, or replaced
by any build with the same exported symbols, without relinking the rest (LGPL section 6). The corresponding source is
this repository. The Windows renderer and controller patch uses [SacredBild](https://github.com/kirides/sacred-bild) under GPL v3. See [the patch notes](windows/launcher/SacredBild-PC.md).


## Android on-device preparation

The optional Android preparer contains CPython 3.14.4, LLVM/Clang/LLD 21.1.8 and Android NDK r30 headers and link inputs. The APK includes their notices and the licenses for the supporting libraries in `assets/android-preparer.zip` under `licenses/`. The compiler runs as its own process and its shared libraries are separate files. The [build guide](docs/compilar-android.md) explains how to rebuild this part of the APK.

- [CPython 3.14.4 sources and PSF license](https://www.python.org/downloads/release/python-3144/).
- [LLVM 21.1.8 source and Apache-2.0 with LLVM exceptions](https://github.com/llvm/llvm-project/tree/llvmorg-21.1.8). The ARM64 binaries and supporting libraries come from the [Termux package recipes](https://github.com/termux/termux-packages/tree/master/packages), pinned by archive hash in [device-toolchain.json](android/tools/release/device-toolchain.json).
- Termux library sources include [libffi 3.8.3](https://github.com/libffi/libffi/tree/v3.8.3), [libiconv 1.19.1](https://ftp.gnu.org/pub/gnu/libiconv/), [libxml2 2.15.4](https://gitlab.gnome.org/GNOME/libxml2/-/tree/v2.15.4), [zlib 1.4](https://github.com/madler/zlib/tree/v1.4) and [Zstandard 1.6.0](https://github.com/facebook/zstd/tree/v1.6.0).
- [Android NDK r30](https://developer.android.com/ndk/downloads) and [Android NDK sources](https://android.googlesource.com/platform/ndk/). The preparer bundles only the headers and link-time files necessary for the ARM64 API 26 target.
