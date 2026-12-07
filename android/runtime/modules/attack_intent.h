#pragma once
#include <cstdint>

namespace sacred {
inline bool attacking_character(uint32_t action_state, uint32_t target, uint32_t selected,
                                uint32_t hero, uint32_t mount) {
    if (!target || (target != hero && target != mount)) return false;
    const unsigned action = action_state & 0xffff, phase = action_state >> 16;
    // Ranged arts can store a ground coordinate in the target field, so require a matching selected object.
    return (action == 3 && phase == 1) || (action == 5 && phase <= 1 && selected == target);
}
}
