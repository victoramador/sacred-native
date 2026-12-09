#pragma once
#include <optional>
#include <string>

namespace sacred {
constexpr int android_control_event = 0x53414352;
constexpr int android_control_bits = 9;
constexpr int android_control_mask = (1 << android_control_bits) - 1;

// Codes below 256 are Windows virtual keys. Keep the touch action codes in sync with TouchActions.java.
enum AndroidControl {
    android_left_click = 256,
    android_right_click,
    android_middle_click,
    android_wheel_up,
    android_wheel_down,
    android_auto_ability = 263,
    android_target_attack,
};

constexpr bool valid_android_control_combination(int action) {
    if (action < 0) return false;
    const int first = action & android_control_mask, second = action >> android_control_bits;
    return first > 0 && second > 0 && first != second &&
           first <= android_middle_click && second <= android_middle_click;
}

enum class AndroidTargetAction { None, Ability, Attack };

enum class AndroidControlPhase {
    Release,
    Press,
    Tap,
    Cancel,
};

struct AndroidStick {
    float x, y;
    bool active;
};

struct MobileInputSettings {
    bool cursor_only;
    std::string bindings; // One BUTTON:ACTION assignment per line.
};

void request_mobile_input_settings(MobileInputSettings settings);
std::optional<MobileInputSettings> take_mobile_input_settings();

AndroidStick android_stick(int index);
AndroidTargetAction take_android_target_action();
void send_touch_stick(int index, float x, float y, bool active);
bool send_touch_control(int action, int phase);
}
