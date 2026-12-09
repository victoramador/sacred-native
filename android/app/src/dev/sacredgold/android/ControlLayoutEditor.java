package dev.sacredgold.android;

import android.app.AlertDialog;
import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Switch;
import android.widget.TextView;
import java.util.function.IntConsumer;

final class ControlLayoutEditor {
    private final Context context;
    private final Context labels;
    private TouchControls controls;
    private TouchControls.ControlView selected;
    private TextView title;
    private TextView sizeLabel;
    private TextView opacityLabel;
    private SeekBar size;
    private SeekBar opacity;
    private Button layoutButton, add, addCombination, action, secondAction, remove;
    private Switch cursorOnly;
    private TouchControls.Layout layout;

    ControlLayoutEditor(Context context, TouchControls.Layout layout) {
        this.context = context;
        this.labels = AppLanguage.context(context);
        this.layout = layout;
    }

    int layoutMode() { return layout.ordinal(); }

    View createView(Runnable done) {
        FrameLayout screen = new FrameLayout(context);
        screen.setBackgroundColor(0xff11151c);
        controls = new TouchControls(context, null, null, this::select);
        screen.addView(controls, new FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));

        LinearLayout panel = new LinearLayout(context);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(dp(16), dp(12), dp(16), dp(12));
        GradientDrawable background = new GradientDrawable();
        background.setColor(0xff232936);
        background.setCornerRadius(dp(14));
        panel.setBackground(background);

        title = text(18, Color.WHITE);
        panel.addView(title);
        TextView instructions = text(13, 0xffc7cfdf);
        instructions.setText(labels.getString(R.string.control_editor_instruction));
        panel.addView(instructions);
        layoutButton = button(labels.getString(layout.label), view -> chooseLayout());
        panel.addView(layoutButton);
        add = button(labels.getString(R.string.touch_add), view -> chooseAction(true, false));
        panel.addView(add);
        addCombination = button(labels.getString(R.string.touch_add_combination), view -> chooseAction(true, true));
        panel.addView(addCombination);
        action = button(labels.getString(R.string.touch_assign), view -> chooseAction(false, false));
        panel.addView(action);
        secondAction = button(labels.getString(R.string.touch_second_action), view -> chooseSecondAction(selected, selected.action));
        panel.addView(secondAction);

        sizeLabel = text(14, Color.WHITE);
        panel.addView(sizeLabel);
        size = slider(panel, labels.getString(R.string.control_size), TouchControls.MAX_SIZE - TouchControls.MIN_SIZE, value -> {
            int diameter = value + TouchControls.MIN_SIZE;
            controls.changeSize(selected, diameter);
            sizeLabel.setText(labels.getString(R.string.control_size_value, diameter));
        });

        opacityLabel = text(14, Color.WHITE);
        panel.addView(opacityLabel);
        opacity = slider(panel, labels.getString(R.string.control_opacity), 100 - TouchControls.MIN_OPACITY, value -> {
            int percent = value + TouchControls.MIN_OPACITY;
            controls.changeOpacity(selected, percent);
            opacityLabel.setText(labels.getString(R.string.control_opacity_value, percent));
        });
        remove = button(labels.getString(R.string.touch_remove), view -> {
            controls.removeButton(selected);
            select(controls.first());
        });
        panel.addView(remove);
        cursorOnly = new Switch(context);
        cursorOnly.setTextColor(Color.WHITE);
        cursorOnly.setText(labels.getString(R.string.touch_cursor_only));
        cursorOnly.setChecked(TouchControls.cursorOnly(context));
        cursorOnly.setOnCheckedChangeListener((view, checked) -> controls.setCursorOnly(checked));
        panel.addView(cursorOnly);
        panel.addView(button(labels.getString(R.string.reset), view ->
            new AlertDialog.Builder(context).setMessage(labels.getString(R.string.touch_reset_layout))
                .setNegativeButton(android.R.string.cancel, null)
                .setPositiveButton(labels.getString(R.string.reset), (dialog, which) -> {
                    controls.reset();
                    select(controls.first());
                }).show()));

        ScrollView settings = new ScrollView(context);
        settings.addView(panel);
        FrameLayout.LayoutParams panelPlacement = new FrameLayout.LayoutParams(dp(260),
            FrameLayout.LayoutParams.MATCH_PARENT, Gravity.CENTER_HORIZONTAL | Gravity.TOP);
        panelPlacement.topMargin = dp(62);
        panelPlacement.bottomMargin = dp(12);
        screen.addView(settings, panelPlacement);

        Button toggle = button(labels.getString(R.string.hide_settings), view -> {
            boolean show = settings.getVisibility() != View.VISIBLE;
            settings.setVisibility(show ? View.VISIBLE : View.GONE);
            ((Button) view).setText(show ? labels.getString(R.string.hide_settings) : labels.getString(R.string.show_settings));
        });
        screen.addView(toggle, corner(Gravity.START));
        screen.addView(button(labels.getString(R.string.done), view -> done.run()), corner(Gravity.END));
        controls.setLayout(layout);
        select(controls.first());
        return screen;
    }

    private void select(TouchControls.ControlView control) {
        selected = control;
        controls.choose(control);
        add.setEnabled(controls.canAdd());
        addCombination.setEnabled(controls.canAdd());
        boolean hasSelection = control != null;
        title.setText(hasSelection ? control.label(labels) : labels.getString(R.string.touch_controls));
        for (View view : new View[] {action, sizeLabel, size, opacityLabel, opacity, remove}) {
            view.setVisibility(hasSelection ? View.VISIBLE : View.GONE);
        }
        secondAction.setVisibility(hasSelection && control.action.canCombine() ? View.VISIBLE : View.GONE);
        if (!hasSelection) return;
        int diameter = control.size;
        int percent = control.opacity;
        size.setProgress(diameter - TouchControls.MIN_SIZE);
        opacity.setProgress(percent - TouchControls.MIN_OPACITY);
        sizeLabel.setText(labels.getString(R.string.control_size_value, diameter));
        opacityLabel.setText(labels.getString(R.string.control_opacity_value, percent));
    }

    private void chooseLayout() {
        TouchControls.Layout[] layouts = TouchControls.Layout.values();
        String[] options = new String[layouts.length];
        for (TouchControls.Layout option : layouts) options[option.ordinal()] = labels.getString(option.label);
        new AlertDialog.Builder(context).setTitle(labels.getString(R.string.touch_layout_select))
            .setSingleChoiceItems(options, layout.ordinal(), (dialog, index) -> {
                layout = layouts[index];
                controls.setLayout(layout);
                layoutButton.setText(options[index]);
                select(controls.first());
                dialog.dismiss();
            }).setNegativeButton(android.R.string.cancel, null).show();
    }

    private void chooseAction(boolean adding, boolean combination) {
        TouchControls.ControlView target = selected;
        java.util.List<TouchActions.Action> choices = new java.util.ArrayList<>();
        for (TouchActions.Action choice : TouchActions.ALL) {
            if ((!combination || choice.canCombine()) && controls.canAssign(choice, adding ? null : target)) choices.add(choice);
        }
        String[] options = new String[choices.size()];
        int current = -1;
        for (int i = 0; i < options.length; i++) {
            TouchActions.Action choice = choices.get(i);
            options[i] = choice.label(labels);
            if (!adding && target != null && target.action == choice) current = i;
        }
        new AlertDialog.Builder(context).setTitle(labels.getString(R.string.touch_assign))
            .setSingleChoiceItems(options, current, (dialog, index) -> {
                TouchActions.Action choice = choices.get(index);
                dialog.dismiss();
                if (combination) {
                    chooseSecondAction(null, choice);
                } else if (adding) {
                    select(controls.addButton(choice));
                } else if (target != null) {
                    controls.changeAction(target, choice);
                    select(target);
                }
            })
            .setNegativeButton(android.R.string.cancel, null).show();
    }

    private void chooseSecondAction(TouchControls.ControlView target, TouchActions.Action first) {
        java.util.List<TouchActions.Action> choices = new java.util.ArrayList<>();
        if (target != null) choices.add(null);
        for (TouchActions.Action choice : TouchActions.ALL) {
            if (TouchActions.compatible(first, choice)) choices.add(choice);
        }
        String[] options = new String[choices.size()];
        int current = -1;
        for (int i = 0; i < options.length; i++) {
            TouchActions.Action choice = choices.get(i);
            options[i] = choice == null ? labels.getString(R.string.touch_single_action) : choice.label(labels);
            if (target != null && target.secondary == choice) current = i;
        }
        new AlertDialog.Builder(context).setTitle(labels.getString(R.string.touch_second_action))
            .setSingleChoiceItems(options, current, (dialog, index) -> {
                dialog.dismiss();
                if (target == null) {
                    select(controls.addButton(first, choices.get(index)));
                } else {
                    controls.changeSecondAction(target, choices.get(index));
                    select(target);
                }
            }).setNegativeButton(android.R.string.cancel, null).show();
    }

    private SeekBar slider(LinearLayout parent, String label, int max, IntConsumer changed) {
        SeekBar slider = new SeekBar(context);
        slider.setContentDescription(label);
        slider.setMax(max);
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar bar, int value, boolean fromUser) {
                if (fromUser) {
                    changed.accept(value);
                }
            }

            @Override
            public void onStartTrackingTouch(SeekBar bar) {}

            @Override
            public void onStopTrackingTouch(SeekBar bar) {}
        });
        parent.addView(slider, new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, dp(36)));
        return slider;
    }

    private TextView text(int size, int color) {
        TextView view = new TextView(context);
        view.setTextColor(color);
        view.setTextSize(size);
        return view;
    }

    private Button button(String text, View.OnClickListener click) {
        Button button = new Button(context);
        button.setText(text);
        button.setAllCaps(false);
        button.setOnClickListener(click);
        return button;
    }

    private FrameLayout.LayoutParams corner(int gravity) {
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.TOP | gravity);
        params.setMarginStart(dp(16));
        params.setMarginEnd(dp(16));
        params.topMargin = dp(8);
        return params;
    }

    private int dp(int value) {
        return Math.round(value * context.getResources().getDisplayMetrics().density);
    }
}
