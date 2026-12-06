package dev.sacredgold.android;

import android.content.Context;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class GameProfileOptions {
    enum Option {
        AUTOSAVE(R.string.autosave, true),
        SHOWPOTIONS(R.string.show_potions, true),
        AUTO_PICKUP(R.string.pickup_loot, false),
        GAMEPAD(R.string.physical_controller, false);

        final int label;
        final boolean fallback;
        final Pattern line;

        Option(int label, boolean fallback) {
            this.label = label;
            this.fallback = fallback;
            line = Pattern.compile("(?mi)^([ \\t]*" + name() + "[ \\t]*:[ \\t]*)([^\\r\\n]*)");
        }
    }

    private GameProfileOptions() {}

    private static File profile(Context context) {
        return new File(context.getFilesDir(), "profile");
    }

    private static AtomicFile settings(Context context) {
        return new AtomicFile(new File(profile(context), "Settings.cfg"));
    }

    static boolean enabled(Context context, Option option) {
        try {
            String text = new String(settings(context).readFully(), StandardCharsets.ISO_8859_1);
            Matcher line = option.line.matcher(text);
            boolean enabled = option.fallback;
            while (line.find()) {
                enabled = !"0".equals(line.group(2).trim());
            }
            return enabled;
        } catch (IOException missing) {
            return option.fallback;
        }
    }

    static synchronized void set(Context context, Option option, boolean enabled) throws IOException {
        update(context, Collections.singletonMap(option.name(), enabled ? "1" : "0"));
    }

    static String value(Context context, String key) {
        try {
            Matcher line = settingLine(key).matcher(new String(settings(context).readFully(), StandardCharsets.ISO_8859_1));
            String value = "";
            while (line.find()) value = line.group(2).trim();
            return value;
        } catch (IOException missing) {
            return "";
        }
    }

    static synchronized void update(Context context, Map<String, String> values) throws IOException {
        ImportActivity.prepareProfile(context, profile(context));
        AtomicFile file = settings(context);
        String text = new String(file.readFully(), StandardCharsets.ISO_8859_1);
        String updated = text;
        for (Map.Entry<String, String> value : values.entrySet()) {
            updated = replace(updated, value.getKey(), value.getValue());
        }
        if (text.equals(updated)) return;
        FileOutputStream output = file.startWrite();
        try {
            output.write(updated.getBytes(StandardCharsets.ISO_8859_1));
            file.finishWrite(output);
        } catch (IOException error) {
            file.failWrite(output);
            throw error;
        }
    }

    private static Pattern settingLine(String key) {
        return Pattern.compile("(?mi)^([ \\t]*" + Pattern.quote(key) + "[ \\t]*:[ \\t]*)([^\\r\\n]*)");
    }

    private static String replace(String text, String key, String value) {
        Matcher lines = settingLine(key).matcher(text);
        if (lines.find()) {
            StringBuffer output = new StringBuffer(text.length());
            do {
                lines.appendReplacement(output, Matcher.quoteReplacement(lines.group(1) + value));
            } while (lines.find());
            lines.appendTail(output);
            return output.toString();
        }
        String newline = text.contains("\r\n") || !text.contains("\n") ? "\r\n" : "\n";
        return text + (text.isEmpty() || text.endsWith("\n") ? "" : newline) + key + " : " + value + newline;
    }
}
