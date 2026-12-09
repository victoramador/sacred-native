cmake_minimum_required(VERSION 3.20)
project(sacred_native_android C CXX)
# SACRED_HOST_IOS builds the same runtime as an iOS/simulator app. Android remains the NDK path.
if(NOT ANDROID AND NOT SACRED_HOST_IOS)
    message(FATAL_ERROR "Configure the Android project with the Android NDK toolchain.")
endif()
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_CXX_STANDARD 17)
set(SACRED_ASSETS "" CACHE PATH "Optional original game directory")
set(SACRED_GENERATED_DIR "${CMAKE_BINARY_DIR}/generated" CACHE PATH "Locally generated game sources")
set(SACRED_QA OFF CACHE BOOL "QA hooks are excluded from this source distribution" FORCE)
set(CMAKE_HAVE_LIBC_PTHREAD TRUE)
find_package(Threads REQUIRED)
option(SACRED_STRICT "Require strict native guest execution" ON)
# Runtime libraries (CPU/x87, process, control, window, HLE) use -O2: the guest thread spends most of its time there
# and generated shards keep the -O1 compile budget.
set(SACRED_RUNTIME_OPT -O2 CACHE STRING "Optimization level of the runtime libraries")
set(SACRED_GENERATED_OPT -O1 CACHE STRING "Optimization level of the generated guest-code shards")
option(SACRED_BUILD_GAME "Link the complete generated game shard set" OFF)
# Distribution: the runtime ships without game code and loads the game module (runtime/modules/game_module.h) that
# the launcher compiles on the player's machine; the build tree also builds that module (libsacred_game) to test it.
option(SACRED_GAME_MODULE "Load the generated game code from a shared library (--game-module)" OFF)
set(SACRED_SERVER_GENERATED_DIR "" CACHE PATH
    "Generated GameServer.exe shards for the optional Android host")
set(CMAKE_C_STANDARD 11)
# Guest faults, thread exits and process exits are C++ exceptions that unwind through generated C frames and
# sacred_drive. That needs unwind tables on every C object under both GCC and clang, so request them explicitly.
add_compile_options("$<$<COMPILE_LANGUAGE:C>:-fexceptions>")
file(GLOB SOFTFLOAT_SOURCES CONFIGURE_DEPENDS
    third_party/bochs/softfloat3e/*.cc
    third_party/bochs/softfloat3e/8086-SSE/*.cc
    third_party/bochs/fpu/*.cc)
# Shared on purpose: Bochs numerics are LGPL-2.1+, and a separate shared object lets users relink/replace them (LGPL
# section 6).
# iOS apps load one signed binary. Android keeps the LGPL shared object so it can be replaced.
if(SACRED_HOST_IOS)
    add_library(sacred_softfloat STATIC ${SOFTFLOAT_SOURCES})
else()
    add_library(sacred_softfloat SHARED ${SOFTFLOAT_SOURCES})
endif()
target_include_directories(sacred_softfloat PUBLIC third_party/bochs
    third_party/bochs/softfloat3e/include)
target_compile_options(sacred_softfloat PRIVATE -include config.h)
add_library(sacred_cpu STATIC runtime/cpu/x87_arithmetic.cpp
    runtime/cpu/x87_transcendental.cpp runtime/cpu/x87_state.cpp runtime/cpu/simd.cpp)
target_include_directories(sacred_cpu PUBLIC third_party/recomp-kit/runtime)
target_link_libraries(sacred_cpu PUBLIC sacred_softfloat)
target_compile_options(sacred_cpu PRIVATE -Wall -Wextra -Werror)
foreach(target sacred_cpu sacred_softfloat)
    set_target_properties(${target} PROPERTIES POSITION_INDEPENDENT_CODE ON)
    target_compile_options(${target} PRIVATE ${SACRED_RUNTIME_OPT} -g1 -fno-fast-math -ffp-contract=off)
endforeach()
add_library(sacred_process STATIC platform/guest_arena.cpp platform/digest.cpp
    runtime/process/memory.cpp runtime/process/loader.cpp)
target_include_directories(sacred_process PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_options(sacred_process PRIVATE -Wall -Wextra -Werror ${SACRED_RUNTIME_OPT} -g1)
add_library(sacred_control STATIC runtime/process/control.cpp
    runtime/process/boundary.c third_party/recomp-kit/runtime/seh.cpp)
if(NOT SACRED_GAME_MODULE)
    # The Sacred.exe stand-ins call generated code: with a game module they are compiled into it.
    target_sources(sacred_control PRIVATE runtime/sacred/native.c)
endif()
# The runtime arms neither a memory watch nor surface dirty tracking (x86.h recomp_watch, recomp_dirty): guest
# stores carry no check for them. The host MMU checks the generated code's guest accesses (x86.h RECOMP_MMU_GUEST,
# the fault handler in control.cpp).
target_compile_definitions(sacred_control PUBLIC SACRED_DRIVER_CHECKPOINTS=1 RECOMP_NO_STORE_HOOKS=1 RECOMP_MMU_GUEST=1)
target_link_libraries(sacred_control PUBLIC sacred_process sacred_cpu Threads::Threads)
target_compile_options(sacred_control PRIVATE -Wall -Wextra -Werror ${SACRED_RUNTIME_OPT} -g1)
# Native stand-ins for the hottest granny.dll functions, under the floating-point contract of the generated code.
add_library(sacred_granny STATIC runtime/granny/native.c runtime/granny/install.cpp runtime/granny/threads.cpp)
target_link_libraries(sacred_granny PUBLIC sacred_control)
target_compile_options(sacred_granny PRIVATE -Wall -Wextra -Werror ${SACRED_RUNTIME_OPT} -g1
    -fno-fast-math -ffp-contract=off)
set(SACRED_ANDROID_DEPS "" CACHE PATH "Directory containing the pinned SDL2 and FreeType sources")
set(SACRED_ANDROID_SDL_LIBRARY "" CACHE FILEPATH "SDL2 shared library compiled with SDL-Android.mk")
set(FT_DISABLE_BZIP2 ON CACHE BOOL "" FORCE)
set(FT_DISABLE_PNG ON CACHE BOOL "" FORCE)
set(FT_DISABLE_HARFBUZZ ON CACHE BOOL "" FORCE)
set(FT_DISABLE_BROTLI ON CACHE BOOL "" FORCE)
add_subdirectory("${SACRED_ANDROID_DEPS}/freetype-2.13.3" android-freetype EXCLUDE_FROM_ALL)
if(SACRED_HOST_IOS)
    # SDL2::SDL2-static is created by ios/CMakeLists.txt before this directory.
    set(SACRED_VIDEO_LIBRARIES SDL2::SDL2-static)
else()
    add_library(sacred_android_sdl SHARED IMPORTED)
    set_target_properties(sacred_android_sdl PROPERTIES
        IMPORTED_LOCATION "${SACRED_ANDROID_SDL_LIBRARY}"
        INTERFACE_INCLUDE_DIRECTORIES "${SACRED_ANDROID_DEPS}/SDL2-2.32.10/include")
    set(SACRED_VIDEO_LIBRARIES sacred_android_sdl GLESv3)
endif()
set(SACRED_FONT_LIBRARY freetype)

add_library(sacred_movie STATIC platform/movie_decoder_none.cpp)
target_include_directories(sacred_movie PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_options(sacred_movie PRIVATE -Wall -Wextra -Werror -O1 -g1)
add_library(sacred_window STATIC platform/window_host.cpp platform/renderer_gl.cpp platform/font.cpp
    platform/font_match.cpp
    platform/fvf.cpp platform/app_icon.cpp)
target_include_directories(sacred_window PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(sacred_window PUBLIC ${SACRED_VIDEO_LIBRARIES} PRIVATE ${SACRED_FONT_LIBRARY})
target_compile_definitions(sacred_window PUBLIC SACRED_MOBILE_INPUT=1)
if(SACRED_HOST_IOS)
    target_compile_definitions(sacred_window PUBLIC SACRED_GLES=1)
    target_compile_options(sacred_window PRIVATE -Wno-deprecated-declarations)
    target_link_libraries(sacred_window PUBLIC "-framework OpenGLES")
endif()
target_sources(sacred_window PRIVATE platform/display_safe_area.cpp)
target_compile_options(sacred_window PRIVATE -Wall -Wextra -Werror ${SACRED_RUNTIME_OPT} -g1)
add_library(sacred_startup STATIC platform/system_info.cpp platform/calendar.cpp platform/file_metadata.cpp
    runtime/win32/startup.cpp runtime/win32/threads.cpp runtime/win32/strings.cpp runtime/win32/locale.cpp
    runtime/win32/system.cpp runtime/win32/input.cpp runtime/win32/virtual.cpp runtime/win32/menu.cpp
    runtime/win32/gdi.cpp runtime/win32/crt.cpp runtime/win32/registry.cpp runtime/win32/winsock.cpp
    platform/net_socket.cpp
    runtime/ddraw/ddraw.cpp runtime/ddraw/device.cpp runtime/ddraw/surfaces.cpp runtime/ddraw/surface_pixels.cpp
    runtime/ddraw/texture_pack.cpp runtime/ddraw/texture_pak.cpp runtime/ddraw/texture_upscale.cpp
    runtime/ddraw/menu_backdrops.cpp runtime/ddraw/ground_mesh.cpp runtime/ddraw/gpu_skin.cpp
    runtime/ddraw/vertices.cpp runtime/ole/com.cpp runtime/ole/movie_playback.cpp runtime/miles/miles.cpp
    runtime/miles/mixer.cpp runtime/miles/wav.cpp
    platform/xml_native.cpp runtime/xml/xml.cpp)
target_include_directories(sacred_startup SYSTEM PRIVATE third_party/minimp3 third_party/dr_libs)
target_link_libraries(sacred_startup PUBLIC sacred_window sacred_movie)
target_link_libraries(sacred_startup PUBLIC sacred_control)
target_sources(sacred_startup PRIVATE runtime/ddraw/android_hud.cpp)
target_compile_options(sacred_startup PRIVATE -Wall -Wextra -Werror ${SACRED_RUNTIME_OPT} -g1)

if(SACRED_BUILD_GAME)
    if(NOT SACRED_STRICT)
        message(FATAL_ERROR "The game requires SACRED_STRICT=ON")
    endif()
    if(NOT EXISTS "${SACRED_GENERATED_DIR}/sources.cmake" AND NOT SACRED_GAME_MODULE)
        message(FATAL_ERROR "Generated game shards are missing in ${SACRED_GENERATED_DIR}. "
            "Generate local modules using the Android build guide.")
    endif()
    if(EXISTS "${SACRED_GENERATED_DIR}/sources.cmake")
        include("${SACRED_GENERATED_DIR}/sources.cmake")
    endif()
    if(SACRED_GAME_MODULE AND NOT SACRED_GENERATED)
        # The runtime alone (distribution): no game files on this machine, the launcher builds the module later.
        message(STATUS "No generated shards: building the runtime without a game module")
    elseif(SACRED_GAME_MODULE)
        # Position independent with only the module entry exported. Desktop resolves helpers from its executable.
        # Android links explicitly to libmain.so, which SDL can load as a local library in the app's namespace.
        add_library(sacred_generated MODULE ${SACRED_GENERATED} runtime/sacred/native.c)
        set_target_properties(sacred_generated PROPERTIES OUTPUT_NAME sacred_game C_VISIBILITY_PRESET hidden
            POSITION_INDEPENDENT_CODE ON)
        target_include_directories(sacred_generated PRIVATE
            $<TARGET_PROPERTY:sacred_control,INTERFACE_INCLUDE_DIRECTORIES>)
        target_compile_definitions(sacred_generated PRIVATE
            $<TARGET_PROPERTY:sacred_control,INTERFACE_COMPILE_DEFINITIONS>)
        if(APPLE)
            target_link_options(sacred_generated PRIVATE -undefined dynamic_lookup)
        endif()
    else()
        add_library(sacred_generated STATIC ${SACRED_GENERATED})
        target_link_libraries(sacred_generated PUBLIC sacred_control)
    endif()
    if(TARGET sacred_generated)
        target_compile_options(sacred_generated PRIVATE ${SACRED_GENERATED_OPT} -g1 -fno-fast-math -ffp-contract=off)
        if(ANDROID)
            target_compile_options(sacred_generated PRIVATE -g0)
        endif()
    endif()
    # The AArch64 machine outliner turned the region functions (external since the direct calls) into hundreds of
    # thousands of shared fragments, a branch-and-link pair on most memory accesses: +40% game-thread time.
    if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
        include(CheckCCompilerFlag)
        check_c_compiler_flag(-mno-outline SACRED_HAS_NO_OUTLINE)
    endif()
    if(SACRED_HAS_NO_OUTLINE AND TARGET sacred_generated)
        target_compile_options(sacred_generated PRIVATE -mno-outline)
    endif()
    set(sacred_native_sources runtime/modules/main.cpp runtime/modules/profiler.cpp runtime/modules/machine.cpp
        runtime/modules/resolution.cpp runtime/modules/auto_pickup.cpp runtime/modules/town_portal.cpp
        runtime/modules/region_kills.cpp
        runtime/modules/gamepad_play.cpp
        runtime/modules/gamepad_ui.cpp
        runtime/modules/game_module.cpp platform/android_input.cpp runtime/modules/tap_attack.cpp)
    if(ANDROID)
        add_library(sacred-native SHARED ${sacred_native_sources})
        set_target_properties(sacred-native PROPERTIES OUTPUT_NAME main)
        target_link_libraries(sacred-native PRIVATE log)
    else()
        add_executable(sacred-native ${sacred_native_sources})
    endif()
    if(SACRED_GAME_MODULE)
        # Every helper the generated code may call must be in the executable and visible to the module.
        target_compile_definitions(sacred-native PRIVATE SACRED_GAME_MODULE_DYNAMIC=1)
        set_target_properties(sacred-native PROPERTIES ENABLE_EXPORTS ON)
        target_link_libraries(sacred-native PRIVATE
            "$<LINK_LIBRARY:WHOLE_ARCHIVE,sacred_control,sacred_cpu,sacred_process>"
            sacred_startup sacred_granny ${CMAKE_DL_LIBS})
        if(ANDROID AND TARGET sacred_generated)
            target_link_libraries(sacred_generated PRIVATE sacred-native m)
            target_link_options(sacred_generated PRIVATE "LINKER:--no-undefined")
        elseif(TARGET sacred_generated)
            add_dependencies(sacred-native sacred_generated)
        endif()
    else()
        target_link_libraries(sacred-native PRIVATE sacred_generated sacred_startup sacred_granny)
    endif()
    target_compile_options(sacred-native PRIVATE -Wall -Wextra -Werror -O1 -g1)
    if(SACRED_HOST_IOS)
        set_source_files_properties("${SACRED_IOS_MOBILE_CATALOG}" PROPERTIES
            GENERATED TRUE MACOSX_PACKAGE_LOCATION Resources)
        set_source_files_properties(${SACRED_IOS_LAUNCHER_FONTS} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
        set_source_files_properties("${SACRED_IOS_EMBLEM}" "${SACRED_IOS_ICON_CATALOG}"
            PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
        target_sources(sacred-native PRIVATE "${SACRED_IOS_IMPORT}" "${SACRED_IOS_MOBILE_UI}" "${SACRED_IOS_LAUNCHER_THEME}"
            "${SACRED_IOS_PRIVATE_GAME}" "${SACRED_IOS_GAME_INVITATION}" "${SACRED_IOS_PROFILE_IMPORT}" "${SACRED_IOS_TEXTURE_PACK}"
            "${SACRED_IOS_PROXIMITY_VOICE}" "${SACRED_IOS_DRIVE_SAVE}" "${SACRED_IOS_DRIVE_AUTH}"
            "${SACRED_IOS_MOBILE_CATALOG}" ${SACRED_IOS_LAUNCHER_FONTS} "${SACRED_IOS_ICON_CATALOG}" "${SACRED_IOS_EMBLEM}")
        add_dependencies(sacred-native sacred_mobile_catalog sacred_ios_icon)
        # A privately built game module resolves these helpers via dyld after the app has launched.
        target_link_options(sacred-native PRIVATE "LINKER:-export_dynamic")
        set_target_properties(sacred-native PROPERTIES
            OBJCXX_STANDARD 17
            OBJCXX_STANDARD_REQUIRED YES
            MACOSX_BUNDLE TRUE
            OUTPUT_NAME "SacredNative"
            MACOSX_BUNDLE_INFO_PLIST "${SACRED_IOS_PLIST}"
            XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "dev.sacredgold.ios"
            XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME "AppIcon"
            XCODE_ATTRIBUTE_CLANG_ENABLE_OBJC_ARC "YES"
            XCODE_ATTRIBUTE_DEAD_CODE_STRIPPING "NO"
            XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED "NO"
            XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY ""
            XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2")
        target_compile_definitions(sacred-native PRIVATE SACRED_GLES=1)
        target_include_directories(sacred-native PRIVATE "${SACRED_ANDROID_DEPS}/SDL2-2.32.10/src/video/uikit")
        if(SACRED_IOS_ENTITLEMENTS)
            set_target_properties(sacred-native PROPERTIES XCODE_ATTRIBUTE_CODE_SIGN_ENTITLEMENTS "${SACRED_IOS_ENTITLEMENTS}")
        endif()
        target_compile_options(sacred-native PRIVATE -Wno-deprecated-declarations)
        target_link_libraries(sacred-native PRIVATE
            SDL2::SDL2main
            MINIZIP::minizip
            z
            "-framework UIKit"
            "-framework Foundation"
            "-framework AuthenticationServices"
            "-framework Security"
            "-framework UniformTypeIdentifiers"
            "-framework QuartzCore"
            "-framework OpenGLES"
            "-framework CoreGraphics"
            "-framework CoreText"
            "-framework AudioToolbox"
            "-framework AVFoundation"
            "-framework GameController"
            "-framework Metal"
            "-framework CoreMotion")
    endif()
endif()

# Android runs the dedicated server in a separate process with its own guest executable and memory.
if(ANDROID AND (SACRED_SERVER_GENERATED_DIR OR (SACRED_BUILD_GAME AND SACRED_GAME_MODULE)))
    add_library(sacred_server SHARED runtime/modules/android_server.cpp runtime/modules/android_server_window.cpp
        runtime/modules/machine.cpp)
    if(SACRED_GAME_MODULE)
        target_sources(sacred_server PRIVATE runtime/modules/game_module.cpp)
        target_compile_definitions(sacred_server PRIVATE SACRED_GAME_MODULE_DYNAMIC=1)
        target_link_libraries(sacred_server PRIVATE
            "$<LINK_LIBRARY:WHOLE_ARCHIVE,sacred_control,sacred_cpu,sacred_process>"
            sacred_startup log ${CMAKE_DL_LIBS})
    else()
        target_link_libraries(sacred_server PRIVATE sacred_server_generated sacred_startup log)
    endif()
    target_compile_options(sacred_server PRIVATE -Wall -Wextra -Werror -O1 -g1)

    if(SACRED_SERVER_GENERATED_DIR)
        include("${SACRED_SERVER_GENERATED_DIR}/sources.cmake")
        if(SACRED_GAME_MODULE)
            add_library(sacred_server_generated MODULE ${SACRED_GENERATED})
            set_target_properties(sacred_server_generated PROPERTIES OUTPUT_NAME sacred_server_game C_VISIBILITY_PRESET hidden)
            target_include_directories(sacred_server_generated PRIVATE
                $<TARGET_PROPERTY:sacred_control,INTERFACE_INCLUDE_DIRECTORIES>)
            target_compile_definitions(sacred_server_generated PRIVATE
                $<TARGET_PROPERTY:sacred_control,INTERFACE_COMPILE_DEFINITIONS>)
            target_link_libraries(sacred_server_generated PRIVATE sacred_server m)
            target_link_options(sacred_server_generated PRIVATE "LINKER:--no-undefined")
        else()
            add_library(sacred_server_generated STATIC ${SACRED_GENERATED})
            target_link_libraries(sacred_server_generated PUBLIC sacred_control)
        endif()
        target_compile_options(sacred_server_generated PRIVATE
            ${SACRED_GENERATED_OPT} -g0 -fno-fast-math -ffp-contract=off)
        if(SACRED_HAS_NO_OUTLINE)
            target_compile_options(sacred_server_generated PRIVATE -mno-outline)
        endif()
    endif()
endif()
