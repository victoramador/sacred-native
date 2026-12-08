package dev.sacredgold.android;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;
import java.util.regex.Pattern;
import java.util.stream.Stream;

/** Runs the real Android SaveSync/ProfileSave against a fake Drive store. Compiled by tools/test_save_sync.py. */
final class SaveSyncCheck {
    static final Pattern RECOVERY = Pattern.compile("^(GAME|HERO|SAVE|GAMEF)[0-9]{1,2}-[0-9a-f]{16}\\.bak$");

    static final class FakeStore implements SaveSync.Store {
        final List<SaveSync.Version> versions = new ArrayList<>();
        final Map<String, byte[]> blobs = new HashMap<>();
        boolean failUploads;

        public String account() { return "tester@example.com"; }
        public List<SaveSync.Version> list() { return new ArrayList<>(versions); }

        public byte[] download(SaveSync.Version version) throws IOException {
            byte[] bytes = blobs.get(version.hash);
            if (bytes == null) throw new IOException("Missing blob.");
            return bytes.clone();
        }

        public void upload(SaveSync.Version version, byte[] payload) throws IOException {
            if (failUploads) throw new IOException("Simulated Drive upload failure.");
            versions.add(version);
            blobs.put(version.hash, payload.clone());
        }

        void seed(String slot, String text, String parent, long sequence) {
            byte[] bytes = text.getBytes(StandardCharsets.UTF_8);
            String hash = SaveSync.digest(bytes);
            versions.add(new SaveSync.Version(slot, hash, parent, sequence, "seed-" + slot + sequence));
            blobs.put(hash, bytes);
        }

        TreeSet<String> slots() {
            TreeSet<String> slots = new TreeSet<>();
            for (SaveSync.Version version : versions) slots.add(version.slot);
            return slots;
        }
    }

    static final class Skip extends RuntimeException {
        Skip(String reason) { super(reason); }
    }

    private static int failures;

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }

    /** The runtime faults on a profile entry that matches another one case-insensitively. */
    private static void checkNoCaseCollision(File profile) {
        String[] names = profile.list();
        check(names != null, "profile missing");
        TreeSet<String> folded = new TreeSet<>();
        for (String name : names) check(folded.add(name.toLowerCase(java.util.Locale.ROOT)), "case-colliding entry " + name);
    }

    private static void requireCaseSensitive(File root) throws IOException {
        if (!caseSensitive(root)) throw new Skip("filesystem is case-insensitive");
    }

    private static void put(File file, String text) throws IOException {
        Files.createDirectories(file.getParentFile().toPath());
        Files.write(file.toPath(), text.getBytes(StandardCharsets.UTF_8));
    }

    private static String text(File file) throws IOException {
        return new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8);
    }

    private static File anchor(File state, FakeStore store, String slot) {
        File account = new File(state, SaveSync.digest(store.account().getBytes(StandardCharsets.UTF_8)));
        return new File(account, slot + ".txt");
    }

    private static boolean caseSensitive(File root) throws IOException {
        File probe = new File(root, "case-probe");
        Files.createDirectories(new File(probe, "save").toPath());
        boolean distinct = new File(probe, "SAVE").mkdir();
        return distinct;
    }

    private static void delete(File root) throws IOException {
        if (!root.exists()) return;
        try (Stream<java.nio.file.Path> paths = Files.walk(root.toPath())) {
            for (java.nio.file.Path path : (Iterable<java.nio.file.Path>) paths.sorted(Comparator.reverseOrder())::iterator) {
                Files.deleteIfExists(path);
            }
        }
    }

    interface Case { void run(File root) throws Exception; }

    private static void run(String name, Case body) throws IOException {
        File root = Files.createTempDirectory("sacred-sync-java-").toFile();
        try {
            body.run(root);
            System.out.println("PASS " + name);
        } catch (Skip skip) {
            System.out.println("SKIP " + name + ": " + skip.getMessage());
        } catch (Throwable error) {
            failures++;
            System.out.println("FAIL " + name + ": " + error);
        } finally {
            delete(root);
        }
    }

    public static void main(String[] args) throws IOException {
        run("slot patterns are uploaded from profile/SAVE", root -> {
            File profile = new File(root, "profile"), state = new File(root, "state");
            for (String name : new String[] {"GAME01.PAK", "HERO02.PAX", "SAVE03.PAK", "GAMEF1.PAK", "Settings.cfg", "GAME1.PAK"})
                put(new File(profile, "SAVE/" + name), name);
            FakeStore store = new FakeStore();
            SaveSync.Result result = SaveSync.run(store, profile, state, true);
            check(result.sent == 4, "sent " + result.sent);
            check(store.slots().toString().equals("[GAME01.PAK, GAMEF1.PAK, HERO02.PAX, SAVE03.PAK]"), store.slots().toString());
        });

        run("legacy profile/save is read and lands in profile/SAVE", root -> {
            File profile = new File(root, "profile"), state = new File(root, "state");
            put(new File(profile, "save/GAME05.PAK"), "legacy");
            FakeStore store = new FakeStore();
            SaveSync.Result result = SaveSync.run(store, profile, state, true);
            check(result.sent == 1 && store.slots().contains("GAME05.PAK"), "legacy slot not uploaded");
            check(text(new File(profile, "SAVE/GAME05.PAK")).equals("legacy"), "legacy file not reachable under SAVE");
            checkNoCaseCollision(profile);
        });

        run("legacy-only profile/save is renamed to SAVE (case-sensitive filesystems)", root -> {
            requireCaseSensitive(root);
            File profile = new File(root, "profile");
            put(new File(profile, "save/HERO00.PAX"), "hero");
            ProfileSave.prepare(profile);
            check(!new File(profile, "save").exists(), "legacy folder left next to SAVE");
            check(text(new File(profile, "SAVE/HERO00.PAX")).equals("hero"), "hero not moved");
            checkNoCaseCollision(profile);
        });

        run("cloud-only slot is written into profile/SAVE", root -> {
            File profile = new File(root, "profile"), state = new File(root, "state");
            FakeStore store = new FakeStore();
            store.seed("GAME07.PAK", "remote", "", 1);
            SaveSync.Result result = SaveSync.run(store, profile, state, false);
            check(result.received == 1, "received " + result.received);
            check(text(new File(profile, "SAVE/GAME07.PAK")).equals("remote"), "download not in SAVE");
        });

        run("conflict backups use short recovery names", root -> {
            File profile = new File(root, "profile"), state = new File(root, "state");
            put(new File(profile, "SAVE/GAME01.PAK"), "mine");
            FakeStore store = new FakeStore();
            store.seed("GAME01.PAK", "theirs", "", 1);
            SaveSync.Result result = SaveSync.run(store, profile, state, false);
            check(result.conflicts == 1, "conflicts " + result.conflicts);
            File recovery = anchor(state, store, "GAME01.PAK").getParentFile().toPath().resolve("recovery").toFile();
            File[] backups = recovery.listFiles();
            check(backups != null && backups.length == 1, "expected one backup");
            check(RECOVERY.matcher(backups[0].getName()).matches(), "long recovery name " + backups[0].getName());
            check(text(backups[0]).equals("theirs"), "backup holds the wrong version");
            check(text(new File(profile, "SAVE/GAME01.PAK")).equals("mine"), "local slot was overwritten");
        });

        run("failed upload does not advance the anchor", root -> {
            File profile = new File(root, "profile"), state = new File(root, "state");
            File slot = new File(profile, "SAVE/GAME01.PAK");
            put(slot, "v1");
            FakeStore store = new FakeStore();
            SaveSync.run(store, profile, state, false);
            File anchor = anchor(state, store, "GAME01.PAK");
            String before = text(anchor);
            check(before.equals("1." + SaveSync.digest("v1".getBytes(StandardCharsets.UTF_8))), "anchor " + before);
            put(slot, "v2");
            store.failUploads = true;
            boolean threw = false;
            try {
                SaveSync.run(store, profile, state, false);
            } catch (IOException expected) {
                threw = true;
            }
            check(threw, "upload failure was swallowed");
            check(text(anchor).equals(before), "anchor advanced to " + text(anchor));

            File freshState = new File(root, "fresh-state");
            try {
                SaveSync.run(store, profile, freshState, false);
            } catch (IOException expected) {
                // The first upload of a slot fails before any anchor exists.
            }
            check(!anchor(freshState, store, "GAME01.PAK").exists(), "anchor written for a failed first upload");
        });

        run("resolved conflict follows either branch and syncs later writes in both directions", root -> {
            File phone = new File(root, "phone"), pc = new File(root, "pc");
            File phoneState = new File(root, "phone-state"), pcState = new File(root, "pc-state");
            String name = "GAME01.PAK";
            File phoneSlot = new File(phone, "SAVE/" + name), pcSlot = new File(pc, "SAVE/" + name);
            FakeStore store = new FakeStore();
            put(phoneSlot, "original save");
            check(SaveSync.run(store, phone, phoneState, false).sent == 1, "initial upload");
            check(SaveSync.run(store, pc, pcState, false).received == 1, "initial download");
            put(phoneSlot, "phone progress");
            put(pcSlot, "PC progress");
            SaveSync.run(store, phone, phoneState, true);
            SaveSync.run(store, pc, pcState, true);
            SaveSync.Result conflicts = SaveSync.run(store, phone, phoneState, false);
            check(conflicts.choices.size() == 1, "missing selectable conflict");
            SaveSync.resolve(store, phone, phoneState, conflicts.choices.get(0),
                    SaveSync.digest("phone progress".getBytes(StandardCharsets.UTF_8)));
            check(SaveSync.run(store, pc, pcState, false).received == 1, "PC did not follow its branch to the merge");
            check(text(pcSlot).equals("phone progress"), "incorrect selected save");
            check(SaveSync.run(store, phone, phoneState, false).conflicts == 0, "merged alternatives still active");
            put(pcSlot, "new progress on PC");
            check(SaveSync.run(store, pc, pcState, true).sent == 1, "PC did not upload an overwritten slot");
            check(SaveSync.run(store, phone, phoneState, false).received == 1, "phone did not receive PC progress");
            put(phoneSlot, "new progress on phone");
            check(SaveSync.run(store, phone, phoneState, true).sent == 1, "phone did not upload an overwritten slot");
            check(SaveSync.run(store, pc, pcState, false).received == 1, "PC did not receive phone progress");
            check(text(pcSlot).equals("new progress on phone"), "final save contents differ");
        });

        run("SAVE wins over a legacy duplicate and save/ is merged away (case-sensitive filesystems)", root -> {
            requireCaseSensitive(root);
            File profile = new File(root, "profile"), state = new File(root, "state");
            put(new File(profile, "SAVE/GAME01.PAK"), "current");
            put(new File(profile, "save/GAME01.PAK"), "stale");
            put(new File(profile, "save/GAME02.PAK"), "legacy-only");
            FakeStore store = new FakeStore();
            SaveSync.run(store, profile, state, true);
            String current = SaveSync.digest("current".getBytes(StandardCharsets.UTF_8));
            boolean uploadedCurrent = false;
            for (SaveSync.Version version : store.versions)
                if (version.slot.equals("GAME01.PAK")) uploadedCurrent = version.hash.equals(current);
            check(uploadedCurrent, "legacy duplicate replaced the SAVE slot");
            check(text(new File(profile, "SAVE/GAME02.PAK")).equals("legacy-only"), "legacy-only slot not migrated");
            check(!new File(profile, "save").exists(), "legacy folder left next to SAVE");
            checkNoCaseCollision(profile);
            File[] parked = new File(root, "legacy-save").listFiles();
            check(parked != null && parked.length == 1, "stale duplicate not preserved");
            check(text(new File(parked[0], "GAME01.PAK")).equals("stale"), "stale duplicate lost");
        });

        if (failures != 0) {
            System.out.println(failures + " Android SaveSync check(s) failed");
            System.exit(1);
        }
    }

    private SaveSyncCheck() {}
}
