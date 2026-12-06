package dev.sacredgold.android;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.file.Files;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

final class AndroidTexturePack {
    private static final String DIRECTORY = "texture-packs";
    private static final String NAME = "texture_pack";
    private static final String FOLDER = "folder";
    private static final String ENABLED = "enabled";
    private static final String COUNT = "count";
    private static final String LARGEST = "largest_side";
    private static final int MAX_SIDE = 4096;
    private static final int MAX_ENTRIES = 24_000;
    private static final long FILE_LIMIT = 72L << 20;
    private static final long PACK_LIMIT = 1536L << 20;
    private static final long METADATA_LIMIT = 8L << 20;
    private static final Pattern FILE_NAME = Pattern.compile("(?i)(?:.*_)?([0-9a-f]{16})\\.png");

    private AndroidTexturePack() {}

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(NAME, Context.MODE_PRIVATE);
    }

    private static File installed(Context context) {
        String id = prefs(context).getString(FOLDER, "");
        if (!id.matches("pack-[a-zA-Z0-9-]+")) {
            return null;
        }
        File directory = new File(new File(context.getFilesDir(), DIRECTORY), id);
        return directory.isDirectory() ? directory : null;
    }

    static File active(Context context) {
        return enabled(context) ? installed(context) : null;
    }

    static boolean enabled(Context context) { return prefs(context).getBoolean(ENABLED, false); }
    static int count(Context context) { return installed(context) == null ? 0 : prefs(context).getInt(COUNT, 0); }
    static int largestSide(Context context) { return prefs(context).getInt(LARGEST, 0); }
    static void setEnabled(Context context, boolean enabled) { prefs(context).edit().putBoolean(ENABLED, enabled).apply(); }

    static synchronized void install(Context context, Uri source) throws IOException {
        File root = new File(context.getFilesDir(), DIRECTORY);
        Files.createDirectories(root.toPath());
        File previous = installed(context);
        File pack = Files.createTempDirectory(root.toPath(), "pack-").toFile();
        boolean installed = false;
        try {
            int count = 0;
            int largest = 0;
            int entries = 0;
            long total = 0, metadata = 0;
            byte[] buffer = new byte[32 * 1024];
            byte[] header = new byte[24];
            try (InputStream sourceStream = context.getContentResolver().openInputStream(source)) {
                if (sourceStream == null) {
                    throw new AppLanguage.LocalizedError(R.string.pack_open_error);
                }
                try (ZipInputStream zip = new ZipInputStream(new BufferedInputStream(sourceStream))) {
                    ZipEntry entry;
                    while ((entry = zip.getNextEntry()) != null) {
                        if (++entries > MAX_ENTRIES) {
                            throw new AppLanguage.LocalizedError(R.string.pack_entries_error);
                        }
                        String name = entry.getName().replace('\\', '/');
                        if (name.length() > 512 || name.startsWith("/") || name.contains(":")
                                || ("/" + name + "/").contains("/../")) {
                            throw new AppLanguage.LocalizedError(R.string.pack_path_error);
                        }
                        Matcher image = FILE_NAME.matcher(name.substring(name.lastIndexOf('/') + 1));
                        if (entry.isDirectory() || !image.matches()) {
                            metadata += read(zip, null, buffer, METADATA_LIMIT - metadata);
                        } else {
                            File png = new File(pack, image.group(1).toLowerCase(Locale.ROOT) + ".png");
                            if (!png.createNewFile()) {
                                throw new AppLanguage.LocalizedError(R.string.pack_duplicate_error);
                            }
                            int received = 0;
                            while (received < header.length) {
                                int next = zip.read(header, received, header.length - received);
                                if (next < 0) {
                                    throw new AppLanguage.LocalizedError(R.string.pack_png_truncated);
                                }
                                received += next;
                            }
                            largest = Math.max(largest, pngSize(header));
                            try (BufferedOutputStream out = new BufferedOutputStream(new FileOutputStream(png))) {
                                out.write(header);
                                total += header.length;
                                total += read(zip, out, buffer, Math.min(FILE_LIMIT - header.length, PACK_LIMIT - total));
                            }
                            ++count;
                        }
                        zip.closeEntry();
                    }
                }
            }
            if (count == 0) {
                throw new AppLanguage.LocalizedError(R.string.pack_hash_error);
            }
            installed = prefs(context).edit().putString(FOLDER, pack.getName()).putInt(COUNT, count)
                .putInt(LARGEST, largest).putBoolean(ENABLED, true).commit();
            if (!installed) {
                throw new AppLanguage.LocalizedError(R.string.pack_save_error);
            }
        } finally {
            discard(installed ? previous : pack);
        }
    }

    private static long read(ZipInputStream zip, BufferedOutputStream out, byte[] buffer, long limit) throws IOException {
        if (limit < 0) {
            throw new AppLanguage.LocalizedError(R.string.pack_size_error);
        }
        long total = 0;
        int size;
        while ((size = zip.read(buffer)) != -1) {
            total += size;
            if (total > limit) {
                throw new AppLanguage.LocalizedError(R.string.pack_size_error);
            }
            if (out != null) {
                out.write(buffer, 0, size);
            }
        }
        return total;
    }

    static int pngSize(byte[] header) throws IOException {
        ByteBuffer data = ByteBuffer.wrap(header);
        if (data.getLong() != 0x89504e470d0a1a0aL || data.getInt() != 13 || data.getInt() != 0x49484452) {
            throw new AppLanguage.LocalizedError(R.string.pack_header_error);
        }
        int width = data.getInt(), height = data.getInt();
        if (width < 1 || height < 1 || width > MAX_SIDE || height > MAX_SIDE) {
            throw new AppLanguage.LocalizedError(R.string.pack_dimensions_error);
        }
        return Math.max(width, height);
    }

    private static void discard(File pack) {
        if (pack == null) {
            return;
        }
        File[] images = pack.listFiles();
        if (images != null) {
            for (File image : images) {
                image.delete(); // All staged PNG files are direct children created by this importer.
            }
        }
        pack.delete();
    }
}
