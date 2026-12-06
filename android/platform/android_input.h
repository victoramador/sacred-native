#pragma once

namespace sacred {
constexpr int android_control_event = 0x53414352;

enum class AndroidControl {
    Inventory = 1,
    Ability,
    Healing,
    Concentration,
    Menu,
    ZoomIn,
    ZoomOut,
};
}
