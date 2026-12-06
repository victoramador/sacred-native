package dev.sacredgold.android;

import android.content.ContentResolver;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.regex.Pattern;

final class UnderworldHeroes {
    private static final Pattern NAME = Pattern.compile("HERO[0-9]{2}\\.PAX");

    private UnderworldHeroes() {}

    static synchronized int importFiles(Context context, List<Uri> files) throws IOException {
        Path directory = new File(context.getFilesDir(), "profile/save").toPath();
        Files.createDirectories(directory);
        File[] entries = directory.toFile().listFiles();
        if (entries == null) throw new IOException("Unable to read the save folder");
        Set<String> occupied = new HashSet<>();
        for (File entry : entries) occupied.add(entry.getName().toUpperCase(Locale.ROOT));

        ContentResolver resolver = context.getContentResolver();
        List<Path> staged = new ArrayList<>();
        List<Path> destinations = new ArrayList<>();
        try {
            for (Uri file : files) {
                String name = fileName(resolver, file);
                if (!occupied.add(name)) continue;
                Path stage = Files.createTempFile(directory, "hero-import-", ".tmp");
                staged.add(stage);
                destinations.add(directory.resolve(name));
                try (InputStream input = resolver.openInputStream(file); OutputStream out = Files.newOutputStream(stage)) {
                    if (input == null) throw new IOException("Unable to open the selected hero");
                    byte[] buffer = new byte[32 * 1024];
                    int total = 0;
                    int count;
                    while ((count = input.read(buffer)) != -1) {
                        total += count;
                        if (total > SaveSync.MAX_SAVE) throw new IOException("Hero file is too large");
                        out.write(buffer, 0, count);
                    }
                    if (total == 0) throw new IOException("Hero file is empty");
                }
            }

            int imported = 0;
            for (int i = 0; i < staged.size(); ++i) {
                try {
                    Files.move(staged.get(i), destinations.get(i));
                    ++imported;
                } catch (FileAlreadyExistsException occupiedDuringImport) {
                    // Preserve a slot that appeared after it was checked.
                }
            }
            return imported;
        } finally {
            for (Path stage : staged) Files.deleteIfExists(stage);
        }
    }

    private static String fileName(ContentResolver resolver, Uri source) throws IOException {
        try (Cursor cursor = resolver.query(source, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst() && !cursor.isNull(0)) {
                String name = cursor.getString(0).toUpperCase(Locale.ROOT);
                if (NAME.matcher(name).matches()) return name;
            }
        }
        throw new IOException("Choose a HEROxx.PAX file");
    }
}
