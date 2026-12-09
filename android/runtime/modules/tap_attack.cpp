#include "tap_attack.h"
#include "attack_intent.h"
#include "game_frame.h"
#include "../process/control.h"
#include <utility>

namespace sacred {
namespace {
// Sacred Gold 2.28 English GOG, as pinned by the loader. MouseDown/Up events are cEngine::receiveEvent inputs.
constexpr uint32_t engine_slot = 0x00891f34, engine_receive = 0x00618090;
constexpr uint32_t creature_vtable = 0x00891184, creature_slot = creature_vtable + 0x18;
constexpr uint32_t creature_receive = 0x0052e590;
constexpr uint32_t creature_rtti = 0x0089e2c8, creature_vtable_entries = 12;
constexpr uint32_t token = layout::hle_end - 0x20100;
constexpr uint32_t order_token = token + layout::token_stride;
constexpr uint32_t mouse_down = 0x0089704c, mouse_up = 0x00899248, key_event = 0x00897568;
constexpr uint32_t left_button = 0, right_button = 2;

constexpr uint32_t engine_cell = 0x00ad6ef8, render_flags = 0x00ad6ef4, world_input_flags = 0x00ab73dc;
constexpr uint32_t manager_cell = 0x00ad5c40, ui_cell = 0x017eebbc, mouse_cell = 0x00cddb5c;
constexpr uint32_t session_cell = 0x0182ebe8, session_player = 0x14;
constexpr uint32_t engine_flags = 0x54, engine_actor = 0x13c, engine_no_input = 0x4000;
constexpr uint32_t engine_views = 0x08, engine_view_index = 0x48;
constexpr uint32_t view_pick_begin = 0x96b24, view_pick_end = 0x96b28, pick_entry_size = 0x1c;
constexpr uint32_t ui_flags = 0x08, ui_dialog = 0x144, ui_windows = 0x80, ui_game_menu = ui_windows + 4 * 12;
constexpr uint32_t ui_in_game_with_windows = 0x0c, ui_in_menu_or_movie = 0x11;
constexpr uint32_t mouse_left_held = 0x100;
constexpr uint32_t mouse_picked_target = 0x6c;

constexpr uint32_t object_id = 0x0c, object_type = 0x10, object_flags = 0x14, object_x = 0x1c, object_y = 0x20;
constexpr uint32_t creature_layer = 0x24, creature_state = 0xfc, creature_action = 0x150, creature_mount = 0x1ec;
constexpr uint32_t creature_flags = 0x200, creature_health = 0x4d8, removed = 0x10, mounted = 0x2;
constexpr uint32_t creature_talking_or_held = 0x10 | 0x40000;
constexpr uint32_t creature_selected_victim = 0x154, creature_attack_target = 0x158;
constexpr uint32_t enemy_test = 0x00548f60;
constexpr uint32_t action_stand = 0, action_dying = 6, state_idle = 0, state_dead = 9;

// Calls from the left branch of cEngine's world mouse handler (0x6172c0). 0x617259 is the return
// inside cEngine::sendOrder. The creature otherwise receives a use order directly for a picked object.
constexpr uint32_t after_object_order = 0x00617a1b, after_mount_order = 0x0061779c, after_move_order = 0x00617259;
constexpr uint32_t after_map_use = 0x006179ab;
constexpr uint32_t order_vtable = 0x0089095c, order_move = 4, order_damage = 5, order_use = 7;
constexpr size_t order_kind = 0x04 / 4, order_target = 0x18 / 4, order_x = 0x1c / 4, order_y = 0x20 / 4;
constexpr auto manual_priority = std::chrono::milliseconds(250);
constexpr auto hit_lifetime = std::chrono::milliseconds(1500);
constexpr auto attack_scan_interval = std::chrono::milliseconds(50);
constexpr auto defense_retry_interval = std::chrono::milliseconds(50);
const Signature event_call{Convention::Thiscall, ReturnChannel::Eax, {{4}, {4}}, ""};

uint32_t peek(Memory& memory, uint32_t base, uint32_t offset = 0) {
    const uint64_t address = uint64_t(base) + offset;
    return base && address <= UINT32_MAX && memory.readable(uint32_t(address), 4) ? memory.load32(uint32_t(address)) : 0;
}

uint32_t object_by_id(Memory& memory, uint32_t id) {
    if (!id || (id & 0x80000000u)) return 0;
    const uint32_t manager = peek(memory, manager_cell);
    const uint32_t begin = peek(memory, manager, 4), end = peek(memory, manager, 8);
    if (!begin || end < begin || id >= (end - begin) / 4) return 0;
    const uint32_t object = peek(memory, begin, 4 * id);
    return peek(memory, object, object_id) == id ? object : 0;
}

bool creature(Memory& memory, uint32_t object) {
    const uint32_t table = peek(memory, object);
    return (table == creature_vtable || (table > 4 && peek(memory, table - 4) == creature_rtti &&
            peek(memory, table, 0x18) == order_token)) && memory.readable(object, creature_health + 4);
}

bool alive(Memory& memory, uint32_t object) {
    return creature(memory, object) && !(peek(memory, object, object_flags) & removed) &&
           (peek(memory, object, creature_state) & 0xffff) != state_dead &&
           (peek(memory, object, creature_action) & 0xffff) != action_dying && int32_t(peek(memory, object, creature_health)) > 0;
}

bool visible(Memory& memory, uint32_t window) {
    return (peek(memory, window, 0x10) & 1) != 0;
}

bool idle(Memory& memory, uint32_t actor) {
    return (peek(memory, actor, creature_state) & 0xffff) == state_idle &&
           (peek(memory, actor, creature_action) & 0xffff) == action_stand;
}

bool windows_open(Memory& memory) {
    const uint32_t ui = peek(memory, ui_cell);
    // Same 23 windows as GamepadUi, with the chat input also blocking automatic defense.
    // Inventory, equipment and arts are ordinary non-HUD windows in this table.
    for (uint32_t slot = 0; slot < 23; ++slot) {
        if (slot == 0 || slot == 6 || slot == 7 || slot == 19) continue;
        if (visible(memory, peek(memory, ui, ui_windows + slot * 4))) return true;
    }
    return false;
}

bool world(Memory& memory, uint32_t engine) {
    if (!engine || engine != peek(memory, engine_cell) || !(peek(memory, render_flags) & 1) ||
        (peek(memory, engine, engine_flags) & engine_no_input) || (peek(memory, world_input_flags) & 2)) return false;
    const uint32_t ui = peek(memory, ui_cell), flags = peek(memory, ui, ui_flags);
    return (flags & ui_in_game_with_windows) == ui_in_game_with_windows && !(flags & ui_in_menu_or_movie) &&
           !visible(memory, peek(memory, ui, ui_dialog)) && !visible(memory, peek(memory, ui, ui_game_menu)) &&
           !peek(memory, peek(memory, mouse_cell), 0x68); // the item on the cursor
}

void set_slot(Memory& memory, uint32_t slot, uint32_t value) {
    const uint32_t page = slot & ~(Memory::page_size - 1);
    const auto permissions = memory.permissions(page);
    memory.protect(page, Memory::page_size, permissions | Write, "sacred.exe");
    memory.store32(slot, value);
    memory.protect(page, Memory::page_size, permissions, "sacred.exe");
}

struct ScopedSlot {
    Memory& memory;
    uint32_t previous;

    explicit ScopedSlot(Memory& mem) : memory(mem), previous(mem.load32(creature_slot)) {
        if (previous != order_token) set_slot(memory, creature_slot, order_token);
    }

    ~ScopedSlot() {
        if (previous != order_token) set_slot(memory, creature_slot, previous);
    }
};
}

TapAttack::TapAttack(std::function<void(const std::string&)> log, bool trace, bool tap_attack, bool auto_defense)
    : log_(std::move(log)), trace_(trace), tap_attack_(tap_attack), auto_defense_(auto_defense) {}

void TapAttack::bind(Control& control) {
    if (peek(control.memory, engine_slot) != engine_receive || peek(control.memory, creature_slot) != creature_receive) {
        log_("TAP_ATTACK_DISABLED unexpected Sacred Gold event table");
        tap_attack_ = auto_defense_ = false;
        return;
    }
    if (auto_defense_ && (peek(control.memory, creature_vtable - 4) != creature_rtti ||
                          peek(control.memory, creature_vtable, creature_vtable_entries * 4) != 0)) {
        log_("AUTO_DEFENSE_DISABLED unexpected Sacred Gold creature table");
        auto_defense_ = false;
    }
    if (!tap_attack_ && !auto_defense_) return;
    control.host(token, event_call, [this](Control& guest, const auto& args) { return engine_event(guest, args); },
                 "Android tap attack input");
    control.host(order_token, event_call,
                 [this](Control& guest, const auto& args) { return creature_event(guest, args); }, "Android tap attack order");
    set_slot(control.memory, engine_slot, token);
}

Result TapAttack::engine_event(Control& control, const std::vector<uint64_t>& args) {
    Memory& memory = control.memory;
    const uint32_t engine = uint32_t(args[0]), event = uint32_t(args[1]);
    const uint32_t kind = peek(memory, event);
    if (auto_defense_ && (kind == mouse_down || kind == key_event)) player_input(control, "manual input");
    if (kind != mouse_down && kind != mouse_up) return control.invoke(engine_receive, event_call, args);
    const uint32_t button = peek(memory, event, 4);
    if (button == right_button) {
        right_held_ = kind == mouse_down;
        if (auto_defense_) player_input(control, "manual ability input");
        if (selection_.target) {
            right_settle_frames_ = 2;
            if (right_held_) note("manual ability input");
        }
    }
    if (!tap_attack_ || kind != mouse_down || button != left_button || !world(memory, engine)) {
        return control.invoke(engine_receive, event_call, args);
    }

    const uint32_t actor = object_by_id(memory, peek(memory, engine, engine_actor));
    if (!alive(memory, actor)) return control.invoke(engine_receive, event_call, args);
    Capture capture{control, actor, object_by_id(memory, peek(memory, actor, creature_mount))};
    Result result;
    {
        struct ScopedCapture {
            Capture*& slot;
            Capture* previous;
            ScopedCapture(Capture*& slot, Capture& capture) : slot(slot), previous(std::exchange(slot, &capture)) {}
            ~ScopedCapture() { slot = previous; }
        } active(capture_, capture);
        const ScopedSlot orders(memory);
        result = control.invoke(engine_receive, event_call, args);
    }
    if (!control.transferring() && capture.selection.world_order) select(control, engine, capture.selection);
    return result;
}

Result TapAttack::creature_event(Control& control, const std::vector<uint64_t>& args) {
    Memory& memory = control.memory;
    const uint32_t actor = uint32_t(args[0]), order = uint32_t(args[1]);
    const uint32_t kind = peek(memory, order) == order_vtable ? peek(memory, order, 4) : 0;
    if (capture_ && &capture_->control == &control) {
        const uint32_t source = peek(memory, control.cpu.r[R_ESP]);
        if (actor == capture_->actor || actor == capture_->mount) {
            if (kind == order_use && (source == after_object_order || source == after_mount_order) &&
                memory.readable(order, sizeof(Order))) {
                Selection& selection = capture_->selection;
                selection.actor = actor;
                selection.world_order = true;
                selection.update_point = source == after_object_order;
                memory.read(order, selection.order.data(), sizeof(selection.order));
                selection.target = object_by_id(memory, selection.order[order_target]);
            } else if ((kind == order_move && source == after_move_order) || (kind == order_use && source == after_map_use)) {
                capture_->selection = {};
                capture_->selection.world_order = true;
            }
        }
    }

    // In the stock damage branch (0x531dc8) the order's +8 is the attacking entity. The damage
    // computation includes misses and absorbs (result zero goes to 0x532731); healing is order 6.
    const uint32_t defender = defenders_.actor();
    if (!auto_defense_ || !defenders_.contains(actor)) return control.invoke(creature_receive, event_call, args);
    if (kind == order_move && peek(memory, control.cpu.r[R_ESP]) == after_move_order) player_input(control, "manual movement");
    if (kind != order_damage || selection_.target || defense_.attacker || right_held_ || !idle(memory, defender)) {
        return control.invoke(creature_receive, event_call, args);
    }
    const auto now = Clock::now();
    const uint32_t attacker_id = peek(memory, order, 8);
    const uint32_t attacker = object_by_id(memory, attacker_id);
    const int32_t before = int32_t(peek(memory, actor, creature_health));
    if (now < quiet_after_input_ || before <= 0 || !alive(memory, attacker) || defenders_.contains(attacker) ||
        !world(memory, peek(memory, engine_cell)) || windows_open(memory)) {
        return control.invoke(creature_receive, event_call, args);
    }
    const uint32_t attacker_type = peek(memory, attacker, object_type);
    const uint32_t map = peek(memory, peek(memory, manager_cell));
    const Result result = control.invoke(creature_receive, event_call, args);
    const int32_t after = int32_t(peek(memory, actor, creature_health));
    if (!control.transferring() && after > 0 && after <= before && now >= quiet_after_input_ && map &&
        !(peek(memory, actor, object_flags) & removed) &&
        (control.invoke(enemy_test, event_call, {defender, attacker}).integer & 0xff)) {
        if (!defense_.attacker) defense_ = {attacker, attacker_id, attacker_type, defender, map, now};
        if (trace_) {
            note_defense("hit attacker=" + std::to_string(attacker_id) + " victim=" +
                         std::to_string(peek(memory, actor, object_id)) + " hp=" + std::to_string(before) + "->" +
                         std::to_string(after) + (after == before ? " no_damage=1" : " no_damage=0"));
        }
    }
    return result;
}

void TapAttack::select(Control& control, uint32_t engine, const Selection& selection) {
    Memory& memory = control.memory;
    if (!world(memory, engine) || !alive(memory, selection.actor) || !alive(memory, selection.target) ||
        selection.target == selection.actor ||
        !(control.invoke(enemy_test, event_call, {selection.actor, selection.target}).integer & 0xff)) {
        cancel("new ground or non-hostile order");
        return;
    }
    const uint32_t map = peek(memory, peek(memory, manager_cell));
    if (!map) {
        cancel("map changed");
        return;
    }
    selection_ = selection;
    player_ = peek(memory, engine, engine_actor);
    actor_id_ = peek(memory, selection.actor, object_id);
    position_map_ = map;
    target_type_ = peek(memory, selection.target, object_type);
    layer_ = peek(memory, selection.actor, creature_layer) & 0xff;
    may_repeat_ = true;
    if (trace_) {
        note("target " + std::to_string(selection.order[order_target]) + " actor " + std::to_string(actor_id_) +
             " hp=" + std::to_string(peek(memory, selection.target, creature_health)));
    }
}

void TapAttack::present(Control& control) {
    if ((!auto_defense_ && !selection_.target) || control.transferring()) return;
    Memory& memory = control.memory;
    const uint32_t engine = peek(memory, engine_cell);
    if (!world(memory, engine)) {
        cancel("left world or opened menu");
        cancel_defense(control, "left world or opened menu");
        if (auto_defense_) sync_defenders(control, 0);
        return;
    }
    if (!main_loop_present(control)) return;
    if (auto_defense_) {
        sync_defenders(control, engine);
        if (!selection_.target) {
            observe_attacks(control, engine);
            defend(control, engine);
        }
    }
    if (!selection_.target) return;
    if (player_ != peek(memory, engine, engine_actor) || position_map_ != peek(memory, peek(memory, manager_cell))) {
        cancel("left world or changed player");
        return;
    }
    const uint32_t actor = object_by_id(memory, actor_id_);
    const uint32_t target_id = selection_.order[order_target];
    const uint32_t target = object_by_id(memory, target_id);
    if (actor != selection_.actor || !alive(memory, actor) || target != selection_.target || !alive(memory, target) ||
        target_type_ != peek(memory, target, object_type) || layer_ != (peek(memory, actor, creature_layer) & 0xff) ||
        layer_ != (peek(memory, target, creature_layer) & 0xff)) {
        cancel("actor or target unavailable");
        return;
    }

    if (!idle(memory, actor)) {
        may_repeat_ = true;
        return;
    }
    if (right_held_ || (peek(memory, peek(memory, mouse_cell)) & mouse_left_held)) return;
    if (right_settle_frames_) {
        --right_settle_frames_;
        return;
    }
    if (!may_repeat_) return;
    if (!(control.invoke(enemy_test, event_call, {actor, target}).integer & 0xff)) {
        cancel("target ceased to be hostile");
        return;
    }
    Order order = selection_.order;
    order[order_kind] = order_use;
    if (selection_.update_point) {
        order[order_x] = peek(memory, target, object_x);
        order[order_y] = peek(memory, target, object_y);
    }
    may_repeat_ = false;
    issue(control, actor, order);
    if (trace_) {
        note("repeat " + std::to_string(target_id) + " hp=" + std::to_string(peek(memory, target, creature_health)) +
             " state=" + std::to_string(peek(memory, actor, creature_state) & 0xffff));
    }
}

void TapAttack::sync_defenders(Control& control, uint32_t engine) {
    Memory& memory = control.memory;
    Defenders current;
    if (engine) {
        const uint32_t hero_id = peek(memory, peek(memory, session_cell), session_player);
        const uint32_t hero = hero_id >= 1 && hero_id <= 16 ? object_by_id(memory, hero_id) : 0;
        if (alive(memory, hero)) {
            const uint32_t controlled = peek(memory, engine, engine_actor);
            if (peek(memory, hero, object_flags) & mounted) {
                const uint32_t mount_id = peek(memory, hero, creature_mount);
                const uint32_t mount = object_by_id(memory, mount_id);
                if (alive(memory, mount) && (controlled == hero_id || controlled == mount_id)) current = {hero, mount};
            } else if (controlled == hero_id) {
                current = {hero, 0};
            }
        }
    }

    if (!defense_vtable_ && current.hero) {
        // Clone the twelve cCreature entries and MSVC's preceding complete-object locator. Only the
        // local controlled character's receiveEvent entry differs, so NPC events keep their fast path.
        std::array<uint32_t, creature_vtable_entries + 1> table{};
        memory.read(creature_vtable - 4, table.data(), sizeof(table));
        table[1 + 0x18 / 4] = order_token;
        const uint32_t allocation = control.heap.allocate(sizeof(table));
        memory.write(allocation, table.data(), sizeof(table));
        defense_vtable_ = allocation + 4;
    }
    for (const uint32_t object : {defenders_.hero, defenders_.mount}) {
        if (object && !current.contains(object) && peek(memory, object) == defense_vtable_) {
            memory.store32(object, creature_vtable);
        }
    }
    for (const uint32_t object : {current.hero, current.mount}) {
        if (object && peek(memory, object) == creature_vtable) memory.store32(object, defense_vtable_);
    }
    if (current.actor() != defenders_.actor()) cancel_defense(control, "controlled character changed");
    defenders_ = current;
}

void TapAttack::observe_attacks(Control& control, uint32_t engine) {
    const uint32_t actor = defenders_.actor();
    if (defense_.attacker || !actor || right_held_) return;
    const auto now = Clock::now();
    if (now < quiet_after_input_ || now < next_attack_scan_) return;
    next_attack_scan_ = now + attack_scan_interval;

    Memory& memory = control.memory;
    if (!idle(memory, actor) || windows_open(memory) || (peek(memory, peek(memory, mouse_cell)) & mouse_left_held) ||
        (peek(memory, actor, creature_flags) & creature_talking_or_held)) return;

    // The renderer's object IDs (same list used by GamepadPlay) keep the search bounded to the live
    // surroundings. No object qualifies by distance or hostility alone: it must be swinging/shooting
    // and its current engine target must actually be this player's hero or mount.
    const uint32_t view_index = peek(memory, engine, engine_view_index) & 0xffff;
    if (view_index >= 8) return;
    const uint32_t view = peek(memory, engine, engine_views + 4 * view_index);
    const uint32_t begin = peek(memory, view, view_pick_begin), end = peek(memory, view, view_pick_end);
    const uint32_t map = peek(memory, peek(memory, manager_cell));
    if (!map || !begin || end < begin || end - begin > 4096 * pick_entry_size ||
        (end - begin) % pick_entry_size) return;

    const uint32_t hero_id = peek(memory, defenders_.hero, object_id), mount_id = peek(memory, defenders_.mount, object_id);
    for (uint32_t entry = begin; entry < end; entry += pick_entry_size) {
        const uint32_t attacker_id = peek(memory, entry);
        if (!attacker_id || attacker_id == hero_id || attacker_id == mount_id) continue;
        const uint32_t attacker = object_by_id(memory, attacker_id);
        const uint32_t actions = peek(memory, attacker, creature_action);
        const uint32_t action = actions & 0xffff, phase = actions >> 16;
        const uint32_t victim = peek(memory, attacker, creature_attack_target);
        if (!attacking_character(actions, victim, peek(memory, attacker, creature_selected_victim),
                                 hero_id, mount_id) || !alive(memory, attacker) ||
            ((peek(memory, actor, creature_layer) ^ peek(memory, attacker, creature_layer)) & 0xff) ||
            !(control.invoke(enemy_test, event_call, {actor, attacker}).integer & 0xff)) continue;
        defense_ = {attacker, attacker_id, peek(memory, attacker, object_type), actor, map, now};
        if (trace_) {
            note_defense("attempt attacker=" + std::to_string(attacker_id) + " victim=" + std::to_string(victim) +
                         " action=" + std::to_string(action) + " phase=" + std::to_string(phase) +
                         " hp=" + std::to_string(peek(memory, defenders_.hero, creature_health)));
        }
        return;
    }
}

void TapAttack::defend(Control& control, uint32_t engine) {
    if (!defense_.attacker) return;
    Memory& memory = control.memory;
    const auto now = Clock::now();
    if (now < quiet_after_input_ || windows_open(memory)) {
        cancel_defense(control, "manual input or window open");
        return;
    }
    if (!defense_.started && now - defense_.at >= hit_lifetime) {
        cancel_defense(control, "hit expired");
        return;
    }
    const uint32_t attacker = object_by_id(memory, defense_.attacker_id);
    const uint32_t actor = defenders_.actor();
    if (actor != defense_.actor || !alive(memory, actor) || attacker != defense_.attacker || !alive(memory, attacker) ||
        defense_.attacker_type != peek(memory, attacker, object_type) ||
        defense_.map != peek(memory, peek(memory, manager_cell)) ||
        ((peek(memory, actor, creature_layer) ^ peek(memory, attacker, creature_layer)) & 0xff)) {
        cancel_defense(control, "attacker or character unavailable");
        return;
    }
    if (right_held_ || (peek(memory, actor, creature_flags) & creature_talking_or_held)) {
        cancel_defense(control, "ability or dialogue interrupted defense");
        return;
    }
    if (!idle(memory, actor)) {
        if (defense_.started) {
            defense_.may_repeat = true;
            hold_defense_mouse(memory);
        }
        return;
    }
    if (defense_mouse_ && defense_.may_repeat) {
        // The guest must get a chance to continue its held attack before another explicit order.
        defense_.may_repeat = false;
        defense_.retry_at = now + defense_retry_interval;
    }
    if ((defense_.started && !defense_.may_repeat && now < defense_.retry_at) ||
        (!defense_mouse_ && (peek(memory, peek(memory, mouse_cell)) & mouse_left_held))) {
        if (defense_mouse_) hold_defense_mouse(memory);
        return;
    }
    if (!world(memory, engine) || !(control.invoke(enemy_test, event_call, {actor, attacker}).integer & 0xff)) {
        cancel_defense(control, "attacker no longer hostile");
        return;
    }

    Order order{};
    order[0] = order_vtable;
    order[order_kind] = order_use;
    order[order_target] = defense_.attacker_id;
    if (!defenders_.mount) {
        order[order_x] = peek(memory, attacker, object_x);
        order[order_y] = peek(memory, attacker, object_y);
    }
    const bool repeat = defense_.started;
    defense_.started = true;
    defense_.may_repeat = false;
    defense_.retry_at = now + defense_retry_interval;
    const uint32_t hp = trace_ ? peek(memory, defenders_.hero, creature_health) : 0;
    const uint32_t target_hp = trace_ ? peek(memory, attacker, creature_health) : 0;
    issue(control, actor, order);
    if (!control.transferring()) hold_defense_mouse(memory);
    if (trace_) {
        note_defense(std::string(repeat ? "repeat attacker=" : "attack attacker=") + std::to_string(order[order_target]) + " actor=" +
                     std::to_string(peek(memory, actor, object_id)) + " state=" +
                     std::to_string(peek(memory, actor, creature_state) & 0xffff) + " hp=" + std::to_string(hp) +
                     " target_hp=" + std::to_string(target_hp));
    }
}

void TapAttack::hold_defense_mouse(Memory& memory) {
    const uint32_t mouse = peek(memory, mouse_cell);
    if (!mouse || !memory.readable(mouse, mouse_picked_target + 4)) return;

    uint16_t flags = 0;
    memory.read(mouse, &flags, sizeof flags);
    const uint32_t picked = peek(memory, mouse, mouse_picked_target);
    if (defense_mouse_ != mouse) {
        if (flags & mouse_left_held) return; // the player owns this press
        defense_mouse_ = mouse;
        previous_mouse_target_ = picked;
        if (trace_) note_defense("hold attacker=" + std::to_string(defense_.attacker_id));
    }
    if (picked != defense_.attacker_id) {
        previous_mouse_target_ = picked;
        memory.store32(mouse + mouse_picked_target, defense_.attacker_id);
    }
    // Both the animation and the normal attack update consume this word from the guest mouse.
    if (!(flags & mouse_left_held)) {
        flags |= mouse_left_held;
        memory.write(mouse, &flags, sizeof flags);
    }
}

void TapAttack::release_defense_mouse(Memory& memory) {
    const uint32_t mouse = std::exchange(defense_mouse_, 0);
    if (!mouse || mouse != peek(memory, mouse_cell) || !memory.readable(mouse, mouse_picked_target + 4)) return;
    uint16_t flags = 0;
    memory.read(mouse, &flags, sizeof flags);
    flags &= ~mouse_left_held;
    memory.write(mouse, &flags, sizeof flags);
    if (peek(memory, mouse, mouse_picked_target) == defense_.attacker_id) {
        memory.store32(mouse + mouse_picked_target, previous_mouse_target_);
    }
}

void TapAttack::interrupt_defense_input(Control& control) {
    if (defense_mouse_) player_input(control, "manual input");
}

void TapAttack::issue(Control& control, uint32_t actor, const Order& order) {
    if (!scratch_) scratch_ = control.heap.allocate(sizeof(Order));
    control.memory.write(scratch_, order.data(), sizeof(order));
    control.invoke(creature_receive, event_call, {actor, scratch_});
}

void TapAttack::player_input(Control& control, const char* reason) {
    quiet_after_input_ = Clock::now() + manual_priority;
    cancel_defense(control, reason);
}

void TapAttack::cancel_defense(Control& control, const char* reason) {
    if (!defense_.attacker) return;
    release_defense_mouse(control.memory);
    if (trace_) note_defense("cancel attacker=" + std::to_string(defense_.attacker_id) + " " + reason);
    defense_ = {};
}

void TapAttack::cancel(const char* reason) {
    if (!selection_.target) return;
    selection_ = {};
    may_repeat_ = false;
    right_settle_frames_ = 0;
    note(std::string("cancel ") + reason);
}

void TapAttack::note(const std::string& message) {
    if (trace_) log_("TAP_ATTACK_TRACE " + message);
}

void TapAttack::note_defense(const std::string& message) {
    if (trace_) log_("AUTO_DEFENSE_TRACE " + message);
}
}
