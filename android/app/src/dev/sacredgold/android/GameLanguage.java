package dev.sacredgold.android;

import android.content.Context;
import android.util.AtomicFile;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.LinkedHashMap;
import java.util.Map;

final class GameLanguage {
    static final String[] CODES = {"0", "US", "FR", "DE", "IT", "SP"};
    static final String[] NAMES = {"", "English", "Français", "Deutsch", "Italiano", "Español"};
    private static final String ORIGINAL = "NATIVE_ORIGINAL_LANGUAGE";
    private static final String SELECTED = "NATIVE_GAME_LANGUAGE";
    private static final int LIMIT = 64 * 1024 * 1024;

    private GameLanguage() {}

    static int selected(Context context) {
        String selection = GameProfileOptions.value(context, SELECTED);
        for (int i = 1; i < CODES.length; i++) {
            if (CODES[i].equals(selection) && available(context, i)) return i;
        }
        return 0;
    }

    static boolean available(Context context, int index) {
        String code = CODES[index];
        if (valid(imported(context, code))) return true;
        if (code.equals(original(context))) return false;
        File game = new File(context.getFilesDir(), "game");
        return valid(child(child(child(game, "scripts"), code), "global.res"));
    }

    static void set(Context context, int index) throws IOException {
        Map<String, String> values = new LinkedHashMap<>();
        String original = original(context);
        values.put(ORIGINAL, original);
        values.put(SELECTED, CODES[index]);
        values.put("LANGUAGE", index == 0 ? original : CODES[index]);
        GameProfileOptions.update(context, values);
    }

    static void restoreIfMissing(Context context) throws IOException {
        String selection = GameProfileOptions.value(context, SELECTED);
        if (!selection.isEmpty() && !selection.equals("0") && selected(context) == 0) set(context, 0);
    }

    static void importTable(Context context, int index, InputStream input) throws IOException {
        File target = imported(context, CODES[index]);
        File directory = target.getParentFile();
        if (!directory.isDirectory() && !directory.mkdirs()) throw new IOException(directory.getName());
        File stage = File.createTempFile("language-", ".part", directory);
        try {
            try (FileOutputStream output = new FileOutputStream(stage)) {
                byte[] buffer = new byte[65536];
                int bytes = 0;
                for (int count; (count = input.read(buffer)) != -1;) {
                    if ((bytes += count) > LIMIT) throw new AppLanguage.LocalizedError(R.string.game_language_bad_file);
                    output.write(buffer, 0, count);
                }
            }
            byte[] decoded = null;
            if (!valid(stage)) {
                decoded = SacredTextResource.read(stage, LIMIT);
                if (decoded == null || !valid(new java.io.ByteArrayInputStream(decoded), decoded.length))
                    throw new AppLanguage.LocalizedError(R.string.game_language_bad_file);
            }

            AtomicFile table = new AtomicFile(target);
            try (InputStream source = new FileInputStream(stage)) {
                FileOutputStream output = table.startWrite();
                try {
                    if (decoded != null) {
                        output.write(decoded);
                    } else {
                        byte[] buffer = new byte[65536];
                        for (int count; (count = source.read(buffer)) != -1;) output.write(buffer, 0, count);
                    }
                    table.finishWrite(output);
                } catch (IOException error) {
                    table.failWrite(output);
                    throw error;
                }
            }
        } finally {
            stage.delete();
        }
    }

    private static String original(Context context) {
        String stored = GameProfileOptions.value(context, ORIGINAL);
        if (!stored.isEmpty()) return stored;
        String configured = GameProfileOptions.value(context, "LANGUAGE");
        return configured.isEmpty() ? "US" : configured;
    }

    private static File imported(Context context, String code) {
        return new File(new File(context.getFilesDir(), "profile/translations"), code + ".res");
    }

    private static File child(File folder, String name) {
        if (folder == null) return null;
        File[] entries = folder.listFiles((directory, candidate) -> name.equalsIgnoreCase(candidate));
        return entries != null && entries.length == 1 ? entries[0] : null;
    }

    private static long uint32(DataInputStream input) throws IOException {
        return Integer.toUnsignedLong(Integer.reverseBytes(input.readInt()));
    }

    private static boolean valid(File file) {
        if (file == null || !file.isFile()) return false;
        try (InputStream input = new FileInputStream(file)) {
            return valid(input, file.length());
        } catch (IOException invalid) {
            return false;
        }
    }

    private static boolean valid(InputStream source, long length) {
        if (length < 20 || length > LIMIT || length % 2 != 0) return false;
        try (DataInputStream input = new DataInputStream(new java.io.BufferedInputStream(source))) {
            long count = uint32(input);
            if (count == 0 || count > (length - 4) / 16) return false;
            long previous = -1;
            for (long i = 0; i < count; i++) {
                long id = uint32(input);
                long offset = uint32(input);
                input.readInt();
                long size = uint32(input);
                if (id <= previous || 4 + offset + size > length) return false;
                previous = id;
            }
            return true;
        } catch (IOException invalid) {
            return false;
        }
    }
}
