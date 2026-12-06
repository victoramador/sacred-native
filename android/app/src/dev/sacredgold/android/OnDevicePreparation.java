package dev.sacredgold.android;

import android.content.Context;
import android.system.ErrnoException;
import android.system.Os;
import java.io.BufferedReader;
import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import java.util.function.IntConsumer;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class OnDevicePreparation {
    private static final Pattern COMPILE_COUNT = Pattern.compile("([0-9]+)/([0-9]+)");

    private OnDevicePreparation() {}

    static boolean ready(Context context, String module) {
        File output = LocalGameModules.file(context, module);
        if (!output.isFile()) return false;
        if (BuildMode.PREPARER_ID.isEmpty()) return true;
        try {
            return BuildMode.PREPARER_ID.equals(new String(Files.readAllBytes(stamp(output).toPath()),
                StandardCharsets.US_ASCII));
        } catch (IOException missingStamp) {
            return false;
        }
    }

    private static File stamp(File module) {
        return new File(module.getParentFile(), module.getName() + ".preparer");
    }

    static synchronized void prepare(Context context, boolean server, IntConsumer progress) throws IOException, InterruptedException {
        String module = server ? LocalGameModules.SERVER : LocalGameModules.CLIENT;
        if (ready(context, module)) return;
        File output = LocalGameModules.file(context, module);

        File prepareRoot = new File(context.getFilesDir(), "local-preparer");
        Files.createDirectories(prepareRoot.toPath());
        File tools = new File(prepareRoot, BuildMode.PREPARER_ID);
        if (!tools.isDirectory()) installTools(context, prepareRoot, tools);
        File installed = new File(context.getApplicationInfo().nativeLibraryDir);
        File linker = new File(tools, "ld.lld");
        File nativeLinker = new File(installed, "libsetup_lld.so");
        if (!Files.isSymbolicLink(linker.toPath()) ||
                !Files.readSymbolicLink(linker.toPath()).equals(nativeLinker.toPath())) {
            Files.deleteIfExists(linker.toPath());
            try { Os.symlink(nativeLinker.getPath(), linker.getPath()); }
            catch (ErrnoException error) { throw new IOException("Could not locate the bundled linker", error); }
        }
        File modules = output.getParentFile();
        Files.createDirectories(modules.toPath());

        List<String> command = new ArrayList<>(Arrays.asList(
            new File(installed, "libsetup_python.so").getPath(), "-B",
            new File(tools, "sources/tools/release/prepare_on_device.py").getPath(),
            new File(context.getFilesDir(), "game").getPath(), installed.getPath(), modules.getPath(),
            new File(tools, "sysroot").getPath(), new File(tools, "resource").getPath(),
            new File(installed, "libsetup_clang.so").getPath(), linker.getPath(),
            new File(tools, "compiler").getPath()));
        if (server) command.add("server");
        ProcessBuilder builder = new ProcessBuilder(command).redirectErrorStream(true).directory(tools);
        builder.environment().put("LD_LIBRARY_PATH", new File(tools, "python/lib").getPath());
        builder.environment().put("PYTHONHOME", new File(tools, "python").getPath());
        builder.environment().put("TMPDIR", modules.getPath());
        Process process = builder.start();
        String lastMessage = "";
        try {
            try (BufferedReader lines = new BufferedReader(new InputStreamReader(
                    process.getInputStream(), StandardCharsets.UTF_8))) {
                String line;
                while ((line = lines.readLine()) != null) {
                    android.util.Log.i("SacredPreparation", line);
                    if (!line.trim().isEmpty()) lastMessage = line;
                    Matcher count = COMPILE_COUNT.matcher(line);
                    if (count.matches()) {
                        int done = Integer.parseInt(count.group(1));
                        int total = Integer.parseInt(count.group(2));
                        if (total > 0) progress.accept((int) Math.min(99, 100L * done / total));
                    }
                }
            }
            if (process.waitFor() != 0 || !output.isFile()) {
                throw new IOException(lastMessage.isEmpty() ? "Game module generation failed" : lastMessage);
            }
            File preparedStamp = stamp(output);
            File temporaryStamp = File.createTempFile("preparer-", ".tmp", modules);
            try {
                Files.write(temporaryStamp.toPath(), BuildMode.PREPARER_ID.getBytes(StandardCharsets.US_ASCII));
                Files.move(temporaryStamp.toPath(), preparedStamp.toPath(), StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING);
            } finally {
                Files.deleteIfExists(temporaryStamp.toPath());
            }
        } finally {
            process.destroy();
        }
    }

    private static void installTools(Context context, File parent, File destination) throws IOException {
        File staging = Files.createTempDirectory(parent.toPath(), "setup-").toFile();
        try {
            String prefix = staging.getCanonicalPath() + File.separator;
            try (ZipInputStream zip = new ZipInputStream(context.getAssets().open("android-preparer.zip"))) {
                ZipEntry entry;
                while ((entry = zip.getNextEntry()) != null) {
                    File file = new File(staging, entry.getName());
                    if (!file.getCanonicalPath().startsWith(prefix)) throw new IOException("Invalid setup path");
                    if (entry.isDirectory()) {
                        Files.createDirectories(file.toPath());
                    } else {
                        Files.createDirectories(file.getParentFile().toPath());
                        Files.copy(zip, file.toPath());
                    }
                    zip.closeEntry();
                }
            }
            Files.move(staging.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE);
        } finally {
            erase(staging);
        }
    }

    private static void erase(File path) {
        File[] children = path.listFiles();
        if (children != null) for (File child : children) erase(child);
        path.delete();
    }
}
