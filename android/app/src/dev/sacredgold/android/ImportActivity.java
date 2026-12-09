package dev.sacredgold.android;

import android.app.Activity;
import android.app.ActivityManager;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.graphics.drawable.GradientDrawable;
import android.net.ConnectivityManager;
import android.net.LinkAddress;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PersistableBundle;
import android.os.ResultReceiver;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.Toast;
import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.text.NumberFormat;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

public final class ImportActivity extends Activity {
    private static final int PICK_DATA = 1;
    private static final int PICK_SERVER = 2;
    private static final int PICK_TEXTURE_PACK = 3;
    private static final int PICK_GAME_FOLDER = 4;
    private static final int PICK_GAME_MODULES = 5;
    private static final int PICK_UNDERWORLD_HEROES = 6;
    private static final int PICK_GAME_LANGUAGE = 81;
    private static final long MAX_DATA_BYTES = 4L * 1024 * 1024 * 1024;
    private static final String SECTION = "settings_section";
    private static final String SETTINGS_DETAIL = "settings_detail";
    private static boolean hostReady;
    private static int activeHostDifficulty;
    private static String hostVoiceKey;
    private TextView status;
    private LinearLayout preparationProgress;
    private ProgressBar preparationBar;
    private TextView preparationPercentage;
    private boolean preparingLocally;
    private int preparationPercent = -1;
    private Button action;
    private Button join;
    private Button host;
    private SacredArt art = SacredArt.fallback();
    private SacredMenu menu;
    private volatile Context localized;
    private LauncherSettings.Section section;
    private ScrollView settingsScroll;
    private boolean settingsDetail;
    private boolean importingGame, importingServer, startingHost, importingTextures;
    private boolean importingModules, importingHeroes;
    private boolean importingLanguage;
    private GoogleDriveController drive;
    private AlertDialog joinDialog;

    @Override
    public void onCreate(Bundle state) {
        super.onCreate(state);
        localized = AppLanguage.context(this);
        drive = new GoogleDriveController(this);
        int saved = state == null ? -1 : state.getInt(SECTION, -1);
        if (saved >= 0 && saved < LauncherSettings.Section.values().length) {
            showSettings(LauncherSettings.Section.values()[saved], state.getBoolean(SETTINGS_DETAIL));
        } else {
            showHome();
        }
        loadArt();
        if (state == null) openInvitation(getIntent());
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        openInvitation(intent);
    }

    private void openInvitation(Intent intent) {
        if (!Intent.ACTION_VIEW.equals(intent.getAction())) return;
        GameInvitation invite = GameInvitation.parse(intent.getDataString());
        if (invite == null) {
            Toast.makeText(this, text(R.string.invite_invalid), Toast.LENGTH_LONG).show();
            return;
        }
        if (section != null) showHome();
        if (!join.isEnabled()) {
            Toast.makeText(this, text(R.string.invite_game_required), Toast.LENGTH_LONG).show();
            return;
        }
        askServer(invite);
    }

    String text(int id, Object... args) {
        Context labels = localized;
        return args.length == 0 ? labels.getString(id) : labels.getString(id, args);
    }

    GoogleDriveController drive() { return drive; }

    void refreshDriveSettings() {
        if (section != LauncherSettings.Section.GAMEPLAY) return;
        int offset = settingsScroll == null ? 0 : settingsScroll.getScrollY();
        showSettings(section, settingsDetail);
        ScrollView current = settingsScroll;
        current.post(() -> current.scrollTo(0, offset));
    }

    void changeLanguage(String option) {
        if (option.equals(AppLanguage.selection(this))) {
            return;
        }
        AppLanguage.setSelection(this, option);
        localized = AppLanguage.context(this);
        showSettings(LauncherSettings.Section.LANGUAGE);
    }

    void changeGameLanguage(int option) {
        if (importingLanguage) return;
        try {
            GameLanguage.set(this, option);
        } catch (IOException error) {
            Toast.makeText(this, AppLanguage.message(localized, error), Toast.LENGTH_LONG).show();
        }
        showSettings(LauncherSettings.Section.LANGUAGE);
    }

    void chooseGameLanguageFile() {
        if (importingLanguage) return;
        new AlertDialog.Builder(this).setTitle(text(R.string.game_language_import))
            .setItems(java.util.Arrays.copyOfRange(GameLanguage.NAMES, 1, GameLanguage.NAMES.length), (dialog, row) -> {
                Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                picker.addCategory(Intent.CATEGORY_OPENABLE);
                picker.setType("*/*");
                startActivityForResult(picker, PICK_GAME_LANGUAGE + row);
            }).show();
    }

    private void importGameLanguage(Uri source, int index) {
        importingLanguage = true;
        new Thread(() -> {
            String message;
            try (InputStream input = getContentResolver().openInputStream(source)) {
                if (input == null) throw new AppLanguage.LocalizedError(R.string.selected_file_open_error);
                GameLanguage.importTable(this, index, input);
                GameLanguage.set(this, index);
                message = text(R.string.game_language_imported);
            } catch (IOException | SecurityException error) {
                message = AppLanguage.message(localized, error);
            }
            String result = message;
            runOnUiThread(() -> {
                importingLanguage = false;
                if (isFinishing() || isDestroyed()) return;
                Toast.makeText(this, result, Toast.LENGTH_LONG).show();
                if (section == LauncherSettings.Section.LANGUAGE) showSettings(section);
            });
        }, "sacred-game-language-import").start();
    }

    private void loadArt() {
        File game = new File(getFilesDir(), "game");
        if (!new File(game, "Sacred.exe").isFile()) {
            return;
        }
        new Thread(() -> {
            SacredArt imported = SacredArt.load(game);
            runOnUiThread(() -> {
                if (!isDestroyed()) {
                    art = imported;
                    menu.setArt(art);
                }
            });
        }, "sacred-launcher-art").start();
    }

    void showHome() {
        section = null;
        settingsDetail = false;
        menu = new SacredMenu(this, art);
        menu.styleWindow();
        SacredMenu.Page page = menu.new Page();
        page.content.addView(cover(), menu.full(0));
        action = menu.action(text(R.string.play), SacredArt.Icon.PLAY, true, null);
        page.content.addView(action, menu.full(12));
        page.content.addView(menu.title(text(R.string.multiplayer), 25), menu.full(16));
        join = menu.action(text(R.string.join_address), SacredArt.Icon.JOIN, false, this::askServer);
        host = null;
        if (HostService.available(this)) {
            host = menu.action(text(R.string.host_game), SacredArt.Icon.HOST, false, this::askToHost);
            menu.pair(page.content, host, join, 7);
        } else {
            page.content.addView(join, menu.full(7));
        }
        page.content.addView(menu.title(text(R.string.settings), 25), menu.full(16));
        LauncherSettings.Section[] options = LauncherSettings.Section.values();
        for (int i = 0; i < options.length; i += 2) {
            menu.pair(page.content, setting(options[i]), i + 1 < options.length ? setting(options[i + 1]) : null, 8);
        }
        setContentView(page.scroll);
        showReadyState();
    }

    private FrameLayout cover() {
        FrameLayout cover = new FrameLayout(this);
        GradientDrawable shade = new GradientDrawable(GradientDrawable.Orientation.TL_BR,
            new int[] {0xff293a2c, 0xff172822, 0xff111c1a});
        shade.setCornerRadius(menu.dp(22));
        shade.setStroke(menu.dp(1), 0xff5d6750);
        cover.setBackground(shade);
        cover.setClipToOutline(true);

        ImageView rune = menu.image(SacredArt.Icon.RUNE);
        rune.setAlpha(0.24f);
        FrameLayout.LayoutParams runePlacement = new FrameLayout.LayoutParams(menu.dp(180), menu.dp(180),
            Gravity.END | Gravity.CENTER_VERTICAL);
        runePlacement.setMarginEnd(-menu.dp(35));
        cover.addView(rune, runePlacement);

        LinearLayout words = menu.column();
        words.setPadding(menu.dp(19), menu.dp(25), menu.dp(16), menu.dp(22));
        ImageView crest = menu.image(SacredArt.Icon.EMBLEM);
        LinearLayout.LayoutParams crestPlacement = new LinearLayout.LayoutParams(menu.dp(44), menu.dp(44));
        words.addView(crest, crestPlacement);
        TextView title = menu.title(text(R.string.app_name), 43);
        title.setShadowLayer(menu.dp(3), 0f, menu.dp(1), 0xaa000000);
        words.addView(title, menu.full(5));
        status = menu.text("", 14, SacredMenu.MUTED);
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        words.addView(status, menu.full(6));

        preparationProgress = menu.column();
        preparationBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        preparationBar.setMax(100);
        ColorStateList gold = ColorStateList.valueOf(SacredMenu.GOLD);
        preparationBar.setProgressTintList(gold);
        preparationBar.setIndeterminateTintList(gold);
        preparationBar.setProgressBackgroundTintList(ColorStateList.valueOf(0xff48594b));
        preparationBar.setContentDescription(text(R.string.module_prepare));
        preparationProgress.addView(preparationBar, new LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, menu.dp(10)));
        preparationPercentage = menu.text("", 14, SacredMenu.GOLD);
        preparationPercentage.setGravity(Gravity.END);
        preparationProgress.addView(preparationPercentage, menu.full(2));
        words.addView(preparationProgress, menu.full(8));
        showPreparationProgress();
        cover.addView(words, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT));
        return cover;
    }

    private void showPreparationProgress() {
        preparationProgress.setVisibility(preparingLocally ? View.VISIBLE : View.GONE);
        if (!preparingLocally) return;

        boolean counting = preparationPercent >= 0;
        preparationBar.setIndeterminate(!counting);
        preparationPercentage.setVisibility(counting ? View.VISIBLE : View.GONE);
        if (counting) {
            preparationBar.setProgress(preparationPercent, true);
            NumberFormat format = NumberFormat.getPercentInstance(
                localized.getResources().getConfiguration().getLocales().get(0));
            preparationPercentage.setText(format.format(preparationPercent / 100.0));
        }
    }

    private Button setting(LauncherSettings.Section category) {
        return menu.action(text(category.label), category.symbol, false, () -> showSettings(category));
    }

    void showSettings(LauncherSettings.Section category) {
        showSettings(category, false);
    }

    void showSettings(LauncherSettings.Section category, boolean detail) {
        section = category;
        settingsDetail = detail;
        menu = new SacredMenu(this, art);
        menu.styleWindow();
        settingsScroll = new LauncherSettings(this, menu).screen(category, detail);
        setContentView(settingsScroll);
    }

    @Override public void onBackPressed() {
        if (settingsDetail) {
            showSettings(section);
        } else if (section != null) {
            showHome();
        } else {
            super.onBackPressed();
        }
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        if (section != null) {
            state.putInt(SECTION, section.ordinal());
            state.putBoolean(SETTINGS_DETAIL, settingsDetail);
        }
        super.onSaveInstanceState(state);
    }

    private void showReadyState() {
        if (section != null) {
            return;
        }
        join.setEnabled(false);
        if (host != null) {
            host.setEnabled(false);
        }
        ActivityManager manager = getSystemService(ActivityManager.class);
        if (manager == null || manager.getDeviceConfigurationInfo().reqGlEsVersion < 0x00030002) {
            status.setText(text(R.string.opengl_required));
            action.setEnabled(false);
        } else if (new File(getFilesDir(), "game/Sacred.exe").isFile()) {
            if (BuildMode.EXTERNAL_MODULES && (importingModules ||
                    !OnDevicePreparation.ready(this, LocalGameModules.CLIENT))) {
                boolean automatic = !BuildMode.PREPARER_ID.isEmpty();
                status.setText(text(importingModules
                    ? (automatic ? R.string.module_preparing : R.string.game_importing)
                    : (automatic ? R.string.module_prepare : R.string.module_import_prompt)));
                action.setText(text(automatic ? R.string.module_prepare : R.string.module_choose));
                menu.setButtonIcon(action, SacredArt.Icon.IMPORT);
                action.setEnabled(!importingModules);
                action.setOnClickListener(view -> {
                    if (automatic) prepareModules(false);
                    else chooseModules();
                });
                return;
            }
            forgetStoppedHost();
            status.setText(startingHost ? text(R.string.host_starting) : hostReady ? text(R.string.host_port_open, HostService.PORT) : text(R.string.game_ready));
            action.setText(text(R.string.play));
            menu.setButtonIcon(action, SacredArt.Icon.PLAY);
            action.setEnabled(true);
            action.setOnClickListener(view -> play(new Intent(this, GameActivity.class)));
            join.setEnabled(true);
            if (host != null) {
                host.setText(text(R.string.host_game));
                host.setEnabled(!importingServer && !startingHost);
            }
        } else {
            status.setText(importingGame ? text(R.string.game_importing)
                : text(R.string.game_import_prompt));
            action.setText(text(R.string.choose_game_data));
            menu.setButtonIcon(action, SacredArt.Icon.IMPORT);
            action.setEnabled(!importingGame);
            action.setOnClickListener(view -> chooseGameData());
        }
    }

    private void chooseGameData() {
        AlertDialog window = new AlertDialog.Builder(this).setTitle(text(R.string.choose_game_data))
            .setMessage(text(R.string.game_source_help))
            .setNegativeButton(text(R.string.cancel), null)
            .setNeutralButton(text(R.string.choose_game_zip), (dialog, button) -> openZip(PICK_DATA))
            .setPositiveButton(text(R.string.choose_game_folder), (dialog, button) -> {
                Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
                picker.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                startActivityForResult(picker, PICK_GAME_FOLDER);
            }).show();
        menu.styleDialog(window);
    }

    private void chooseModules() {
        AlertDialog window = new AlertDialog.Builder(this).setTitle(text(R.string.module_choose))
            .setMessage(text(R.string.module_import_help))
            .setNegativeButton(text(R.string.cancel), null)
            .setPositiveButton(text(R.string.choose_file), (dialog, button) -> openZip(PICK_GAME_MODULES))
            .show();
        menu.styleDialog(window);
    }

    boolean canReplaceModules() {
        return BuildMode.EXTERNAL_MODULES && BuildMode.PREPARER_ID.isEmpty() && new File(getFilesDir(), "game/Sacred.exe").isFile();
    }

    void replaceModules() {
        showHome();
        if (!importingModules) chooseModules();
    }

    private void openZip(int request) {
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        picker.addCategory(Intent.CATEGORY_OPENABLE);
        picker.setType("*/*");
        startActivityForResult(picker, request);
    }

    private void askToHost() {
        if (BuildMode.EXTERNAL_MODULES && BuildMode.PREPARER_ID.isEmpty() &&
                !LocalGameModules.file(this, LocalGameModules.SERVER).isFile()) {
            chooseModules();
            return;
        }
        if (!new File(getFilesDir(), "game/" + HostService.EXECUTABLE).isFile()) {
            Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            picker.addCategory(Intent.CATEGORY_OPENABLE);
            picker.setType("*/*");
            AlertDialog dialog = new AlertDialog.Builder(this).setTitle(text(R.string.server_import_title))
                .setMessage(text(R.string.server_import_prompt))
                .setNegativeButton(text(R.string.cancel), null)
                .setPositiveButton(text(R.string.choose_file), (window, button) -> startActivityForResult(picker, PICK_SERVER))
                .show();
            menu.styleDialog(dialog);
            return;
        }

        if (!BuildMode.PREPARER_ID.isEmpty() && !OnDevicePreparation.ready(this, LocalGameModules.SERVER)) {
            prepareModules(true);
            return;
        }

        Spinner difficulty = difficulties(AppSettings.hostDifficulty(this));
        LinearLayout form = menu.column();
        form.setPadding(menu.dp(22), menu.dp(4), menu.dp(22), menu.dp(10));
        form.addView(difficulty, menu.full(0));
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle(text(R.string.game_difficulty))
            .setView(form)
            .setNeutralButton(text(R.string.stop_server), (window, button) -> {
                stopService(new Intent(this, HostService.class));
                clearHostVoiceKey();
                showReadyState();
            })
            .setNegativeButton(text(R.string.cancel), null)
            .setPositiveButton(text(R.string.host_game), (window, button) -> startHost(difficulty.getSelectedItemPosition()))
            .show();
        menu.styleDialog(dialog);
    }

    private void startHost(int difficulty) {
        forgetStoppedHost();
        AppSettings.setHostDifficulty(this, difficulty);
        startingHost = true;
        host.setEnabled(false);
        status.setText(text(R.string.host_starting));
        ResultReceiver result = new ResultReceiver(new Handler(Looper.getMainLooper())) {
            @Override
            protected void onReceiveResult(int code, Bundle data) {
                if (isFinishing() || isDestroyed()) {
                    return;
                }

                startingHost = false;
                if (code == HostService.READY) {
                    hostReady = true;
                    activeHostDifficulty = data.getInt(PrivateGame.DIFFICULTY, difficulty);
                    showReadyState();
                    Intent game = new Intent(ImportActivity.this, GameActivity.class)
                        .putExtra(PrivateGame.HOST, "127.0.0.1")
                        .putExtra(PrivateGame.PORT, HostService.PORT)
                        .putExtra(PrivateGame.DIFFICULTY, activeHostDifficulty)
                        .putExtra(VoiceSettings.HOST_EXTRA, true)
                        .putExtra(VoiceSettings.KEY_EXTRA, activeHostVoiceKey());
                    showHostedGame(game);
                } else if (code == HostService.ENDED) {
                    clearHostVoiceKey();
                    showReadyState();
                    status.setText(data.getString(HostService.ERROR));
                }
            }
        };
        startForegroundService(new Intent(this, HostService.class).putExtra(HostService.RECEIVER, result)
            .putExtra(AppLanguage.EXTRA, AppLanguage.resolved(this))
            .putExtra(PrivateGame.DIFFICULTY, difficulty));
    }

    void addOnlineInvitation(LinearLayout parent, SacredMenu style) {
        forgetStoppedHost();
        if (!hostReady) return;
        style.rule(parent, 11);
        addInvitationActions(parent, style, activeHostVoiceKey());
    }

    private String activeHostVoiceKey() {
        if (!hostReady || VoiceSettings.mode(this) == VoiceSettings.OFF) {
            return null;
        }
        if (hostVoiceKey == null) {
            hostVoiceKey = VoiceSettings.newKey();
        }
        return hostVoiceKey;
    }

    private static void clearHostVoiceKey() {
        hostReady = false;
        hostVoiceKey = null;
    }

    @SuppressWarnings("deprecation") // Android still lists services in this app's own processes.
    private void forgetStoppedHost() {
        if (!hostReady) {
            return;
        }
        ActivityManager manager = getSystemService(ActivityManager.class);
        if (manager != null) {
            for (ActivityManager.RunningServiceInfo running : manager.getRunningServices(Integer.MAX_VALUE)) {
                if (HostService.class.getName().equals(running.service.getClassName())) {
                    return;
                }
            }
        }
        clearHostVoiceKey();
    }

    private void showHostedGame(Intent game) {
        LinearLayout form = menu.column();
        form.setPadding(menu.dp(22), menu.dp(4), menu.dp(22), menu.dp(10));
        addInvitationActions(form, menu, game.getStringExtra(VoiceSettings.KEY_EXTRA));
        AlertDialog window = new AlertDialog.Builder(this).setTitle(text(R.string.game_hosted)).setView(form)
            .setNegativeButton(text(R.string.close), null)
            .setPositiveButton(text(R.string.enter), (dialog, button) -> play(game)).show();
        menu.styleDialog(window);
    }

    private void addInvitationActions(LinearLayout parent, SacredMenu style, String key) {
        InetAddress vpn = VoiceSettings.vpnAddress(this);
        String address = vpn == null ? hostAddress() : vpn.getHostAddress();
        GameInvitation invite = GameInvitation.parse(new GameInvitation(address, HostService.PORT, activeHostDifficulty, key).code());
        if (invite == null) {
            parent.addView(style.text(text(R.string.invite_no_address), 14, SacredMenu.TEXT), style.full(0));
            if (key != null) {
                parent.addView(style.action(text(R.string.copy_code), SacredArt.Icon.VOICE,
                    false, () -> copyInvitation(key, true)), style.full(8));
            }
            return;
        }
        String network = text(vpn == null ? R.string.invite_local : R.string.invite_tailscale);
        String details = text(R.string.friend_address, address + ":" + invite.port) + "\n"
            + text(R.string.server_difficulty) + " · " + difficultiesText()[invite.difficulty];
        parent.addView(style.text(details + "\n" + network, 14, SacredMenu.TEXT), style.full(0));
        String message = text(R.string.invite_label) + "\n" + details + "\n" + network + "\n"
            + text(R.string.invite_recipient) + "\n\n" + invite.code();
        parent.addView(style.action(text(R.string.share_invite), SacredArt.Icon.JOIN, true, () -> {
            Intent share = new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, invite.card());
            startActivity(Intent.createChooser(share, text(R.string.share_invite)));
        }), style.full(8));
        parent.addView(style.action(text(R.string.copy_invite), SacredArt.Icon.JOIN,
            false, () -> copyInvitation(message, invite.voiceKey != null)), style.full(8));
    }

    private void copyInvitation(String value, boolean sensitive) {
        ClipData clip = ClipData.newPlainText(text(R.string.invite_label), value);
        if (sensitive) {
            PersistableBundle extras = new PersistableBundle();
            extras.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true);
            clip.getDescription().setExtras(extras);
        }
        getSystemService(ClipboardManager.class).setPrimaryClip(clip);
    }

    @SuppressWarnings("deprecation") // Prefer LAN even when mobile data is the default network.
    private String hostAddress() {
        ConnectivityManager manager = getSystemService(ConnectivityManager.class);
        if (manager == null) return "";
        for (Network network : manager.getAllNetworks()) {
            NetworkCapabilities capabilities = manager.getNetworkCapabilities(network);
            LinkProperties properties = manager.getLinkProperties(network);
            if (capabilities == null || properties == null ||
                (!capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                 !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))) continue;
            for (LinkAddress link : properties.getLinkAddresses()) {
                if (link.getAddress() instanceof Inet4Address && !link.getAddress().isLoopbackAddress()) {
                    return link.getAddress().getHostAddress();
                }
            }
        }
        return "";
    }

    private void askServer() {
        askServer(null);
    }

    private void askServer(GameInvitation invite) {
        if (joinDialog != null) joinDialog.dismiss();
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        int padding = Math.round(24 * getResources().getDisplayMetrics().density);
        form.setPadding(padding, 0, padding, 0);
        TextView hint = new TextView(this);
        hint.setText(text(R.string.game_join_hint));
        form.addView(hint);

        EditText host = new EditText(this);
        host.setHint(text(R.string.server_address_hint));
        host.setText(invite == null ? AppSettings.server(this) : invite.host);
        host.setSingleLine(true);
        host.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        form.addView(host);
        EditText port = new EditText(this);
        port.setHint(text(R.string.tcp_port));
        port.setText(Integer.toString(invite == null ? AppSettings.port(this) : invite.port));
        port.setInputType(InputType.TYPE_CLASS_NUMBER);
        form.addView(port);

        EditText voiceKey = new EditText(this);
        voiceKey.setHint(text(R.string.voice_code_hint));
        voiceKey.setSingleLine(true);
        voiceKey.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        voiceKey.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        if (invite != null) voiceKey.setText(invite.voiceKey);
        form.addView(voiceKey);
        if (VoiceSettings.mode(this) == VoiceSettings.OFF) {
            TextView voiceHint = new TextView(this);
            voiceHint.setText(text(R.string.voice_enable_hint));
            form.addView(voiceHint);
        }

        TextView difficultyLabel = new TextView(this);
        difficultyLabel.setText(text(R.string.server_difficulty));
        form.addView(difficultyLabel);
        Spinner difficulty = difficulties(invite == null ? AppSettings.guestDifficulty(this) : invite.difficulty);
        form.addView(difficulty);
        form.addView(menu.action(text(R.string.paste_invite), SacredArt.Icon.JOIN, false, () -> {
            ClipData clip = getSystemService(ClipboardManager.class).getPrimaryClip();
            CharSequence contents = clip == null || clip.getItemCount() == 0 ? null : clip.getItemAt(0).getText();
            GameInvitation pasted = GameInvitation.parse(contents == null ? null : contents.toString());
            if (pasted == null) {
                Toast.makeText(this, text(R.string.invite_invalid), Toast.LENGTH_LONG).show();
                return;
            }
            host.setText(pasted.host);
            port.setText(Integer.toString(pasted.port));
            voiceKey.setText(pasted.voiceKey);
            difficulty.setSelection(pasted.difficulty);
        }), menu.full(8));

        ScrollView scroll = new ScrollView(this);
        scroll.addView(form);
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle(text(R.string.join_game))
            .setView(scroll).setNegativeButton(text(R.string.cancel), null).setPositiveButton(text(R.string.open_game), null).create();
        joinDialog = dialog;
        dialog.setOnDismissListener(window -> { if (joinDialog == dialog) joinDialog = null; });
        dialog.show();
        menu.styleDialog(dialog);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(view -> {
            AppSettings.Endpoint endpoint;
            try {
                endpoint = AppSettings.endpoint(host.getText().toString(), port.getText().toString(), false);
            } catch (AppSettings.InvalidEndpoint invalid) {
                (invalid.address ? host : port).setError(text(invalid.address ? R.string.invalid_address : R.string.invalid_port));
                return;
            }
            String key = voiceKey.getText().toString().trim();
            if (!key.isEmpty() && VoiceSettings.parseKey(key) == null) {
                voiceKey.setError(text(R.string.voice_code_invalid));
                return;
            }

            int selected = difficulty.getSelectedItemPosition();
            AppSettings.rememberServer(this, endpoint, selected);
            Intent game = new Intent(this, GameActivity.class).putExtra(PrivateGame.HOST, endpoint.server)
                .putExtra(PrivateGame.PORT, endpoint.port).putExtra(PrivateGame.DIFFICULTY, selected);
            if (!key.isEmpty()) {
                game.putExtra(VoiceSettings.KEY_EXTRA, key);
            }
            dialog.dismiss();
            play(game);
        });
    }

    Spinner difficulties(int selected) {
        Spinner spinner = new Spinner(this);
        ArrayAdapter<String> adapter = new ArrayAdapter<>(this,
            android.R.layout.simple_spinner_item, difficultiesText());
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        spinner.setAdapter(adapter);
        spinner.setSelection(selected);
        spinner.setMinimumHeight(menu.dp(45));
        return spinner;
    }

    private String[] difficultiesText() {
        int[] labels = AppSettings.DIFFICULTY_LABELS;
        String[] result = new String[labels.length];
        for (int i = 0; i < labels.length; i++) {
            result[i] = text(labels[i]);
        }
        return result;
    }

    private void play(Intent game) {
        if (importingHeroes || importingLanguage) return;
        if (importingTextures) {
            Toast.makeText(this, text(R.string.wait_for_textures), Toast.LENGTH_SHORT).show();
            return;
        }
        try {
            prepareProfile(this, new File(getFilesDir(), "profile"));
            GameLanguage.restoreIfMissing(this);
            drive.beforeGame(() -> startActivityForResult(game, GoogleDriveController.GAME));
        } catch (IOException error) {
            status.setText(text(R.string.profile_prepare_error) + AppLanguage.message(localized, error));
        }
    }

    static void prepareProfile(Context context, File profile) throws IOException {
        ProfileSave.prepare(profile);
        File settings = new File(profile, "Settings.cfg");
        if (!settings.isFile()) {
            try (InputStream defaults = context.getAssets().open("Settings.cfg")) {
                try {
                    Files.copy(defaults, settings.toPath());
                } catch (FileAlreadyExistsException error) {
                    if (!settings.isFile()) {
                        throw error;
                    }
                }
            }
        }
    }

    void chooseUnderworldHeroes() {
        if (importingHeroes) return;
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        picker.addCategory(Intent.CATEGORY_OPENABLE);
        picker.setType("*/*");
        picker.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        startActivityForResult(picker, PICK_UNDERWORLD_HEROES);
    }

    private void importHeroes(Intent selection) {
        java.util.ArrayList<Uri> files = new java.util.ArrayList<>();
        ClipData picked = selection.getClipData();
        if (picked == null) {
            if (selection.getData() != null) files.add(selection.getData());
        } else {
            for (int i = 0; i < picked.getItemCount(); ++i) {
                Uri uri = picked.getItemAt(i).getUri();
                if (uri != null) files.add(uri);
            }
        }
        if (files.isEmpty() || importingHeroes) return;

        importingHeroes = true;
        new Thread(() -> {
            String message;
            try {
                int count = UnderworldHeroes.importFiles(getApplicationContext(), files);
                message = text(R.string.underworld_heroes_imported, count);
            } catch (IOException | SecurityException error) {
                android.util.Log.w("SacredNative", "Could not import an Underworld hero", error);
                message = text(R.string.underworld_heroes_error);
            }
            String result = message;
            runOnUiThread(() -> {
                importingHeroes = false;
                if (!isDestroyed()) Toast.makeText(this, result, Toast.LENGTH_LONG).show();
            });
        }, "sacred-hero-import").start();
    }

    boolean importingTexturePack() {
        return importingTextures;
    }

    void chooseTexturePack() {
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        picker.addCategory(Intent.CATEGORY_OPENABLE);
        picker.setType("*/*");
        picker.putExtra(Intent.EXTRA_MIME_TYPES, new String[] {"application/zip", "application/x-zip-compressed"});
        startActivityForResult(picker, PICK_TEXTURE_PACK);
    }

    private void importTextures(Uri source) {
        importingTextures = true;
        if (section == LauncherSettings.Section.DISPLAY) {
            showSettings(section);
        }
        new Thread(() -> {
            String message;
            try {
                AndroidTexturePack.install(getApplicationContext(), source);
                message = text(R.string.pack_installed);
            } catch (IOException | SecurityException error) {
                message = text(R.string.pack_import_error) + AppLanguage.message(localized, error);
            }
            String result = message;
            runOnUiThread(() -> {
                importingTextures = false;
                if (!isDestroyed()) {
                    if (section == LauncherSettings.Section.DISPLAY) {
                        showSettings(section);
                    }
                    Toast.makeText(this, result, Toast.LENGTH_LONG).show();
                }
            });
        }, "sacred-texture-import").start();
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent result) {
        super.onActivityResult(requestCode, resultCode, result);
        if (requestCode == GoogleDriveController.AUTH) {
            drive.onAuthorizationResult(resultCode, result);
            return;
        }
        if (requestCode == GoogleDriveController.GAME) {
            drive.afterGame();
            return;
        }
        if (requestCode == GoogleDriveController.EXPORT) {
            if (resultCode == RESULT_OK && result != null && result.getData() != null) drive.export(result.getData());
            return;
        }
        if (requestCode == PICK_UNDERWORLD_HEROES) {
            if (resultCode == RESULT_OK && result != null) importHeroes(result);
            return;
        }
        if (requestCode == PICK_TEXTURE_PACK && resultCode == RESULT_OK && result != null && result.getData() != null) {
            importTextures(result.getData());
            return;
        }
        if (requestCode == PICK_SERVER && resultCode == RESULT_OK && result != null && result.getData() != null) {
            importServer(result.getData());
            return;
        }
        if (resultCode != RESULT_OK || result == null || result.getData() == null) {
            return;
        }
        if (requestCode >= PICK_GAME_LANGUAGE && requestCode < PICK_GAME_LANGUAGE + GameLanguage.NAMES.length - 1) {
            importGameLanguage(result.getData(), requestCode - PICK_GAME_LANGUAGE + 1);
            return;
        }
        if (requestCode == PICK_GAME_MODULES && BuildMode.EXTERNAL_MODULES) {
            importModules(result.getData());
            return;
        }
        if (requestCode != PICK_DATA && requestCode != PICK_GAME_FOLDER) {
            return;
        }

        importingGame = true;
        action.setEnabled(false);
        status.setText(text(R.string.game_importing));
        Uri archive = result.getData();
        new Thread(() -> {
            try {
                importGameData(archive, requestCode == PICK_GAME_FOLDER);
                runOnUiThread(() -> {
                    importingGame = false;
                    showReadyState();
                    loadArt();
                    if (!BuildMode.PREPARER_ID.isEmpty()) prepareModules(false);
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    importingGame = false;
                    showReadyState();
                    status.setText(text(R.string.game_import_error) + AppLanguage.message(localized, error));
                });
            }
        }, "sacred-import").start();
    }

    private void importModules(Uri source) {
        importingModules = true;
        showReadyState();
        new Thread(() -> {
            String error = null;
            try {
                LocalGameModules.install(getApplicationContext(), source);
            } catch (IOException | SecurityException invalid) {
                error = text(R.string.module_import_error) + AppLanguage.message(localized, invalid);
            }
            String result = error;
            runOnUiThread(() -> {
                importingModules = false;
                if (isDestroyed()) return;
                showReadyState();
                if (result != null && section == null) status.setText(result);
            });
        }, "sacred-module-import").start();
    }

    private void importServer(Uri source) {
        importingServer = true;
        host.setEnabled(false);
        new Thread(() -> {
            File game = new File(getFilesDir(), "game");
            File staging = null;
            try {
                staging = File.createTempFile("server-import", ".tmp", game);
                try (InputStream input = getContentResolver().openInputStream(source);
                     FileOutputStream output = new FileOutputStream(staging)) {
                    if (input == null) {
                        throw new AppLanguage.LocalizedError(R.string.file_open_error);
                    }
                    byte[] buffer = new byte[32 * 1024];
                    int count;
                    int total = 0;
                    while ((count = input.read(buffer)) != -1) {
                        total += count;
                        if (total > 2 * 1024 * 1024) {
                            throw new AppLanguage.LocalizedError(R.string.choose_sacred_server);
                        }
                        output.write(buffer, 0, count);
                    }
                }
                verify(game, staging.getName(), HostService.EXECUTABLE_HASH);
                Files.move(staging.toPath(), new File(game, HostService.EXECUTABLE).toPath());
                runOnUiThread(() -> {
                    importingServer = false;
                    showReadyState();
                    askToHost();
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    importingServer = false;
                    showReadyState();
                    status.setText(text(R.string.server_import_error) + AppLanguage.message(localized, error));
                });
            } finally {
                if (staging != null) {
                    staging.delete();
                }
            }
        }, "sacred-host-import").start();
    }

    private void prepareModules(boolean server) {
        if (importingModules) return;
        importingModules = true;
        preparingLocally = true;
        preparationPercent = -1;
        int screenFlag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON;
        boolean addedScreenFlag = (getWindow().getAttributes().flags & screenFlag) == 0;
        if (addedScreenFlag) getWindow().addFlags(screenFlag);
        showHome();
        status.setText(text(R.string.module_preparing));
        if (host != null) host.setEnabled(false);
        new Thread(() -> {
            Exception failure = null;
            try {
                OnDevicePreparation.prepare(getApplicationContext(), server, percent -> runOnUiThread(() -> {
                    if (isDestroyed()) return;
                    preparationPercent = percent;
                    if (section == null) showPreparationProgress();
                }));
            } catch (IOException | InterruptedException error) {
                failure = error;
            }
            Exception result = failure;
            runOnUiThread(() -> {
                importingModules = false;
                preparingLocally = false;
                if (isDestroyed()) return;
                if (section == null) showPreparationProgress();
                if (addedScreenFlag) getWindow().clearFlags(screenFlag);
                showReadyState();
                if (result != null) {
                    status.setText(text(R.string.game_import_error) + AppLanguage.message(localized, result));
                } else if (server) {
                    askToHost();
                }
            });
        }, "sacred-local-preparation").start();
    }

    private void importGameData(Uri source, boolean folder) throws Exception {
        File game = new File(getFilesDir(), "game");
        if (game.exists()) {
            throw new AppLanguage.LocalizedError(R.string.import_destination_error);
        }

        File staging = Files.createTempDirectory(getFilesDir().toPath(), "game-import-").toFile();
        try {
            if (folder) GameDataFolder.copy(getContentResolver(), source, staging, MAX_DATA_BYTES);
            else extractArchive(source, staging);

            verify(staging, "Sacred.exe",
                    "db9b86a44c8c1cc8c5ed9e3f427121ab8b4ed62760861e58995f10af9d971e74",
                    "531212e4a3a649c01899777982a08ee79323e2f627a79e64c58a45acdb386da8");
            verify(staging, "granny.dll", "9ac73f4aa5cc5f0096bac3bc79b299bcae0e839d08a470fc14b924142c643d68");
            verify(staging, "tincat2.dll", "f134adde22cc50052dd0abd9fcc1dcea2807f0733dee45f099e1119b644ed137");
            for (String directory : new String[] {"PAK", "World", "scripts"}) {
                if (!new File(staging, directory).isDirectory()) {
                    throw new AppLanguage.LocalizedError(R.string.missing_folder, directory);
                }
            }
            if (!new File(staging, "PAK/texture.pak").isFile()) {
                throw new AppLanguage.LocalizedError(R.string.missing_file, "PAK/texture.pak");
            }
            if (!staging.renameTo(game)) {
                throw new AppLanguage.LocalizedError(R.string.import_activate_error);
            }
        } finally {
            erase(staging);
        }
    }

    private void extractArchive(Uri archive, File staging) throws IOException {
            String prefix = staging.getCanonicalPath() + File.separator;
            long total = 0;
            int count = 0;
            byte[] buffer = new byte[128 * 1024];
            InputStream selected = getContentResolver().openInputStream(archive);
            if (selected == null) {
                throw new AppLanguage.LocalizedError(R.string.selected_file_open_error);
            }
            try (InputStream input = selected;
                 ZipInputStream zip = new ZipInputStream(new BufferedInputStream(input))) {
                ZipEntry entry;
                while ((entry = zip.getNextEntry()) != null) {
                    if (++count > 3000) {
                        throw new AppLanguage.LocalizedError(R.string.archive_entries_error);
                    }
                    File target = new File(staging, entry.getName());
                    if (!target.getCanonicalPath().startsWith(prefix)) {
                        throw new AppLanguage.LocalizedError(R.string.archive_path_error);
                    }
                    if (entry.isDirectory()) {
                        ensureDirectory(target);
                    } else {
                        ensureDirectory(target.getParentFile());
                        if (!target.createNewFile()) {
                            throw new AppLanguage.LocalizedError(R.string.archive_duplicate_error);
                        }
                        try (BufferedOutputStream output = new BufferedOutputStream(new FileOutputStream(target))) {
                            int bytes;
                            while ((bytes = zip.read(buffer)) != -1) {
                                total += bytes;
                                if (total > MAX_DATA_BYTES) {
                                    throw new AppLanguage.LocalizedError(R.string.archive_size_error);
                                }
                                output.write(buffer, 0, bytes);
                            }
                        }
                    }
                    zip.closeEntry();
                }
            }

    }

    private static void verify(File root, String name, String... accepted) throws Exception {
        File file = new File(root, name);
        if (!file.isFile()) {
            throw new AppLanguage.LocalizedError(R.string.missing_file, name);
        }
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        byte[] buffer = new byte[32 * 1024];
        try (FileInputStream input = new FileInputStream(file)) {
            int count;
            while ((count = input.read(buffer)) != -1) {
                hash.update(buffer, 0, count);
            }
        }
        StringBuilder actual = new StringBuilder();
        for (byte value : hash.digest()) {
            actual.append(Character.forDigit((value >> 4) & 15, 16));
            actual.append(Character.forDigit(value & 15, 16));
        }
        for (String expected : accepted) {
            if (expected.contentEquals(actual)) return;
        }
        throw new AppLanguage.LocalizedError(R.string.gog_file_version, name);
    }

    private static void ensureDirectory(File path) throws IOException {
        if (!path.isDirectory() && !path.mkdirs()) {
            throw new AppLanguage.LocalizedError(R.string.directory_create_error, path.getName());
        }
    }

    private static void erase(File path) throws IOException {
        if (path.isDirectory()) {
            File[] files = path.listFiles();
            if (files == null) {
                throw new AppLanguage.LocalizedError(R.string.import_folder_read_error);
            }
            for (File file : files) {
                erase(file);
            }
        }
        if (path.exists() && !path.delete()) {
            throw new AppLanguage.LocalizedError(R.string.import_cleanup_error);
        }
    }
}
