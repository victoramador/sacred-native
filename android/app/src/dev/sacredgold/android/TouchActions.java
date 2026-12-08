package dev.sacredgold.android;

import android.content.Context;
import java.util.ArrayList;
import java.util.List;

final class TouchActions {
    // Windows virtual-key codes, followed by mouse actions shared with android_input.h.
    static final int LEFT_CLICK = 256, RIGHT_CLICK = 257, MIDDLE_CLICK = 258;
    static final int WHEEL_UP = 259, WHEEL_DOWN = 260;
    static final int MOVE_STICK = 261, CURSOR_STICK = 262;
    static final int AUTO_ABILITY = 263;
    static final int TARGET_ATTACK = 264;
    static final int ESC = 27, ENTER = 13, TAB = 9, SPACE = 32;
    // Must match android_control_bits in android_input.h.
    private static final int CONTROL_BITS = 9;

    static final class Action {
        final int code;
        final String caption;
        private final int description;

        Action(int code, String caption, int description) {
            this.code = code;
            this.caption = caption;
            this.description = description;
        }

        String label(Context context) {
            if (isStick()) return context.getString(description);
            return description == 0 ? caption : caption + " · " + context.getString(description);
        }

        boolean isStick() {
            return code == MOVE_STICK || code == CURSOR_STICK;
        }

        boolean availableInMenus() {
            return code == CURSOR_STICK || (code >= LEFT_CLICK && code <= WHEEL_DOWN)
                || code == ESC || code == ENTER || code == TAB
                || code == 8 || (code >= 33 && code <= 40);
        }

        boolean canCombine() {
            return code <= MIDDLE_CLICK;
        }

        boolean isModifier() {
            return code >= 16 && code <= 18;
        }
    }

    static final List<Action> ALL = actions();

    private TouchActions() {}

    static Action find(int code) {
        for (Action action : ALL) {
            if (action.code == code) return action;
        }
        return null;
    }

    static boolean compatible(Action first, Action second) {
        return first != null && second != null && first != second && first.canCombine() && second.canCombine();
    }

    static int encode(Action first, Action second) {
        if (second == null) return first.code;
        if (second.isModifier() && !first.isModifier()) return second.code | first.code << CONTROL_BITS;
        return first.code | second.code << CONTROL_BITS;
    }

    private static List<Action> actions() {
        List<Action> list = new ArrayList<>();
        add(list, MOVE_STICK, "✥", R.string.touch_move_stick);
        add(list, CURSOR_STICK, "↖", R.string.touch_cursor_stick);
        add(list, AUTO_ABILITY, "✦", R.string.touch_auto_ability);
        add(list, TARGET_ATTACK, "⚔", R.string.touch_target_attack);
        add(list, LEFT_CLICK, "LMB", R.string.pad_left_click);
        add(list, RIGHT_CLICK, "RMB", R.string.pad_right_click);
        add(list, MIDDLE_CLICK, "MMB", R.string.touch_middle_click);
        add(list, WHEEL_UP, "↑ +", R.string.zoom_in);
        add(list, WHEEL_DOWN, "↓ −", R.string.zoom_out);
        add(list, SPACE, "Space", R.string.pad_heal);
        add(list, ESC, "Esc", R.string.pad_back);
        add(list, ENTER, "Enter", R.string.touch_confirm);
        add(list, TAB, "Tab", R.string.touch_overview);
        add(list, 'I', "I", R.string.pad_inventory);
        add(list, 'M', "M", R.string.touch_world_map);
        add(list, 'R', "R", R.string.pad_concentration);
        add(list, 'E', "E", R.string.pad_antidote);
        add(list, 'B', "B", R.string.pad_hirelings);
        add(list, 'A', "A", R.string.pad_collect);
        add(list, 17, "Ctrl", R.string.pad_still);
        add(list, 18, "Alt", R.string.pad_show_items);
        add(list, 16, "Shift", 0);
        add(list, 37, "←", 0);
        add(list, 38, "↑", 0);
        add(list, 39, "→", 0);
        add(list, 40, "↓", 0);
        add(list, 8, "Backspace", 0);
        add(list, 19, "Pause", 0);
        add(list, 33, "Page Up", 0);
        add(list, 34, "Page Down", 0);
        add(list, 35, "End", 0);
        add(list, 36, "Home", 0);
        add(list, 45, "Insert", 0);
        add(list, 46, "Delete", 0);
        for (int digit = 1; digit <= 10; digit++) {
            int key = digit % 10;
            list.add(new Action('0' + key, Integer.toString(key),
                digit <= 5 ? R.string.touch_weapon_slot : R.string.touch_art_slot));
        }
        for (char key = 'A'; key <= 'Z'; key++) {
            if ("ABEIMR".indexOf(key) < 0) add(list, key, Character.toString(key), 0);
        }
        for (int i = 0; i < 12; i++) add(list, 112 + i, "F" + (i + 1), 0);
        for (int i = 0; i < 10; i++) add(list, 96 + i, "Num " + i, 0);
        add(list, 106, "Num *", 0);
        add(list, 107, "Num +", 0);
        add(list, 109, "Num −", 0);
        add(list, 110, "Num .", 0);
        add(list, 111, "Num /", 0);
        add(list, 186, ";", 0);
        add(list, 187, "=", 0);
        add(list, 188, ",", 0);
        add(list, 189, "-", 0);
        add(list, 190, ".", 0);
        add(list, 191, "/", 0);
        add(list, 192, "`", 0);
        add(list, 219, "[", 0);
        add(list, 220, "\\", 0);
        add(list, 221, "]", 0);
        add(list, 222, "'", 0);
        return java.util.Collections.unmodifiableList(list);
    }

    private static void add(List<Action> list, int code, String caption, int description) {
        list.add(new Action(code, caption, description));
    }
}
