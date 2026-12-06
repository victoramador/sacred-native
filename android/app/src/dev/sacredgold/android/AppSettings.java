package dev.sacredgold.android;

import android.content.Context;
import android.content.SharedPreferences;

final class AppSettings {
    static final int[] HEIGHTS = {0, 900, 1080, 1200, 1440, 1600, 1800, 2160, -1};
    static final int[] ASPECTS = {0, 1, 2, 3, 4, 5};
    static final int[] UI_SCALES = {0, -1, 85, 115, 130};
    static final int[] FRAME_LIMITS = {0, 30, 45, 90, 120};
    static final int[] TEXTURE_SCALES = {0, 2, 3, 4};
    static final int[] DIFFICULTY_LABELS = {R.string.difficulty_bronze, R.string.difficulty_silver,
        R.string.difficulty_gold, R.string.difficulty_platinum, R.string.difficulty_niobium};
    private static final String GRAPHICS = "graphics";
    private static final String AUDIO = "audio";
    private static final String ONLINE = "online";
    private static final String PLAY = "play";
    private static final String HD_TEXTURES = "hd_textures";
    private static final String TEXTURE_SCALE = "texture_scale";
    private static final String HEIGHT = "render_height";
    private static final String ASPECT = "render_aspect";
    private static final String UI_SCALE = "ui_scale";
    private static final String FRAME_LIMIT = "frame_limit";
    private static final String SHOW_FPS = "show_fps";
    private static final String TAP_ATTACK = "tap_attack";
    private static final String AUTO_DEFENSE = "auto_defense";
    private static final String HAPTIC_CONTROLS = "haptic_controls";
    private static final String MIC_GAIN = "mic_gain";
    private static final String VOICE_VOLUME = "voice_volume";
    private static final String GAME_VOLUME = "game_volume";
    private static final String SERVER = "last_server";
    private static final String PORT = "last_port";
    private static final String GUEST_DIFFICULTY = "guest_difficulty";
    private static final String HOST_DIFFICULTY = "host_difficulty";

    private AppSettings() {}

    private static SharedPreferences prefs(Context context, String name) {
        return context.getSharedPreferences(name, Context.MODE_PRIVATE);
    }

    static int textureScale(Context context) {
        SharedPreferences graphics = prefs(context, GRAPHICS);
        int legacy = graphics.getBoolean(HD_TEXTURES, false) ? 2 : 0;
        return allowed(graphics.getInt(TEXTURE_SCALE, legacy), TEXTURE_SCALES);
    }

    static void setTextureScale(Context context, int scale) {
        prefs(context, GRAPHICS).edit().putInt(TEXTURE_SCALE, allowed(scale, TEXTURE_SCALES)).apply();
    }

    private static int allowed(int value, int[] choices) {
        for (int choice : choices) {
            if (choice == value) {
                return value;
            }
        }
        return choices[0];
    }

    static int renderHeight(Context context) {
        return allowed(prefs(context, GRAPHICS).getInt(HEIGHT, 0), HEIGHTS);
    }

    static void setRenderHeight(Context context, int value) {
        prefs(context, GRAPHICS).edit().putInt(HEIGHT, allowed(value, HEIGHTS)).apply();
    }

    static int renderAspect(Context context) {
        return allowed(prefs(context, GRAPHICS).getInt(ASPECT, 0), ASPECTS);
    }

    static void setRenderAspect(Context context, int value) {
        prefs(context, GRAPHICS).edit().putInt(ASPECT, allowed(value, ASPECTS)).apply();
    }

    static int uiScale(Context context) {
        return allowed(prefs(context, GRAPHICS).getInt(UI_SCALE, 0), UI_SCALES);
    }

    static void setUiScale(Context context, int value) {
        prefs(context, GRAPHICS).edit().putInt(UI_SCALE, allowed(value, UI_SCALES)).apply();
    }

    static int frameLimit(Context context) {
        return allowed(prefs(context, GRAPHICS).getInt(FRAME_LIMIT, 0), FRAME_LIMITS);
    }

    static void setFrameLimit(Context context, int value) {
        prefs(context, GRAPHICS).edit().putInt(FRAME_LIMIT, allowed(value, FRAME_LIMITS)).apply();
    }

    static boolean showFps(Context context) { return prefs(context, GRAPHICS).getBoolean(SHOW_FPS, false); }
    static boolean tapAttack(Context context) { return prefs(context, PLAY).getBoolean(TAP_ATTACK, true); }
    static boolean autoDefense(Context context) { return prefs(context, PLAY).getBoolean(AUTO_DEFENSE, true); }
    static boolean hapticControls(Context context) { return prefs(context, PLAY).getBoolean(HAPTIC_CONTROLS, false); }
    static void setShowFps(Context context, boolean enabled) {
        prefs(context, GRAPHICS).edit().putBoolean(SHOW_FPS, enabled).apply();
    }
    static void setTapAttack(Context context, boolean enabled) {
        prefs(context, PLAY).edit().putBoolean(TAP_ATTACK, enabled).apply();
    }
    static void setAutoDefense(Context context, boolean enabled) {
        prefs(context, PLAY).edit().putBoolean(AUTO_DEFENSE, enabled).apply();
    }
    static void setHapticControls(Context context, boolean enabled) {
        prefs(context, PLAY).edit().putBoolean(HAPTIC_CONTROLS, enabled).apply();
    }

    private static int clamp(int value, int max) {
        return Math.max(0, Math.min(max, value));
    }

    private static int volume(Context context, String key, int max) {
        return clamp(prefs(context, AUDIO).getInt(key, 100), max);
    }

    private static void setVolume(Context context, String key, int value, int max) {
        prefs(context, AUDIO).edit().putInt(key, clamp(value, max)).apply();
    }

    static int micGain(Context context) { return volume(context, MIC_GAIN, 200); }
    static int voiceVolume(Context context) { return volume(context, VOICE_VOLUME, 100); }
    static int gameVolume(Context context) { return volume(context, GAME_VOLUME, 100); }
    static void setMicGain(Context context, int value) { setVolume(context, MIC_GAIN, value, 200); }
    static void setVoiceVolume(Context context, int value) { setVolume(context, VOICE_VOLUME, value, 100); }
    static void setGameVolume(Context context, int value) { setVolume(context, GAME_VOLUME, value, 100); }

    static String server(Context context) { return prefs(context, ONLINE).getString(SERVER, ""); }

    static int port(Context context) {
        int port = prefs(context, ONLINE).getInt(PORT, PrivateGame.DEFAULT_PORT);
        return port >= 1 && port <= 65535 ? port : PrivateGame.DEFAULT_PORT;
    }

    static int guestDifficulty(Context context) { return difficulty(context, GUEST_DIFFICULTY); }
    static int hostDifficulty(Context context) { return difficulty(context, HOST_DIFFICULTY); }

    private static int difficulty(Context context, String key) {
        return clamp(prefs(context, ONLINE).getInt(key, 0), DIFFICULTY_LABELS.length - 1);
    }

    static void setHostDifficulty(Context context, int value) {
        prefs(context, ONLINE).edit().putInt(HOST_DIFFICULTY, clamp(value, DIFFICULTY_LABELS.length - 1)).apply();
    }

    static void rememberServer(Context context, Endpoint endpoint, int value) {
        prefs(context, ONLINE).edit().putString(SERVER, endpoint.server).putInt(PORT, endpoint.port)
            .putInt(GUEST_DIFFICULTY, clamp(value, DIFFICULTY_LABELS.length - 1)).apply();
    }

    static final class Endpoint {
        final String server;
        final int port;

        Endpoint(String server, int port) {
            this.server = server;
            this.port = port;
        }
    }

    static final class InvalidEndpoint extends IllegalArgumentException {
        final boolean address;

        InvalidEndpoint(boolean address) {
            this.address = address;
        }
    }

    static Endpoint endpoint(String host, String port, boolean allowBlank) {
        String server = host.trim();
        String portText = port.trim();
        int separator = server.indexOf(':');
        if (separator > 0) {
            portText = server.substring(separator + 1);
            server = server.substring(0, separator);
        }
        if (!(allowBlank && server.isEmpty()) && !server.matches("[a-zA-Z0-9][a-zA-Z0-9.-]{0,252}")) {
            throw new InvalidEndpoint(true);
        }
        int number = portText.matches("[0-9]{1,5}") ? Integer.parseInt(portText) : 0;
        if (number < 1 || number > 65535) {
            throw new InvalidEndpoint(false);
        }
        return new Endpoint(server, number);
    }
}
