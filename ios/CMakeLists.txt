cmake_minimum_required(VERSION 3.22)
project(SacredNativeIOS LANGUAGES C CXX OBJC OBJCXX)

if(NOT CMAKE_SYSTEM_NAME STREQUAL "iOS")
    message(FATAL_ERROR "Configure with -DCMAKE_SYSTEM_NAME=iOS and an iphonesimulator or iphoneos SDK.")
endif()

set(CMAKE_OSX_DEPLOYMENT_TARGET "15.0" CACHE STRING "" FORCE)
# Apple clang warns that OpenGL ES is deprecated. The runtime still uses it, and -Werror must not stop the simulator build.
foreach(lang C CXX OBJC OBJCXX)
    set(CMAKE_${lang}_FLAGS "${CMAKE_${lang}_FLAGS} -Wno-deprecated-declarations")
endforeach()
add_compile_options(-Wno-deprecated-declarations)
# Xcode enables this warning for the shared Win32 runtime, unlike the Android build.
# Keep the diagnostics visible without making them fatal for the iOS build.
add_compile_options(-Wno-error=shorten-64-to-32)
set(CMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED "NO")
set(CMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED "NO")
set(CMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY "")

set(SACRED_DEPS_DIR "" CACHE PATH "Directory that contains SDL2-2.32.10 and freetype-2.13.3")
if(NOT SACRED_DEPS_DIR)
    message(FATAL_ERROR "Set SACRED_DEPS_DIR to the directory that contains SDL2-2.32.10 and freetype-2.13.3.")
endif()

set(SDL_SHARED OFF CACHE BOOL "" FORCE)
set(SDL_STATIC ON CACHE BOOL "" FORCE)
set(SDL_TEST OFF CACHE BOOL "" FORCE)
set(SDL_TESTS OFF CACHE BOOL "" FORCE)
add_subdirectory("${SACRED_DEPS_DIR}/SDL2-2.32.10" sdl2 EXCLUDE_FROM_ALL)

set(SACRED_HOST_IOS ON)
set(SACRED_BUILD_GAME ON CACHE BOOL "" FORCE)
set(SACRED_GAME_MODULE ON CACHE BOOL "" FORCE)
set(SACRED_ANDROID_DEPS "${SACRED_DEPS_DIR}" CACHE PATH "" FORCE)
set(SACRED_IOS_GOOGLE_CLIENT_ID "$ENV{SACRED_IOS_GOOGLE_CLIENT_ID}" CACHE STRING "Public Google OAuth client ID for dev.sacredgold.ios")
if(NOT SACRED_IOS_GOOGLE_CLIENT_ID AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/../build/drive-config/ios-client-id.txt")
    file(READ "${CMAKE_CURRENT_SOURCE_DIR}/../build/drive-config/ios-client-id.txt" SACRED_IOS_GOOGLE_CLIENT_ID)
    string(STRIP "${SACRED_IOS_GOOGLE_CLIENT_ID}" SACRED_IOS_GOOGLE_CLIENT_ID)
endif()
option(SACRED_IOS_ASSOCIATED_DOMAINS "Attach the invitation entitlement to an iPhone build signed by its maintainer" OFF)
if(SACRED_IOS_ASSOCIATED_DOMAINS)
    set(SACRED_IOS_ENTITLEMENTS "${CMAKE_CURRENT_SOURCE_DIR}/SacredNative.entitlements")
endif()
if(NOT SACRED_IOS_GOOGLE_CLIENT_ID MATCHES "^[a-zA-Z0-9_-]+\\.apps\\.googleusercontent\\.com$")
    message(FATAL_ERROR "Google Drive is required. Set SACRED_IOS_GOOGLE_CLIENT_ID to the iOS OAuth client ID from the shared Google project.")
endif()
string(REGEX REPLACE "\\.apps\\.googleusercontent\\.com$" "" SACRED_IOS_GOOGLE_CLIENT_SUFFIX "${SACRED_IOS_GOOGLE_CLIENT_ID}")
set(SACRED_IOS_GOOGLE_PLIST "<key>SacredGoogleClientID</key><string>${SACRED_IOS_GOOGLE_CLIENT_ID}</string>")
set(SACRED_IOS_GOOGLE_URL_TYPE "<dict><key>CFBundleURLSchemes</key><array>\n\
    <string>com.googleusercontent.apps.${SACRED_IOS_GOOGLE_CLIENT_SUFFIX}</string></array></dict>")
set(SACRED_IOS_PLIST "${CMAKE_CURRENT_BINARY_DIR}/Info.plist")
configure_file("${CMAKE_CURRENT_SOURCE_DIR}/Info.plist" "${SACRED_IOS_PLIST}" @ONLY)
set(SACRED_IOS_IMPORT "${CMAKE_CURRENT_SOURCE_DIR}/import_game.mm")
set(SACRED_IOS_MOBILE_UI "${CMAKE_CURRENT_SOURCE_DIR}/mobile_ui.mm")
set(SACRED_IOS_LAUNCHER_THEME "${CMAKE_CURRENT_SOURCE_DIR}/launcher_theme.mm")
set(SACRED_IOS_EMBLEM "${CMAKE_CURRENT_SOURCE_DIR}/../assets/sacred-native-256.png")
set(SACRED_IOS_ICON_CATALOG "${CMAKE_CURRENT_BINARY_DIR}/SacredIcons.xcassets")
set(SACRED_IOS_ICON_SET "${SACRED_IOS_ICON_CATALOG}/AppIcon.appiconset")
file(MAKE_DIRECTORY "${SACRED_IOS_ICON_SET}")
file(WRITE "${SACRED_IOS_ICON_CATALOG}/Contents.json" [=[{"info":{"author":"xcode","version":1}}]=])
file(WRITE "${SACRED_IOS_ICON_SET}/Contents.json"
    [=[{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}]=])
add_custom_command(OUTPUT "${SACRED_IOS_ICON_SET}/AppIcon.png"
    COMMAND xcrun --sdk macosx swift "${CMAKE_CURRENT_SOURCE_DIR}/build_app_icon.swift"
        "${SACRED_IOS_EMBLEM}" "${SACRED_IOS_ICON_SET}/AppIcon.png"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/build_app_icon.swift" "${SACRED_IOS_EMBLEM}"
    VERBATIM)
add_custom_target(sacred_ios_icon DEPENDS "${SACRED_IOS_ICON_SET}/AppIcon.png")
set(SACRED_IOS_LAUNCHER_FONTS
    "${CMAKE_CURRENT_SOURCE_DIR}/launcher_fonts/NotoSerif-Regular.ttf"
    "${CMAKE_CURRENT_SOURCE_DIR}/launcher_fonts/NotoSerif-Bold.ttf"
    "${CMAKE_CURRENT_SOURCE_DIR}/launcher_fonts/NotoSerif-NOTICE.txt"
    "${CMAKE_CURRENT_SOURCE_DIR}/launcher_fonts/RobotoStatic-Regular.ttf"
    "${CMAKE_CURRENT_SOURCE_DIR}/launcher_fonts/Roboto-NOTICE.txt")
set(SACRED_IOS_PRIVATE_GAME "${CMAKE_CURRENT_SOURCE_DIR}/private_game.mm")
set(SACRED_IOS_GAME_INVITATION "${CMAKE_CURRENT_SOURCE_DIR}/game_invitation.mm")
set(SACRED_IOS_PROFILE_IMPORT "${CMAKE_CURRENT_SOURCE_DIR}/profile_import.mm")
set(SACRED_IOS_TEXTURE_PACK "${CMAKE_CURRENT_SOURCE_DIR}/texture_pack.mm")
set(SACRED_IOS_PROXIMITY_VOICE "${CMAKE_CURRENT_SOURCE_DIR}/proximity_voice.mm")
set(SACRED_IOS_DRIVE_SAVE "${CMAKE_CURRENT_SOURCE_DIR}/drive_save.mm")
set(SACRED_IOS_DRIVE_AUTH "${CMAKE_CURRENT_SOURCE_DIR}/drive_auth.mm")
include(FetchContent)
foreach(feature COMPAT BZIP2 LZMA PPMD ZSTD LIBCOMP FETCH_LIBS PKCRYPT WZAES OPENSSL LIBBSD ICONV)
    set(MZ_${feature} OFF CACHE BOOL "" FORCE)
endforeach()
set(MZ_ZLIB_FLAVOR zlib CACHE STRING "" FORCE)
FetchContent_Declare(sacred_minizip
    URL https://codeload.github.com/zlib-ng/minizip-ng/tar.gz/refs/tags/4.2.2
    URL_HASH SHA256=71af7b9799856d8b03619df3949e9c1be9703f8de0795af71399ba283cb27aac)
FetchContent_MakeAvailable(sacred_minizip)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
file(GLOB SACRED_ANDROID_STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/res/values*/strings.xml")
set(SACRED_IOS_MOBILE_CATALOG "${CMAKE_CURRENT_BINARY_DIR}/MobileCatalog.json")
add_custom_command(OUTPUT "${SACRED_IOS_MOBILE_CATALOG}"
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/generate_mobile_catalog.py" "${SACRED_IOS_MOBILE_CATALOG}"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/generate_mobile_catalog.py" ${SACRED_ANDROID_STRINGS}
        "${CMAKE_CURRENT_SOURCE_DIR}/launcher_strings.json"
        "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/dev/sacredgold/android/AppSettings.java"
        "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/dev/sacredgold/android/TouchControls.java"
        "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/dev/sacredgold/android/PadBindings.java"
        "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/dev/sacredgold/android/LauncherSettings.java"
        "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/dev/sacredgold/android/SacredArt.java"
        "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/dev/sacredgold/android/SacredMenu.java"
    VERBATIM)
add_custom_target(sacred_mobile_catalog DEPENDS "${SACRED_IOS_MOBILE_CATALOG}")
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../android" sacred-runtime)
