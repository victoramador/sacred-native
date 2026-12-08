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
set(SACRED_IOS_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist")
set(SACRED_IOS_IMPORT "${CMAKE_CURRENT_SOURCE_DIR}/import_game.mm")
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../android" sacred-runtime)
