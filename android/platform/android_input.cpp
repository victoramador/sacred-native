#include "android_input.h"

#include <SDL.h>
#ifdef __ANDROID__
#include <jni.h>
#endif
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>

namespace {
constexpr uint64_t active_bit = uint64_t{1} << 32;
std::atomic<uint64_t> sticks[2]{};
std::atomic<uint64_t> target_request{};
constexpr int target_action_bits = 2;
constexpr uint64_t target_action_mask = (1 << target_action_bits) - 1;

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

sacred::AndroidTargetAction sacred::take_android_target_action() {
    const uint64_t requested = target_request.exchange(0, std::memory_order_relaxed);
    if (!requested || monotonic_ns() - int64_t(requested >> target_action_bits) > 350'000'000) {
        return AndroidTargetAction::None;
    }
    return AndroidTargetAction(requested & target_action_mask);
}

void sacred::send_touch_stick(int index, float x, float y, bool active) {
    if (index < 0 || index >= 2) return;
    uint64_t value = 0;
    if (active && std::isfinite(x) && std::isfinite(y)) {
        value = active_bit | (uint64_t(pack_axis(y)) << 16) | pack_axis(x);
    }
    sticks[index].store(value, std::memory_order_relaxed);
}

bool sacred::send_touch_control(int action, int phase) {
    if (action == sacred::android_auto_ability || action == sacred::android_target_attack) {
        const auto kind = action == sacred::android_auto_ability ? sacred::AndroidTargetAction::Ability
                                                                 : sacred::AndroidTargetAction::Attack;
        const auto edge = sacred::AndroidControlPhase(phase);
        if (edge == sacred::AndroidControlPhase::Press || edge == sacred::AndroidControlPhase::Tap) {
            if (!(SDL_WasInit(SDL_INIT_EVENTS) & SDL_INIT_EVENTS)) return false;
            target_request.store((uint64_t(monotonic_ns()) << target_action_bits) | uint64_t(kind), std::memory_order_relaxed);
        } else if (edge == sacred::AndroidControlPhase::Cancel) {
            uint64_t requested = target_request.load(std::memory_order_relaxed);
            while ((requested & target_action_mask) == uint64_t(kind) &&
                   !target_request.compare_exchange_weak(requested, 0, std::memory_order_relaxed)) {}
        }
        return true;
    }
    const int first = action & sacred::android_control_mask;
    const int second = action >> sacred::android_control_bits;
    const bool valid = first > 0 && (second == 0 ? first <= sacred::android_wheel_down
        : second > 0 && first != second && first <= sacred::android_middle_click && second <= sacred::android_middle_click);
    if (!valid ||
        phase < int(sacred::AndroidControlPhase::Release) || phase > int(sacred::AndroidControlPhase::Cancel) ||
        !(SDL_WasInit(SDL_INIT_EVENTS) & SDL_INIT_EVENTS)) {
        return false;
    }

    SDL_Event event{};
    event.type = SDL_USEREVENT;
    event.user.code = sacred::android_control_event;
    event.user.windowID = Uint32(action * 4 + phase);
    return SDL_PushEvent(&event) == 1;
}

#ifdef __ANDROID__
extern "C" JNIEXPORT void JNICALL
Java_dev_sacredgold_android_GameActivity_sendStick(JNIEnv*, jclass, jint index, jfloat x, jfloat y, jboolean active) {
    sacred::send_touch_stick(index, x, y, active == JNI_TRUE);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_sacredgold_android_GameActivity_sendControl(JNIEnv*, jclass, jint action, jint phase) {
    return sacred::send_touch_control(action, phase) ? JNI_TRUE : JNI_FALSE;
}
#endif
