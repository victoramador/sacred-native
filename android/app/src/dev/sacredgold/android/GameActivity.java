package dev.sacredgold.android;

import android.Manifest;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.os.Bundle;
import android.view.MotionEvent;
import android.view.View;
import android.widget.Button;
import android.widget.RelativeLayout;
import android.widget.Toast;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import org.libsdl.app.SDLActivity;

public final class GameActivity extends SDLActivity {
    private static final int REQUEST_MICROPHONE = 106;
    private static final String MICROPHONE_REQUESTED = "voice_microphone_requested";

    private static native boolean sendControl(int action, int phase);
    private static native void sendStick(int stick, float x, float y, boolean active);
    private PrivateGame privateGame;
    private ProximityVoice voice;
    private Button talkButton;
    private int talkPointer = -1;
    private boolean voiceResumed;
    private boolean microphoneRequested;

    @Override
    protected String[] getLibraries() {
        return new String[] {"c++_shared", "SDL2", "sacred_softfloat", "main"};
    }

    @Override
    protected String[] getArguments() {
        List<String> arguments = new ArrayList<>();
        arguments.add("--assets");
        arguments.add(new File(getFilesDir(), "game").getAbsolutePath());
        arguments.add("--profile");
        arguments.add(new File(getFilesDir(), "profile").getAbsolutePath());
        if (BuildMode.EXTERNAL_MODULES) {
            arguments.add("--game-module");
            arguments.add(LocalGameModules.file(this, LocalGameModules.CLIENT).getAbsolutePath());
        }
        arguments.add("--android-texture-scale");
        arguments.add(Integer.toString(AppSettings.textureScale(this)));
        File texturePack = AndroidTexturePack.active(this);
        if (texturePack != null) {
            arguments.add("--android-texture-pack");
            arguments.add(texturePack.getAbsolutePath());
        }
        int height = AppSettings.renderHeight(this);
        if (height != 0) {
            arguments.add("--android-render-height");
            arguments.add(Integer.toString(height));
        }
        int aspect = AppSettings.renderAspect(this);
        if (aspect != 0) {
            arguments.add("--android-render-aspect");
            arguments.add(Integer.toString(aspect));
        }
        arguments.add("--android-ui-scale");
        arguments.add(Integer.toString(AppSettings.uiScale(this)));
        int fps = AppSettings.frameLimit(this);
        if (fps != 0) {
            arguments.add("--android-fps-limit");
            arguments.add(Integer.toString(fps));
        }
        arguments.add("--android-show-fps");
        arguments.add(AppSettings.showFps(this) ? "1" : "0");
        if (!AppSettings.tapAttack(this)) {
            arguments.add("--android-no-tap-attack");
        }
        if (!AppSettings.autoDefense(this)) {
            arguments.add("--android-no-auto-defense");
        }
        if (TouchControls.cursorOnly(this)) {
            arguments.add("--android-touch-cursor-only");
        }
        if (TouchControls.hasGamepadControls(this)) {
            arguments.add("--android-touch-sticks");
        }
        int volume = AppSettings.gameVolume(this);
        if (volume != 100) {
            arguments.add("--android-game-volume");
            arguments.add(Integer.toString(volume));
        }
        arguments.addAll(PadBindings.arguments(this));
        return arguments.toArray(new String[0]);
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (!(mLayout instanceof RelativeLayout)) {
            return;
        }

        ((RelativeLayout) mLayout).setMotionEventSplittingEnabled(true);
        sendStick(0, 0, 0, false);
        sendStick(1, 0, 0, false);
        TouchControls controls = new TouchControls(this, GameActivity::sendControl, GameActivity::sendStick, null);
        RelativeLayout.LayoutParams placement = new RelativeLayout.LayoutParams(
            RelativeLayout.LayoutParams.MATCH_PARENT, RelativeLayout.LayoutParams.MATCH_PARENT);
        mLayout.addView(controls, placement);
        microphoneRequested = state != null && state.getBoolean(MICROPHONE_REQUESTED);
        startVoice();
    }

    private void startVoice() {
        Intent game = getIntent();
        int mode = VoiceSettings.mode(this);
        String remote = game.getStringExtra(PrivateGame.HOST);
        byte[] key = VoiceSettings.parseKey(game.getStringExtra(VoiceSettings.KEY_EXTRA));
        if (mode == VoiceSettings.OFF || remote == null || key == null) {
            return;
        }
        boolean localHost = game.getBooleanExtra(VoiceSettings.HOST_EXTRA, false) && "127.0.0.1".equals(remote);
        int port = game.getIntExtra(PrivateGame.PORT, PrivateGame.DEFAULT_PORT);
        try {
        voice = new ProximityVoice(this, localHost ? null : remote, port, key, mode);
        } catch (IllegalStateException error) {
            Toast.makeText(this, AppLanguage.text(this, R.string.voice_start_error), Toast.LENGTH_LONG).show();
            return;
        }
        if (mode == VoiceSettings.PUSH_TO_TALK) {
            addTalkButton();
        }
    }

    private void addTalkButton() {
        talkButton = new Button(this);
        talkButton.setText(AppLanguage.text(this, R.string.talk));
        talkButton.setTextSize(10);
        talkButton.setTextColor(0xfff6f1e7);
        talkButton.setContentDescription(AppLanguage.text(this, R.string.hold_to_talk));
        talkButton.setAllCaps(false);
        talkButton.setPadding(0, 0, 0, 0);
        talkButton.setSoundEffectsEnabled(false);
        StateListDrawable background = new StateListDrawable();
        background.addState(new int[] {-android.R.attr.state_enabled}, voiceButtonColor(0x991a1e27));
        background.addState(new int[] {android.R.attr.state_pressed}, voiceButtonColor(0xff335b43));
        background.addState(new int[0], voiceButtonColor(0xeb1a1e27));
        talkButton.setBackground(background);
        talkButton.setEnabled(false);
        talkButton.setOnTouchListener(this::onTalkTouch);
        int size = pixels(50);
        RelativeLayout.LayoutParams button = new RelativeLayout.LayoutParams(size, size);
        button.addRule(RelativeLayout.ALIGN_PARENT_END);
        button.addRule(RelativeLayout.ALIGN_PARENT_TOP);
        button.setMarginEnd(pixels(12));
        button.topMargin = pixels(12);
        mLayout.addView(talkButton, button);
    }

    private GradientDrawable voiceButtonColor(int fill) {
        GradientDrawable background = new GradientDrawable();
        background.setShape(GradientDrawable.OVAL);
        background.setColor(fill);
        background.setStroke(pixels(1), 0xffe6c875);
        return background;
    }

    private int pixels(int dp) {
        return Math.round(dp * getResources().getDisplayMetrics().density);
    }

    private boolean onTalkTouch(View button, MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                if (voiceResumed && hasWindowFocus() && button.isEnabled()) {
                    talkPointer = event.getPointerId(0);
                    button.setPressed(true);
                    voice.setPressed(true);
                }
                break;
            case MotionEvent.ACTION_MOVE:
                int pointer = event.findPointerIndex(talkPointer);
                if (talkPointer >= 0 && (pointer < 0
                        || event.getX(pointer) < 0 || event.getX(pointer) >= button.getWidth()
                        || event.getY(pointer) < 0 || event.getY(pointer) >= button.getHeight())) {
                    releaseTalkButton();
                }
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_POINTER_UP:
                if (event.getPointerId(event.getActionIndex()) == talkPointer) {
                    releaseTalkButton();
                    button.performClick();
                }
                break;
            case MotionEvent.ACTION_CANCEL:
                releaseTalkButton();
                break;
            default:
                break;
        }
        return true;
    }

    private void releaseTalkButton() {
        talkPointer = -1;
        if (talkButton != null) {
            talkButton.setPressed(false);
            if (voice != null) {
                voice.setPressed(false);
            }
        }
    }

    private boolean microphoneAllowed() {
        return checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
    }

    private void updateVoiceState(boolean focus) {
        if (voice == null) {
            return;
        }
        boolean active = voiceResumed && focus;
        boolean allowed = microphoneAllowed();
        voice.setMicrophoneAllowed(allowed);
        if (talkButton != null) {
            talkButton.setEnabled(allowed);
        }
        if (!active || !allowed) {
            releaseTalkButton();
        }
        voice.setForeground(active);
    }

    @Override
    protected void onStart() {
        super.onStart();
        String host = getIntent().getStringExtra(PrivateGame.HOST);
        int port = getIntent().getIntExtra(PrivateGame.PORT, PrivateGame.DEFAULT_PORT);
        if (host != null) {
            int difficulty = getIntent().getIntExtra(PrivateGame.DIFFICULTY, 0);
            privateGame = new PrivateGame(host, port, difficulty, AppLanguage.text(this, R.string.private_game_name), () -> runOnUiThread(() -> {
                if (!isFinishing()) {
                    Toast.makeText(this, AppLanguage.text(this, R.string.game_address_not_found), Toast.LENGTH_LONG).show();
                }
            }));
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        voiceResumed = true;
        updateVoiceState(hasWindowFocus());
        if (voice != null && !microphoneRequested && !microphoneAllowed()) {
            microphoneRequested = true;
            requestPermissions(new String[] {Manifest.permission.RECORD_AUDIO}, REQUEST_MICROPHONE);
        }
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        updateVoiceState(hasFocus);
        super.onWindowFocusChanged(hasFocus);
        if (!hasFocus && mLayout != null) {
            sendControl(TouchActions.AUTO_ABILITY, TouchControls.CANCEL);
            sendControl(TouchActions.TARGET_ATTACK, TouchControls.CANCEL);
        }
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] results) {
        if (requestCode != REQUEST_MICROPHONE) {
            super.onRequestPermissionsResult(requestCode, permissions, results);
            return;
        }
        updateVoiceState(hasWindowFocus());
        if (!microphoneAllowed() && !isFinishing()) {
            Toast.makeText(this, AppLanguage.text(this, R.string.microphone_disabled),
                Toast.LENGTH_LONG).show();
        }
    }

    @Override
    protected void onPause() {
        voiceResumed = false;
        updateVoiceState(false);
        super.onPause();
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        state.putBoolean(MICROPHONE_REQUESTED, microphoneRequested);
        super.onSaveInstanceState(state);
    }

    @Override
    protected void onStop() {
        if (privateGame != null) {
            privateGame.close();
            privateGame = null;
        }
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        if (voice != null) {
            voice.close();
            voice = null;
        }
        super.onDestroy();
    }
}
