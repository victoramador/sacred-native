package dev.sacredgold.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

final class PadBindingDialogs {
    private PadBindingDialogs() {}

    static void show(Activity activity, Runnable changed) {
        PadBindings.Button[] buttons = PadBindings.Button.values();
        String[] rows = new String[buttons.length];
        for (int i = 0; i < buttons.length; ++i) {
            rows[i] = buttons[i].label(activity) + " · " + label(activity, buttons[i]);
        }
        new AlertDialog.Builder(activity).setTitle(text(activity, R.string.pad_bindings))
            .setItems(rows, (dialog, index) -> choose(activity, buttons[index], changed))
            .setNegativeButton(android.R.string.cancel, null).show();
    }

    private static String text(Activity activity, int id) { return AppLanguage.text(activity, id); }

    static String label(Activity activity, PadBindings.Button button) {
        PadBindings.Combination combination = PadBindings.combination(activity, button);
        return combination == null ? PadBindings.selected(activity, button).label(activity)
            : combination.label(AppLanguage.context(activity));
    }

    static void choose(Activity activity, PadBindings.Button button, Runnable changed) {
        PadBindings.Action[] actions = PadBindings.Action.values();
        String[] labels = new String[actions.length + 1];
        labels[0] = text(activity, R.string.pad_combine);
        for (int i = 0; i < actions.length; i++) labels[i + 1] = actions[i].label(activity);
        PadBindings.Combination combination = PadBindings.combination(activity, button);
        int selected = combination != null ? 0 : PadBindings.selected(activity, button).ordinal() + 1;
        new AlertDialog.Builder(activity).setTitle(button.label(activity))
            .setSingleChoiceItems(labels, selected, (dialog, index) -> {
                dialog.dismiss();
                if (index == 0) {
                    choosePadCombinationAction(activity, R.string.pad_first_action, null, combination, first ->
                        choosePadCombinationAction(activity, R.string.touch_second_action, first, combination, second -> {
                            PadBindings.setCombination(activity, button, new PadBindings.Combination(first, second));
                            changed.run();
                        }));
                } else {
                    PadBindings.set(activity, button, actions[index - 1]);
                    changed.run();
                }
            }).setNegativeButton(android.R.string.cancel, null).show();
    }

    private static void choosePadCombinationAction(Activity activity, int title, TouchActions.Action first, PadBindings.Combination current,
                                            Consumer<TouchActions.Action> chosen) {
        List<TouchActions.Action> choices = new ArrayList<>();
        for (TouchActions.Action action : TouchActions.ALL) {
            if (first == null ? action.canCombine() : TouchActions.compatible(first, action)) choices.add(action);
        }
        Context context = AppLanguage.context(activity);
        String[] labels = new String[choices.size()];
        for (int i = 0; i < labels.length; i++) labels[i] = choices.get(i).label(context);
        int selected = current == null ? -1 : choices.indexOf(first == null ? current.first : current.second);
        new AlertDialog.Builder(activity).setTitle(text(activity, title))
            .setSingleChoiceItems(labels, selected, (dialog, index) -> {
                dialog.dismiss();
                chosen.accept(choices.get(index));
            }).setNegativeButton(android.R.string.cancel, null).show();
    }
}
