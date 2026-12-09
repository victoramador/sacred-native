using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using System.Xml.Linq;
using Microsoft.Win32;
using SacredVoice;
using Forms = System.Windows.Forms;

namespace SacredWindows
{
    sealed class LauncherText
    {
        internal static readonly string[] Languages = { "en", "es", "fr", "de", "it" };
        internal static readonly string[] LanguageNames = { "English", "Español", "Français", "Deutsch", "Italiano" };
        private readonly Dictionary<string, string[]> catalog = new Dictionary<string, string[]>(StringComparer.Ordinal);
        private int index;

        internal LauncherText()
        {
            using (var stream = typeof(LauncherText).Assembly.GetManifestResourceStream("Sacred.Strings"))
            using (var reader = new StreamReader(stream, Encoding.UTF8))
            {
                reader.ReadLine();
                for (string line; (line = reader.ReadLine()) != null;)
                {
                    var fields = line.Split('\t');
                    if (fields.Length != Languages.Length + 1 || fields.Any(string.IsNullOrWhiteSpace))
                        throw new InvalidDataException("Invalid launcher translation: " + fields[0]);
                    catalog.Add(fields[0], fields.Skip(1).ToArray());
                }
            }
        }

        internal static string Resolve(string preference, CultureInfo systemLanguage)
        {
            if (Languages.Contains(preference)) return preference;
            var system = systemLanguage.TwoLetterISOLanguageName;
            return Languages.Contains(system) ? system : "en";
        }

        internal void Select(string preference)
        {
            index = Array.IndexOf(Languages, Resolve(preference, CultureInfo.CurrentUICulture));
        }

        internal string Get(string key) { return catalog[key][index]; }
    }

    sealed class LauncherProfile
    {
        private readonly string path;
        internal string Folder = "", Language = "system", Server = "", Port = "2006", Difficulty = "0";
        internal int? GameVolume;

        internal LauncherProfile(string directory)
        {
            path = Path.Combine(directory, "launcher.xml");
            if (!File.Exists(path)) return;
            using (var stream = File.OpenRead(path))
            {
                var root = XDocument.Load(stream).Root;
                if (root == null || root.Name != "sacredLauncher") throw new InvalidDataException(path);
                Folder = (string)root.Element("folder") ?? Folder;
                Language = (string)root.Element("language") ?? Language;
                Server = (string)root.Element("server") ?? Server;
                Port = (string)root.Element("port") ?? Port;
                Difficulty = (string)root.Element("difficulty") ?? Difficulty;
                int volume;
                if (int.TryParse((string)root.Element("gameVolume"), NumberStyles.None, CultureInfo.InvariantCulture, out volume)
                    && volume <= 100) GameVolume = volume;
            }
            if (!LauncherText.Languages.Contains(Language)) Language = "system";
            if (!new[] { "0", "1", "2", "3", "4" }.Contains(Difficulty)) Difficulty = "0";
        }

        internal void Save()
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            var data = new XElement("sacredLauncher", new XElement("folder", Folder), new XElement("language", Language),
                new XElement("server", Server), new XElement("port", Port), new XElement("difficulty", Difficulty));
            if (GameVolume.HasValue) data.Add(new XElement("gameVolume", GameVolume.Value));
            var stage = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try
            {
                data.Save(stage);
                if (File.Exists(path)) File.Replace(stage, path, null);
                else File.Move(stage, path);
            }
            finally { File.Delete(stage); }
        }

        internal LauncherProfile Snapshot() { return (LauncherProfile)MemberwiseClone(); }
    }

    sealed class Launcher
    {
        private static readonly string[] Pages = { "display", "sound", "online", "controls", "game", "language" };
        private static readonly string[] PageIcons = {
            "M3,5 L21,5 21,17 3,17 Z M12,17 L12,21 M8,21 L16,21",
            "M3,9 L7,9 12,5 12,19 7,15 3,15 Z M15,8 C18,10 18,14 15,16 M18,5 C23,9 23,15 18,19",
            "M12,3 A9,9 0 1 1 11.99,3 M3,12 L21,12 M12,3 C7,7 7,17 12,21 M12,3 C17,7 17,17 12,21",
            "M7,8 L17,8 C20,8 22,14 21,17 C20,20 18,18 16,15 L8,15 C6,18 4,20 3,17 C2,14 4,8 7,8 Z M8,10 L8,14 M6,12 L10,12 M16,11 L16.1,11 M18,13 L18.1,13",
            "M5,21 L16,10 20,4 14,6 3,17 M4,12 L12,20 M15,21 L21,15 M6,5 L8,8",
            "M3,5 L17,5 17,15 10,15 6,19 6,15 3,15 Z M8,8 L12,12 M12,8 L8,12 M19,9 L21,9 21,19 17,19 15,21 15,17"
        };
        private readonly LauncherText text = new LauncherText();
        private readonly LauncherProfile profile;
        private readonly Window window;
        private readonly string baseDirectory;
        private readonly string settingsDirectory;
        private readonly string logPath;
        private readonly HashSet<string> changed = new HashSet<string>(StringComparer.Ordinal);
        private readonly StackPanel fields;
        private GameSettings game;
        private Dictionary<string, string> options = new Dictionary<string, string>(StringComparer.Ordinal);
        private string page = "display", status;
        private object[] statusArguments;
        private VoiceMode? voiceModeEdit;
        private GameInvitation gameInvitation;
        private int? micGainEdit, voiceVolumeEdit;
        private bool occupied, gameOpen, settingsDetail;
        private volatile bool closed;
        private string driveStatus;
        private object[] driveArguments;

        internal Launcher(string settingsDirectory, string gameFolder, GameInvitation invitation)
        {
            this.settingsDirectory = settingsDirectory;
            baseDirectory = AppDomain.CurrentDomain.BaseDirectory;
            profile = new LauncherProfile(settingsDirectory);
            logPath = Path.Combine(settingsDirectory, "launcher-session.log");
            text.Select(profile.Language);
            using (var source = typeof(Launcher).Assembly.GetManifestResourceStream("Sacred.Window"))
                window = (Window)XamlReader.Load(source);
            window.Closed += delegate { closed = true; };
            fields = View<StackPanel>("PageFields");
            View<TextBlock>("Status").TextWrapping = TextWrapping.Wrap;
            using (var source = typeof(Launcher).Assembly.GetManifestResourceStream("Sacred.Crest"))
            {
                window.Icon = BitmapFrame.Create(source, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
                View<Image>("Crest").Source = window.Icon;
            }

            View<Button>("BrowseButton").Click += ChooseFolder;
            View<Button>("SaveButton").Click += delegate { Apply(false); };
            View<Button>("PlayButton").Click += delegate { Apply(true); };
#if SACRED_PUBLIC_RELEASE
            OpenFolder(profile.Folder);
            if (game == null || !game.Supported) window.ContentRendered += RequestInstallation;
#else
            OpenFolder(string.IsNullOrWhiteSpace(gameFolder) ? FindFolder() : gameFolder);
#endif
            if (invitation != null)
            {
                page = "online";
                LoadInvitation(invitation);
            }
            Render();
        }

        internal Window Window { get { return window; } }
        private T View<T>(string name) where T : class { return (T)window.FindName(name); }
        private string T(string key) { return text.Get(key); }

#if SACRED_PUBLIC_RELEASE
        private void RequestInstallation(object sender, EventArgs args)
        {
            window.ContentRendered -= RequestInstallation;
            ChooseFolder(null, null);
        }
#else
        private string FindFolder()
        {
            if (!string.IsNullOrWhiteSpace(profile.Folder)) return profile.Folder;
            foreach (var candidate in new[] { Environment.GetEnvironmentVariable("SACRED_GOLD_DIR"), baseDirectory,
                @"C:\GOG Games\Sacred Gold", @"D:\GOG Games\Sacred Gold" })
            {
                if (!string.IsNullOrWhiteSpace(candidate) && new GameSettings(candidate).Supported) return candidate;
            }
            return "";
        }
#endif

        private void OpenFolder(string folder)
        {
            game = string.IsNullOrWhiteSpace(folder) ? null : new GameSettings(folder);
            options = game != null && game.Supported ? game.ReadOptions() : new Dictionary<string, string>(StringComparer.Ordinal);
            changed.Clear();
            settingsDetail = false;
            status = null;
        }

        private void ChooseFolder(object sender, RoutedEventArgs args)
        {
            if (occupied) return;
            using (var dialog = new Forms.FolderBrowserDialog { Description = T("choose_hint"),
                SelectedPath = game == null ? "" : game.Folder, ShowNewFolderButton = false })
            {
                if (dialog.ShowDialog(new WindowOwner(new System.Windows.Interop.WindowInteropHelper(window).Handle)) != Forms.DialogResult.OK)
                    return;
                try
                {
                    var selected = new GameSettings(dialog.SelectedPath);
                    if (!selected.Supported) { SetStatus("invalid_installation"); return; }
                    OpenFolder(selected.Folder);
                    profile.Folder = selected.Folder;
                    profile.Save();
                    Render();
                }
                catch (Exception problem) { if (!IsOperationError(problem)) throw; ShowError(problem); }
            }
        }

        private void Render()
        {
            View<TextBlock>("InstallTitle").Text = T("installation");
            var installPath = View<TextBlock>("InstallPath");
            installPath.Text = game == null ? T("no_installation") : game.Folder;
            installPath.ToolTip = game == null ? null : game.Folder;
            View<Button>("BrowseButton").Content = T("choose");
            View<Button>("SaveButton").Content = T("save");
            View<Button>("PlayButton").Content = T("play");
            var nav = View<StackPanel>("NavItems");
            nav.Children.Clear();
            for (var index = 0; index < Pages.Length; index++)
            {
                var name = Pages[index];
                var label = new StackPanel { Orientation = Orientation.Horizontal };
                var icon = new System.Windows.Shapes.Path {
                    Data = Geometry.Parse(PageIcons[index]), Width = 22, Height = 22, Stretch = Stretch.Uniform,
                    Stroke = (Brush)window.FindResource("Gold"), StrokeThickness = 1.6, Margin = new Thickness(0, 0, 10, 0),
                    StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round
                };
                label.Children.Add(icon);
                var words = new TextBlock { Text = T(name), VerticalAlignment = VerticalAlignment.Center };
                label.Children.Add(words);
                var item = new RadioButton {
                    GroupName = "Pages", Content = label, Style = (Style)window.FindResource("Nav"), IsChecked = name == page
                };
                words.SetBinding(TextBlock.ForegroundProperty, new System.Windows.Data.Binding("Foreground") { Source = item });
                AutomationProperties.SetName(item, T(name));
                item.Checked += delegate { page = name; settingsDetail = false; RenderFields(); };
                nav.Children.Add(item);
            }
            RenderFields();
        }

        private void RenderFields()
        {
            var valid = game != null && game.Supported;
            string title = settingsDetail ? (page == "controls" ? "pad_bindings" : "online_guide") : page;
            View<TextBlock>("PageTitle").Text = T(title);
            View<Button>("BrowseButton").IsEnabled = !occupied;
            View<Button>("PlayButton").IsEnabled = !occupied && valid;
            View<Button>("SaveButton").IsEnabled = !occupied && (valid || page == "online");
            View<TextBlock>("Status").Text = status == null ? T(valid ? "ready" : "choose_hint")
                : string.Format(T(status), statusArguments);
            fields.Children.Clear();
            View<ScrollViewer>("PageScroll").ScrollToTop();
            if (!valid && page != "language" && page != "online") { Note(T("choose_hint")); return; }
            switch (page)
            {
                case "display": Display(); break;
                case "sound":
                    Toggle("sound", "sound_enabled");
                    VolumeSlider("game_volume", 100, profile.GameVolume ?? 100, value => profile.GameVolume = value);
                    Slider("music"); Slider("effects"); Slider("speech");
                    Voice();
                    break;
                case "online":
                    if (settingsDetail) OnlineGuide();
                    else Online();
                    break;
                case "controls":
                    if (settingsDetail && game.HasButtonRemap) PadEditor();
                    else Controls();
                    break;
                case "game":
                    Toggle("autosave"); Toggle("shake"); Toggle("showmovie");
                    Select("pickup_filter", "pickup_filter", new[] { ChoiceOf("0", T("loot_gold")),
                        ChoiceOf("1", T("loot_unique")), ChoiceOf("2", T("loot_all")) });
                    DriveOptions();
                    break;
                case "language":
                    Pick("language_label", profile.Language,
                        new[] { ChoiceOf("system", T("automatic")) }.Concat(LauncherText.Languages.Select((code, index) =>
                            ChoiceOf(code, LauncherText.LanguageNames[index]))), ChangeLanguage);
                    Note(T("language_hint"));
                    if (game.CanSelectGameLanguage)
                    {
                        string[] codes = { "US", "SP", "FR", "DE", "IT" };
                        string original = game.OriginalLanguageCode();
                        var languages = new[] { ChoiceOf("original", T("game_language_original")) }.Concat(
                            codes.Select((code, index) => ChoiceOf(code, LauncherText.LanguageNames[index]))
                                .Where(choice => choice.Value != original && game.HasGameText(choice.Value)));
                        Select("game_language", "game_language", languages);
                        Note(T("game_language_hint"));
                    }
                    break;
            }
        }

        private bool DriveLinked { get { return File.Exists(GoogleDriveSaves.Credentials(settingsDirectory)); } }

        private void DriveOptions()
        {
            fields.Children.Add(new TextBlock { Text = T("drive_title"), FontSize = 21, Margin = new Thickness(0, 12, 0, 8) });
            Note(T("drive_note"));
            Note(driveStatus == null ? T(DriveLinked ? "drive_linked" : "drive_unlinked")
                : String.Format(CultureInfo.CurrentCulture, T(driveStatus), driveArguments));
            if (DriveLinked)
            {
                Button(T("drive_sync"), delegate { RunDrive(false); }, !occupied);
                Button(T("drive_disconnect"), delegate
                {
                    if (occupied) return;
                    try
                    {
                        GoogleDriveSaves.Disconnect(settingsDirectory);
                        RecordDrive("drive_unlinked");
                    }
                    catch (IOException) { RecordDrive("drive_error"); }
                    catch (UnauthorizedAccessException) { RecordDrive("drive_error"); }
                }, !occupied);
            }
            else Button(T("drive_connect"), delegate { RunDrive(true); }, !occupied && GoogleDriveSaves.Configured);
            string recovery = GoogleDriveSaves.State(settingsDirectory, game.Folder);
            if (Directory.Exists(Path.Combine(recovery, "recovery")) ||
                (Directory.Exists(recovery) && Directory.EnumerateDirectories(recovery).Any(
                    account => Directory.Exists(Path.Combine(account, "recovery")))))
                Button(T("drive_export"), delegate
                {
                    Process.Start(new ProcessStartInfo(recovery) { UseShellExecute = true });
                }, !occupied);
        }

        private void RecordDrive(string message, params object[] args)
        {
            driveStatus = message;
            driveArguments = args;
            if (page == "game") RenderFields();
        }

        private async void RunDrive(bool connect)
        {
            var selected = game;
            if (occupied || selected == null || !selected.Supported) return;
            occupied = true;
            RecordDrive("drive_working");
            try { await Task.Run(() => SyncDrive(selected, false, connect)); }
            finally { occupied = false; if (!closed) RenderFields(); }
        }

        private void SyncDrive(GameSettings selected, bool sendOnly, bool connect = false)
        {
            try
            {
                selected.EnsureNotRunning();
                var store = connect ? GoogleDriveSaves.Connect(settingsDirectory) : GoogleDriveSaves.Open(settingsDirectory);
                selected.EnsureNotRunning();
                var result = SaveSync.Run(store, Path.Combine(selected.Folder, "save"),
                    GoogleDriveSaves.State(settingsDirectory, selected.Folder), sendOnly);
                OnUi(delegate
                {
                    RecordDrive(result.Conflicts == 0 ? "drive_result" : "drive_conflict",
                        result.Sent, result.Received, result.Conflicts);
                    if (result.Conflicts != 0) SetStatus("drive_conflict", result.Sent, result.Received, result.Conflicts);
                });
            }
            catch (Exception error)
            {
                TraceFailure("drive", error);
                OnUi(delegate
                {
                    string message = error is OperationCanceledException ? "drive_cancelled" : "drive_error";
                    RecordDrive(message);
                    SetStatus(message);
                });
            }
        }

        private void Controls()
        {
            Toggle("gamepad", "gamepad_enable");
            Toggle("dualstick");
            if (game.HasButtonRemap)
            {
                Note(T("pad_sticks"));
                Button(T("pad_bindings"), delegate { ShowDetail(true); });
            }
            else if (game.HasDualStick)
            {
                if (Option("dualstick", "1") == "1")
                {
                    Note(T("controller_sticks"));
                    Note(T("controller_buttons"));
                    Note(T("controller_dpad"));
                }
                Note(T("pad_remap_update"));
            }
            Select("pad_deadzone", "pad_deadzone", new[] { 0, 10, 15, 20, 24, 30, 35, 40, 50 }.Select(percent =>
                ChoiceOf(percent.ToString(CultureInfo.InvariantCulture), percent + " %")));
            Select("pad_speed", "pad_speed", new[] { 350, 600, 900, 1200, 1600, 2200 }.Select(speed =>
                ChoiceOf(speed.ToString(CultureInfo.InvariantCulture), speed + " px/s")));
            Toggle("track"); Toggle("potions"); Toggle("zoomwheel");
        }

        private void ShowDetail(bool detail)
        {
            settingsDetail = detail;
            RenderFields();
        }

        private void PadEditor()
        {
            Button(T("controls"), delegate { ShowDetail(false); });
            Note(T("pad_bindings_hint"));
            if (Option("gamepad", "0") != "1" || Option("dualstick", "0") != "1")
                Note(T("pad_windows_mode"));
            Button(T("pad_reset"), delegate
            {
                foreach (string button in PadBindings.Buttons)
                {
                    string key = PadBindings.Key(button);
                    if (options[key] != PadBindings.Default) Change(key, PadBindings.Default);
                }
                RenderFields();
            }, !occupied);
            var actions = PadBindings.Actions.Select(action => ChoiceOf(action, PadBindings.ActionLabel(action, T))).ToArray();
            for (int index = 0; index < PadBindings.Buttons.Length; index++)
            {
                string key = PadBindings.Key(PadBindings.Buttons[index]);
                PickLabel(PadBindings.ButtonLabel(index, T), options[key], actions, value => Change(key, value));
            }
        }

        private void Display()
        {
            var modes = new List<Choice> { ChoiceOf("0", T("windowed")), ChoiceOf("1", T("fullscreen")) };
            if (game.HasSacredBild) modes.Add(ChoiceOf("2", T("stretched")));
            Select("fullscreen", "display_mode", modes);
            if (game.HasSacredBild)
            {
                var sizes = new[] { "1024x768", "1280x768", "1280x800", "1366x768", "1200x900", "1440x900", "1600x900",
                    "1440x1080", "1728x1080", "1920x1080", "1600x1200", "1920x1200", "1920x1440", "2304x1440",
                    "2560x1440", "3200x1800", "2880x2160", "3456x2160", "3840x2160" };
                Select("resolution", "resolution", new[] { ChoiceOf("0x0", T("desktop_resolution")) }.Concat(
                    sizes.Select(size => ChoiceOf(size, size.Replace("x", " × ")))).Concat(new[] {
                        ChoiceOf("2560x1080", "2560 × 1080 · 21:9"),
                        ChoiceOf("3440x1440", "3440 × 1440 · 21:9"),
                        ChoiceOf("3840x1600", "3840 × 1600 · 21:9"),
                        ChoiceOf("5120x2160", "5120 × 2160 · 21:9"),
                        ChoiceOf("3840x1080", "3840 × 1080 · 32:9"),
                        ChoiceOf("5120x1440", "5120 × 1440 · 32:9")
                    }));
                Select("uiscale", "uiscale", new[] { ChoiceOf("0", T("fit_ui")), ChoiceOf("1", T("original_ui")) }.Concat(
                    new[] { "1.25", "1.5", "2", "2.5", "3" }.Select(size => ChoiceOf(size, size + "×"))));
                Select("uiscalemode", "uiscalemode", new[] {
                    ChoiceOf("InGame", T("ingame_ui")), ChoiceOf("Full", T("all_ui"))
                });
                foreach (var key in new[] { "fps", "menufps", "backgroundfps" })
                    Select(key, key, new[] { ChoiceOf("0", T("unlimited")) }.Concat(new[] { 15, 30, 45, 60, 90, 120, 144, 165, 240 }
                        .Select(fps => ChoiceOf(fps.ToString(CultureInfo.InvariantCulture), fps + " FPS"))));
                Toggle("vsync");
                Toggle("show_fps");
                if (options.ContainsKey("world_texture_scale"))
                {
                    var textureScales = new List<Choice> { ChoiceOf("0", T("world_texture_original")) };
                    if (game.HasWorldTexturePack) textureScales.Add(ChoiceOf("2", "2×"));
                    if (game.HasWorldTexturePack4x) textureScales.Add(ChoiceOf("4", "4×"));
                    Select("world_texture_scale", "world_texture_pack", textureScales);
                }
                else Toggle("world_texture_pack");
                Select("texture_filter", "texture_filter", new[] { ChoiceOf("Point", T("texture_point")),
                    ChoiceOf("Sharp", T("texture_sharp")), ChoiceOf("Bilinear", T("texture_bilinear")) });
            }
            else Note(T("wrapper_notice"));
            Select("detail", "graphics_detail", new[] { ChoiceOf("0", T("low")), ChoiceOf("1", T("medium")), ChoiceOf("2", T("high")) });
        }

        private void Online()
        {
            var vpnAddress = PrivateLan.VpnAddress();
            Note(vpnAddress == null ? T("vpn_off") : string.Format(T("vpn_address"), vpnAddress));
            Button(T("online_guide"), delegate { ShowDetail(true); });
            Edit("server", profile.Server, value => profile.Server = value);
            Edit("port", profile.Port, value => profile.Port = value);
            Pick("difficulty", profile.Difficulty, new[] { "bronze", "silver", "gold", "platinum", "niobium" }
                .Select((label, index) => ChoiceOf(index.ToString(CultureInfo.InvariantCulture), T(label))), value => profile.Difficulty = value);
            Button(T("paste_invitation"), PasteInvitation, !occupied);
            Button(T("invitation_links_enable"), EnableInvitationLinks, !occupied);
            Button(T("join"), JoinPrivate, game != null && game.Supported && !occupied);
            Button(T("copy"), delegate
            {
                if (!EndpointValid(true)) { SetStatus("invalid_endpoint"); return; }
                try { Clipboard.SetText(profile.Server + ":" + profile.Port); SetStatus("copied"); RenderFields(); }
                catch (System.Runtime.InteropServices.ExternalException error) { ShowError(error); }
            });
            Note(T("online_hint"));
        }

        private void PasteInvitation(object sender, RoutedEventArgs args)
        {
            if (occupied) return;
            try
            {
                var invite = GameInvitation.Parse(Clipboard.ContainsText() ? Clipboard.GetText() : null);
                if (invite == null) { SetStatus("invalid_invitation"); return; }
                LoadInvitation(invite);
                RenderFields();
            }
            catch (System.Runtime.InteropServices.ExternalException error) { ShowError(error); }
        }

        private void LoadInvitation(GameInvitation invite)
        {
            gameInvitation = invite;
            profile.Server = invite.Host;
            profile.Port = invite.Port;
            profile.Difficulty = invite.Difficulty;
            SetStatus("invitation_loaded");
        }

        private void EnableInvitationLinks(object sender, RoutedEventArgs args)
        {
            try
            {
                const string key = @"Software\Classes\" + GameInvitation.Protocol;
                string executable = typeof(Launcher).Assembly.Location;
                using (var protocol = Registry.CurrentUser.CreateSubKey(key))
                {
                    protocol.SetValue("", "URL:Sacred Native invitation");
                    protocol.SetValue("URL Protocol", "");
                    using (var command = protocol.CreateSubKey(@"shell\open\command"))
                        command.SetValue("", "\"" + executable + "\" --invite \"%1\"");
                }
                SetStatus("invitation_links_enabled");
            }
            catch (Exception error) { if (!IsOperationError(error) && !(error is System.Security.SecurityException)) throw; ShowError(error); }
        }

        private void OnlineGuide()
        {
            Button(T("online"), delegate { ShowDetail(false); });
            foreach (string block in new[] { "local", "remote", "troubleshoot" })
            {
                string key = "online_guide_" + block;
                fields.Children.Add(new TextBlock { Text = T(key + "_title"), FontWeight = FontWeights.SemiBold, FontSize = 17,
                    Foreground = (Brush)window.FindResource("Gold"), Margin = new Thickness(0, 4, 0, 7) });
                Note(T(key).Replace("\\n", "\n"));
            }
        }

        private void JoinPrivate(object sender, RoutedEventArgs args)
        {
            if (occupied || game == null || !game.Supported) return;
            if (!EndpointValid(true)) { SetStatus("invalid_endpoint"); return; }
            RunAction(true, profile.Server.Trim(), int.Parse(profile.Port, CultureInfo.InvariantCulture),
                int.Parse(profile.Difficulty, CultureInfo.InvariantCulture));
        }

        private void OnUi(Action action)
        {
            var dispatcher = window.Dispatcher;
            if (closed || dispatcher.HasShutdownStarted) return;
            try { dispatcher.Invoke(action); }
            catch (OperationCanceledException) { if (!dispatcher.HasShutdownStarted) throw; }
        }

        private void Voice()
        {
            var voice = new[] { Path.Combine(baseDirectory, "SacredVoice.exe"), Path.Combine(baseDirectory, "proximity-voice", "SacredVoice.exe") }
                .FirstOrDefault(File.Exists);
            if (voice == null) { Note(T("voice_missing")); return; }
            var preferences = VoicePreferences.Load(settingsDirectory);
            Pick("voice_mode", ((int)(voiceModeEdit ?? preferences.Mode)).ToString(CultureInfo.InvariantCulture),
                new[] { ChoiceOf("0", T("voice_off")), ChoiceOf("1", T("voice_ptt")), ChoiceOf("2", T("voice_always")) },
                value => voiceModeEdit = (VoiceMode)int.Parse(value, CultureInfo.InvariantCulture));
            VolumeSlider("voice_receive", 100, voiceVolumeEdit ?? preferences.ReceiveVolume, value => voiceVolumeEdit = value);
            VolumeSlider("mic_gain", 200, micGainEdit ?? preferences.MicrophoneGain, value => micGainEdit = value, 100);
            Button(T("voice"), delegate { OpenVoice(voice); }, game.KnownClient && (!occupied || gameOpen));
            if (!game.KnownClient) Note(T("voice_client_unsupported"));
            Note(T("voice_hint"));
        }

        private async void OpenVoice(string executable)
        {
            if (occupied && !gameOpen) return;
            var mode = voiceModeEdit;
            var micGain = micGainEdit;
            var voiceVolume = voiceVolumeEdit;
            bool save = !occupied && (mode.HasValue || micGain.HasValue || voiceVolume.HasValue);
            if (save)
            {
                occupied = true;
                RenderFields();
            }
            try
            {
                if (save)
                {
                    await Task.Run(() => SaveVoiceChanges(mode, micGain, voiceVolume));
                    if (closed) return;
                    ClearVoiceChanges();
                }
                var start = new ProcessStartInfo(executable) { WorkingDirectory = Path.GetDirectoryName(executable), UseShellExecute = false };
                start.EnvironmentVariables[VoicePreferences.ProfileDirectoryVariable] = settingsDirectory;
                if (gameInvitation != null && gameInvitation.Host == profile.Server && gameInvitation.Port == profile.Port
                    && gameInvitation.VoiceKey.Length != 0)
                    start.EnvironmentVariables[GameInvitation.EnvironmentKey] = gameInvitation.Code;
                using (Process.Start(start)) { }
            }
            catch (Exception error) { if (!IsOperationError(error)) throw; if (!closed) ShowError(error); }
            finally
            {
                if (save && !closed) { occupied = false; RenderFields(); }
            }
        }

        private void SaveVoiceChanges(VoiceMode? mode, int? micGain, int? voiceVolume)
        {
            if (!mode.HasValue && !micGain.HasValue && !voiceVolume.HasValue) return;
            VoicePreferences.Update(settingsDirectory, preferences =>
            {
                if (mode.HasValue) preferences.Mode = mode.Value;
                if (micGain.HasValue) preferences.MicrophoneGain = micGain.Value;
                if (voiceVolume.HasValue) preferences.ReceiveVolume = voiceVolume.Value;
            });
        }

        private void ClearVoiceChanges()
        {
            voiceModeEdit = null;
            micGainEdit = voiceVolumeEdit = null;
        }

        private bool EndpointValid(bool requireAddress)
        {
            var address = profile.Server.Trim();
            var portText = profile.Port.Trim();
            int delimiter = address.IndexOf(':');
            if (delimiter >= 0)
            {
                portText = address.Substring(delimiter + 1).Trim();
                address = address.Substring(0, delimiter).Trim();
                if (address.Length == 0) return false;
            }
            int port;
            if (!int.TryParse(portText, NumberStyles.None, CultureInfo.InvariantCulture, out port) || port < 1 || port > 65535) return false;
            if (address.Length == 0 && requireAddress) return false;
            var addressType = Uri.CheckHostName(address);
            if (address.Length != 0 && addressType != UriHostNameType.Dns && addressType != UriHostNameType.IPv4)
                return false;
            profile.Server = address;
            profile.Port = port.ToString(CultureInfo.InvariantCulture);
            return true;
        }

        private void Apply(bool play)
        {
            if (occupied) return;
            if (!EndpointValid(false)) { SetStatus("invalid_endpoint"); return; }
            RunAction(play);
        }

        private async void RunAction(bool play, string host = null, int port = 0, int difficulty = 0)
        {
            var selected = game != null && game.Supported ? game : null;
            if (play && selected == null) return;
            var snapshot = profile.Snapshot();
            if (selected != null) snapshot.Folder = selected.Folder;
            var edits = changed.ToDictionary(key => key, key => options[key], StringComparer.Ordinal);
            var mode = voiceModeEdit;
            var micGain = micGainEdit;
            var voiceVolume = voiceVolumeEdit;
            string announcementName = host == null ? null : T("private_name");
            string action = host != null ? "join" : play ? "play" : "save";
            occupied = true;
            SetStatus(host != null ? "resolving" : play ? "started" : "saving");
            RenderFields();

            Process process = null;
            try
            {
                var address = await Task.Run(delegate
                {
                    WriteTrace(action + "-begin");
                    var target = host == null ? null : PrivateLan.Resolve(host);
                    if (closed) return target;
                    if (selected != null && (edits.Count != 0 || (play && selected.HasSacredBild))) selected.SaveOptions(edits);
                    SaveVoiceChanges(mode, micGain, voiceVolume);
                    snapshot.Save();
                    WriteTrace(action + "-saved");
                    return target;
                }).ConfigureAwait(false);
                if (closed) return;
                OnUi(delegate
                {
                    profile.Folder = snapshot.Folder;
                    changed.Clear();
                    ClearVoiceChanges();
                    SetStatus(play ? "started" : "saved");
                });
                if (!play) return;

                process = await Task.Run(delegate
                {
                    if (closed) return null;
                    if (DriveLinked) SyncDrive(selected, false);
                    if (closed) return null;
                    var child = selected.Start();
                    if (selected.HasSacredBild) WriteTrace("game-log", Path.Combine(selected.Folder, "SacredBild.log"));
                    WriteTrace("game-started", child.Id.ToString(CultureInfo.InvariantCulture));
                    return child;
                }).ConfigureAwait(false);
                if (process == null) return;
                OnUi(delegate { gameOpen = true; RenderFields(); });

                int code = await Task.Run(() => WaitForGame(process, address, port, difficulty, announcementName, snapshot.GameVolume))
                    .ConfigureAwait(false);
                WriteTrace("game-exit", "0x" + code.ToString("X8", CultureInfo.InvariantCulture));
                OnUi(delegate { SetStatus(code == 0 ? "game_closed" : "game_exit_error", code); });
                if (code == 0 && !closed && DriveLinked)
                    await Task.Run(() => SyncDrive(selected, true)).ConfigureAwait(false);
            }
            catch (Exception error)
            {
                TraceFailure(action, error);
                if (!IsOperationError(error)) throw;
                OnUi(delegate { ShowError(error); });
            }
            finally
            {
                if (process != null) process.Dispose();
                OnUi(delegate { occupied = gameOpen = false; RenderFields(); });
            }
        }

        private int WaitForGame(Process process, IPAddress address, int port, int difficulty, string name, int? gameVolume)
        {
            Task announcement = null;
            bool announcementFailed = false;
            if (address != null && !process.HasExited)
            {
                try
                {
                    announcement = PrivateLan.Start(process, address, port, difficulty, name);
                    WriteTrace("lan-announcement-started");
                }
                catch (Exception error)
                {
                    TraceFailure("lan-announcement", error);
                    if (!IsOperationError(error)) throw;
                    announcementFailed = true;
                    if (!process.HasExited) OnUi(delegate { ShowError(error); });
                }
            }

            var elapsed = Stopwatch.StartNew();
            bool opened = false;
            int misses = 0;
            string previous = null;
            while (!process.WaitForExit(750))
            {
                if (announcement != null && announcement.IsFaulted)
                {
                    var error = announcement.Exception.GetBaseException();
                    TraceFailure("lan-announcement", error);
                    if (!IsOperationError(error)) throw error;
                    announcementFailed = true;
                    announcement = null;
                    OnUi(delegate { ShowError(error); });
                }

                process.Refresh();
                if (process.HasExited) break;
                if (gameVolume.HasValue && elapsed.Elapsed.TotalSeconds < 35)
                {
                    try
                    {
                        if (GameAudio.SetVolume(process.Id, gameVolume.Value))
                        {
                            WriteTrace("game-volume", gameVolume.Value.ToString(CultureInfo.InvariantCulture));
                            gameVolume = null;
                        }
                    }
                    catch (Exception error)
                    {
                        if (!(error is System.Runtime.InteropServices.COMException) && !(error is InvalidCastException)) throw;
                        TraceFailure("game-volume", error);
                        gameVolume = null;
                    }
                }
                bool responsive = process.MainWindowHandle != IntPtr.Zero && process.Responding;
                if (responsive) { opened = true; misses = 0; }
                else ++misses;

                string state = null;
                if (responsive) state = address == null || announcementFailed ? "game_open" : "private_ready";
                else if (opened && misses >= 2) state = "game_unresponsive";
                else if (!opened && elapsed.Elapsed.TotalSeconds >= 12) state = "game_slow_start";

                if (state != null && state != previous)
                {
                    previous = state;
                    WriteTrace(state);
                    if (!announcementFailed || !responsive) OnUi(delegate { SetStatus(state); });
                }
            }
            if (announcement != null && announcement.IsFaulted) TraceFailure("lan-announcement", announcement.Exception.GetBaseException());
            return process.ExitCode;
        }

        private void ChangeLanguage(string language)
        {
            if (language == profile.Language || (occupied && !gameOpen)) return;
            window.Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(delegate
            {
                if (occupied && !gameOpen) return;
                var previous = profile.Language;
                profile.Language = language;
                try { profile.Save(); text.Select(language); if (!occupied) status = null; Render(); }
                catch (Exception error)
                {
                    if (!IsOperationError(error)) throw;
                    profile.Language = previous;
                    Render();
                    ShowError(error);
                }
            }));
        }

        private void SetStatus(string key, params object[] arguments)
        {
            status = key;
            statusArguments = arguments;
            View<TextBlock>("Status").Text = string.Format(T(key), arguments);
        }

        private void ShowError(Exception problem)
        {
            if (problem is GameRunningException) SetStatus("game_running");
            else if (problem is AggregateException) SetStatus("rollback_failed");
            else SetStatus("error", problem.Message);
        }

        private static bool IsOperationError(Exception problem)
        {
            var rollback = problem as AggregateException;
            if (rollback != null) return rollback.Flatten().InnerExceptions.All(IsOperationError);
            return problem is IOException || problem is UnauthorizedAccessException || problem is InvalidOperationException ||
                problem is System.ComponentModel.Win32Exception || problem is ArgumentException || problem is System.Xml.XmlException ||
                problem is SocketException;
        }

        private void TraceFailure(string action, Exception error)
        {
            WriteTrace(action + "-error", error.GetType().Name + " 0x" + error.HResult.ToString("X8", CultureInfo.InvariantCulture));
            var rollback = error as AggregateException;
            if (rollback == null) return;
            foreach (var detail in rollback.Flatten().InnerExceptions)
                WriteTrace("rollback-error", detail.GetType().Name + " 0x" + detail.HResult.ToString("X8", CultureInfo.InvariantCulture));
        }

        private void WriteTrace(string name, string detail = null)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(logPath));
                if (File.Exists(logPath) && new FileInfo(logPath).Length >= 65536)
                {
                    var previous = logPath + ".previous";
                    if (File.Exists(previous)) File.Delete(previous);
                    File.Move(logPath, previous);
                }
                var suffix = detail == null ? "" : "\t" + detail.Replace('\r', ' ').Replace('\n', ' ').Replace('\t', ' ');
                File.AppendAllText(logPath, DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture) + "\t" + name + suffix + Environment.NewLine);
            }
            catch (IOException error) { System.Diagnostics.Trace.TraceWarning("Sacred launcher log: " + error.GetType().Name); }
            catch (UnauthorizedAccessException error) { System.Diagnostics.Trace.TraceWarning("Sacred launcher log: " + error.GetType().Name); }
        }

        private string Option(string key, string fallback)
        {
            string value;
            return options.TryGetValue(key, out value) ? value : fallback;
        }

        private void Change(string key, string value)
        {
            options[key] = value;
            changed.Add(key);
        }

        private void Note(string words)
        {
            fields.Children.Add(new TextBlock { Text = words, TextWrapping = TextWrapping.Wrap, Foreground = (Brush)window.FindResource("Muted"),
                Margin = new Thickness(0, 0, 0, 14) });
        }

        private void Toggle(string key, string label = null)
        {
            if (!options.ContainsKey(key)) return;
            var check = new CheckBox { Content = T(label ?? key), IsChecked = Option(key, "0") == "1", IsEnabled = !occupied };
            check.Checked += delegate { Change(key, "1"); };
            check.Unchecked += delegate { Change(key, "0"); };
            if (key == "dualstick")
            {
                check.Checked += delegate { RenderFields(); };
                check.Unchecked += delegate { RenderFields(); };
            }
            fields.Children.Add(check);
        }

        private sealed class Choice
        {
            internal string Value, Label;
            public override string ToString() { return Label; }
        }

        private static Choice ChoiceOf(string value, string label) { return new Choice { Value = value, Label = label }; }

        private void Select(string key, string label, IEnumerable<Choice> choices)
        {
            if (!options.ContainsKey(key)) return;
            PickLabel(T(label), options[key], choices, value => Change(key, value), false);
        }

        private void Pick(string label, string current, IEnumerable<Choice> choices, Action<string> change)
        {
            PickLabel(T(label), current, choices, change, label == "language_label");
        }

        private void PickLabel(string label, string current, IEnumerable<Choice> choices, Action<string> change, bool whilePlaying = false)
        {
            var pick = new ComboBox { IsEnabled = !occupied || (gameOpen && whilePlaying) };
            var rows = choices.ToList();
            var selected = rows.FirstOrDefault(choice => choice.Value == current);
            if (selected == null) { selected = ChoiceOf(current, current); rows.Add(selected); }
            pick.ItemsSource = rows;
            pick.SelectedItem = selected;
            pick.SelectionChanged += delegate { if (pick.SelectedItem is Choice) change(((Choice)pick.SelectedItem).Value); };
            AddField(label, pick);
        }

        private void Slider(string key)
        {
            if (!options.ContainsKey(key)) return;
            int value;
            if (!int.TryParse(options[key], out value)) return;
            VolumeSlider(key, 125, value, level => Change(key, level.ToString(CultureInfo.InvariantCulture)), 125);
        }

        private void VolumeSlider(string key, int maximum, int value, Action<int> change, int fullVolume = 100)
        {
            var slider = new Slider { Minimum = 0, Maximum = maximum, Value = value, SmallChange = 1, LargeChange = 6,
                TickFrequency = 1, IsSnapToTickEnabled = true, VerticalAlignment = VerticalAlignment.Center, IsEnabled = !occupied };
            var label = AddField(T(key), slider);
            Action show = delegate { label.Text = T(key) + " · " + (int)Math.Round(slider.Value * 100 / fullVolume) + " %"; };
            show();
            slider.ValueChanged += delegate { show(); change((int)slider.Value); };
        }

        private void Edit(string key, string value, Action<string> change)
        {
            var edit = new TextBox { Text = value, MaxLength = key == "port" ? 5 : 253,
                MaxWidth = key == "port" ? 110 : 425, Width = key == "port" ? 110 : double.NaN,
                HorizontalAlignment = key == "port" ? HorizontalAlignment.Left : HorizontalAlignment.Stretch, IsEnabled = !occupied };
            edit.TextChanged += delegate { change(edit.Text); };
            AddField(T(key), edit);
        }

        private TextBlock AddField(string words, Control control)
        {
            var row = new Grid { Margin = new Thickness(0, 0, 0, 11), MinHeight = 34 };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(55, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(45, GridUnitType.Star) });
            var label = new TextBlock { Text = words, Margin = new Thickness(0, 0, 12, 0), FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center };
            AutomationProperties.SetName(control, words);
            Grid.SetColumn(control, 1);
            row.Children.Add(label);
            row.Children.Add(control);
            fields.Children.Add(row);
            return label;
        }

        private void Button(string caption, RoutedEventHandler handle, bool enabled = true)
        {
            var button = new Button { Content = caption, HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(0, 0, 0, 12), Style = (Style)window.FindResource("Action"), IsEnabled = enabled };
            button.Click += handle;
            fields.Children.Add(button);
        }

        private sealed class WindowOwner : Forms.IWin32Window
        {
            public IntPtr Handle { get; private set; }
            internal WindowOwner(IntPtr handle) { Handle = handle; }
        }
    }

    static class Program
    {
        [STAThread]
        private static void Main(string[] args)
        {
            var app = new Application();
            var directory = Environment.GetEnvironmentVariable(VoicePreferences.ProfileDirectoryVariable);
            if (string.IsNullOrWhiteSpace(directory)) directory = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SacredGoldLauncher");
            var invitation = args.Length == 2 && args[0] == "--invite" ? GameInvitation.Parse(args[1]) : null;
            try { app.Run(new Launcher(directory, args.Length == 1 ? args[0] : null, invitation).Window); }
            catch (Exception error) { MessageBox.Show(error.Message, "Sacred Gold", MessageBoxButton.OK, MessageBoxImage.Error); }
        }
    }
}
