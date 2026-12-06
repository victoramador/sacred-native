package dev.sacredgold.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.res.ColorStateList;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.Typeface;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.graphics.drawable.StateListDrawable;
import android.os.Build;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Space;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;

final class SacredMenu {
    static final int INK = 0xff0d1514;
    static final int PANEL = 0xff172522;
    static final int LINE = 0xff3f5043;
    static final int GOLD = 0xffe6c27b;
    static final int TEXT = 0xfff6ead2;
    static final int MUTED = 0xffb7c4b8;
    static final int ERROR = 0xffffb3a5;
    private static final int MATCH = ViewGroup.LayoutParams.MATCH_PARENT;
    private static final int WRAP = ViewGroup.LayoutParams.WRAP_CONTENT;

    final Activity context;
    private SacredArt art;
    private final ArrayList<TextView> titles = new ArrayList<>();
    private final ArrayList<TextView> gameText = new ArrayList<>();
    private final Map<Button, SacredArt.Icon> buttonIcons = new HashMap<>();
    private final Map<ImageView, SacredArt.Icon> images = new HashMap<>();

    SacredMenu(Activity context, SacredArt art) {
        this.context = context;
        this.art = art;
    }

    void setArt(SacredArt next) {
        art = next;
        for (TextView title : titles) {
            title.setTypeface(headingTypeface(title.getText()));
        }
        for (TextView button : gameText) {
            button.setTypeface(art.text);
        }
        for (Map.Entry<Button, SacredArt.Icon> button : buttonIcons.entrySet()) {
            applyIcon(button.getKey(), button.getValue());
        }
        for (Map.Entry<ImageView, SacredArt.Icon> image : images.entrySet()) {
            image.getKey().setImageDrawable(icon(image.getValue()));
        }
    }

    int dp(int value) {
        return Math.round(context.getResources().getDisplayMetrics().density * value);
    }

    void styleWindow() {
        Window window = context.getWindow();
        window.setStatusBarColor(INK);
        window.setNavigationBarColor(INK);
    }

    final class Page {
        final ScrollView scroll = new ScrollView(context);
        final LinearLayout content = new LinearLayout(context) {
            @Override protected void onMeasure(int width, int height) {
                super.onMeasure(MeasureSpec.makeMeasureSpec(Math.min(MeasureSpec.getSize(width), dp(700)),
                    MeasureSpec.EXACTLY), height);
            }
        };

        Page() {
            scroll.setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
                new int[] {0xff111e1a, INK}));
            scroll.setFillViewport(true);
            scroll.setClipToPadding(false);
            FrameLayout frame = new FrameLayout(context);
            scroll.addView(frame, new ScrollView.LayoutParams(MATCH, WRAP));
            content.setOrientation(LinearLayout.VERTICAL);
            content.setPadding(dp(20), dp(18), dp(20), dp(24));
            frame.addView(content, new FrameLayout.LayoutParams(MATCH, WRAP, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        }
    }

    GradientDrawable background(int color, int radius, int stroke) {
        GradientDrawable result = new GradientDrawable();
        result.setColor(color);
        result.setCornerRadius(dp(radius));
        if (stroke != 0) {
            result.setStroke(dp(1), stroke);
        }
        return result;
    }

    LinearLayout column() {
        LinearLayout result = new LinearLayout(context);
        result.setOrientation(LinearLayout.VERTICAL);
        return result;
    }

    LinearLayout panel() {
        LinearLayout panel = column();
        panel.setBackground(background(PANEL, 18, LINE));
        panel.setPadding(dp(16), dp(15), dp(16), dp(15));
        return panel;
    }

    LinearLayout.LayoutParams full(int topMargin) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(MATCH, WRAP);
        params.topMargin = dp(topMargin);
        return params;
    }

    void rule(LinearLayout parent, int margin) {
        View rule = new View(context);
        rule.setBackgroundColor(LINE);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(MATCH, dp(1));
        params.topMargin = params.bottomMargin = dp(margin);
        parent.addView(rule, params);
    }

    TextView text(String value, int sp, int color) {
        TextView text = new TextView(context);
        text.setText(value);
        text.setTextSize(sp);
        text.setTextColor(color);
        text.setLineSpacing(dp(2), 1f);
        return text;
    }

    TextView title(String value, int sp) {
        TextView text = text(value, sp, GOLD);
        text.setTypeface(headingTypeface(value));
        if (Build.VERSION.SDK_INT >= 28) {
            text.setAccessibilityHeading(true);
        }
        titles.add(text);
        return text;
    }

    private Typeface headingTypeface(CharSequence text) {
        // Carolingia's accented lowercase glyphs do not all render in the original font.
        for (int i = 0; i < text.length(); i++) {
            char character = text.charAt(i);
            if (character > 127 && Character.isLetter(character)) {
                return art.text;
            }
        }
        return art.title;
    }

    TextView label(String value) {
        TextView text = text(value, 16, TEXT);
        text.setTypeface(art.text);
        gameText.add(text);
        return text;
    }

    Button action(String value, SacredArt.Icon symbol, boolean primary, Runnable click) {
        Button button = new Button(context);
        button.setAllCaps(false);
        button.setText(value);
        button.setTextSize(primary ? 22 : 16);
        button.setTypeface(art.text);
        button.setTextColor(new ColorStateList(new int[][] {{-android.R.attr.state_enabled}, {}},
            new int[] {MUTED, primary ? 0xff291d0b : TEXT}));
        button.setPadding(dp(13), dp(9), dp(13), dp(9));
        button.setCompoundDrawablePadding(dp(9));
        button.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
        button.setMinHeight(dp(primary ? 62 : 54));
        button.setMinimumHeight(dp(primary ? 62 : 54));
        button.setStateListAnimator(null);
        button.setSoundEffectsEnabled(false);
        StateListDrawable body = new StateListDrawable();
        body.addState(new int[] {-android.R.attr.state_enabled}, background(PANEL, 12, LINE));
        body.addState(new int[] {android.R.attr.state_selected}, background(0xff2b382a, 12, GOLD));
        body.addState(new int[0], background(primary ? 0xffe1b866 : 0xff1d2c27,
            12, primary ? 0xfff6d697 : LINE));
        button.setBackground(new RippleDrawable(ColorStateList.valueOf(0x35e6c27b), body, null));
        if (click != null) {
            button.setOnClickListener(v -> click.run());
        }
        gameText.add(button);
        setButtonIcon(button, symbol);
        return button;
    }

    void setButtonIcon(Button button, SacredArt.Icon symbol) {
        if (symbol == null) {
            buttonIcons.remove(button);
        } else {
            buttonIcons.put(button, symbol);
        }
        applyIcon(button, symbol);
    }

    private void applyIcon(Button button, SacredArt.Icon symbol) {
        Drawable drawable = symbol == null ? null : icon(symbol);
        if (drawable != null) {
            int width = dp(25), height = dp(25);
            if (drawable.getIntrinsicWidth() > 0 && drawable.getIntrinsicHeight() > 0) {
                height = Math.round(width * Math.min(1f, (float) drawable.getIntrinsicHeight() / drawable.getIntrinsicWidth()));
                width = Math.round(dp(25) * Math.min(1f, (float) drawable.getIntrinsicWidth() / drawable.getIntrinsicHeight()));
            }
            drawable.setBounds(0, 0, width, height);
        }
        button.setCompoundDrawablesRelative(drawable, null, null, null);
    }

    private Drawable icon(SacredArt.Icon symbol) {
        if (symbol == SacredArt.Icon.AUDIO) {
            return new SpeakerIcon();
        }
        Bitmap bitmap = art.icon(symbol);
        if (bitmap != null) {
            BitmapDrawable drawable = new BitmapDrawable(context.getResources(), bitmap);
            drawable.setFilterBitmap(true);
            drawable.setAntiAlias(true);
            return drawable;
        }
        int fallback;
        switch (symbol) {
            case PLAY: fallback = android.R.drawable.ic_media_play; break;
            case HOST: fallback = android.R.drawable.ic_input_add; break;
            case JOIN: fallback = android.R.drawable.ic_menu_directions; break;
            case VOICE: fallback = android.R.drawable.ic_btn_speak_now; break;
            case IMPORT: fallback = android.R.drawable.ic_menu_save; break;
            default: fallback = android.R.drawable.ic_menu_manage; break;
        }
        Drawable drawable = context.getDrawable(fallback).mutate();
        drawable.setTint(GOLD);
        return drawable;
    }

    private static final class SpeakerIcon extends Drawable {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path speaker = new Path();

        SpeakerIcon() {
            paint.setColor(GOLD);
            paint.setStrokeWidth(1.7f);
            paint.setStrokeCap(Paint.Cap.ROUND);
            speaker.moveTo(3, 8.5f);
            speaker.lineTo(6.7f, 8.5f);
            speaker.lineTo(11, 4.8f);
            speaker.quadTo(12, 4, 12, 5.3f);
            speaker.lineTo(12, 18.7f);
            speaker.quadTo(12, 20, 11, 19.2f);
            speaker.lineTo(6.7f, 15.5f);
            speaker.lineTo(3, 15.5f);
            speaker.quadTo(2, 15.5f, 2, 14.5f);
            speaker.lineTo(2, 9.5f);
            speaker.quadTo(2, 8.5f, 3, 8.5f);
            speaker.close();
        }

        @Override public void draw(Canvas canvas) {
            Rect bounds = getBounds();
            float scale = Math.min(bounds.width(), bounds.height()) / 24f;
            int saved = canvas.save();
            canvas.translate(bounds.exactCenterX() - 12 * scale, bounds.exactCenterY() - 12 * scale);
            canvas.scale(scale, scale);
            paint.setStyle(Paint.Style.FILL);
            canvas.drawPath(speaker, paint);
            paint.setStyle(Paint.Style.STROKE);
            canvas.drawArc(4, 6, 18, 18, -43, 86, false, paint);
            canvas.drawArc(0, 2, 22, 22, -48, 96, false, paint);
            canvas.restoreToCount(saved);
        }

        @Override public void setAlpha(int alpha) {
            paint.setAlpha(alpha);
            invalidateSelf();
        }

        @Override public void setColorFilter(ColorFilter filter) {
            paint.setColorFilter(filter);
            invalidateSelf();
        }

        @Override public int getOpacity() {
            return PixelFormat.TRANSLUCENT;
        }
    }

    ImageView image(SacredArt.Icon symbol) {
        ImageView image = new ImageView(context);
        image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        image.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        image.setImageDrawable(icon(symbol));
        images.put(image, symbol);
        return image;
    }

    void pair(LinearLayout parent, View first, View second, int topMargin) {
        LinearLayout pair = new LinearLayout(context);
        pair.setBaselineAligned(false);
        pair.addView(first, new LinearLayout.LayoutParams(0, WRAP, 1));
        if (second != null) {
            pair.addView(new Space(context), new LinearLayout.LayoutParams(dp(9), 1));
            pair.addView(second, new LinearLayout.LayoutParams(0, WRAP, 1));
        }
        parent.addView(pair, full(topMargin));
    }

    void styleDialog(AlertDialog dialog) {
        Window window = dialog.getWindow();
        if (window != null) {
            window.setBackgroundDrawable(background(PANEL, 18, LINE));
        }
        for (int type : new int[] {AlertDialog.BUTTON_POSITIVE, AlertDialog.BUTTON_NEGATIVE, AlertDialog.BUTTON_NEUTRAL}) {
            Button button = dialog.getButton(type);
            if (button != null) {
                button.setAllCaps(false);
                button.setTextColor(type == AlertDialog.BUTTON_NEGATIVE ? MUTED : GOLD);
            }
        }
    }
}
