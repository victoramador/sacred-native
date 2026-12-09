#pragma once

#include <array>
#include <chrono>
#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace sacred {
class Control;
class Memory;
struct Result;

// Android's ordinary left click still goes through the stock UI and world. Only a native attack on a
// valid enemy is remembered. The same target can be attacked again when its actor finishes an action.
class TapAttack {
public:
    explicit TapAttack(std::function<void(const std::string&)> log, bool trace = false, bool tap_attack = true,
                       bool auto_defense = false);
    void bind(Control& control);
    void present(Control& control);
    void interrupt_defense_input(Control& control);

private:
    using Order = std::array<uint32_t, 0x44 / 4>;

    struct Selection {
        uint32_t actor = 0;
        uint32_t target = 0;
        bool world_order = false;
        bool update_point = false;
        Order order{};
    };

    struct Capture {
        Control& control;
        uint32_t actor;
        uint32_t mount;
        Selection selection{};
    };

    using Clock = std::chrono::steady_clock;

    struct Defenders {
        uint32_t hero = 0;
        uint32_t mount = 0;
        uint32_t actor() const { return mount ? mount : hero; }
        bool contains(uint32_t object) const { return object && (object == hero || object == mount); }
    };

    struct DefenseTarget {
        uint32_t attacker = 0, attacker_id = 0, attacker_type = 0;
        uint32_t actor = 0, map = 0;
        Clock::time_point at{};
        bool started = false, may_repeat = true;
        Clock::time_point retry_at{};
    };

    Result engine_event(Control& control, const std::vector<uint64_t>& args);
    Result creature_event(Control& control, const std::vector<uint64_t>& args);
    void select(Control& control, uint32_t engine, const Selection& selection);
    void cancel(const char* reason);
    void note(const std::string& message);
    void note_defense(const std::string& message);
    void cancel_defense(Control& control, const char* reason);
    void player_input(Control& control, const char* reason);
    void hold_defense_mouse(Memory& memory);
    void release_defense_mouse(Memory& memory);
    void sync_defenders(Control& control, uint32_t engine);
    void observe_attacks(Control& control, uint32_t engine);
    void defend(Control& control, uint32_t engine);
    void issue(Control& control, uint32_t actor, const Order& order);

    std::function<void(const std::string&)> log_;
    bool trace_;
    bool tap_attack_;
    bool auto_defense_;
    Capture* capture_ = nullptr;
    Selection selection_{};
    uint32_t player_ = 0, actor_id_ = 0, position_map_ = 0, target_type_ = 0, layer_ = 0, scratch_ = 0;
    bool right_held_ = false, may_repeat_ = false;
    unsigned right_settle_frames_ = 0;
    Defenders defenders_{};
    DefenseTarget defense_{};
    uint32_t defense_mouse_ = 0, previous_mouse_target_ = 0;
    uint32_t defense_vtable_ = 0;
    Clock::time_point quiet_after_input_{};
    Clock::time_point next_attack_scan_{};
};
}
