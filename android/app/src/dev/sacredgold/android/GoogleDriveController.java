package dev.sacredgold.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.Intent;
import android.content.IntentSender;
import android.content.SharedPreferences;
import android.net.Uri;
import android.widget.Toast;
import com.google.android.gms.auth.api.identity.AuthorizationRequest;
import com.google.android.gms.auth.api.identity.AuthorizationResult;
import com.google.android.gms.auth.api.identity.Identity;
import com.google.android.gms.common.api.ApiException;
import com.google.android.gms.common.api.Scope;
import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.util.Collections;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;
import java.nio.file.Files;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.time.format.FormatStyle;
import java.util.ArrayList;
import java.util.List;

final class GoogleDriveController {
    static final int AUTH = 31, GAME = 32, EXPORT = 33;
    private static final String ACCOUNT = "visible-account";
    private final ImportActivity activity;
    private final SharedPreferences preferences;
    private final File profile, state;
    private boolean busy, linking, sendOnly;
    private Runnable after;
    private String status;
    private List<SaveSync.Conflict> conflicts = Collections.emptyList();
    private SaveSync.Conflict resolving;
    private String chosenHash;

    GoogleDriveController(ImportActivity activity) {
        this.activity = activity;
        preferences = activity.getSharedPreferences("google-drive", Context.MODE_PRIVATE);
        profile = new File(activity.getFilesDir(), "profile");
        state = new File(activity.getFilesDir(), "drive-saves");
    }

    boolean linked() { return preferences.contains(ACCOUNT); }
    boolean busy() { return busy; }
    boolean hasConflicts() { return !conflicts.isEmpty(); }
    String status() {
        if (busy) return activity.text(R.string.drive_working);
        return status == null ? activity.text(linked() ? R.string.drive_linked : R.string.drive_unlinked) : status;
    }

    void connect() { authorize(true, true, false, null); }
    void sync() { if (linked()) authorize(false, true, false, null); }
    void beforeGame(Runnable launch) {
        if (busy) return;
        if (linked()) authorize(false, false, false, launch);
        else launch.run();
    }
    void afterGame() { if (linked()) authorize(false, false, true, null); }

    void chooseConflict() {
        if (busy || !linked() || conflicts.isEmpty()) return;
        List<SaveSync.Conflict> available = new ArrayList<>(conflicts);
        String[] slots = new String[available.size()];
        for (int i = 0; i < slots.length; i++) slots[i] = available.get(i).slot;
        new AlertDialog.Builder(activity).setTitle(activity.text(R.string.drive_resolve))
                .setItems(slots, (dialog, index) -> chooseVersion(available.get(index)))
                .setNegativeButton(android.R.string.cancel, null).show();
    }

    private void chooseVersion(SaveSync.Conflict conflict) {
        List<String> hashes = new ArrayList<>(), options = new ArrayList<>();
        if (!conflict.localHash.isEmpty()) {
            hashes.add(conflict.localHash);
            options.add(activity.text(R.string.drive_version_device));
        }
        for (SaveSync.Version version : conflict.choices) {
            if (version.hash.equals(conflict.localHash)) continue;
            hashes.add(version.hash);
            String date = "";
            if (!version.modified.isEmpty()) {
                try {
                    date = " · " + OffsetDateTime.parse(version.modified).atZoneSameInstant(ZoneId.systemDefault())
                            .format(DateTimeFormatter.ofLocalizedDateTime(FormatStyle.SHORT));
                } catch (java.time.DateTimeException ignored) { }
            }
            options.add(activity.text(R.string.drive_version_remote, version.sequence, version.hash.substring(0, 8)) + date);
        }
        new AlertDialog.Builder(activity).setTitle(activity.text(R.string.drive_resolve_slot, conflict.slot))
                .setItems(options.toArray(new String[0]), (dialog, index) -> new AlertDialog.Builder(activity)
                        .setTitle(options.get(index)).setMessage(activity.text(R.string.drive_resolve_confirm))
                        .setPositiveButton(android.R.string.ok, (confirm, which) -> {
                            if (busy) return;
                            resolving = conflict;
                            chosenHash = hashes.get(index);
                            authorize(false, true, false, null);
                        }).setNegativeButton(android.R.string.cancel, null).show())
                .setNegativeButton(android.R.string.cancel, null).show();
    }

    void disconnect() {
        if (busy) return;
        preferences.edit().remove(ACCOUNT).apply();
        conflicts = Collections.emptyList();
        status = null;
        activity.refreshDriveSettings();
    }

    private void authorize(boolean link, boolean interactive, boolean outgoing, Runnable completion) {
        if (busy) return;
        busy = true;
        linking = link;
        sendOnly = outgoing;
        after = completion;
        activity.refreshDriveSettings();
        AuthorizationRequest request = AuthorizationRequest.builder()
                .setRequestedScopes(Collections.singletonList(new Scope(GoogleDriveStore.SCOPE))).build();
        Identity.getAuthorizationClient(activity).authorize(request)
                .addOnSuccessListener(result -> {
                    if (!result.hasResolution()) {
                        authorized(result);
                    } else if (interactive && result.getPendingIntent() != null) {
                        try {
                            activity.startIntentSenderForResult(result.getPendingIntent().getIntentSender(), AUTH,
                                    null, 0, 0, 0);
                        } catch (IntentSender.SendIntentException error) {
                            finish(R.string.drive_error);
                        }
                    } else {
                        finish(R.string.drive_error);
                    }
                }).addOnFailureListener(error -> finish(R.string.drive_error));
    }

    void onAuthorizationResult(int code, Intent intent) {
        if (!busy) { linking = !linked(); busy = true; }
        try {
            if (code != Activity.RESULT_OK || intent == null) {
                finish(R.string.drive_cancelled);
            } else {
                authorized(Identity.getAuthorizationClient(activity).getAuthorizationResultFromIntent(intent));
            }
        } catch (ApiException error) {
            finish(R.string.drive_error);
        }
    }

    private void authorized(AuthorizationResult authorization) {
        String token = authorization.getAccessToken();
        if (token == null || token.isEmpty()) {
            finish(R.string.drive_error);
            return;
        }
        String expected = preferences.getString(ACCOUNT, "");
        boolean link = linking, outgoing = sendOnly;
        SaveSync.Conflict selection = resolving;
        String hash = chosenHash;
        new Thread(() -> {
            try {
                GoogleDriveStore store = new GoogleDriveStore(token);
                if (!link && !expected.equals(store.account())) {
                    activity.runOnUiThread(() -> finish(R.string.drive_account_changed));
                    return;
                }
                if (link) {
                    store.prepare();
                    preferences.edit().putString(ACCOUNT, store.account()).apply();
                }
                if (selection != null) SaveSync.resolve(store, profile, state, selection, hash);
                SaveSync.Result result = SaveSync.run(store, profile, state, outgoing);
                activity.runOnUiThread(() -> {
                    conflicts = result.choices;
                    int message = result.conflicts == 0 ? R.string.drive_result : R.string.drive_conflict;
                    if (selection != null) message = R.string.drive_resolved;
                    finish(message, result.sent, result.received, result.conflicts);
                });
            } catch (SaveSync.ChangedConflict error) {
                activity.runOnUiThread(() -> {
                    conflicts = Collections.emptyList();
                    finish(R.string.drive_conflict_changed);
                });
            } catch (IOException | SecurityException error) {
                activity.runOnUiThread(() -> finish(R.string.drive_error));
            }
        }, "sacred-drive").start();
    }

    private void finish(int message, Object... args) {
        busy = false;
        status = activity.text(message, args);
        Runnable completion = after;
        after = null;
        resolving = null;
        chosenHash = null;
        if (activity.isFinishing() || activity.isDestroyed()) return;
        activity.refreshDriveSettings();
        if (completion == null || message == R.string.drive_error || message == R.string.drive_conflict
                || message == R.string.drive_account_changed)
            Toast.makeText(activity, status, Toast.LENGTH_LONG).show();
        if (completion != null) completion.run();
    }

    boolean hasRecovery() {
        File[] accounts = state.listFiles();
        if (accounts == null) return false;
        for (File account : accounts) {
            File[] files = new File(account, "recovery").listFiles();
            if (files != null && files.length > 0) return true;
        }
        return false;
    }

    void chooseExport() {
        if (busy || !hasRecovery()) return;
        Intent export = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/zip").putExtra(Intent.EXTRA_TITLE, "Sacred-Gold-save-backups.zip");
        activity.startActivityForResult(export, EXPORT);
    }

    void export(Uri uri) {
        if (busy) return;
        busy = true;
        activity.refreshDriveSettings();
        new Thread(() -> {
            try (OutputStream raw = activity.getContentResolver().openOutputStream(uri, "wt")) {
                if (raw == null) throw new IOException("No export destination.");
                try (ZipOutputStream zip = new ZipOutputStream(raw)) {
                    File[] accounts = state.listFiles();
                    if (accounts == null) throw new IOException("No backups.");
                    for (File account : accounts) {
                        File[] files = new File(account, "recovery").listFiles();
                        if (files == null) continue;
                        for (File file : files) {
                            if (!file.isFile()) continue;
                            zip.putNextEntry(new ZipEntry(account.getName() + "/" + file.getName()));
                            Files.copy(file.toPath(), zip);
                            zip.closeEntry();
                        }
                    }
                }
                activity.runOnUiThread(() -> finish(R.string.drive_exported));
            } catch (IOException | SecurityException error) {
                activity.runOnUiThread(() -> finish(R.string.drive_export_error));
            }
        }, "sacred-drive-export").start();
    }
}
