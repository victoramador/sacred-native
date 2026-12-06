package dev.sacredgold.android;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.Process;
import android.os.ResultReceiver;
import android.os.SystemClock;
import android.util.AtomicFile;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.zip.ZipFile;

public final class HostService extends Service {
    static final String STOP = "dev.sacredgold.android.STOP_HOST";
    static final String RECEIVER = "host_status_receiver";
    static final String ERROR = "host_error";
    static final int READY = 1;
    static final int ENDED = 2;
    static final int PORT = 2006;
    static final String EXECUTABLE = "GameServer.exe";
    static final String EXECUTABLE_HASH = "8af79b0236388df47848cb98605596c00a52269ed4806094943c8aa3a00e214e";
    private static final String CHANNEL = "sacred-host";
    private final Handler main = new Handler(Looper.getMainLooper());
    private boolean running;
    private boolean loaded;
    private int difficulty;
    private long startupDeadline;
    private ResultReceiver receiver;
    private Context labels;

    private static native int runServer(String assets, String profile);
    private static native int serverPort();

    static boolean available(Context context) {
        try (ZipFile apk = new ZipFile(context.getApplicationInfo().sourceDir)) {
            return apk.getEntry("lib/arm64-v8a/libsacred_server.so") != null;
        } catch (IOException error) {
            return false;
        }
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    @SuppressWarnings("deprecation")
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null || STOP.equals(intent.getAction())) {
            stopSelf();
            return START_NOT_STICKY;
        }

        receiver = intent.getParcelableExtra(RECEIVER);
        String selectedLanguage = intent.getStringExtra(AppLanguage.EXTRA);
        labels = selectedLanguage == null ? AppLanguage.context(this) : AppLanguage.context(this, selectedLanguage);
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(CHANNEL, labels.getString(R.string.host_channel), NotificationManager.IMPORTANCE_LOW));
        startForeground(29, notification(labels.getString(R.string.host_game_starting)));
        if (running) {
            main.removeCallbacksAndMessages(null);
            checkPort();
            return START_NOT_STICKY;
        }

        int difficulty = intent.getIntExtra(PrivateGame.DIFFICULTY, 0);
        if (difficulty < 0 || difficulty > 4) {
            end(labels.getString(R.string.host_difficulty_invalid));
            return START_NOT_STICKY;
        }
        this.difficulty = difficulty;
        running = true;
        startupDeadline = SystemClock.elapsedRealtime() + 120_000;
        new Thread(() -> run(difficulty), "Sacred dedicated server").start();
        main.postDelayed(this::checkPort, 500);
        return START_NOT_STICKY;
    }

    private void run(int difficulty) {
        try {
            File profile = new File(getFilesDir(), "host");
            ImportActivity.prepareProfile(this, profile);
            writeConfig(profile, difficulty);
            System.loadLibrary("sacred_server");
            main.post(() -> loaded = true);
            int result = runServer(new File(getFilesDir(), "game").getAbsolutePath(), profile.getAbsolutePath());
            main.post(() -> end(labels.getString(R.string.host_ended, result)));
        } catch (IOException | LinkageError error) {
            Log.e("SacredHost", "Server startup failed", error);
            main.post(() -> end(labels.getString(R.string.server_start_error) + AppLanguage.message(labels, error)));
        }
    }

    private static void writeConfig(File profile, int difficulty) throws IOException {
        AtomicFile file = new AtomicFile(new File(profile, "Gameserver.cfg"));
        String settings = "NETWORK_INTERNET : 0\r\n"
            + "NETWORK_NOCONFIRMATION : 1\r\n"
            + "NETWORK_PLAYERDATA : 1\r\n"
            + "NETWORK_PORT_LISTEN : 2005\r\n"
            + "NETWORK_PORT_TCP : " + PORT + "\r\n"
            + "NETWORK_PRECONFIG_LEVEL : " + difficulty + "\r\n"
            + "NETWORK_PRECONFIG_MAXPLAYERS : 4\r\n"
            + "NETWORK_PRECONFIG_MODE : 4\r\n"
            + "NETWORK_SESSION : Sacred Android\r\n";
        FileOutputStream output = file.startWrite();
        try {
            output.write(settings.getBytes(StandardCharsets.US_ASCII));
            file.finishWrite(output);
        } catch (IOException error) {
            file.failWrite(output);
            throw error;
        }
    }

    private void checkPort() {
        if (loaded && serverPort() == PORT) {
            getSystemService(NotificationManager.class).notify(29, notification(labels.getString(R.string.host_port_open, PORT)));
            if (receiver != null) {
                Bundle data = new Bundle();
                data.putInt(PrivateGame.DIFFICULTY, difficulty);
                receiver.send(READY, data);
            }
        } else if (SystemClock.elapsedRealtime() < startupDeadline) {
            main.postDelayed(this::checkPort, 500);
        } else {
            end(labels.getString(R.string.host_timeout));
        }
    }

    private Notification notification(String description) {
        Intent launch = new Intent(this, ImportActivity.class);
        Intent stop = new Intent(this, HostService.class).setAction(STOP);
        int flags = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
        return new Notification.Builder(this, CHANNEL).setSmallIcon(android.R.drawable.ic_menu_share)
            .setContentTitle(labels.getString(R.string.host_notification)).setContentText(description).setOngoing(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, launch, flags))
            .addAction(new Notification.Action.Builder(null, labels.getString(R.string.stop_game),
                PendingIntent.getService(this, 1, stop, flags)).build()).build();
    }

    private void end(String message) {
        if (receiver != null) {
            Bundle data = new Bundle();
            data.putString(ERROR, message);
            receiver.send(ENDED, data);
        }
        stopSelf();
    }

    @Override
    public void onDestroy() {
        main.removeCallbacksAndMessages(null);
        stopForeground(STOP_FOREGROUND_REMOVE);
        super.onDestroy();
        // The guest owns worker threads and sockets inside this dedicated Android process.
        Process.killProcess(Process.myPid());
    }
}
