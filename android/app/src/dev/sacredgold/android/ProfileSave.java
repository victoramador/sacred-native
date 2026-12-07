package dev.sacredgold.android;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/** Canonical Sacred profile save location (the game writes {@code profile/SAVE}). */
final class ProfileSave {
    static final String CANONICAL = "SAVE";
    static final String LEGACY = "save";

    private ProfileSave() {}

    static File canonical(File profile) {
        return new File(profile, CANONICAL);
    }

    static File legacy(File profile) {
        return new File(profile, LEGACY);
    }

    static void prepare(File profile) throws IOException {
        Files.createDirectories(canonical(profile).toPath());
        File old = legacy(profile);
        if (!old.isDirectory()) return;
        File target = canonical(profile);
        if (samePath(old, target)) return;
        File[] entries = old.listFiles();
        if (entries == null) return;
        for (File entry : entries) {
            if (!entry.isFile()) continue;
            File destination = new File(target, entry.getName());
            if (destination.isFile()) continue;
            Files.move(entry.toPath(), destination.toPath(), StandardCopyOption.REPLACE_EXISTING);
        }
    }

    /** Every save directory that should be scanned for sync (SAVE preferred when both exist). */
    static List<File> syncDirectories(File profile) throws IOException {
        List<File> folders = new ArrayList<>(2);
        Set<String> seen = new HashSet<>();
        for (String name : new String[] {CANONICAL, LEGACY}) {
            File folder = new File(profile, name);
            if (!folder.isDirectory()) continue;
            String key = folder.getCanonicalPath().toLowerCase(Locale.ROOT);
            if (!seen.add(key)) continue;
            folders.add(folder);
        }
        if (folders.isEmpty()) folders.add(canonical(profile));
        return folders;
    }

    static File writeDirectory(File profile) throws IOException {
        prepare(profile);
        return canonical(profile);
    }

    private static boolean samePath(File left, File right) throws IOException {
        try {
            return left.getCanonicalPath().equalsIgnoreCase(right.getCanonicalPath());
        } catch (IOException error) {
            return left.getAbsolutePath().equalsIgnoreCase(right.getAbsolutePath());
        }
    }
}