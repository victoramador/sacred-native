package dev.sacredgold.android;

import android.content.Context;
import android.net.Uri;
import java.io.BufferedInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

final class LocalGameModules {
    static final String CLIENT = "libsacred_game.so";
    static final String SERVER = "libsacred_server_game.so";
    private static final long MAX_BYTES = 512L * 1024 * 1024;

    private LocalGameModules() {}

    static File file(Context context, String name) {
        return new File(directory(context), name);
    }

    private static File directory(Context context) {
        return new File(context.getFilesDir(), "game-modules");
    }

    static synchronized void install(Context context, Uri uri) throws IOException {
        File directory = directory(context);
        Files.createDirectories(directory.toPath());
        File stage = Files.createTempDirectory(context.getFilesDir().toPath(), "module-import-").toFile();
        List<File> files = new ArrayList<>();
        try {
            long total = 0;
            byte[] buffer = new byte[128 * 1024];
            try (InputStream source = context.getContentResolver().openInputStream(uri)) {
                if (source == null) throw new AppLanguage.LocalizedError(R.string.selected_file_open_error);
                try (ZipInputStream zip = new ZipInputStream(new BufferedInputStream(source))) {
                    for (ZipEntry entry; (entry = zip.getNextEntry()) != null; zip.closeEntry()) {
                        String name = entry.getName();
                        if (entry.isDirectory() || (!name.equals(CLIENT) && !name.equals(SERVER))) {
                            throw new AppLanguage.LocalizedError(R.string.module_invalid);
                        }
                        File staged = new File(stage, name);
                        if (!staged.createNewFile()) throw new AppLanguage.LocalizedError(R.string.archive_duplicate_error);
                        files.add(staged);
                        try (OutputStream output = Files.newOutputStream(staged.toPath())) {
                            int count;
                            while ((count = zip.read(buffer)) != -1) {
                                total += count;
                                if (total > MAX_BYTES) throw new AppLanguage.LocalizedError(R.string.archive_size_error);
                                output.write(buffer, 0, count);
                            }
                        }
                        checkElf(staged);
                        if (!staged.setWritable(false, false)) throw new IOException("Could not make the game module read-only");
                    }
                }
            }
            File client = new File(stage, CLIENT);
            File server = new File(stage, SERVER);
            if (!client.isFile()) throw new AppLanguage.LocalizedError(R.string.module_invalid);
            if (server.isFile()) publish(server, directory);
            publish(client, directory);
        } finally {
            for (File file : files) file.delete();
            stage.delete();
        }
    }

    private static void publish(File source, File directory) throws IOException {
        File destination = new File(directory, source.getName());
        Files.move(source.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
    }

    private static void checkElf(File file) throws IOException {
        byte[] header = new byte[20];
        try (FileInputStream input = new FileInputStream(file)) {
            int offset = 0;
            while (offset != header.length) {
                int count = input.read(header, offset, header.length - offset);
                if (count < 0) throw new AppLanguage.LocalizedError(R.string.module_invalid);
                offset += count;
            }
        }
        if (header[0] != 0x7f || header[1] != 'E' || header[2] != 'L' || header[3] != 'F' ||
                header[4] != 2 || header[5] != 1 || header[16] != 3 || header[17] != 0 ||
                (header[18] & 255) != 183 || header[19] != 0) {
            throw new AppLanguage.LocalizedError(R.string.module_invalid);
        }
    }
}
