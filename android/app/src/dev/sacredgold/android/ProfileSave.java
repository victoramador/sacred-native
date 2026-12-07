package dev.sacredgold.android;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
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

    /**
     * Leaves a single save folder named SAVE. The runtime's case-insensitive file lookup faults when the profile holds
     * both {@code save} and {@code SAVE}, which case-sensitive Android storage allows.
     */
    static void prepare(File profile) throws IOException {
        File target = canonical(profile), old = legacy(profile);
        if (old.isDirectory() && !target.exists()) {
            Files.move(old.toPath(), target.toPath());
            return;
        }
        Files.createDirectories(target.toPath());
        if (!old.isDirectory() || Files.isSameFile(old.toPath(), target.toPath())) return;
        File[] entries = old.listFiles();
        if (entries == null) throw new IOException("Could not read the legacy save folder.");
        File parked = null;
        for (File entry : entries) {
            File destination = new File(target, entry.getName());
            if (!destination.exists()) {
                Files.move(entry.toPath(), destination.toPath());
                continue;
            }
            if (parked == null) {
                parked = new File(profile.getAbsoluteFile().getParentFile(), "legacy-save/" + System.currentTimeMillis());
                Files.createDirectories(parked.toPath());
            }
            Files.move(entry.toPath(), new File(parked, entry.getName()).toPath());
        }
        Files.delete(old.toPath());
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
}