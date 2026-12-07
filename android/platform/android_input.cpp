#include "android_input.h"

#include <SDL.h>
#include <jni.h>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>

namespace {
constexpr uint64_t active_bit = uint64_t{1} << 32;
std::atomic<uint64_t> sticks[2]{};
std::atomic<int64_t> ability_request{};

int64_t monotonic_ns() {
    return std::chrono::duration_cast<std::chrono::nanoseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

uint16_t pack_axis(float value) {
    return uint16_t(int16_t(std::lround(32767 * std::clamp(value, -1.0f, 1.0f))));
}

float unpack_axis(uint64_t value) {
    return float(int16_t(uint16_t(value))) / 32767.0f;
}
}

sacred::AndroidStick sacred::android_stick(int index) {
    uint64_t value = sticks[index].load(std::memory_order_relaxed);
    return {unpack_axis(value), unpack_axis(value >> 16), bool(value & active_bit)};
}

bool sacred::take_android_ability() {
    const int64_t requested = ability_request.exchange(0, std::memory_order_relaxed);
    return requested && monotonic_ns() - requested <= 350'000'000;
}

extern "C" JNIEXPORT void JNICALL
Java_dev_sacredgold_android_GameActivity_sendStick(JNIEnv*, jclass, jint index, jfloat x, jfloat y,
                                                  jboolean active) {
    if (index < 0 || index >= 2) return;
    uint64_t value = 0;
    if (active && std::isfinite(x) && std::isfinite(y)) {
        value = active_bit | (uint64_t(pack_axis(y)) << 16) | pack_axis(x);
    }
    sticks[index].store(value, std::memory_order_relaxed);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_sacredgold_android_GameActivity_sendControl(JNIEnv*, jclass, jint action, jint phase) {
    if (action == sacred::android_auto_ability) {
        const auto edge = sacred::AndroidControlPhase(phase);
        if (edge == sacred::AndroidControlPhase::Press || edge == sacred::AndroidControlPhase::Tap) {
            if (!(SDL_WasInit(SDL_INIT_EVENTS) & SDL_INIT_EVENTS)) return JNI_FALSE;
            ability_request.store(monotonic_ns(), std::memory_order_relaxed);
        } else if (edge == sacred::AndroidControlPhase::Cancel) {
            ability_request.store(0, std::memory_order_relaxed);
        }
        return JNI_TRUE;
    }
    if (action <= 0 || action > sacred::android_wheel_down ||
        phase < int(sacred::AndroidControlPhase::Release) || phase > int(sacred::AndroidControlPhase::Cancel) ||
        !(SDL_WasInit(SDL_INIT_EVENTS) & SDL_INIT_EVENTS)) {
        return JNI_FALSE;
    }

    SDL_Event event{};
    event.type = SDL_USEREVENT;
    event.user.code = sacred::android_control_event;
    event.user.windowID = Uint32(action * 4 + phase);
    return SDL_PushEvent(&event) == 1 ? JNI_TRUE : JNI_FALSE;
}
