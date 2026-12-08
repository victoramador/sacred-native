package dev.sacredgold.android;

import android.app.Activity;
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

final class GoogleDriveController {
    static final int AUTH = 31, GAME = 32, EXPORT = 33;
    private static final String ACCOUNT = "visible-account";
    private final ImportActivity activity;
    private final SharedPreferences preferences;
    private final File profile, state;
    private boolean busy, linking, sendOnly;
    private Runnable after;
    private String status;

    GoogleDriveController(ImportActivity activity) {
        this.activity = activity;
        preferences = activity.getSharedPreferences("google-drive", Context.MODE_PRIVATE);
        profile = new File(activity.getFilesDir(), "profile");
        state = new File(activity.getFilesDir(), "drive-saves");
    }

    boolean linked() { return preferences.contains(ACCOUNT); }
    boolean busy() { return busy; }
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

    void disconnect() {
        if (busy) return;
        preferences.edit().remove(ACCOUNT).apply();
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
                SaveSync.Result result = SaveSync.run(store, profile, state, outgoing);
                activity.runOnUiThread(() -> finish(result.conflicts == 0 ? R.string.drive_result : R.string.drive_conflict,
                        result.sent, result.received, result.conflicts));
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
