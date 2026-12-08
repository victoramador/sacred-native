package dev.sacredgold.android;

import android.app.AlertDialog;
import android.content.Context;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.SeekBar;
import android.widget.ScrollView;
import android.widget.Space;
import android.widget.Spinner;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;
import java.net.InetAddress;
import java.util.ArrayList;
import java.util.List;
import java.util.function.IntConsumer;
import java.util.function.Consumer;

final class LauncherSettings {
    enum Section {
        DISPLAY(R.string.section_display, SacredArt.Icon.DISPLAY),
        SOUND(R.string.section_sound, SacredArt.Icon.AUDIO),
        ONLINE(R.string.section_online, SacredArt.Icon.ONLINE),
        CONTROLS(R.string.section_controls, SacredArt.Icon.CONTROLS),
        GAMEPLAY(R.string.section_gameplay, SacredArt.Icon.PLAY),
        LANGUAGE(R.string.language, null);

        final int label;
        final SacredArt.Icon symbol;

        Section(int label, SacredArt.Icon symbol) {
            this.label = label;
            this.symbol = symbol;
        }
    }

    private static final ColorStateList CHOICE_TINT = new ColorStateList(
        new int[][] {{android.R.attr.state_checked}, {}}, new int[] {SacredMenu.GOLD, SacredMenu.MUTED});

    private final ImportActivity activity;
    private final SacredMenu menu;

    LauncherSettings(ImportActivity activity, SacredMenu menu) {
        this.activity = activity;
        this.menu = menu;
    }

    ScrollView screen(Section selected, boolean detail) {
        SacredMenu.Page page = menu.new Page();
        if (detail && (selected == Section.CONTROLS || selected == Section.ONLINE)) {
            Button back = menu.action(activity.text(selected.label), null, false, () -> activity.showSettings(selected));
            page.content.addView(back, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));
            if (selected == Section.CONTROLS) padEditor(page.content);
            else onlineGuide(page.content);
            return page.scroll;
        }
        Button back = menu.action(activity.text(R.string.home), null, false, activity::showHome);
        page.content.addView(back, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT));
        page.content.addView(menu.title(activity.text(R.string.settings), 32), menu.full(13));
        Section[] sections = Section.values();
        LinearLayout tabs = null;
        for (int i = 0; i < sections.length; i++) {
            if (i % 3 == 0) {
                tabs = new LinearLayout(activity);
                tabs.setBaselineAligned(false);
                page.content.addView(tabs, menu.full(i == 0 ? 10 : 5));
            } else {
                tabs.addView(new Space(activity), new LinearLayout.LayoutParams(menu.dp(5), 1));
            }
            Section section = sections[i];
            Button tab = menu.action(activity.text(section.label), null, false, () -> activity.showSettings(section));
            tab.setTextSize(13);
            tab.setGravity(Gravity.CENTER);
            tab.setPadding(menu.dp(4), menu.dp(7), menu.dp(4), menu.dp(7));
            tab.setMinHeight(menu.dp(48));
            tab.setMinimumHeight(menu.dp(48));
            tab.setSelected(section == selected);
            tabs.addView(tab, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        }
        switch (selected) {
            case DISPLAY: display(page.content); break;
            case SOUND: sound(page.content); break;
            case ONLINE: online(page.content); break;
            case CONTROLS: controls(page.content); break;
            case GAMEPLAY: gameplay(page.content); break;
            case LANGUAGE: language(page.content); break;
        }
        return page.scroll;
    }

    private void language(LinearLayout parent) {
        LinearLayout settings = menu.panel();
        parent.addView(settings, menu.full(12));
        String title = activity.text(R.string.launcher_language);
        settings.addView(menu.title(title, 24));
        String[] options = AppLanguage.OPTIONS;
        int selected = java.util.Arrays.asList(options).indexOf(AppLanguage.selection(activity));
        choice(settings, title, new String[] {activity.text(R.string.language_system), "English", "Français",
            "Deutsch", "Italiano", "Español"}, new int[] {0, 1, 2, 3, 4, 5}, selected,
            value -> activity.changeLanguage(options[value]));
        String gameTitle = activity.text(R.string.game_language);
        settings.addView(menu.title(gameTitle, 24), menu.full(16));
        java.util.List<String> labels = new java.util.ArrayList<>();
        java.util.List<Integer> values = new java.util.ArrayList<>();
        labels.add(activity.text(R.string.game_language_original));
        values.add(0);
        for (int i = 1; i < GameLanguage.NAMES.length; i++) {
            if (GameLanguage.available(activity, i)) {
                labels.add(GameLanguage.NAMES[i]);
                values.add(i);
            }
        }
        choice(settings, gameTitle, labels.toArray(new String[0]),
            values.stream().mapToInt(Integer::intValue).toArray(), GameLanguage.selected(activity),
            activity::changeGameLanguage);
        note(settings, activity.text(R.string.game_language_note));
        settings.addView(menu.action(activity.text(R.string.game_language_import), SacredArt.Icon.IMPORT,
            false, activity::chooseGameLanguageFile), menu.full(8));
    }

    private void display(LinearLayout parent) {
        LinearLayout settings = menu.panel();
        parent.addView(settings, menu.full(12));
        settings.addView(menu.title(activity.text(R.string.render_resolution), 24));
        select(settings, activity.text(R.string.render_height), new String[] {activity.text(R.string.height_default), "900p", "1080p", "1200p", "1440p",
            "1600p", "1800p", "2160p · UHD", activity.text(R.string.height_native)}, AppSettings.HEIGHTS, AppSettings.renderHeight(activity),
            value -> AppSettings.setRenderHeight(activity, value));
        select(settings, activity.text(R.string.aspect_ratio), new String[] {activity.text(R.string.aspect_auto), "16:9", "16:10", "21:9", activity.text(R.string.aspect_classic), "32:9"},
            AppSettings.ASPECTS, AppSettings.renderAspect(activity), value -> AppSettings.setRenderAspect(activity, value));
        note(settings, activity.text(R.string.render_note));
        menu.rule(settings, 13);
        settings.addView(menu.title(activity.text(R.string.game_interface), 24));
        select(settings, activity.text(R.string.hud_scale), new String[] {
            activity.text(R.string.scale_auto), activity.text(R.string.scale_original), activity.text(R.string.scale_small), activity.text(R.string.scale_large), activity.text(R.string.scale_very_large)
        }, AppSettings.UI_SCALES, AppSettings.uiScale(activity), value -> AppSettings.setUiScale(activity, value));
        note(settings, activity.text(R.string.scale_note));
        menu.rule(settings, 13);
        settings.addView(menu.title(activity.text(R.string.performance), 24));
        select(settings, activity.text(R.string.fps_limit), new String[] {activity.text(R.string.fps_default), "30 FPS", "45 FPS", "90 FPS", "120 FPS"},
            AppSettings.FRAME_LIMITS, AppSettings.frameLimit(activity), value -> AppSettings.setFrameLimit(activity, value));
        toggle(settings, activity.text(R.string.show_fps), AppSettings.showFps(activity), value -> AppSettings.setShowFps(activity, value));
        note(settings, activity.text(R.string.online_fps_note));

        LinearLayout textures = menu.panel();
        parent.addView(textures, menu.full(12));
        textures.addView(menu.title(activity.text(R.string.textures), 24));
        select(textures, activity.text(R.string.texture_scale), new String[] {activity.text(R.string.original), activity.text(R.string.enhanced_2), activity.text(R.string.enhanced_3), activity.text(R.string.enhanced_4)},
            AppSettings.TEXTURE_SCALES, AppSettings.textureScale(activity), value -> AppSettings.setTextureScale(activity, value));
        note(textures, activity.text(R.string.texture_scale_note));
        int images = AndroidTexturePack.count(activity);
        if (images > 0) {
            note(textures, activity.text(R.string.pack_details, images, AndroidTexturePack.largestSide(activity)));
            toggle(textures, activity.text(R.string.use_texture_pack), AndroidTexturePack.enabled(activity),
                value -> AndroidTexturePack.setEnabled(activity, value));
        }
        boolean importing = activity.importingTexturePack();
        Button importPack = menu.action(importing ? activity.text(R.string.importing_pack) : activity.text(R.string.import_4k_pack),
            SacredArt.Icon.IMPORT, false, activity::chooseTexturePack);
        importPack.setEnabled(!importing);
        textures.addView(importPack, menu.full(8));
        note(textures, activity.text(R.string.pack_format_note));
    }

    private void sound(LinearLayout parent) {
        LinearLayout settings = menu.panel();
        parent.addView(settings, menu.full(12));
        settings.addView(menu.title(activity.text(R.string.volumes), 24));
        slider(settings, activity.text(R.string.game_volume), 100, AppSettings.gameVolume(activity),
            value -> AppSettings.setGameVolume(activity, value));
        slider(settings, activity.text(R.string.voice_volume), 100, AppSettings.voiceVolume(activity),
            value -> AppSettings.setVoiceVolume(activity, value));
        slider(settings, activity.text(R.string.mic_gain), 200, AppSettings.micGain(activity),
            value -> AppSettings.setMicGain(activity, value));
        note(settings, activity.text(R.string.mic_zero_note));
        menu.rule(settings, 13);
        settings.addView(menu.title(activity.text(R.string.proximity_voice), 24));
        choice(settings, activity.text(R.string.proximity_voice), new String[] {activity.text(R.string.voice_off), activity.text(R.string.push_to_talk), activity.text(R.string.voice_always)},
            new int[] {VoiceSettings.OFF, VoiceSettings.PUSH_TO_TALK, VoiceSettings.ALWAYS},
            VoiceSettings.mode(activity), value -> VoiceSettings.setMode(activity, value));
        note(settings, activity.text(R.string.voice_modes_note));
    }

    private void online(LinearLayout parent) {
        LinearLayout network = menu.panel();
        parent.addView(network, menu.full(12));
        network.addView(menu.title(activity.text(R.string.private_network), 24));
        network.addView(menu.action(activity.text(R.string.online_guide), SacredArt.Icon.ONLINE, false,
            () -> activity.showSettings(Section.ONLINE, true)), menu.full(10));
        InetAddress tailscale = VoiceSettings.vpnAddress(activity);
        network.addView(menu.label(tailscale == null ? activity.text(R.string.tailscale_offline) : activity.text(R.string.tailscale_online)), menu.full(7));
        if (tailscale != null) {
            TextView address = menu.text(activity.text(R.string.phone_address, tailscale.getHostAddress()), 14, SacredMenu.MUTED);
            address.setTextIsSelectable(true);
            network.addView(address, menu.full(3));
        }
        activity.addOnlineInvitation(network, menu);

        LinearLayout defaults = menu.panel();
        parent.addView(defaults, menu.full(12));
        defaults.addView(menu.title(activity.text(R.string.join_address), 24));
        EditText server = field(defaults, activity.text(R.string.server_address_hint), AppSettings.server(activity),
            InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        EditText port = field(defaults, activity.text(R.string.tcp_port), Integer.toString(AppSettings.port(activity)), InputType.TYPE_CLASS_NUMBER);
        defaults.addView(menu.label(activity.text(R.string.guest_difficulty)), menu.full(10));
        Spinner guest = activity.difficulties(AppSettings.guestDifficulty(activity));
        defaults.addView(guest, menu.full(1));
        TextView saved = menu.text("", 13, SacredMenu.MUTED);
        saved.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        Button save = menu.action(activity.text(R.string.save_connection), null, false, () -> {
            try {
                AppSettings.Endpoint endpoint = AppSettings.endpoint(server.getText().toString(), port.getText().toString(), true);
                AppSettings.rememberServer(activity, endpoint, guest.getSelectedItemPosition());
                server.setText(endpoint.server);
                port.setText(Integer.toString(endpoint.port));
                saved.setText(activity.text(R.string.connection_saved));
            } catch (AppSettings.InvalidEndpoint invalid) {
                (invalid.address ? server : port).setError(activity.text(invalid.address ? R.string.invalid_address : R.string.invalid_port));
            }
        });
        defaults.addView(save, menu.full(8));
        defaults.addView(saved, menu.full(5));
        menu.rule(defaults, 12);
        defaults.addView(menu.label(activity.text(R.string.host_difficulty)));
        Spinner host = activity.difficulties(AppSettings.hostDifficulty(activity));
        defaults.addView(host, menu.full(1));
        host.setOnItemSelectedListener(new android.widget.AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(android.widget.AdapterView<?> list, View item, int position, long id) {
                AppSettings.setHostDifficulty(activity, position);
            }

            @Override public void onNothingSelected(android.widget.AdapterView<?> list) {}
        });
    }

    private void onlineGuide(LinearLayout parent) {
        parent.addView(menu.title(activity.text(R.string.online_guide), 30), menu.full(12));
        guideBlock(parent, R.string.online_guide_local_title, R.string.online_guide_local);
        guideBlock(parent, R.string.online_guide_remote_title, R.string.online_guide_remote);
        guideBlock(parent, R.string.online_guide_troubleshoot_title, R.string.online_guide_troubleshoot);
    }

    private void guideBlock(LinearLayout parent, int title, int body) {
        LinearLayout panel = menu.panel();
        parent.addView(panel, menu.full(12));
        panel.addView(menu.title(activity.text(title), 23), menu.full(8));
        TextView instructions = menu.text(activity.text(body), 15, SacredMenu.TEXT);
        instructions.setTextIsSelectable(true);
        panel.addView(instructions, menu.full(0));
    }

    private void controls(LinearLayout parent) {
        LinearLayout settings = menu.panel();
        parent.addView(settings, menu.full(12));
        settings.addView(menu.title(activity.text(R.string.touch_controls), 24));
        note(settings, activity.text(R.string.control_editor_note));
        settings.addView(menu.action(activity.text(R.string.customize_controls), SacredArt.Icon.CONTROLS, false,
            () -> activity.startActivity(new Intent(activity, ControlLayoutActivity.class))), menu.full(12));
        toggle(settings, activity.text(R.string.control_vibration), AppSettings.hapticControls(activity),
            value -> AppSettings.setHapticControls(activity, value));
        menu.rule(settings, 13);
        settings.addView(menu.title("Xbox / PlayStation", 24));
        profileToggle(settings, GameProfileOptions.Option.GAMEPAD);
        note(settings, activity.text(R.string.pad_sticks));
        settings.addView(menu.action(activity.text(R.string.pad_bindings), SacredArt.Icon.CONTROLS, false,
            () -> activity.showSettings(Section.CONTROLS, true)), menu.full(0));
    }

    private void padEditor(LinearLayout parent) {
        parent.addView(menu.title(activity.text(R.string.pad_bindings), 30), menu.full(10));
        LinearLayout panel = menu.panel();
        parent.addView(panel, menu.full(12));
        note(panel, activity.text(R.string.pad_bindings_hint));
        panel.addView(menu.action(activity.text(R.string.pad_reset), null, false, () -> {
            PadBindings.reset(activity);
            activity.showSettings(Section.CONTROLS, true);
        }), menu.full(8));

        for (PadBindings.Button button : PadBindings.Button.values()) {
            panel.addView(menu.label(button.label(activity)), menu.full(9));
            Button binding = menu.action(padBindingLabel(button), null, false, null);
            binding.setOnClickListener(view -> choosePadBinding(button, binding));
            panel.addView(binding, menu.full(0));
        }
    }

    private String padBindingLabel(PadBindings.Button button) {
        PadBindings.Combination combination = PadBindings.combination(activity, button);
        return combination == null ? PadBindings.selected(activity, button).label(activity)
            : combination.label(AppLanguage.context(activity));
    }

    private void choosePadBinding(PadBindings.Button button, Button row) {
        PadBindings.Action[] actions = PadBindings.Action.values();
        String[] labels = new String[actions.length + 1];
        labels[0] = activity.text(R.string.pad_combine);
        for (int i = 0; i < actions.length; i++) labels[i + 1] = actions[i].label(activity);
        PadBindings.Combination combination = PadBindings.combination(activity, button);
        int selected = combination != null ? 0 : PadBindings.selected(activity, button).ordinal() + 1;
        new AlertDialog.Builder(activity).setTitle(button.label(activity))
            .setSingleChoiceItems(labels, selected, (dialog, index) -> {
                dialog.dismiss();
                if (index == 0) {
                    choosePadCombinationAction(R.string.pad_first_action, null, combination, first ->
                        choosePadCombinationAction(R.string.touch_second_action, first, combination, second -> {
                            PadBindings.setCombination(activity, button, new PadBindings.Combination(first, second));
                            row.setText(padBindingLabel(button));
                        }));
                } else {
                    PadBindings.set(activity, button, actions[index - 1]);
                    row.setText(padBindingLabel(button));
                }
            }).setNegativeButton(android.R.string.cancel, null).show();
    }

    private void choosePadCombinationAction(int title, TouchActions.Action first, PadBindings.Combination current,
                                            Consumer<TouchActions.Action> chosen) {
        List<TouchActions.Action> choices = new ArrayList<>();
        for (TouchActions.Action action : TouchActions.ALL) {
            if (first == null ? action.canCombine() : TouchActions.compatible(first, action)) choices.add(action);
        }
        Context context = AppLanguage.context(activity);
        String[] labels = new String[choices.size()];
        for (int i = 0; i < labels.length; i++) labels[i] = choices.get(i).label(context);
        int selected = current == null ? -1 : choices.indexOf(first == null ? current.first : current.second);
        new AlertDialog.Builder(activity).setTitle(activity.text(title))
            .setSingleChoiceItems(labels, selected, (dialog, index) -> {
                dialog.dismiss();
                chosen.accept(choices.get(index));
            }).setNegativeButton(android.R.string.cancel, null).show();
    }

    private void gameplay(LinearLayout parent) {
        LinearLayout settings = menu.panel();
        parent.addView(settings, menu.full(12));
        settings.addView(menu.title(activity.text(R.string.combat), 24));
        toggle(settings, activity.text(R.string.tap_attack), AppSettings.tapAttack(activity), value -> AppSettings.setTapAttack(activity, value));
        note(settings, activity.text(R.string.tap_attack_note));
        toggle(settings, activity.text(R.string.auto_defense), AppSettings.autoDefense(activity), value -> AppSettings.setAutoDefense(activity, value));
        note(settings, activity.text(R.string.auto_defense_note));
        menu.rule(settings, 13);
        settings.addView(menu.title(activity.text(R.string.game_options), 24));
        profileToggle(settings, GameProfileOptions.Option.AUTOSAVE);
        profileToggle(settings, GameProfileOptions.Option.SHOWPOTIONS);
        profileToggle(settings, GameProfileOptions.Option.AUTO_PICKUP);
        note(settings, activity.text(R.string.loot_note));
        menu.rule(settings, 13);
        settings.addView(menu.title(activity.text(R.string.underworld_heroes), 24));
        note(settings, activity.text(R.string.underworld_heroes_note));
        settings.addView(menu.action(activity.text(R.string.underworld_heroes_import), SacredArt.Icon.IMPORT, false,
            activity::chooseUnderworldHeroes), menu.full(8));
        menu.rule(settings, 13);
        GoogleDriveController drive = activity.drive();
        settings.addView(menu.title(activity.text(R.string.drive_title), 24));
        note(settings, activity.text(R.string.drive_note));
        note(settings, drive.status());
        if (drive.linked()) {
            driveButton(settings, R.string.drive_sync, drive::sync);
            if (drive.hasConflicts()) driveButton(settings, R.string.drive_resolve, drive::chooseConflict);
            driveButton(settings, R.string.drive_disconnect, drive::disconnect);
        } else {
            driveButton(settings, R.string.drive_connect, drive::connect);
        }
        if (drive.hasRecovery()) driveButton(settings, R.string.drive_export, drive::chooseExport);
        if (activity.canReplaceModules()) {
            settings.addView(menu.action(activity.text(R.string.module_choose), SacredArt.Icon.IMPORT, false,
                activity::replaceModules), menu.full(8));
        }
    }

    private void driveButton(LinearLayout parent, int label, Runnable action) {
        View button = menu.action(activity.text(label), SacredArt.Icon.IMPORT, false, action);
        button.setEnabled(!activity.drive().busy());
        parent.addView(button, menu.full(8));
    }

    private void profileToggle(LinearLayout parent, GameProfileOptions.Option option) {
        toggle(parent, activity.text(option.label), GameProfileOptions.enabled(activity, option), value -> {
            try {
                GameProfileOptions.set(activity, option, value);
            } catch (java.io.IOException error) {
                Toast.makeText(activity, activity.text(R.string.profile_save_error), Toast.LENGTH_LONG).show();
                activity.showSettings(option == GameProfileOptions.Option.GAMEPAD ? Section.CONTROLS : Section.GAMEPLAY);
            }
        });
    }

    private void toggle(LinearLayout parent, String label, boolean checked, Consumer<Boolean> changed) {
        Switch control = new Switch(activity);
        control.setText(label);
        control.setTextColor(SacredMenu.TEXT);
        control.setMinHeight(menu.dp(48));
        control.setChecked(checked);
        control.setThumbTintList(CHOICE_TINT);
        control.setTrackTintList(ColorStateList.valueOf(SacredMenu.LINE));
        control.setOnCheckedChangeListener((button, active) -> changed.accept(active));
        parent.addView(control, menu.full(3));
    }

    private void select(LinearLayout parent, String label, String[] labels, int[] values, int value, IntConsumer changed) {
        TextView title = menu.label(label);
        parent.addView(title, menu.full(9));
        Spinner spinner = new Spinner(activity);
        spinner.setId(View.generateViewId());
        title.setLabelFor(spinner.getId());
        spinner.setMinimumHeight(menu.dp(46));
        ArrayAdapter<String> items = new ArrayAdapter<>(activity, android.R.layout.simple_spinner_item, labels);
        items.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        spinner.setAdapter(items);
        for (int position = 0; position < values.length; position++) {
            if (values[position] == value) {
                spinner.setSelection(position);
                break;
            }
        }
        spinner.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(AdapterView<?> list, View item, int position, long id) {
                changed.accept(values[position]);
            }

            @Override public void onNothingSelected(AdapterView<?> list) {}
        });
        parent.addView(spinner, menu.full(0));
    }

    private EditText field(LinearLayout parent, String label, String value, int inputType) {
        TextView name = menu.label(label);
        parent.addView(name, menu.full(10));
        EditText entry = new EditText(activity);
        entry.setId(View.generateViewId());
        name.setLabelFor(entry.getId());
        entry.setSingleLine(true);
        entry.setText(value);
        entry.setTextSize(16);
        entry.setTextColor(SacredMenu.TEXT);
        entry.setInputType(inputType);
        entry.setBackgroundTintList(ColorStateList.valueOf(SacredMenu.GOLD));
        parent.addView(entry, menu.full(0));
        return entry;
    }

    private void note(LinearLayout parent, String value) {
        parent.addView(menu.text(value, 13, SacredMenu.MUTED), menu.full(5));
    }

    private void choice(LinearLayout parent, String groupLabel, String[] labels, int[] values, int value, IntConsumer changed) {
        RadioGroup group = new RadioGroup(activity);
        group.setContentDescription(groupLabel);
        for (int i = 0; i < labels.length; i++) {
            RadioButton radio = new RadioButton(activity);
            radio.setId(View.generateViewId());
            radio.setText(labels[i]);
            radio.setTextColor(SacredMenu.TEXT);
            radio.setTextSize(15);
            radio.setMinHeight(menu.dp(48));
            radio.setButtonTintList(CHOICE_TINT);
            group.addView(radio);
            if (values[i] == value) {
                group.check(radio.getId());
            }
        }
        group.setOnCheckedChangeListener((radios, id) -> {
            int index = radios.indexOfChild(radios.findViewById(id));
            if (index >= 0) {
                changed.accept(values[index]);
            }
        });
        parent.addView(group, menu.full(4));
    }

    private void slider(LinearLayout parent, String label, int maximum, int value, IntConsumer changed) {
        LinearLayout heading = new LinearLayout(activity);
        heading.setGravity(Gravity.CENTER_VERTICAL);
        heading.addView(menu.label(label), new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        TextView amount = menu.text(activity.text(R.string.percent_value, value), 15, SacredMenu.GOLD);
        heading.addView(amount);
        parent.addView(heading, menu.full(12));
        SeekBar bar = new SeekBar(activity);
        bar.setContentDescription(label);
        bar.setMax(maximum / 5);
        bar.setProgress(Math.round(value / 5f));
        bar.setProgressTintList(ColorStateList.valueOf(SacredMenu.GOLD));
        bar.setProgressBackgroundTintList(ColorStateList.valueOf(SacredMenu.LINE));
        bar.setThumbTintList(ColorStateList.valueOf(SacredMenu.GOLD));
        parent.addView(bar, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, menu.dp(42)));
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar slider, int step, boolean user) {
                if (user) {
                    int percent = 5 * step;
                    amount.setText(activity.text(R.string.percent_value, percent));
                    changed.accept(percent);
                }
            }

            @Override public void onStartTrackingTouch(SeekBar slider) {}
            @Override public void onStopTrackingTouch(SeekBar slider) {}
        });
    }
}
