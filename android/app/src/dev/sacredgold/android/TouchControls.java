package dev.sacredgold.android;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.util.Log;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import java.util.function.Consumer;
import java.util.function.IntPredicate;

final class TouchControls extends FrameLayout {
    static final int MIN_SIZE = 42;
    static final int MAX_SIZE = 110;
    static final int MIN_OPACITY = 25;

    enum Control {
        INVENTORY(1, R.string.inventory, .24f, 0xffe6c875),
        ABILITY(2, R.string.ability, .37f, 0xffecc28b),
        HEALING(3, R.string.health_potion, .50f, 0xfffa9d91),
        CONCENTRATION(4, R.string.concentration_potion, .63f, 0xff9edcfe),
        MENU(5, R.string.menu, .76f, 0xffebebeb),
        ZOOM_IN(6, R.string.zoom_in, .08f, .43f, 0xffe6edf2),
        ZOOM_OUT(7, R.string.zoom_out, .08f, .57f, 0xffe6edf2);

        final int action;
        final int label;
        final float defaultX, defaultY;
        final int color;

        Control(int action, int label, float defaultY, int color) {
            this(action, label, .92f, defaultY, color);
        }

        Control(int action, int label, float defaultX, float defaultY, int color) {
            this.action = action;
            this.label = label;
            this.defaultX = defaultX;
            this.defaultY = defaultY;
            this.color = color;
        }
    }

    private static final int DEFAULT_SIZE = 52;
    private static final int DEFAULT_OPACITY = 82;
    private static final long GAME_UI_POLL_MS = 100;
    private static final float INVENTORY_CLOSE_X = .09f, INVENTORY_CLOSE_Y = .22f;

    private enum GameUi { PLAYING, INVENTORY, MENU }

    private static native int nativeUiMode();

    private static GameUi gameUi() {
        int mode = nativeUiMode();
        return mode == 1 ? GameUi.INVENTORY : mode == 2 ? GameUi.MENU : GameUi.PLAYING;
    }

    private final ControlView[] buttons = new ControlView[Control.values().length];
    private final SharedPreferences preferences;
    private final Context labels;
    private final boolean gameControls;
    private final Runnable gameUiPoll = this::pollGameUi;
    private boolean gameUiAvailable = true;
    private GameUi shownUi = GameUi.PLAYING;
    private Control selected;

    TouchControls(Context context, IntPredicate trigger, Consumer<Control> choose) {
        super(context);
        labels = AppLanguage.context(context);
        gameControls = choose == null;
        boolean haptics = gameControls && AppSettings.hapticControls(context);
        preferences = context.getSharedPreferences("touch_controls", Context.MODE_PRIVATE);
        for (Control control : Control.values()) {
            ControlView button = new ControlView(context, control, labels.getString(control.label));
            load(button);
            buttons[control.ordinal()] = button;
            addView(button);
            if (gameControls) {
                button.setOnClickListener(view -> {
                    if (button.closeInventory) {
                        GameUi liveUi = gameUi();
                        if (liveUi != GameUi.INVENTORY) {
                            showGameUi(liveUi);
                            return;
                        }
                    }
                    // I toggles Backpack but switches to it from Combat Arts or Combo. Esc closes every page.
                    int action = button.closeInventory ? Control.MENU.action : control.action;
                    if (trigger.test(action) && haptics) {
                        view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
                    }
                });
                button.setFocusable(true);
            } else {
                button.setOnTouchListener(new Drag(button, choose));
                button.setOnClickListener(view -> choose.accept(control));
            }
        }
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        monitorGameUi();
    }

    @Override
    protected void onDetachedFromWindow() {
        removeCallbacks(gameUiPoll);
        super.onDetachedFromWindow();
    }

    @Override
    protected void onWindowVisibilityChanged(int visibility) {
        super.onWindowVisibilityChanged(visibility);
        monitorGameUi();
    }

    private void monitorGameUi() {
        if (!gameControls || !gameUiAvailable) {
            return;
        }
        removeCallbacks(gameUiPoll);
        if (isAttachedToWindow() && getWindowVisibility() == VISIBLE) {
            post(gameUiPoll);
        }
    }

    private void pollGameUi() {
        if (!isAttachedToWindow() || getWindowVisibility() != VISIBLE) {
            return;
        }
        try {
            showGameUi(gameUi());
            postDelayed(gameUiPoll, GAME_UI_POLL_MS);
        } catch (UnsatisfiedLinkError unavailable) {
            gameUiAvailable = false;
            showGameUi(GameUi.PLAYING);
            Log.w("SacredControls", "Native UI state unavailable", unavailable);
        }
    }

    private void showGameUi(GameUi mode) {
        if (shownUi == mode) {
            return;
        }
        shownUi = mode;
        for (ControlView button : buttons) {
            boolean inventory = button.control == Control.INVENTORY;
            boolean close = inventory && mode == GameUi.INVENTORY;
            boolean interactive = mode == GameUi.PLAYING || close;
            button.setAlpha(interactive ? button.opacity / 100f : 0f);
            button.setClickable(interactive);
            button.setFocusable(interactive);
            button.setImportantForAccessibility(interactive ? IMPORTANT_FOR_ACCESSIBILITY_YES
                : IMPORTANT_FOR_ACCESSIBILITY_NO);
            if (inventory) {
                button.closeInventory = close;
                button.setContentDescription(labels.getString(close ? R.string.close_inventory : button.control.label));
                position(button);
            }
            button.invalidate();
        }
        invalidate();
    }

    private void load(ControlView button) {
        String key = button.control.name();
        button.x = preferences.getFloat(key + "_x", button.control.defaultX);
        button.y = preferences.getFloat(key + "_y", button.control.defaultY);
        button.size = preferences.getInt(key + "_size", DEFAULT_SIZE);
        button.opacity = preferences.getInt(key + "_opacity", DEFAULT_OPACITY);
        appearance(button);
    }

    void choose(Control control) {
        selected = control;
        for (ControlView button : buttons) {
            button.setSelected(button.control == selected);
            button.invalidate();
        }
    }

    int size(Control control) {
        return buttons[control.ordinal()].size;
    }

    int opacity(Control control) {
        return buttons[control.ordinal()].opacity;
    }

    void changeSize(Control control, int value) {
        ControlView button = buttons[control.ordinal()];
        button.size = value;
        appearance(button);
        position(button);
        save(button);
    }

    void changeOpacity(Control control, int value) {
        ControlView button = buttons[control.ordinal()];
        button.opacity = value;
        button.setAlpha(value / 100f);
        save(button);
    }

    void reset() {
        preferences.edit().clear().apply();
        for (ControlView button : buttons) {
            load(button);
            position(button);
        }
    }

    private void save(ControlView button) {
        String key = button.control.name();
        preferences.edit().putFloat(key + "_x", button.x).putFloat(key + "_y", button.y)
            .putInt(key + "_size", button.size).putInt(key + "_opacity", button.opacity).apply();
    }

    private void appearance(ControlView button) {
        int diameter = pixels(button.size);
        button.setLayoutParams(new LayoutParams(diameter, diameter));
        button.setAlpha(button.opacity / 100f);
    }

    @Override
    protected void onLayout(boolean changed, int left, int top, int right, int bottom) {
        super.onLayout(changed, left, top, right, bottom);
        for (ControlView button : buttons) {
            position(button);
        }
    }

    private void position(ControlView button) {
        float radius = pixels(button.size) / 2f;
        boolean closeInventory = button.closeInventory;
        float x = closeInventory ? INVENTORY_CLOSE_X : button.x;
        float y = closeInventory ? INVENTORY_CLOSE_Y : button.y;
        button.setTranslationX(clampCenter(x * getWidth(), getWidth(), radius) - radius);
        button.setTranslationY(clampCenter(y * getHeight(), getHeight(), radius) - radius);
    }

    private static float clampCenter(float value, int extent, float radius) {
        if (extent < radius * 2f) {
            return extent / 2f;
        }
        return Math.max(radius, Math.min(value, extent - radius));
    }

    private int pixels(int dp) {
        return Math.round(dp * getResources().getDisplayMetrics().density);
    }

    private final class Drag implements View.OnTouchListener {
        private final ControlView button;
        private final Consumer<Control> choose;
        private float startX, startY, centerX, centerY;

        Drag(ControlView button, Consumer<Control> choose) {
            this.button = button;
            this.choose = choose;
        }

        @Override
        public boolean onTouch(View view, MotionEvent event) {
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    startX = event.getRawX();
                    startY = event.getRawY();
                    centerX = button.getTranslationX() + button.getWidth() / 2f;
                    centerY = button.getTranslationY() + button.getHeight() / 2f;
                    choose.accept(button.control);
                    return true;
                case MotionEvent.ACTION_MOVE:
                    float radius = pixels(button.size) / 2f;
                    button.x = clampCenter(centerX + event.getRawX() - startX, getWidth(), radius) / getWidth();
                    button.y = clampCenter(centerY + event.getRawY() - startY, getHeight(), radius) / getHeight();
                    position(button);
                    return true;
                case MotionEvent.ACTION_UP:
                    view.performClick();
                    save(button);
                    return true;
                case MotionEvent.ACTION_CANCEL:
                    save(button);
                    return true;
                default:
                    return true;
            }
        }
    }

    private static final class ControlView extends View {
        final Control control;
        final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Path icon = new Path();
        float x, y;
        int size, opacity;
        boolean closeInventory;

        ControlView(Context context, Control control, String label) {
            super(context);
            this.control = control;
            setContentDescription(label);
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
        }

        @Override
        public CharSequence getAccessibilityClassName() {
            return Button.class.getName();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            canvas.save();
            canvas.scale(getWidth() / 48f, getHeight() / 48f);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(isPressed() ? 0xff444853 : 0xff1a1e27);
            canvas.drawCircle(24, 24, 22, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setColor(control.color);
            paint.setStrokeWidth(isSelected() ? 2.6f : 1.4f);
            canvas.drawCircle(24, 24, 21, paint);
            paint.setStrokeWidth(2.1f);
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setStrokeJoin(Paint.Join.ROUND);
            drawIcon(canvas);
            canvas.restore();
        }

        private void drawIcon(Canvas canvas) {
            switch (control) {
                case INVENTORY:
                    if (closeInventory) {
                        canvas.drawLine(18, 18, 30, 30, paint);
                        canvas.drawLine(30, 18, 18, 30, paint);
                        break;
                    }
                    canvas.drawRoundRect(15, 17, 33, 33, 3, 3, paint);
                    canvas.drawRoundRect(20, 13, 28, 17, 2, 2, paint);
                    canvas.drawLine(16, 23, 32, 23, paint);
                    canvas.drawLine(24, 23, 24, 27, paint);
                    break;
                case ABILITY:
                    icon.reset();
                    icon.moveTo(26, 13);
                    icon.lineTo(16, 26);
                    icon.lineTo(23, 26);
                    icon.lineTo(21, 35);
                    icon.lineTo(32, 22);
                    icon.lineTo(25, 22);
                    icon.close();
                    canvas.drawPath(icon, paint);
                    break;
                case HEALING:
                    bottle(canvas);
                    canvas.drawLine(24, 24, 24, 30, paint);
                    canvas.drawLine(21, 27, 27, 27, paint);
                    break;
                case CONCENTRATION:
                    bottle(canvas);
                    canvas.drawLine(21, 28, 27, 28, paint);
                    canvas.drawPoint(25, 24, paint);
                    break;
                case MENU:
                    for (int row = 17; row <= 31; row += 7) {
                        canvas.drawLine(16, row, 32, row, paint);
                    }
                    break;
                case ZOOM_IN:
                    canvas.drawLine(24, 16, 24, 32, paint);
                    canvas.drawLine(16, 24, 32, 24, paint);
                    break;
                case ZOOM_OUT:
                    canvas.drawLine(16, 24, 32, 24, paint);
                    break;
            }
        }

        private void bottle(Canvas canvas) {
            canvas.drawRoundRect(17, 20, 31, 34, 4, 4, paint);
            canvas.drawRect(21, 14, 27, 20, paint);
        }
    }
}
