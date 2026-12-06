package dev.sacredgold.android;

import android.app.Activity;
import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;
import java.util.function.IntConsumer;

public final class ControlLayoutActivity extends Activity {
    private Context labels;
    private TouchControls controls;
    private TouchControls.Control selected;
    private TextView title;
    private TextView sizeLabel;
    private TextView opacityLabel;
    private SeekBar size;
    private SeekBar opacity;

    @Override
    @SuppressWarnings("deprecation")
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        labels = AppLanguage.context(this);
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);

        FrameLayout screen = new FrameLayout(this);
        screen.setBackgroundColor(0xff11151c);
        controls = new TouchControls(this, null, this::select);
        screen.addView(controls, new FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));

        LinearLayout panel = new LinearLayout(this);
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
        panel.addView(button(labels.getString(R.string.reset), view -> {
            controls.reset();
            select(selected);
        }));

        FrameLayout.LayoutParams panelPlacement = new FrameLayout.LayoutParams(dp(260),
            FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.START | Gravity.CENTER_VERTICAL);
        panelPlacement.setMarginStart(dp(16));
        screen.addView(panel, panelPlacement);

        Button toggle = button(labels.getString(R.string.hide_settings), view -> {
            boolean show = panel.getVisibility() != View.VISIBLE;
            panel.setVisibility(show ? View.VISIBLE : View.GONE);
            ((Button) view).setText(show ? labels.getString(R.string.hide_settings) : labels.getString(R.string.show_settings));
        });
        screen.addView(toggle, corner(Gravity.START));
        screen.addView(button(labels.getString(R.string.done), view -> finish()), corner(Gravity.END));
        setContentView(screen);
        select(TouchControls.Control.INVENTORY);
    }

    private void select(TouchControls.Control control) {
        selected = control;
        controls.choose(control);
        title.setText(labels.getString(control.label));
        int diameter = controls.size(control);
        int percent = controls.opacity(control);
        size.setProgress(diameter - TouchControls.MIN_SIZE);
        opacity.setProgress(percent - TouchControls.MIN_OPACITY);
        sizeLabel.setText(labels.getString(R.string.control_size_value, diameter));
        opacityLabel.setText(labels.getString(R.string.control_opacity_value, percent));
    }

    private SeekBar slider(LinearLayout parent, String label, int max, IntConsumer changed) {
        SeekBar slider = new SeekBar(this);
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
        TextView view = new TextView(this);
        view.setTextColor(color);
        view.setTextSize(size);
        return view;
    }

    private Button button(String text, View.OnClickListener click) {
        Button button = new Button(this);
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
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
}
