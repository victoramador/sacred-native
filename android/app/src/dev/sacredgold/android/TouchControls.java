package dev.sacredgold.android;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.Log;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.function.Consumer;

final class TouchControls extends FrameLayout {
    static final int MIN_SIZE = 42, MAX_SIZE = 110, MIN_OPACITY = 0;
    private static final int MAX_BUTTONS = 24;
    private static final int DEFAULT_SIZE = 52, DEFAULT_OPACITY = 82;
    private static final int STICK_SIZE = 96;
    private static final int RELEASE = 0, PRESS = 1, TAP = 2;
    static final int CANCEL = 3;
    private static final String PREFERENCES = "touch_controls", ORDER = "button_order";
    private static final String CURSOR_ONLY = "cursor_only";
    private static final class Preset {
        final String id;
        final int action, second, size, opacity;
        final float x, y;

        Preset(String id, int action, int second, float x, float y, int size, int opacity) {
            this.id = id;
            this.action = action;
            this.second = second;
            this.x = x;
            this.y = y;
            this.size = size;
            this.opacity = opacity;
        }
    }
    private static final Preset[] DEFAULTS = {
        new Preset("PRESET_1", 262, 0, 0.73586310f, 0.72368421f, 110, 25),
        new Preset("PRESET_2", 261, 0, 0.27083333f, 0.72450658f, 110, 25),
        new Preset("PRESET_3", 256, 0, 0.12797619f, 0.65378289f, 96, 25),
        new Preset("PRESET_4", 257, 0, 0.86142113f, 0.38281250f, 84, 25),
        new Preset("PRESET_5", 263, 0, 0.91964286f, 0.62171053f, 75, 25),
        new Preset("PRESET_6", 264, 0, 0.90736607f, 0.87582237f, 75, 25),
        new Preset("PRESET_7", 259, 0, 0.04854911f, 0.22162829f, 52, 25),
        new Preset("PRESET_8", 260, 0, 0.05189732f, 0.39597039f, 52, 25),
        new Preset("PRESET_9", 17, 0, 0.82161458f, 0.55222039f, 52, 25),
        new Preset("PRESET_10", 258, 0, 0.73902530f, 0.11718750f, 52, 25),
        new Preset("PRESET_11", 18, 0, 0.94661458f, 0.34087171f, 52, 25),
        new Preset("PRESET_12", 257, 17, 0.72377232f, 0.34991776f, 52, 25),
        new Preset("PRESET_13", 257, 16, 0.80561756f, 0.90090461f, 52, 25),
    };
    private static final String DEFAULT_ORDER = defaultOrder();

    private static String defaultOrder() {
        String[] ids = new String[DEFAULTS.length];
        for (int i = 0; i < ids.length; ++i) ids[i] = DEFAULTS[i].id;
        return String.join(",", ids);
    }

    private static Preset preset(String id) {
        for (Preset entry : DEFAULTS) if (entry.id.equals(id)) return entry;
        return null;
    }

    enum Layout {
        GAME("", R.string.touch_layout_game),
        INVENTORY("inventory.", R.string.touch_layout_inventory),
        MENUS("menus.", R.string.touch_layout_menus);

        final String prefix;
        final int label;

        Layout(String prefix, int label) {
            this.prefix = prefix;
            this.label = label;
        }

        static Layout fromUiMode(int mode) {
            return mode == 1 ? INVENTORY : mode == 2 ? MENUS : GAME;
        }
    }

    @FunctionalInterface
    interface Input {
        boolean send(int action, int phase);
    }

    @FunctionalInterface
    interface StickInput {
        void send(int stick, float x, float y, boolean active);
    }

    private final Map<String, ControlView> buttons = new LinkedHashMap<>();
    private final SharedPreferences preferences;
    private final Context labels;
    private final Input input;
    private final StickInput sticks;
    private final Consumer<ControlView> select;
    private final boolean haptics;
    private final Runnable gameUiPoll = this::pollGameUi;
    private Layout layout = Layout.GAME;
    private Consumer<Layout> onLayoutChanged;

    private static native int nativeUiMode();

    TouchControls(Context context, Input input, StickInput sticks, Consumer<ControlView> select) {
        super(context);
        this.input = input;
        this.sticks = sticks;
        this.select = select;
        labels = AppLanguage.context(context);
        haptics = input != null && AppSettings.hapticControls(context);
        preferences = preferences(context);
        setMotionEventSplittingEnabled(true);
        loadButtons();
    }

    static boolean cursorOnly(Context context) {
        return preferences(context).getBoolean(CURSOR_ONLY, false);
    }

    static boolean hasGamepadControls(Context context) {
        SharedPreferences saved = preferences(context);
        for (Layout layout : Layout.values()) {
            for (String id : saved.getString(layout.prefix + ORDER, DEFAULT_ORDER).split(",")) {
                Preset fallback = preset(id);
                int action = saved.getInt(layout.prefix + id + "_action", fallback == null ? 0 : fallback.action);
                if (action == TouchActions.MOVE_STICK || action == TouchActions.CURSOR_STICK
                    || action == TouchActions.AUTO_ABILITY || action == TouchActions.TARGET_ATTACK) return true;
            }
        }
        return false;
    }

    void setCursorOnly(boolean enabled) {
        preferences.edit().putBoolean(CURSOR_ONLY, enabled).apply();
    }

    private static SharedPreferences preferences(Context context) {
        return context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE);
    }

    private void loadButtons() {
        boolean inherit = layout != Layout.GAME && !preferences.contains(key(ORDER));
        String order = inherit ? ORDER : key(ORDER);
        HashSet<Integer> inventoryActions = new HashSet<>();
        for (String id : preferences.getString(order, DEFAULT_ORDER).split(",")) {
            if (id.isEmpty() || buttons.containsKey(id) || !canAdd()) continue;
            ControlView button = addViewFor(id, null, inherit);
            if (!inherit) continue;
            if (layout == Layout.INVENTORY) {
                float y = inventoryPosition(button.action.code);
                if (y > 0 && inventoryActions.add(button.action.code)) {
                    button.x = button.action.isStick() ? .22f : .08f;
                    button.y = y;
                    if (!button.action.isStick()) button.size = Math.min(button.size, DEFAULT_SIZE);
                    resize(button);
                    continue;
                }
            } else if (button.secondary == null && button.action.availableInMenus()) {
                continue;
            }
            buttons.remove(id);
            removeView(button);
        }
    }

    private String key(String id) { return layout.prefix + id; }

    void setOnLayoutChanged(Consumer<Layout> listener) {
        onLayoutChanged = listener;
        listener.accept(layout);
    }

    void setLayout(Layout next) {
        if (next == layout) return;
        layout = next;
        reloadLayout();
        if (onLayoutChanged != null) onLayoutChanged.accept(next);
    }

    void reloadLayout() {
        releaseAll();
        buttons.clear();
        removeAllViews();
        loadButtons();
    }

    private ControlView addViewFor(String id, TouchActions.Action initial, boolean inherit) {
        float x = .92f, y = .24f;
        int action = TouchActions.ESC;
        Preset preset = preset(id);
        if (preset != null) {
            x = preset.x;
            y = preset.y;
            action = preset.action;
        } else {
            // The original button IDs keep any saved positions, sizes and opacity.
            switch (id) {
                case "INVENTORY": action = 'I'; break;
                case "ABILITY": action = TouchActions.RIGHT_CLICK; y = .37f; break;
                case "HEALING": action = TouchActions.SPACE; y = .50f; break;
                case "CONCENTRATION": action = 'R'; y = .63f; break;
                case "MENU": y = .76f; break;
                case "ZOOM_IN": action = TouchActions.WHEEL_UP; x = .08f; y = .43f; break;
                case "ZOOM_OUT": action = TouchActions.WHEEL_DOWN; x = .08f; y = .57f; break;
                case "LEFT_CLICK": action = TouchActions.LEFT_CLICK; x = .08f; y = .73f; break;
                case "ENTER": action = TouchActions.ENTER; x = .08f; y = .25f; break;
                case "TAB": action = TouchActions.TAB; x = .08f; y = .89f; break;
                default:
                    // New buttons start in a free spot near the right edge, clear of the editor panel.
                    x = .80f;
                    y = .19f;
                    for (int i = 0; i < MAX_BUTTONS; i++) {
                        if (freeSpot(x, y)) break;
                        y += .15f;
                        if (y > .9f) { y = .19f; x -= .11f; }
                    }
                    break;
            }
        }
        ControlView button = new ControlView(getContext(), id);
        if (initial != null && initial.isStick()) {
            x = initial.code == TouchActions.MOVE_STICK ? .22f : .78f;
            y = .73f;
        }
        String savedId = inherit ? id : key(id);
        button.x = preferences.getFloat(savedId + "_x", x);
        button.y = preferences.getFloat(savedId + "_y", y);
        button.opacity = preferences.getInt(savedId + "_opacity", preset == null ? DEFAULT_OPACITY : preset.opacity);
        TouchActions.Action saved = TouchActions.find(preferences.getInt(savedId + "_action", action));
        button.action = initial != null ? initial : saved != null ? saved : TouchActions.find(action);
        TouchActions.Action second = TouchActions.find(preferences.getInt(savedId + "_second", preset == null ? 0 : preset.second));
        button.secondary = TouchActions.compatible(button.action, second) ? second : null;
        bind(button);
        int defaultSize = preset == null ? (button.action.isStick() ? STICK_SIZE : DEFAULT_SIZE) : preset.size;
        button.size = preferences.getInt(savedId + "_size", defaultSize);
        resize(button);
        button.setAlpha(controlAlpha(button.opacity));
        if (input == null) {
            button.setOnTouchListener(new Drag(button));
            button.setOnClickListener(view -> select.accept(button));
        } else {
            button.setOnTouchListener((view, event) ->
                button.action.isStick() ? playStick(button, event) : playTouch(button, event));
            button.setOnClickListener(view -> {
                if (!button.touchClick && !button.action.isStick()) send(button, TAP);
            });
        }
        button.setFocusable(true);
        buttons.put(id, button);
        addView(button);
        return button;
    }

    private boolean freeSpot(float x, float y) {
        for (ControlView button : buttons.values()) {
            if (Math.abs(button.x - x) < .09f && Math.abs(button.y - y) < .13f) return false;
        }
        return true;
    }

    private boolean playTouch(ControlView button, MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                button.held = send(button, PRESS);
                button.setPressed(button.held);
                return true;
            case MotionEvent.ACTION_UP:
                release(button, RELEASE);
                button.touchClick = true;
                button.performClick();
                button.touchClick = false;
                return true;
            case MotionEvent.ACTION_CANCEL:
                release(button, CANCEL);
                return true;
            default:
                return true;
        }
    }

    private boolean playStick(ControlView button, MotionEvent event) {
        int index = event.getActionIndex();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                button.stickPointer = event.getPointerId(index);
                updateStick(button, event.getX(index), event.getY(index));
                break;
            case MotionEvent.ACTION_MOVE:
                index = event.findPointerIndex(button.stickPointer);
                if (index >= 0) updateStick(button, event.getX(index), event.getY(index));
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_POINTER_UP:
                if (event.getPointerId(index) == button.stickPointer) release(button, CANCEL);
                break;
            case MotionEvent.ACTION_CANCEL:
                release(button, CANCEL);
                break;
        }
        return true;
    }

    private void updateStick(ControlView button, float x, float y) {
        float radius = button.getWidth() * (15f / 48f);
        if (radius <= 0) return;
        x = (x - button.getWidth() / 2f) / radius;
        y = (y - button.getHeight() / 2f) / radius;
        float length = Math.max(1f, (float) Math.hypot(x, y));
        button.stickX = x / length;
        button.stickY = y / length;
        sendStick(button, true);
    }

    private void sendStick(ControlView button, boolean active) {
        int role = button.action.code == TouchActions.MOVE_STICK ? 0 : 1;
        sticks.send(role, button.stickX, button.stickY, active);
        button.invalidate();
    }

    private boolean send(ControlView button, int phase) {
        boolean sent = input.send(TouchActions.encode(button.action, button.secondary), phase);
        if (sent && haptics && (phase == PRESS || phase == TAP)) {
            button.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
        }
        return sent;
    }

    private void release(ControlView button, int phase) {
        if (button.stickPointer >= 0) {
            button.stickPointer = -1;
            button.stickX = button.stickY = 0;
            sendStick(button, false);
        }
        if (button.held) {
            button.held = false;
            button.setPressed(false);
            send(button, phase);
        }
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        if (input != null) post(gameUiPoll);
    }

    @Override
    protected void onDetachedFromWindow() {
        removeCallbacks(gameUiPoll);
        releaseAll();
        super.onDetachedFromWindow();
    }

    @Override
    protected void onWindowVisibilityChanged(int visibility) {
        super.onWindowVisibilityChanged(visibility);
        removeCallbacks(gameUiPoll);
        if (input != null && visibility == VISIBLE && isAttachedToWindow()) post(gameUiPoll);
        else releaseAll();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (!hasFocus) releaseAll();
    }

    private void releaseAll() {
        if (input == null) return;
        for (ControlView button : buttons.values()) release(button, CANCEL);
    }

    private void pollGameUi() {
        if (!isAttachedToWindow() || getWindowVisibility() != VISIBLE) return;
        try {
            setLayout(Layout.fromUiMode(nativeUiMode()));
            postDelayed(gameUiPoll, 100);
        } catch (UnsatisfiedLinkError unavailable) {
            Log.w("SacredControls", "Native UI state unavailable", unavailable);
        }
    }

    ControlView first() {
        return buttons.isEmpty() ? null : buttons.values().iterator().next();
    }

    boolean canAdd() {
        return buttons.size() < MAX_BUTTONS;
    }

    boolean canAssign(TouchActions.Action action, ControlView target) {
        if (!action.isStick()) return true;
        for (ControlView button : buttons.values()) {
            if (button != target && button.action == action) return false;
        }
        return true;
    }

    ControlView addButton(TouchActions.Action action) {
        return addButton(action, null);
    }

    ControlView addButton(TouchActions.Action action, TouchActions.Action second) {
        if (!canAdd()) return null;
        int number = 1;
        while (buttons.containsKey("BUTTON" + number)) number++;
        ControlView button = addViewFor("BUTTON" + number, action, false);
        button.secondary = TouchActions.compatible(action, second) ? second : null;
        bind(button);
        saveLayout();
        return button;
    }

    void removeButton(ControlView button) {
        buttons.remove(button.id);
        removeView(button);
        SharedPreferences.Editor edit = preferences.edit();
        clearButton(edit, button.id);
        saveLayout(edit);
    }

    void choose(ControlView selected) {
        for (ControlView button : buttons.values()) {
            button.setSelected(button == selected);
            button.invalidate();
        }
    }

    void changeAction(ControlView button, TouchActions.Action action) {
        if (button.action.isStick() != action.isStick()) {
            button.size = action.isStick() ? STICK_SIZE : DEFAULT_SIZE;
        }
        button.action = action;
        if (!TouchActions.compatible(action, button.secondary)) button.secondary = null;
        bind(button);
        resize(button);
        position(button);
        save(button);
    }

    void changeSecondAction(ControlView button, TouchActions.Action second) {
        button.secondary = TouchActions.compatible(button.action, second) ? second : null;
        bind(button);
        save(button);
    }

    void changeSize(ControlView button, int value) {
        button.size = value;
        resize(button);
        position(button);
        save(button);
    }

    private float controlAlpha(int opacity) {
        return (input == null ? Math.max(25, opacity) : opacity) / 100f;
    }

    void changeOpacity(ControlView button, int value) {
        button.opacity = value;
        button.setAlpha(controlAlpha(value));
        save(button);
    }

    void reset() {
        SharedPreferences.Editor edit = preferences.edit();
        for (String id : preferences.getString(key(ORDER), DEFAULT_ORDER).split(",")) clearButton(edit, id);
        edit.remove(key(ORDER)).apply();
        buttons.clear();
        removeAllViews();
        loadButtons();
    }

    private void bind(ControlView button) {
        button.setContentDescription(button.label(labels));
        button.invalidate();
    }

    private void clearButton(SharedPreferences.Editor edit, String id) {
        String savedId = key(id);
        edit.remove(savedId + "_x").remove(savedId + "_y").remove(savedId + "_size")
            .remove(savedId + "_opacity").remove(savedId + "_action").remove(savedId + "_second");
    }

    private void saveLayout() { saveLayout(preferences.edit()); }

    private void saveLayout(SharedPreferences.Editor edit) {
        edit.putString(key(ORDER), android.text.TextUtils.join(",", buttons.keySet()));
        for (ControlView button : buttons.values()) writeButton(edit, button);
        edit.apply();
    }

    private void save(ControlView button) {
        if (!preferences.contains(key(ORDER))) {
            saveLayout();
            return;
        }
        writeButton(preferences.edit(), button).apply();
    }

    private SharedPreferences.Editor writeButton(SharedPreferences.Editor edit, ControlView button) {
        String id = key(button.id);
        return edit.putFloat(id + "_x", button.x).putFloat(id + "_y", button.y)
            .putInt(id + "_size", button.size).putInt(id + "_opacity", button.opacity)
            .putInt(id + "_action", button.action.code).putInt(id + "_second", button.secondary == null ? 0 : button.secondary.code);
    }

    private void resize(ControlView button) {
        int diameter = diameter(button);
        button.setLayoutParams(new LayoutParams(diameter, diameter));
    }

    @Override
    protected void onLayout(boolean changed, int left, int top, int right, int bottom) {
        super.onLayout(changed, left, top, right, bottom);
        for (ControlView button : buttons.values()) position(button);
    }

    private void position(ControlView button) {
        float radius = diameter(button) / 2f;
        button.setTranslationX(clampCenter(button.x * getWidth(), getWidth(), radius) - radius);
        button.setTranslationY(clampCenter(button.y * getHeight(), getHeight(), radius) - radius);
    }

    private static float inventoryPosition(int action) {
        switch (action) {
            case TouchActions.ESC: return .19f;
            case TouchActions.MIDDLE_CLICK: return .39f;
            case TouchActions.RIGHT_CLICK: return .59f;
            case TouchActions.LEFT_CLICK: return .79f;
            case TouchActions.CURSOR_STICK: return .74f;
            default: return 0;
        }
    }

    private static float clampCenter(float value, int extent, float radius) {
        return extent < radius * 2f ? extent / 2f : Math.max(radius, Math.min(value, extent - radius));
    }

    private int pixels(int dp) {
        return Math.round(dp * getResources().getDisplayMetrics().density);
    }

    private int diameter(ControlView button) {
        return pixels(button.size);
    }

    private final class Drag implements View.OnTouchListener {
        private final ControlView button;
        private float startX, startY, centerX, centerY;

        Drag(ControlView button) { this.button = button; }

        @Override
        public boolean onTouch(View view, MotionEvent event) {
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    startX = event.getRawX();
                    startY = event.getRawY();
                    centerX = button.getTranslationX() + button.getWidth() / 2f;
                    centerY = button.getTranslationY() + button.getHeight() / 2f;
                    select.accept(button);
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

    static final class ControlView extends View {
        final String id;
        final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        TouchActions.Action action;
        TouchActions.Action secondary;
        float x, y;
        float stickX, stickY;
        int stickPointer = -1;
        int size, opacity;
        boolean held, touchClick;

        ControlView(Context context, String id) {
            super(context);
            this.id = id;
        }

        String label(Context context) {
            return secondary == null ? action.label(context) : action.label(context) + " + " + secondary.label(context);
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
            int color = action.code == TouchActions.CURSOR_STICK ? 0xff9edcfe : 0xffe6c875;
            paint.setColor(isSelected() ? 0xffffe39f : color);
            paint.setStrokeWidth(isSelected() ? 2.6f : 1.4f);
            canvas.drawCircle(24, 24, 21, paint);
            paint.setStyle(Paint.Style.FILL);
            if (action.isStick()) {
                canvas.drawCircle(24 + stickX * 15, 24 + stickY * 15, 7, paint);
                if (stickPointer < 0) {
                    paint.setColor(0xff1a1e27);
                    paint.setTextSize(8);
                    paint.setTextAlign(Paint.Align.CENTER);
                    canvas.drawText(action.caption, 24, 24 - (paint.ascent() + paint.descent()) / 2, paint);
                }
                canvas.restore();
                return;
            }
            paint.setColor(0xfff6e8c6);
            paint.setTextAlign(Paint.Align.CENTER);
            paint.setTypeface(android.graphics.Typeface.DEFAULT_BOLD);
            paint.setTextSize(15);
            String caption = secondary == null ? action.caption : action.caption + "+" + secondary.caption;
            float width = paint.measureText(caption);
            if (width > 35) paint.setTextSize(15 * 35 / width);
            canvas.drawText(caption, 24, 24 - (paint.ascent() + paint.descent()) / 2, paint);
            canvas.restore();
        }
    }
}
