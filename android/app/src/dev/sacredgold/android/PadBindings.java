package dev.sacredgold.android;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.List;

final class PadBindings {
    private static final String COMBINATION = "combine-";

    enum Button {
        A("A / ✕"), B("B / ○"), X("X / □"), Y("Y / △"),
        LB("LB / L1"), RB("RB / R1"), LT("LT / L2"), RT("RT / R2"),
        L3("LS / L3"), R3("RS / R3"), BACK("View / Create"), START("Menu / Options"),
        UP("↑", true), DOWN("↓", true), LEFT("←", true), RIGHT("→", true);

        private final String label;
        private final boolean direction;

        Button(String label) { this(label, false); }

        Button(String label, boolean direction) {
            this.label = label;
            this.direction = direction;
        }

        String label(Context context) {
            return direction ? AppLanguage.text(context, R.string.pad_dpad, label) : label;
        }
    }

    enum Action {
        DEFAULT("default", R.string.pad_default),
        NONE("none", R.string.pad_none),
        LEFT_CLICK("left-click", R.string.pad_left_click),
        RIGHT_CLICK("right-click", R.string.pad_right_click),
        HEAL("heal", R.string.pad_heal),
        CONCENTRATION("concentration", R.string.pad_concentration),
        ANTIDOTE("antidote", R.string.pad_antidote),
        HEAL_HIRELINGS("heal-hirelings", R.string.pad_hirelings),
        OVERVIEW("overview", R.string.pad_overview),
        WORLD_MAP("world-map", R.string.pad_world_map),
        INVENTORY("inventory", R.string.pad_inventory),
        COLLECT("collect", R.string.pad_collect),
        BACK("back", R.string.pad_back),
        PAUSE("pause", R.string.pad_pause),
        STAND_STILL("stand-still", R.string.pad_still),
        SHOW_ITEMS("show-items", R.string.pad_show_items),
        NAV_UP("nav-up", R.string.pad_nav_up),
        NAV_DOWN("nav-down", R.string.pad_nav_down),
        NAV_LEFT("nav-left", R.string.pad_nav_left),
        NAV_RIGHT("nav-right", R.string.pad_nav_right),
        PREVIOUS_TAB("previous-tab", R.string.pad_previous_tab),
        NEXT_TAB("next-tab", R.string.pad_next_tab),
        LEFT_WINDOW("left-window", R.string.pad_left_window),
        RIGHT_WINDOW("right-window", R.string.pad_right_window),
        WEAPON_1("weapon-1", R.string.pad_weapon, 1),
        WEAPON_2("weapon-2", R.string.pad_weapon, 2),
        WEAPON_3("weapon-3", R.string.pad_weapon, 3),
        WEAPON_4("weapon-4", R.string.pad_weapon, 4),
        WEAPON_5("weapon-5", R.string.pad_weapon, 5),
        ART_1("art-1", R.string.pad_art, 1),
        ART_2("art-2", R.string.pad_art, 2),
        ART_3("art-3", R.string.pad_art, 3),
        ART_4("art-4", R.string.pad_art, 4),
        ART_5("art-5", R.string.pad_art, 5);

        final String id;
        private final int label, slot;

        Action(String id, int label) { this(id, label, 0); }

        Action(String id, int label, int slot) {
            this.id = id;
            this.label = label;
            this.slot = slot;
        }

        String label(Context context) {
            return slot == 0 ? AppLanguage.text(context, label) : AppLanguage.text(context, label, slot);
        }

        static Action fromId(String id) {
            for (Action action : values()) {
                if (action.id.equals(id)) return action;
            }
            return DEFAULT;
        }
    }

    static final class Combination {
        final TouchActions.Action first, second;

        Combination(TouchActions.Action first, TouchActions.Action second) {
            this.first = first;
            this.second = second;
        }

        String label(Context context) {
            return first.label(context) + " + " + second.label(context);
        }
    }

    private PadBindings() {}

    static Action selected(Context context, Button button) {
        return Action.fromId(preferences(context).getString(button.name(), null));
    }

    static Combination combination(Context context, Button button) {
        String saved = preferences(context).getString(button.name(), "");
        if (!saved.startsWith(COMBINATION)) return null;
        int separator = saved.indexOf('+', COMBINATION.length());
        if (separator < 0) return null;
        try {
            TouchActions.Action first = TouchActions.find(Integer.parseInt(saved.substring(COMBINATION.length(), separator)));
            TouchActions.Action second = TouchActions.find(Integer.parseInt(saved.substring(separator + 1)));
            return TouchActions.compatible(first, second) ? new Combination(first, second) : null;
        } catch (NumberFormatException invalid) {
            return null;
        }
    }

    static void set(Context context, Button button, Action action) {
        SharedPreferences.Editor edit = preferences(context).edit();
        if (action == Action.DEFAULT) edit.remove(button.name());
        else edit.putString(button.name(), action.id);
        edit.apply();
    }

    static void setCombination(Context context, Button button, Combination combination) {
        preferences(context).edit().putString(button.name(),
            COMBINATION + combination.first.code + "+" + combination.second.code).apply();
    }

    static void reset(Context context) {
        preferences(context).edit().clear().apply();
    }

    static List<String> arguments(Context context) {
        List<String> arguments = new ArrayList<>();
        for (String line : bindings(context)) arguments.add("--android-pad-bind=" + line);
        return arguments;
    }

    static List<String> bindings(Context context) {
        List<String> arguments = new ArrayList<>();
        for (Button button : Button.values()) {
            Combination combination = combination(context, button);
            Action action = selected(context, button);
            String binding = combination != null ? COMBINATION + TouchActions.encode(combination.first, combination.second)
                : action != Action.DEFAULT ? action.id : null;
            if (binding != null) arguments.add(button.name() + ":" + binding);
        }
        return arguments;
    }

    private static SharedPreferences preferences(Context context) {
        return context.getSharedPreferences("pad_bindings", Context.MODE_PRIVATE);
    }
}
