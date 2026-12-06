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
