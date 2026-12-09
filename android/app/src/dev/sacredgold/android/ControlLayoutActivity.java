package dev.sacredgold.android;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;

public final class ControlLayoutActivity extends Activity {
    private static final String LAYOUT = "touch_layout";
    private ControlLayoutEditor editor;

    @Override
    @SuppressWarnings("deprecation")
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
        TouchControls.Layout layout = state == null ? TouchControls.Layout.GAME
            : TouchControls.Layout.fromUiMode(state.getInt(LAYOUT));
        editor = new ControlLayoutEditor(this, layout);
        setContentView(editor.createView(this::finish));
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        state.putInt(LAYOUT, editor.layoutMode());
        super.onSaveInstanceState(state);
    }
}
