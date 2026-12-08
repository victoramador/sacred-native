#include "android_hud.h"
#include "../process/control.h"
#include "../../platform/renderer.h"
#ifdef __ANDROID__
#include <android/log.h>
#include <jni.h>
#else
#define ANDROID_LOG_WARN 5
#define ANDROID_LOG_INFO 4
#define __android_log_print(priority, tag, ...) ((void)0)
#endif
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <optional>
#include <utility>

namespace sacred {
namespace {
constexpr uint32_t taskbar_vtable = 0x00896ac0;
constexpr uint32_t event_slot = taskbar_vtable + 0x10;
constexpr uint32_t draw_slot = taskbar_vtable + 0x14;
constexpr uint32_t inside_slot = taskbar_vtable + 0x1c;
constexpr uint32_t mouse_pointer = 0x00cddb5c;
constexpr uint32_t mouse_down_vtable = 0x0089704c;
constexpr uint32_t mouse_up_vtable = 0x00899248;
constexpr uint32_t token = layout::hle_end - 0x20000;
constexpr uint32_t slot_count_offset = 0x15c;
constexpr uint32_t ui_manager_cell = 0x017eebbc, ui_flags = 0x08, ui_windows_created = 0x08;
constexpr uint32_t scred1_ui_manager_cell = 0x017edb3c;
constexpr uint32_t ui_in_game = 0x04, ui_menus_or_cinematic = 0x11;
constexpr uint32_t inventory_window = 0x84, equipment_window = 0x88;
constexpr uint32_t window_flags = 0x10, window_x = 0x24, window_y = 0x28, window_size = 0x2c;
constexpr uint32_t window_visible = 1;
constexpr uint32_t ui_popup_vector = 0x124, ui_busy_window = 0x144;
constexpr uint32_t tooltip_vtable = 0x896b3c, popup_answers = 0x217c, answer_size = 0x14;
constexpr uint32_t scred1_tooltip_vtable = 0x895b3c;
constexpr float screen_margin = 12.0f;
constexpr float taskbar_height = 137.0f, inventory_gap = 4.0f;
constexpr float inventory_reference_bottom = 644.0f, compact_bar_minimum = 0.75f;
thread_local const AndroidHud* drawing = nullptr;
thread_local bool mapped_event = false;
std::atomic<int64_t> inventory_draw_ns{0};
std::atomic<int64_t> ui_mode_sample{0};
#ifdef __ANDROID__
constexpr int64_t ui_sample_freshness = 500'000'000;
#endif

int64_t monotonic_ns() {
    return std::chrono::duration_cast<std::chrono::nanoseconds>(
               std::chrono::steady_clock::now().time_since_epoch())
        .count();
}

constexpr AndroidHud fit_taskbar(AndroidHud hud, unsigned slots, float reference_scale = 1.0f) {
    // At 1024 pixels wide, n slots of 64 pixels with a 2-pixel gap end at x=640+66*(n-1)+64.
    // Both rows are centered in the HD layout. Reserve room for their frames and the screen edge.
    const unsigned count = std::clamp(slots, 1u, 5u);
    hud.half_width = std::max(hud.half_width, 134.0f + 66.0f * count);
    hud.scale = std::min(hud.scale, (hud.center - screen_margin * reference_scale) / hud.half_width);
    return hud;
}

static_assert(fit_taskbar({849, 768}, 1).scale == 2);
static_assert(fit_taskbar({849, 768}, 5).scale < 2);
static_assert(456 * fit_taskbar({849, 768}, 5).scale < 849 - screen_margin);
static_assert(456 * fit_taskbar({512, 768}, 5).scale < 512 - screen_margin);

struct ItemPanel {
    bool visible = false;
    float left = 0, top = 0, width = 0, height = 0;

    bool contains(float x, float y) const {
        return visible && x >= left && x < left + width && y >= top && y < top + height;
    }

    ItemPanel transformed(const AndroidHud& view) const {
        return {visible, view.screen_x(left), view.screen_y(top), width * view.scale, height * view.scale};
    }
};

struct UiSizing {
    float width, height, scale;

    constexpr float dock_scale() const {
        // The entire authored right-hand panel group and a usable taskbar must fit at the same time.
        return std::min({scale, width / 1024.0f,
                         (height - inventory_gap - 1) /
                             (inventory_reference_bottom + compact_bar_minimum * taskbar_height)});
    }

    AndroidHud right_dock(float factor) const {
        AndroidHud view{width, 0};
        view.scale = factor;
        view.whole_window = true;
        return view;
    }
};

UiSizing active_size{0, 0, 1};

static_assert(UiSizing{2880, 2160, 2160.0f / 768}.dock_scale() == 2160.0f / 768);
static_assert(UiSizing{3840, 2160, 1.3f * 2160 / 768}.dock_scale() < 1.3f * 2160 / 768);
static_assert(UiSizing{1024, 768, 1.3f}.dock_scale() == 1);

struct TaskbarLayout {
    AndroidHud hud;
    std::array<ItemPanel, 2> panels{};

    bool accepts_mouse(uint32_t x, uint32_t y) const {
        const float px = float(int32_t(x)), py = float(int32_t(y));
        if (hud.scale == 0 || std::any_of(panels.begin(), panels.end(),
                                         [&](const ItemPanel& panel) { return panel.contains(px, py); })) {
            return false;
        }
        // The native hit test still knows the unscaled rectangle. Don't leave an invisible hit area around the bar.
        return hud.scale >= 1 || !hud.contains(px, py, false) || hud.contains(px, py, true);
    }
};

ItemPanel item_panel(const Memory& memory, uint32_t address) {
    if (!memory.readable(address, window_size + 4) || !(memory.load32(address + window_flags) & window_visible)) {
        return {};
    }
    const uint32_t size = memory.load32(address + window_size);
    const int width = int16_t(size & 0xffff), height = int16_t(size >> 16);
    if (width <= 0 || height <= 0 || width > 4096 || height > 4096) {
        return {true};
    }
    return {true, float(int32_t(memory.load32(address + window_x))), float(int32_t(memory.load32(address + window_y))),
            float(width), float(height)};
}

constexpr float inventory_taskbar_scale(float bottom, float panel_bottom, float desired = 1.0f) {
    const float fit = (bottom - panel_bottom - inventory_gap) / taskbar_height;
    // Keep the drop targets usable with the inventory open. Hide the bar only if the panels leave it too little room.
    return fit >= compact_bar_minimum * desired ? std::min(desired, fit) : 0.0f;
}

static_assert(inventory_taskbar_scale(768, 644) > 0.75f && inventory_taskbar_scale(768, 644) < 1.0f);
static_assert(inventory_taskbar_scale(900, 776) == inventory_taskbar_scale(768, 644));
static_assert(inventory_taskbar_scale(1080, 956) == inventory_taskbar_scale(768, 644));
static_assert(inventory_taskbar_scale(768, 740) == 0.0f);

uint32_t ui_manager(const Memory& memory, uint32_t bytes, uint32_t cell = ui_manager_cell) {
    if (!memory.readable(cell, 4)) {
        return 0;
    }
    const uint32_t ui = memory.load32(cell);
    return memory.readable(ui, bytes) ? ui : 0;
}

bool visible_window(const Memory& memory, uint32_t window) {
    return memory.readable(window, window_flags + 4) && (memory.load32(window + window_flags) & window_visible);
}

bool popup_has_answers(const Memory& memory, uint32_t popup, uint32_t vtable = tooltip_vtable) {
    if (!memory.readable(popup, popup_answers + 4 * answer_size) || memory.load32(popup) != vtable) {
        return false;
    }
    for (unsigned index = 0; index < 4; ++index) {
        const uint32_t answer = popup + popup_answers + index * answer_size;
        const uint32_t extent = memory.load32(answer + 0x10);
        if (memory.load32(answer) && int16_t(extent & 0xffff) > 0 && int16_t(extent >> 16) > 0) {
            return true;
        }
    }
    return false;
}

bool dialog_popup(const Memory& memory, uint32_t manager, uint32_t vtable) {
    const uint32_t begin = memory.load32(manager + ui_popup_vector), end = memory.load32(manager + ui_popup_vector + 4);
    if (end <= begin || (end - begin) % 4 || end - begin > 256 * 4 || !memory.readable(begin, end - begin)) {
        return false;
    }
    for (uint32_t slot = begin; slot < end; slot += 4) {
        const uint32_t popup = memory.load32(slot);
        if (visible_window(memory, popup) && popup_has_answers(memory, popup, vtable)) {
            return true;
        }
    }
    return false;
}

int classify_ui(const Memory& memory, bool reference_layout = true) {
    const uint32_t ui = ui_manager(memory, ui_busy_window + 4,
                                   reference_layout ? ui_manager_cell : scred1_ui_manager_cell);
    if (!ui) {
        return 2;
    }
    const uint32_t flags = memory.load32(ui + ui_flags);
    if ((flags & (ui_in_game | ui_windows_created)) != (ui_in_game | ui_windows_created) ||
        (flags & ui_menus_or_cinematic) || visible_window(memory, memory.load32(ui + ui_busy_window))) {
        return 2;
    }
    constexpr uint32_t modal_windows[]{0x94, 0xa8, 0xac, 0xb0, 0xb4, 0xbc, 0xc4, 0xd0};
    for (const uint32_t offset : modal_windows) {
        if (visible_window(memory, memory.load32(ui + offset))) {
            return 2;
        }
    }
    if (!(flags & 0x100) && dialog_popup(memory, ui, reference_layout ? tooltip_vtable : scred1_tooltip_vtable)) {
        return 2;
    }
    return visible_window(memory, memory.load32(ui + inventory_window)) ? 1 : 0;
}

TaskbarLayout taskbar_layout(const AndroidHud& base, const UiSizing& size, const Memory& memory, uint32_t taskbar) {
    const unsigned slots = memory.load32(taskbar + slot_count_offset) & 0xffffu;
    TaskbarLayout result{fit_taskbar(base, slots, size.scale)};
    if (classify_ui(memory) == 2) {
        result.hud.scale = 0;
        return result;
    }
    const uint32_t ui = ui_manager(memory, equipment_window + 4);
    if (!ui || !(memory.load32(ui + ui_flags) & ui_windows_created)) {
        return result;
    }

    // cUI_Manager's inventory and equipment slots are top-level windows with absolute screen coordinates.
    const float compact_scale = size.dock_scale();
    const AndroidHud dock = size.right_dock(compact_scale);
    result.panels = {item_panel(memory, memory.load32(ui + inventory_window)).transformed(dock),
                     item_panel(memory, memory.load32(ui + equipment_window)).transformed(dock)};
    const bool inventory_open = result.panels[0].visible || result.panels[1].visible;
    if (inventory_open) {
        const auto& [inventory, equipment] = result.panels;
        const float panel_bottom = std::max(inventory.top + inventory.height, equipment.top + equipment.height);
        result.hud.scale = std::min(result.hud.scale,
                                    inventory_taskbar_scale(result.hud.bottom, panel_bottom, compact_scale));
    }
    return result;
}

std::pair<uint32_t, uint32_t> input_point(const AndroidHud& hud, uint32_t x, uint32_t y) {
    const float px = float(int32_t(x)), py = float(int32_t(y));
    if (!hud.whole_window && !hud.contains(px, py, true)) {
        return {x, y};
    }

    return {uint32_t(int32_t(std::lround(hud.center + (px - hud.center - hud.offset_x) / hud.scale))),
            uint32_t(int32_t(std::lround(hud.bottom + (py - hud.bottom - hud.offset_y) / hud.scale)))};
}

class ScopedPoint {
public:
    ScopedPoint(Memory& memory, uint32_t address, const AndroidHud& hud)
        : memory_(memory), address_(address) {
        if (!address_) {
            return;
        }

        x_ = memory_.load32(address_);
        y_ = memory_.load32(address_ + 4);
        const auto [x, y] = input_point(hud, x_, y_);
        memory_.store32(address_, x);
        memory_.store32(address_ + 4, y);
    }

    ~ScopedPoint() {
        // A modal can close the world and release its event or mouse object before the host callback unwinds.
        if (address_ && memory_.readable(address_, 8) &&
            (memory_.permissions(address_) & Write) && (memory_.permissions(address_ + 7) & Write)) {
            memory_.store32(address_, x_);
            memory_.store32(address_ + 4, y_);
        }
    }

    ScopedPoint(const ScopedPoint&) = delete;
    ScopedPoint& operator=(const ScopedPoint&) = delete;

private:
    Memory& memory_;
    uint32_t address_, x_ = 0, y_ = 0;
};

uint32_t mouse_position(Memory& memory) {
    const uint32_t mouse = memory.load32(mouse_pointer);
    return memory.readable(mouse, 12) ? mouse + 4 : 0;
}

struct DrawingScope {
    const AndroidHud* previous;
    explicit DrawingScope(const AndroidHud& hud) : previous(std::exchange(drawing, &hud)) {}
    ~DrawingScope() { drawing = previous; }
};

struct MappedEvent {
    bool previous = std::exchange(mapped_event, true);
    ~MappedEvent() { mapped_event = previous; }
};

enum class Anchor { RightDock, RightTop, LeftTop, Center, Popup };

struct WindowHooks {
    uint32_t vtable, event, draw, inside;
    Anchor anchor;
    unsigned draw_offset = 0x14, draw_stack_args = 1;
};

// Sacred Gold 2.28. Full-screen windows already have the DirectDraw inset and are deliberately outside this table.
constexpr WindowHooks windows[] = {
    {0x896668, 0x6c61c0, 0x6c63c0, 0x732420, Anchor::RightDock}, // backpack / combat arts / combo tabs
    {0x896490, 0x6b6690, 0x6b7700, 0x732420, Anchor::RightDock}, // equipment
    {0x8962d8, 0x6a6110, 0x6a9f20, 0x732420, Anchor::RightDock}, // character statistics
    {0x896330, 0x6acfc0, 0x6acc00, 0x732420, Anchor::RightDock}, // chest
    {0x896798, 0x6d1300, 0x6d1180, 0x732420, Anchor::RightDock}, // combo master
    {0x896b88, 0x6e8bf0, 0x6e8c00, 0x732420, Anchor::RightDock}, // cube
    {0x896288, 0x6a4380, 0x6a33a0, 0x732420, Anchor::RightDock, 0x44, 3}, // blacksmith
    {0x8969b8, 0x6dbf50, 0x6dbac0, 0x732420, Anchor::RightDock, 0x44, 3}, // merchant
    {0x8968cc, 0x6d6c70, 0x6d70f0, 0x732420, Anchor::RightTop},  // hero and companion portraits
    {0x896918, 0x6d87b0, 0x6d9020, 0x732420, Anchor::LeftTop},   // LAN portraits
    {0x8964dc, 0x6bba80, 0x6bb390, 0x732420, Anchor::Center},    // in-game menu
    {0x897134, 0x721380, 0x721b10, 0x732420, Anchor::Center},    // confirmation / busy dialog
    {0x8963e4, 0x6aed40, 0x6aeec0, 0x6af1b0, Anchor::Center, 0x44, 3}, // quest book
    {0x896b3c, 0x6e74e0, 0x6e76c0, 0x732420, Anchor::Popup},     // tooltip and NPC dialog
};

std::optional<AndroidHud> window_frame(const UiSizing& size, const Memory& memory, uint32_t window, Anchor anchor) {
    const uint32_t ui = ui_manager(memory, ui_flags + 4);
    if (!ui) {
        return std::nullopt;
    }
    const uint32_t flags = memory.load32(ui + ui_flags);
    if (!(flags & ui_in_game) || (flags & ui_menus_or_cinematic)) {
        return std::nullopt;
    }
    const ItemPanel panel = item_panel(memory, window);
    if (!panel.visible || panel.width == 0) {
        return std::nullopt;
    }

    if (anchor == Anchor::RightDock) {
        return size.right_dock(size.dock_scale());
    }

    AndroidHud view{0, 0};
    view.whole_window = true;
    view.scale = std::min({size.scale, (size.width - 8) / panel.width, (size.height - 8) / panel.height});
    if (anchor == Anchor::RightTop) {
        view.center = size.width;
        // The portrait list is positioned from the edge and may include a large transparent click rectangle.
        return view;
    }
    if (anchor == Anchor::LeftTop) {
        return view;
    }

    if (anchor == Anchor::Center || (anchor == Anchor::Popup && popup_has_answers(memory, window))) {
        view.center = panel.left + panel.width / 2;
        view.bottom = panel.top + panel.height / 2;
        view.offset_x = size.width / 2 - view.center;
        view.offset_y = size.height / 2 - view.bottom;
        return view;
    }

    // Keep popups near what opened them, with enough space for their scaled text and answer buttons.
    view.center = panel.left;
    view.bottom = panel.top;
    const float max_left = size.width - 4.0f - panel.width * view.scale;
    const float max_top = size.height - 4.0f - panel.height * view.scale;
    view.offset_x = std::clamp(panel.left, 4.0f, std::max(4.0f, max_left)) - panel.left;
    view.offset_y = std::clamp(panel.top, 4.0f, std::max(4.0f, max_top)) - panel.top;
    return view;
}

void patch_window_vtable(Memory& memory, uint32_t vtable, uint32_t draw_offset, uint32_t thunk) {
    const uint32_t page = vtable & ~(Memory::page_size - 1);
    const auto permissions = memory.permissions(page);
    memory.protect(page, Memory::page_size, permissions | Write, "sacred.exe");
    memory.store32(vtable + 0x10, thunk);
    memory.store32(vtable + draw_offset, thunk + layout::token_stride);
    memory.store32(vtable + 0x1c, thunk + 2 * layout::token_stride);
    memory.protect(page, Memory::page_size, permissions, "sacred.exe");
}

void bind_scaled_windows(Control& control, const UiSizing& size, const Signature& event, const Signature& inside) {
    // At 100% in the authored 768-row mode, and in Original mode, the existing positions already match the reference.
    if (size.scale == 1) {
        return;
    }
    auto& memory = control.memory;
    uint32_t thunk = token + 3 * layout::token_stride;
    for (const WindowHooks window : windows) {
        if (memory.load32(window.vtable + 0x10) != window.event ||
            memory.load32(window.vtable + window.draw_offset) != window.draw ||
            memory.load32(window.vtable + 0x1c) != window.inside) {
            __android_log_print(ANDROID_LOG_WARN, "SacredNative", "ANDROID_UI_SKIP vtable=%x", window.vtable);
            continue;
        }

        const Signature draw{Convention::Thiscall, ReturnChannel::Void,
                             std::vector<Argument>(1 + window.draw_stack_args, Argument{4}), ""};
        control.host(thunk, event, [=](Control& guest, const std::vector<uint64_t>& args) {
            const uint32_t pointer = uint32_t(args[1]);
            if (mapped_event || drawing || !guest.memory.readable(pointer, 16)) {
                return guest.invoke(window.event, event, args);
            }
            const uint32_t kind = guest.memory.load32(pointer);
            if (kind != mouse_down_vtable && kind != mouse_up_vtable) {
                return guest.invoke(window.event, event, args);
            }
            const auto view = window_frame(size, guest.memory, uint32_t(args[0]), window.anchor);
            if (!view) {
                return guest.invoke(window.event, event, args);
            }
            const ScopedPoint mouse(guest.memory, mouse_position(guest.memory), *view);
            const ScopedPoint coordinates(guest.memory, pointer + 8, *view);
            const MappedEvent mapped;
            return guest.invoke(window.event, event, args);
        }, "Android scaled UI mouse event");
        control.host(thunk + layout::token_stride, draw, [=](Control& guest, const std::vector<uint64_t>& args) {
            const auto view = window_frame(size, guest.memory, uint32_t(args[0]), window.anchor);
            if (!view || drawing) {
                return guest.invoke(window.draw, draw, args);
            }
            const ScopedPoint mouse(guest.memory, mouse_position(guest.memory), *view);
            const DrawingScope scope(*view);
            return guest.invoke(window.draw, draw, args);
        }, "Android scaled UI render");
        control.host(thunk + 2 * layout::token_stride, inside, [=](Control& guest, const std::vector<uint64_t>& args) {
            if (mapped_event || drawing) {
                return guest.invoke(window.inside, inside, args);
            }
            const auto view = window_frame(size, guest.memory, uint32_t(args[0]), window.anchor);
            if (!view) {
                return guest.invoke(window.inside, inside, args);
            }
            const auto [x, y] = input_point(*view, uint32_t(args[1]), uint32_t(args[2]));
            return guest.invoke(window.inside, inside, {args[0], x, y});
        }, "Android scaled UI hit test");
        patch_window_vtable(memory, window.vtable, window.draw_offset, thunk);
        thunk += 3 * layout::token_stride;
    }
}
}

#ifdef __ANDROID__
extern "C" JNIEXPORT jboolean JNICALL
Java_dev_sacredgold_android_TouchControls_inventoryOpen(JNIEnv*, jclass) {
    // The guest owns its UI objects. Java only sees an inventory actually drawn in a recent world frame.
    const int64_t visible_at = inventory_draw_ns.load(std::memory_order_relaxed);
    return visible_at && monotonic_ns() - visible_at < ui_sample_freshness ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT jint JNICALL
Java_dev_sacredgold_android_TouchControls_nativeUiMode(JNIEnv*, jclass) {
    return jint(current_mobile_ui_mode());
}
#endif

int current_mobile_ui_mode() {
    const int64_t sample = ui_mode_sample.load(std::memory_order_relaxed);
    const int64_t sampled_at = sample & ~int64_t{3};
    return sampled_at && monotonic_ns() - sampled_at < ui_sample_freshness ? int(sample & 3) : 0;
}

int sample_android_ui_mode(const Memory& memory, bool reference_layout) {
    const int mode = classify_ui(memory, reference_layout);
    const int64_t sample = (monotonic_ns() & ~int64_t{3}) | mode;
    const int previous = int(ui_mode_sample.exchange(sample, std::memory_order_relaxed) & 3);
    if (mode != previous) {
        __android_log_print(ANDROID_LOG_INFO, "SacredNative", "ANDROID_UI_MODE mode=%d", mode);
    }
    return mode;
}

void android_ui_window_point(const Memory& memory, uint32_t window, float& x, float& y) {
    if (active_size.scale == 1 || !memory.readable(window, 4)) {
        return;
    }
    const uint32_t vtable = memory.load32(window);
    for (const WindowHooks hook : windows) {
        if (hook.vtable != vtable) {
            continue;
        }
        const uint32_t event_thunk = memory.load32(vtable + 0x10);
        if (event_thunk >= token + 3 * layout::token_stride &&
            event_thunk < token + 3 * (std::size(windows) + 1) * layout::token_stride) {
            if (const auto view = window_frame(active_size, memory, window, hook.anchor)) {
                x = view->screen_x(x);
                y = view->screen_y(y);
            }
        }
        return;
    }
}

bool AndroidHud::contains(float x, float y, bool scaled) const {
    const float factor = scaled ? scale : 1.0f;
    return std::abs(x - center) <= half_width * factor && y >= bottom - taskbar_height * factor && y <= bottom + 3;
}

float AndroidHud::screen_x(float x) const {
    return center + (x - center) * scale + offset_x;
}

float AndroidHud::screen_y(float y) const {
    return bottom + (y - bottom) * scale + offset_y;
}

void AndroidHud::scale_vertices(uint8_t* vertices, size_t stride, uint32_t count) const {
    float position[2];
    for (uint32_t i = 0; i < count; ++i) {
        std::memcpy(position, vertices + size_t(i) * stride, sizeof position);
        if (!whole_window && !contains(position[0], position[1], false)) {
            return; // A taskbar draw may also contain a control outside the central bar.
        }
    }

    for (uint32_t i = 0; i < count; ++i) {
        auto* vertex = vertices + size_t(i) * stride;
        std::memcpy(position, vertex, sizeof position);
        position[0] = screen_x(position[0]);
        position[1] = screen_y(position[1]);
        std::memcpy(vertex, position, sizeof position);
    }
}

void AndroidHud::scale_projection(RenderState& state) const {
    if (!state.width || !state.height) {
        return;
    }

    const float x = 2 * (center - state.x) / state.width - 1;
    const float y = 1 - 2 * (bottom - state.y) / state.height;
    const float translation_x = (1 - scale) * x + 2 * offset_x / state.width;
    const float translation_y = (1 - scale) * y - 2 * offset_y / state.height;
    auto& projection = state.matrices[2];
    for (unsigned column = 0; column < 16; column += 4) {
        projection[column] = projection[column] * scale + translation_x * projection[column + 3];
        projection[column + 1] = projection[column + 1] * scale + translation_y * projection[column + 3];
    }
}

const AndroidHud* active_android_hud() {
    return drawing;
}

void bind_android_hud(Control& control, int width, int height, int ui_scale_percent) {
    inventory_draw_ns.store(0, std::memory_order_relaxed);
    ui_mode_sample.store(0, std::memory_order_relaxed);
    auto& memory = control.memory;
    const uint32_t event_entry = memory.load32(event_slot);
    const uint32_t draw_entry = memory.load32(draw_slot);
    const uint32_t inside_entry = memory.load32(inside_slot);
    if (event_entry != 0x006e1bc0 || draw_entry != 0x006e3d10 || inside_entry != 0x006dfd60) {
        throw GuestFault("Unexpected Sacred Gold taskbar layout");
    }

    const float percent = ui_scale_percent > 0 ? float(std::clamp(ui_scale_percent, 75, 150)) / 100 : 1.0f;
    const UiSizing size{float(width), float(height), ui_scale_percent == -1 ? 1.0f : float(height) * percent / 768};
    active_size = size;
    AndroidHud hud{width * 0.5f, float(height)};
    hud.scale *= size.scale;
    __android_log_print(ANDROID_LOG_INFO, "SacredNative", "ANDROID_UI frame=%dx%d choice=%d scale=%.3f dock=%.3f",
                        width, height, ui_scale_percent, size.scale, size.dock_scale());
    const Signature event{Convention::Thiscall, ReturnChannel::Eax, {{4}, {4}}, ""};
    const Signature draw{Convention::Thiscall, ReturnChannel::Void, {{4}, {4}}, ""};
    const Signature inside{Convention::Thiscall, ReturnChannel::Eax, {{4}, {4}, {4}}, ""};

    control.host(token, event, [=](Control& guest, const std::vector<uint64_t>& args) {
        const auto pointer = uint32_t(args[1]);
        const auto vtable = guest.memory.load32(pointer);
        if (mapped_event || (vtable != mouse_down_vtable && vtable != mouse_up_vtable)) {
            return guest.invoke(event_entry, event, args);
        }

        const auto layout = taskbar_layout(hud, size, guest.memory, uint32_t(args[0]));
        if (!layout.accepts_mouse(guest.memory.load32(pointer + 8), guest.memory.load32(pointer + 12))) {
            return Result{};
        }
        const ScopedPoint mouse(guest.memory, mouse_position(guest.memory), layout.hud);
        const ScopedPoint coordinates(guest.memory, pointer + 8, layout.hud);
        const MappedEvent scope;
        return guest.invoke(event_entry, event, args);
    }, "Android taskbar mouse event");
    control.host(token + layout::token_stride, draw, [=, last_scale = -1.0f, last_inventory = false]
                 (Control& guest, const std::vector<uint64_t>& args) mutable {
        const auto layout = taskbar_layout(hud, size, guest.memory, uint32_t(args[0]));
        inventory_draw_ns.store(layout.panels[0].visible ? monotonic_ns() : 0, std::memory_order_relaxed);
        const bool inventory = layout.panels[0].visible || layout.panels[1].visible;
        if (layout.hud.scale != last_scale || inventory != last_inventory) {
            last_scale = layout.hud.scale;
            last_inventory = inventory;
            __android_log_print(ANDROID_LOG_INFO, "SacredNative", "ANDROID_UI_TASKBAR inventory=%d scale=%.3f",
                                int(inventory), layout.hud.scale);
        }
        if (layout.hud.scale == 0) {
            return Result{};
        }
        if (layout.hud.scale == 1) {
            return guest.invoke(draw_entry, draw, args);
        }
        const ScopedPoint mouse(guest.memory, mouse_position(guest.memory), layout.hud);
        const DrawingScope scope(layout.hud);
        return guest.invoke(draw_entry, draw, args);
    }, "Android taskbar render");
    control.host(token + 2 * layout::token_stride, inside, [=](Control& guest, const std::vector<uint64_t>& args) {
        if (mapped_event || drawing) {
            return guest.invoke(inside_entry, inside, args);
        }

        const auto layout = taskbar_layout(hud, size, guest.memory, uint32_t(args[0]));
        if (!layout.accepts_mouse(uint32_t(args[1]), uint32_t(args[2]))) {
            return Result{};
        }
        const auto [x, y] = input_point(layout.hud, uint32_t(args[1]), uint32_t(args[2]));
        return guest.invoke(inside_entry, inside, {args[0], x, y});
    }, "Android taskbar hit test");

    patch_window_vtable(memory, taskbar_vtable, 0x14, token);
    bind_scaled_windows(control, size, event, inside);
}
}
