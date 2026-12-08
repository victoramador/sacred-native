package dev.sacredgold.android;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;
import java.util.regex.Pattern;

final class SaveSync {
    static final int MAX_SAVE = 32 * 1024 * 1024;
    static final Pattern SLOT = Pattern.compile(
            "^(GAME[0-9]{2}\\.PAK|HERO[0-9]{2}\\.PAX|SAVE[0-9]{2}\\.PAK|GAMEF[0-9]\\.PAK)$",
            Pattern.CASE_INSENSITIVE);
    static final Pattern HASH = Pattern.compile("^[0-9a-f]{64}$");
    static final Pattern KEY = Pattern.compile("^[1-9][0-9]{0,8}\\.[0-9a-f]{64}$");
    static final int MAX_ADDITIONAL_PARENTS = 25;

    static final class Version {
        final String slot, hash, parent, id, modified;
        final long sequence;
        final List<String> parents;
        Version(String slot, String hash, String parent, long sequence, String id) {
            this(slot, hash, parent, sequence, id, "", Collections.emptyList());
        }
        Version(String slot, String hash, String parent, long sequence, String id, String modified,
                List<String> additionalParents) {
            this.slot = slot;
            this.hash = hash;
            this.parent = parent;
            this.sequence = sequence;
            this.id = id;
            this.modified = modified;
            List<String> all = new ArrayList<>(additionalParents.size() + 1);
            if (!parent.isEmpty()) all.add(parent);
            all.addAll(additionalParents);
            parents = Collections.unmodifiableList(all);
        }
        String key() { return sequence + "." + hash; }
    }

    static final class Conflict {
        final String slot, localHash;
        final List<Version> choices;
        final Set<String> heads;

        Conflict(String slot, String localHash, List<Version> choices, Set<String> heads) {
            this.slot = slot;
            this.localHash = localHash;
            this.choices = choices;
            this.heads = heads;
        }
    }

    interface Store {
        String account();
        List<Version> list() throws IOException;
        byte[] download(Version version) throws IOException;
        void upload(Version version, byte[] payload) throws IOException;
    }

    static final class Result {
        int sent, received, conflicts;
        final List<Conflict> choices = new ArrayList<>();
    }

    static final class ChangedConflict extends IOException {
        ChangedConflict() { super("The conflicting saves changed before the selection was confirmed."); }
    }

    static String digest(byte[] bytes) {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256").digest(bytes);
            char[] text = new char[hash.length * 2];
            char[] digits = "0123456789abcdef".toCharArray();
            for (int i = 0; i < hash.length; ++i) {
                text[2 * i] = digits[(hash[i] & 255) >>> 4];
                text[2 * i + 1] = digits[hash[i] & 15];
            }
            return new String(text);
        } catch (NoSuchAlgorithmException invalid) {
            throw new IllegalStateException(invalid);
        }
    }

    static byte[] read(InputStream stream, int limit) throws IOException {
        ByteArrayOutputStream output = new ByteArrayOutputStream();
        byte[] buffer = new byte[32768];
        for (int read; (read = stream.read(buffer)) != -1;) {
            if (read > limit - output.size()) throw new IOException("Save or response exceeds the size limit.");
            output.write(buffer, 0, read);
        }
        return output.toByteArray();
    }

    private static byte[] readFile(File file, int maximum) throws IOException {
        try (FileInputStream input = new FileInputStream(file)) {
            return read(input, maximum);
        }
    }

    private static void write(File destination, byte[] bytes) throws IOException {
        Files.createDirectories(destination.getParentFile().toPath());
        File temporary = new File(destination.getParentFile(), UUID.randomUUID() + ".tmp");
        try {
            try (FileOutputStream stream = new FileOutputStream(temporary)) {
                stream.write(bytes);
                stream.getFD().sync();
            }
            Files.move(temporary.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(temporary.toPath());
        }
    }

    private static String recoveryName(String slot, String hash) {
        int dot = slot.indexOf('.');
        String stem = dot > 0 ? slot.substring(0, dot) : slot;
        return stem + "-" + hash.substring(0, Math.min(16, hash.length())) + ".bak";
    }

    private static File recovery(File account, String slot, String hash) {
        return new File(new File(account, "recovery"), recoveryName(slot, hash));
    }

    private static boolean preferFile(File candidate, File current) {
        String candidateDir = candidate.getParentFile().getName().toUpperCase(Locale.ROOT);
        String currentDir = current.getParentFile().getName().toUpperCase(Locale.ROOT);
        if (ProfileSave.CANONICAL.equals(candidateDir) && !ProfileSave.CANONICAL.equals(currentDir)) return true;
        if (!ProfileSave.CANONICAL.equals(candidateDir) && ProfileSave.CANONICAL.equals(currentDir)) return false;
        return candidate.lastModified() >= current.lastModified();
    }

    static Map<String, File> localFiles(File profile) throws IOException {
        Map<String, File> files = new HashMap<>();
        for (File folder : ProfileSave.syncDirectories(profile)) {
            File[] entries = folder.listFiles();
            if (entries == null) continue;
            for (File file : entries) {
                if (!file.isFile()) continue;
                String name = file.getName().toUpperCase(Locale.ROOT);
                if (!SLOT.matcher(name).matches()) continue;
                if (Files.isSymbolicLink(file.toPath())) throw new IOException("An ambiguous save file was found.");
                File existing = files.get(name);
                if (existing == null || preferFile(file, existing)) files.put(name, file);
            }
        }
        return files;
    }

    private static boolean descends(Version version, String anchor, Map<String, Version> history) {
        ArrayDeque<String> pending = new ArrayDeque<>();
        Set<String> seen = new HashSet<>();
        pending.add(version.key());
        while (!pending.isEmpty()) {
            String key = pending.removeFirst();
            if (key.equals(anchor)) return true;
            Version prior = history.get(key);
            if (prior != null && seen.add(key)) pending.addAll(prior.parents);
        }
        return false;
    }

    private static Map<String, Version> heads(Map<String, Version> history) {
        Map<String, Version> result = new HashMap<>(history);
        for (Version version : history.values()) {
            for (String parent : version.parents) result.remove(parent);
        }
        return result;
    }

    private static Map<String, Version> distinct(Map<String, Version> heads) {
        Map<String, Version> result = new HashMap<>();
        for (Version version : heads.values()) {
            Version previous = result.get(version.hash);
            if (previous == null || version.sequence > previous.sequence) result.put(version.hash, version);
        }
        return result;
    }

    static boolean validParent(String key, long sequence) {
        return KEY.matcher(key).matches() && Long.parseLong(key.substring(0, key.indexOf('.'))) < sequence;
    }

    private static File accountDirectory(Store store, File state) {
        return new File(state, digest(store.account().getBytes(StandardCharsets.UTF_8)));
    }

    private static byte[] checkedDownload(Store store, Version version) throws IOException {
        byte[] bytes = store.download(version);
        if (bytes.length == 0 || bytes.length > MAX_SAVE || !digest(bytes).equals(version.hash)) {
            throw new IOException("Drive returned a damaged save.");
        }
        return bytes;
    }

    static synchronized Result run(Store store, File profile, File state, boolean sendOnly) throws IOException {
        Result result = new Result();
        File account = accountDirectory(store, state);
        Map<String, List<Version>> cloud = new HashMap<>();
        for (Version version : store.list()) {
            cloud.computeIfAbsent(version.slot, slot -> new ArrayList<>()).add(version);
        }
        ProfileSave.prepare(profile);
        Map<String, File> files = localFiles(profile);
        File writeFolder = ProfileSave.writeDirectory(profile);
        Set<String> slots = new TreeSet<>(files.keySet());
        slots.addAll(cloud.keySet());
        for (String slot : slots) {
            Map<String, Version> history = new HashMap<>();
            for (Version version : cloud.getOrDefault(slot, new ArrayList<>())) {
                history.putIfAbsent(version.key(), version);
            }
            Map<String, Version> heads = heads(history);
            Map<String, Version> distinct = distinct(heads);
            File path = files.get(slot);
            File anchorPath = new File(account, slot + ".txt");
            String anchor = anchorPath.isFile() ? new String(readFile(anchorPath, 128), StandardCharsets.US_ASCII).trim() : "";
            if (!KEY.matcher(anchor).matches()) anchor = "";
            String anchorHash = anchor.isEmpty() ? "" : anchor.substring(anchor.indexOf('.') + 1);
            byte[] local = path == null ? null : readFile(path, MAX_SAVE);
            if (local != null && local.length == 0) throw new IOException("An empty save file was found.");
            String localHash = local == null ? "" : digest(local);
            Version match = distinct.get(localHash);
            Version head = distinct.size() == 1 ? distinct.values().iterator().next() : null;
            if (match != null) {
                write(anchorPath, match.key().getBytes(StandardCharsets.US_ASCII));
            } else if (!sendOnly && head != null && (local == null || (localHash.equals(anchorHash) && descends(head, anchor, history)))) {
                byte[] incoming = checkedDownload(store, head);
                if (local != null) write(recovery(account, slot, localHash), local);
                write(path == null ? new File(writeFolder, slot) : path, incoming);
                write(anchorPath, head.key().getBytes(StandardCharsets.US_ASCII));
                result.received++;
                continue;
            } else if (local != null && (!localHash.equals(anchorHash) || !history.containsKey(anchor))) {
                long sequence = anchor.isEmpty() ? 1 : Long.parseLong(anchor.substring(0, anchor.indexOf('.'))) + 1;
                if (sequence > 999999999) throw new IOException("Drive version count exceeded.");
                Version version = new Version(slot, localHash, anchor, sequence, "");
                store.upload(version, local);
                write(anchorPath, version.key().getBytes(StandardCharsets.US_ASCII));
                result.sent++;
                history.put(version.key(), version);
                heads = heads(history);
                distinct = distinct(heads);
            }
            if (distinct.size() > 1) {
                result.conflicts++;
                for (Version alternative : distinct.values()) {
                    if (alternative.hash.equals(localHash)) continue;
                    File backup = recovery(account, slot, alternative.hash);
                    if (!backup.isFile()) write(backup, checkedDownload(store, alternative));
                }
                List<Version> choices = new ArrayList<>(distinct.values());
                choices.sort(Comparator.comparingLong((Version item) -> item.sequence).reversed()
                        .thenComparing(item -> item.hash));
                result.choices.add(new Conflict(slot, localHash, choices, new TreeSet<>(heads.keySet())));
            }
        }
        return result;
    }

    static synchronized void resolve(Store store, File profile, File state, Conflict conflict, String hash)
            throws IOException {
        Map<String, Version> history = new HashMap<>();
        for (Version version : store.list()) {
            if (version.slot.equals(conflict.slot)) history.putIfAbsent(version.key(), version);
        }
        Map<String, Version> heads = heads(history);
        Map<String, Version> distinct = distinct(heads);
        if (!heads.keySet().equals(conflict.heads) || distinct.size() < 2) throw new ChangedConflict();

        ProfileSave.prepare(profile);
        File localPath = localFiles(profile).get(conflict.slot);
        byte[] local = localPath == null ? null : readFile(localPath, MAX_SAVE);
        String localHash = local == null ? "" : digest(local);
        if (!localHash.equals(conflict.localHash)) throw new ChangedConflict();
        Version selected = distinct.get(hash);
        if (selected == null && (local == null || !localHash.equals(hash))) throw new ChangedConflict();
        byte[] payload = local != null && localHash.equals(hash) ? local : checkedDownload(store, selected);

        Version latest = Collections.max(heads.values(), Comparator.comparingLong((Version item) -> item.sequence)
                .thenComparing(Version::key));
        List<String> parents = new ArrayList<>(new TreeSet<>(heads.keySet()));
        parents.remove(latest.key());
        if (parents.size() > MAX_ADDITIONAL_PARENTS || latest.sequence >= 999999999) {
            throw new IOException("Drive version history exceeds the supported merge size.");
        }
        File account = accountDirectory(store, state);
        if (local != null && !localHash.equals(hash)) write(recovery(account, conflict.slot, localHash), local);
        Version merged = new Version(conflict.slot, hash, latest.key(), latest.sequence + 1, "", "", parents);
        store.upload(merged, payload);
        if (localPath == null || !localHash.equals(hash)) {
            write(localPath == null ? new File(ProfileSave.writeDirectory(profile), conflict.slot) : localPath, payload);
        }
        write(new File(account, conflict.slot + ".txt"), merged.key().getBytes(StandardCharsets.US_ASCII));
    }

    private SaveSync() {}
}
