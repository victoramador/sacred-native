package dev.sacredgold.android;

import android.content.Context;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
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
        ImportActivity.prepareProfile(context, profile(context));
        AtomicFile file = settings(context);
        String text = new String(file.readFully(), StandardCharsets.ISO_8859_1);
        Matcher lines = option.line.matcher(text);
        String value = enabled ? "1" : "0";
        String updated;
        if (lines.find()) {
            StringBuffer output = new StringBuffer(text.length());
            do {
                lines.appendReplacement(output, Matcher.quoteReplacement(lines.group(1) + value));
            } while (lines.find());
            lines.appendTail(output);
            updated = output.toString();
        } else {
            String newline = text.contains("\r\n") || !text.contains("\n") ? "\r\n" : "\n";
            updated = text + (text.isEmpty() || text.endsWith("\n") ? "" : newline)
                + option.name() + " : " + value + newline;
        }
        if (text.equals(updated)) {
            return;
        }
        FileOutputStream output = file.startWrite();
        try {
            output.write(updated.getBytes(StandardCharsets.ISO_8859_1));
            file.finishWrite(output);
        } catch (IOException error) {
            file.failWrite(output);
            throw error;
        }
    }
}
