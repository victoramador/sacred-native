#pragma once
#include <cstddef>
#include <cstdint>

namespace sacred {
class Control;
class Memory;
struct RenderState;

struct AndroidHud {
    float center, bottom;
    float half_width = 285.0f;
    float scale = 2.0f;
    float offset_x = 0, offset_y = 0;
    bool whole_window = false;
    bool contains(float x, float y, bool scaled) const;
    float screen_x(float x) const;
    float screen_y(float y) const;
    void scale_vertices(uint8_t* vertices, size_t stride, uint32_t count) const;
    void scale_projection(RenderState& state) const;
};

// 0 follows the 768-row reference, -1 keeps the original guest sizes, positive is a percentage of the reference.
void bind_android_hud(Control& control, int width, int height, int ui_scale_percent = 0);
int sample_android_ui_mode(const Memory& memory, bool reference_layout);
int current_mobile_ui_mode();
void android_ui_window_point(const Memory& memory, uint32_t window, float& x, float& y);
const AndroidHud* active_android_hud();
}
