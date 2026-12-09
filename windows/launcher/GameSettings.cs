using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace SacredWindows
{
    public sealed class GameRunningException : InvalidOperationException
    {
        internal GameRunningException() : base("Cierra esta copia de Sacred Gold antes de continuar.") { }
    }

    public sealed class GameSettings
    {
        private const string KnownClientSha256 = "DB9B86A44C8C1CC8C5ED9E3F427121AB8B4ED62760861E58995F10AF9D971E74";
        private const string DisplaySection = "Display";
        private const string OriginalLanguage = "NATIVE_ORIGINAL_LANGUAGE";
        private static readonly string[] TextLanguages = { "US", "FR", "DE", "IT", "SP" };

        private static readonly Option[] StockOptions = {
            new Option("music", "MUSICVOLUME", 64, 125),
            new Option("effects", "SFXVOLUME", 64, 125),
            new Option("speech", "VOICEVOLUME", 64, 125),
            new Option("sound", "SOUND", 1, 1),
            new Option("autosave", "AUTOSAVE", 0, 1),
            new Option("potions", "SHOWPOTIONS", 1, 1),
            new Option("pickup_filter", "PICKUPAUTO", 0, 2),
            new Option("track", "AUTOTRACKENEMY", 1, 1),
            new Option("shake", "SCREEN_QUAKE", 1, 1),
            new Option("showmovie", "SHOWMOVIE", 1, 1),
            new Option("detail", "DETAILLEVEL", 2, 2)
        };

        private static readonly Option[] DisplayOptions = {
            new Option("fps", "FpsLimit", 60, 1000),
            new Option("menufps", "FpsLimitMenu", 30, 1000),
            new Option("backgroundfps", "FpsLimitInactive", 20, 1000),
            new Option("vsync", "VSync", 1, 1)
        };

        private static readonly Option[] ControllerOptions = {
            new Option("pad_deadzone", "Deadzone", 24, 90),
            new Option("pad_speed", "CursorSpeed", 900, 5000)
        };

        public string Folder { get; private set; }
        public string Executable { get; private set; }
        public bool Supported { get; private set; }
        public bool KnownClient { get; private set; }
        public bool HasSacredBild { get; private set; }
        public bool HasDualStick { get; private set; }
        public bool HasFpsOverlay { get; private set; }
        public bool HasButtonRemap { get; private set; }
        public bool HasWorldTexturePack { get; private set; }
        public bool HasWorldTexturePack4x { get; private set; }
        public bool CanSelectWorldTextureScale { get; private set; }
        public bool CanSelectGameLanguage { get; private set; }

        public GameSettings(string folder)
        {
            Folder = String.Empty;
            Executable = String.Empty;
            if (String.IsNullOrWhiteSpace(folder)) return;
            try { Folder = Path.GetFullPath(folder); }
            catch (ArgumentException) { return; }
            catch (NotSupportedException) { return; }
            catch (PathTooLongException) { return; }
            Executable = Path.Combine(Folder, "Sacred.exe");
            KnownClient = IsKnownClient();
            Supported = (KnownClient || IsOriginalClient()) && File.Exists(Path.Combine(Folder, "granny.dll")) &&
                File.Exists(Path.Combine(Folder, "tincat2.dll")) && File.Exists(Path.Combine(Folder, "PAK", "texture.pak"));
            string directDraw = Path.Combine(Folder, "ddraw.dll");
            if (File.Exists(directDraw))
            {
                try
                {
                    HasSacredBild = String.Equals(FileVersionInfo.GetVersionInfo(directDraw).ProductName,
                        "SacredBild", StringComparison.OrdinalIgnoreCase);
                    if (HasSacredBild)
                    {
                        CanSelectGameLanguage = ContainsMarker(directDraw, "Language: text from");
                        HasDualStick = ContainsMarker(directDraw, "SacredBild_DualStick_V1");
                        HasFpsOverlay = ContainsMarker(directDraw, "SacredBild_ShowFps_V1");
                        HasButtonRemap = HasDualStick && ContainsMarker(directDraw, "SacredBild_ButtonRemap_V1");
                        if (ContainsMarker(directDraw, "sacred-world-textures"))
                        {
                            HasWorldTexturePack = HasTextureIndex("HD-Textures", "2");
                            CanSelectWorldTextureScale = ContainsMarker(directDraw, "HD-Textures-4x");
                            HasWorldTexturePack4x = CanSelectWorldTextureScale && HasTextureIndex("HD-Textures-4x", "4");
                        }
                    }
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }

        private bool HasTextureIndex(string directory, string scale)
        {
            try
            {
                using (var index = new StreamReader(Path.Combine(Folder, directory, "texture-index.txt")))
                    return index.ReadLine() == "sacred-world-textures 1 " + scale && !String.IsNullOrEmpty(index.ReadLine());
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }

        private bool IsOriginalClient()
        {
            if (!File.Exists(Executable)) return false;
            try
            {
                var version = FileVersionInfo.GetVersionInfo(Executable);
                return String.Equals(version.OriginalFilename, "Sacred.exe", StringComparison.OrdinalIgnoreCase) &&
                    version.FileMajorPart == 2 && version.FileMinorPart == 0 &&
                    version.FileBuildPart == 2 && version.FilePrivatePart == 28;
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
            catch (System.ComponentModel.Win32Exception) { return false; }
        }

        private bool IsKnownClient()
        {
            if (!File.Exists(Executable)) return false;
            try
            {
                using (FileStream binary = File.OpenRead(Executable))
                using (SHA256 sha = SHA256.Create())
                    return BitConverter.ToString(sha.ComputeHash(binary)).Replace("-", "") == KnownClientSha256;
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }

        private static bool ContainsMarker(string file, string tag)
        {
            byte[] pattern = Encoding.ASCII.GetBytes(tag);
            byte[] buffer = new byte[65536];
            int matched = 0, count;
            using (var stream = File.OpenRead(file))
            {
                while ((count = stream.Read(buffer, 0, buffer.Length)) != 0)
                {
                    for (int i = 0; i < count; i++)
                    {
                        byte value = buffer[i];
                        matched = value == pattern[matched] ? matched + 1 : value == pattern[0] ? 1 : 0;
                        if (matched == pattern.Length) return true;
                    }
                }
            }
            return false;
        }

        public Dictionary<string, string> ReadOptions()
        {
            Dictionary<string, string> options = new Dictionary<string, string>(StringComparer.Ordinal);
            ConfigText stock = ConfigText.Load(Folder, "Settings.cfg");
            string language = stock.Value(null, "LANGUAGE", ':');
            string original = stock.Value(null, OriginalLanguage, ':');
            if (CanSelectGameLanguage)
                options["game_language"] = original != null && language != original &&
                    HasGameText(language) ? language : "original";
            ReadOptions(options, stock, null, ':', StockOptions);
            options["fullscreen"] = ReadNumber(stock.Value(null, "FULLSCREEN", ':'), 0, 1);
            if (HasSacredBild)
            {
                ConfigText display = ConfigText.Load(Folder, "SacredBild.ini");
                ReadOptions(options, display, DisplaySection, '=', DisplayOptions);
                string mode = display.Value(DisplaySection, "Fullscreen", '=');
                options["fullscreen"] = String.Equals(mode, "fit", StringComparison.OrdinalIgnoreCase) ? "1"
                    : String.Equals(mode, "stretch", StringComparison.OrdinalIgnoreCase) ? "2" : ReadNumber(mode, 0, 2);
                options["resolution"] = ReadDimension(display.Value(DisplaySection, "Width", '='), 1024) + "x" +
                    ReadDimension(display.Value(DisplaySection, "Height", '='), 768);
                decimal scale;
                options["uiscale"] = TryScale(display.Value("UI", "Scale", '='), out scale) ? FormatScale(scale) : "0";
                options["uiscalemode"] = String.Equals(display.Value("UI", "ScaleMode", '='), "Full",
                    StringComparison.OrdinalIgnoreCase) ? "Full" : "InGame";
                options["zoomwheel"] = ReadNumber(display.Value("Camera", "ZoomWheel", '='), 1, 1);
                options["gamepad"] = ReadSwitch(display.Value("Controller", "Enabled", '='), true);
                ReadOptions(options, display, "Controller", '=', ControllerOptions);
                if (HasDualStick)
                    options["dualstick"] = ReadSwitch(display.Value("Controller", "DualStick", '='), true);
                if (HasButtonRemap)
                {
                    foreach (string button in PadBindings.Buttons)
                        options[PadBindings.Key(button)] = PadBindings.ReadAction(display.Value(PadBindings.Section, button, '='));
                }
                if (UsesDirect3D9(display))
                {
                    options["texture_filter"] = ReadTextureFilter(display.Value("Render", "TextureFilter", '='));
                    string enabled = ReadSwitch(display.Value("Render", "WorldTexturePack", '='), true);
                    if (CanSelectWorldTextureScale && (HasWorldTexturePack || HasWorldTexturePack4x))
                    {
                        string textureScale = display.Value("Render", "WorldTextureScale", '=');
                        if (textureScale != "0" && textureScale != "2" && textureScale != "4") textureScale = enabled == "1" ? "2" : "0";
                        if (textureScale == "4" && !HasWorldTexturePack4x) textureScale = "2";
                        if (textureScale == "2" && !HasWorldTexturePack) textureScale = "0";
                        options["world_texture_scale"] = textureScale;
                    }
                    else if (!CanSelectWorldTextureScale && HasWorldTexturePack)
                        options["world_texture_pack"] = enabled;
                    if (HasFpsOverlay)
                        options["show_fps"] = ReadSwitch(display.Value(DisplaySection, "ShowFps", '='), false);
                }
            }
            return options;
        }

        public void SaveOptions(IReadOnlyDictionary<string, string> options)
        {
            if (options == null) throw new ArgumentNullException("options");
            RequireSupported();
            EnsureNotRunning();
            ConfigText stock = ConfigText.Load(Folder, "Settings.cfg");
            ConfigText display = HasSacredBild ? ConfigText.Load(Folder, "SacredBild.ini") : null;
            SetOptions(options, stock, null, ':', StockOptions);
            string value;
            if (options.TryGetValue("game_language", out value))
            {
                if (!CanSelectGameLanguage || (value != "original" &&
                    (Array.IndexOf(TextLanguages, value) < 0 || !HasGameText(value))))
                    throw new ArgumentException("Game language files are unavailable.", "game_language");
                string original = stock.Value(null, OriginalLanguage, ':') ??
                    stock.Value(null, "LANGUAGE", ':') ?? "DE";
                stock.Set(null, OriginalLanguage, ':', original);
                stock.Set(null, "LANGUAGE", ':', value == "original" ? original : value);
            }
            else if (CanSelectGameLanguage)
            {
                string original = stock.Value(null, OriginalLanguage, ':');
                string language = stock.Value(null, "LANGUAGE", ':');
                if (original != null && original != language && !HasGameText(language))
                    stock.Set(null, "LANGUAGE", ':', original);
            }
            if (options.TryGetValue("fullscreen", out value))
            {
                string mode = RequireNumber("fullscreen", value, HasSacredBild ? 2 : 1);
                stock.Set(null, "FULLSCREEN", ':', HasSacredBild ? "0" : mode);
                if (display != null) display.Set(DisplaySection, "Fullscreen", '=', mode);
            }
            if (display != null)
            {
                if (options.TryGetValue("resolution", out value))
                {
                    string[] size = (value ?? String.Empty).ToLowerInvariant().Split('x');
                    if (size.Length != 2) throw new ArgumentException("Resolución no válida.", "resolution");
                    string width = ReadDimension(RequireNumber("resolution", size[0], 16384), 1024);
                    string height = ReadDimension(RequireNumber("resolution", size[1], 16384), 768);
                    display.Set(DisplaySection, "Width", '=', width);
                    display.Set(DisplaySection, "Height", '=', height);
                }
                SetOptions(options, display, DisplaySection, '=', DisplayOptions);
                if (options.TryGetValue("uiscale", out value))
                {
                    decimal scale;
                    if (!TryScale(value, out scale)) throw new ArgumentException("Escala de interfaz no válida.", "uiscale");
                    display.Set("UI", "Scale", '=', FormatScale(scale));
                }
                if (options.TryGetValue("uiscalemode", out value))
                {
                    if (value != "Full" && value != "InGame")
                        throw new ArgumentException("Modo de escala de interfaz no válido.", "uiscalemode");
                    display.Set("UI", "ScaleMode", '=', value);
                }
                if (options.TryGetValue("zoomwheel", out value))
                    display.Set("Camera", "ZoomWheel", '=', RequireNumber("zoomwheel", value, 1));
                if (options.TryGetValue("gamepad", out value))
                    display.Set("Controller", "Enabled", '=', RequireNumber("gamepad", value, 1));
                SetOptions(options, display, "Controller", '=', ControllerOptions);
                if (HasDualStick)
                {
                    if (options.TryGetValue("dualstick", out value))
                        display.Set("Controller", "DualStick", '=', RequireNumber("dualstick", value, 1));
                    else if (display.Value("Controller", "DualStick", '=') == null)
                        display.Set("Controller", "DualStick", '=', "1");
                }
                if (HasButtonRemap)
                {
                    foreach (string button in PadBindings.Buttons)
                    {
                        if (!options.TryGetValue(PadBindings.Key(button), out value)) continue;
                        if (PadBindings.ReadAction(value) != value)
                            throw new ArgumentException("Asignación del mando no válida.", button);
                        display.Set(PadBindings.Section, button, '=', value);
                    }
                }
                if (UsesDirect3D9(display) && options.TryGetValue("texture_filter", out value))
                {
                    if (value != "Point" && value != "Sharp" && value != "Bilinear")
                        throw new ArgumentException("Filtro de texturas no válido.", "texture_filter");
                    display.Set("Render", "TextureFilter", '=', value);
                }
                if (HasFpsOverlay && UsesDirect3D9(display) && options.TryGetValue("show_fps", out value))
                    display.Set(DisplaySection, "ShowFps", '=', RequireNumber("show_fps", value, 1));
                if (HasWorldTexturePack && UsesDirect3D9(display) && options.TryGetValue("world_texture_pack", out value))
                    display.Set("Render", "WorldTexturePack", '=', RequireNumber("world_texture_pack", value, 1));
                if (CanSelectWorldTextureScale && UsesDirect3D9(display) && options.TryGetValue("world_texture_scale", out value))
                {
                    if (value != "0" && !(value == "2" && HasWorldTexturePack) && !(value == "4" && HasWorldTexturePack4x))
                        throw new ArgumentException("Escala de texturas no disponible.", "world_texture_scale");
                    display.Set("Render", "WorldTextureScale", '=', value);
                    display.Set("Render", "WorldTexturePack", '=', value == "0" ? "0" : "1");
                }
                display.Set("Launcher", "HideSettingsWindow", '=', "1");
            }
            byte[] writtenStock = stock.Save();
            try
            {
                if (display != null) display.Save();
            }
            catch (Exception failure)
            {
                if (writtenStock != null)
                {
                    try { stock.Restore(writtenStock); }
                    catch (Exception rollback)
                    {
                        throw new AggregateException("No se pudo completar la escritura ni restaurar Settings.cfg.", failure, rollback);
                    }
                }
                throw;
            }
        }

        public bool HasGameText(string code)
        {
            if (!CanSelectGameLanguage || Array.IndexOf(TextLanguages, code) < 0) return false;
            try
            {
                using (var stream = File.OpenRead(Path.Combine(Folder, "scripts", code, "global.res")))
                using (var input = new BinaryReader(stream))
                {
                    if (stream.Length < 20 || stream.Length > 64 * 1024 * 1024) return false;
                    uint count = input.ReadUInt32(), previous = 0;
                    if (count == 0 || count > (stream.Length - 4) / 16) return false;
                    for (uint i = 0; i < count; i++)
                    {
                        uint id = input.ReadUInt32(), offset = input.ReadUInt32();
                        input.ReadUInt32();
                        uint size = input.ReadUInt32();
                        if ((i != 0 && id <= previous) || 4L + offset + size > stream.Length) return false;
                        previous = id;
                    }
                    return true;
                }
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }

        public string OriginalLanguageCode()
        {
            ConfigText stock = ConfigText.Load(Folder, "Settings.cfg");
            return stock.Value(null, OriginalLanguage, ':') ?? stock.Value(null, "LANGUAGE", ':') ?? "DE";
        }

        public Process Start()
        {
            RequireSupported();
            EnsureNotRunning(true);
            return Process.Start(new ProcessStartInfo
            {
                FileName = Executable,
                WorkingDirectory = Folder,
                UseShellExecute = false
            });
        }

        private void RequireSupported()
        {
            if (!Supported || !File.Exists(Executable))
                throw new InvalidOperationException("Selecciona una instalación completa de Sacred Gold 2.28.");
        }

        internal void EnsureNotRunning(bool anyInstallation = false)
        {
            foreach (Process running in Process.GetProcessesByName("Sacred"))
            {
                using (running)
                {
                    // The Windows game refuses to open a second instance, even from a different installation.
                    if (anyInstallation && !running.HasExited) throw new GameRunningException();
                    string path;
                    try { path = running.MainModule.FileName; }
                    catch (InvalidOperationException) { continue; }
                    catch (System.ComponentModel.Win32Exception) { continue; }
                    if (String.Equals(path, Executable, StringComparison.OrdinalIgnoreCase))
                        throw new GameRunningException();
                }
            }
        }

        private static void ReadOptions(Dictionary<string, string> options, ConfigText file, string section, char separator,
                                        IEnumerable<Option> entries)
        {
            foreach (Option option in entries)
                options.Add(option.Name, ReadNumber(file.Value(section, option.Key, separator), option.Default, option.Maximum));
        }

        private static void SetOptions(IReadOnlyDictionary<string, string> options, ConfigText file, string section, char separator,
                                       IEnumerable<Option> entries)
        {
            foreach (Option option in entries)
            {
                string value;
                if (options.TryGetValue(option.Name, out value))
                    file.Set(section, option.Key, separator, RequireNumber(option.Name, value, option.Maximum));
            }
        }

        private static bool TryNumber(string value, int maximum, out int number)
        {
            return Int32.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out number) && number <= maximum;
        }

        private static string ReadNumber(string value, int fallback, int maximum)
        {
            int number;
            return (TryNumber(value, maximum, out number) ? number : fallback).ToString(CultureInfo.InvariantCulture);
        }

        private static string ReadSwitch(string value, bool fallback)
        {
            switch ((value ?? "").ToLowerInvariant())
            {
                case "1":
                case "true":
                case "yes":
                case "on":
                    return "1";
                case "0":
                case "false":
                case "no":
                case "off":
                    return "0";
                default:
                    return fallback ? "1" : "0";
            }
        }

        private static bool UsesDirect3D9(ConfigText display)
        {
            string backend = display.Value("DDraw", "Backend", '=');
            return !String.Equals(backend, "chain", StringComparison.OrdinalIgnoreCase) &&
                !String.Equals(backend, "nvrhi", StringComparison.OrdinalIgnoreCase);
        }

        private static string ReadTextureFilter(string value)
        {
            return String.Equals(value, "Sharp", StringComparison.OrdinalIgnoreCase) ? "Sharp" :
                String.Equals(value, "Bilinear", StringComparison.OrdinalIgnoreCase) ? "Bilinear" : "Point";
        }

        private static string ReadDimension(string value, int minimum)
        {
            int number;
            if (!TryNumber(value, 16384, out number) || number == 0) return "0";
            return Math.Max(number, minimum).ToString(CultureInfo.InvariantCulture);
        }

        private static string RequireNumber(string name, string value, int maximum)
        {
            int number;
            if (!TryNumber(value, maximum, out number)) throw new ArgumentException("Valor de configuración fuera de rango.", name);
            return number.ToString(CultureInfo.InvariantCulture);
        }

        private static bool TryScale(string value, out decimal scale)
        {
            return Decimal.TryParse(value, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out scale);
        }

        private static string FormatScale(decimal scale)
        {
            return scale.ToString("0.############################", CultureInfo.InvariantCulture);
        }

        private sealed class Option
        {
            public readonly string Name, Key;
            public readonly int Default, Maximum;

            public Option(string name, string key, int fallback, int maximum)
            {
                Name = name;
                Key = key;
                Default = fallback;
                Maximum = maximum;
            }
        }

        private sealed class ConfigText
        {
            private static readonly Encoding ByteEncoding = Encoding.GetEncoding(28591);
            private static readonly Regex Section = new Regex(@"^\s*\[\s*([^\]]+?)\s*\]\s*(?:[;#].*)?$");
            private static readonly Regex Lines = new Regex(@"([^\r\n]*)(\r\n|\r|\n|$)");
            private readonly string path;
            private readonly byte[] original;
            private readonly Encoding encoding;
            private readonly int bomLength;
            private readonly string lineEnding = "\r\n";
            private readonly List<Line> lines = new List<Line>();
            private bool changed;

            private sealed class Line
            {
                public string Text, Ending;
            }

            public static ConfigText Load(string directory, string filename)
            {
                string path = String.IsNullOrEmpty(directory) ? null : Path.Combine(directory, filename);
                return new ConfigText(path);
            }

            private ConfigText(string path)
            {
                this.path = path;
                original = path != null && File.Exists(path) ? File.ReadAllBytes(path) : null;
                encoding = ByteEncoding;
                if (original == null) return;
                if (original.Length >= 3 && original[0] == 0xef && original[1] == 0xbb && original[2] == 0xbf)
                    bomLength = 3;
                else if (original.Length >= 2 && original[0] == 0xff && original[1] == 0xfe)
                {
                    bomLength = 2;
                    encoding = new UnicodeEncoding(false, false, true);
                }
                else if (original.Length >= 2 && original[0] == 0xfe && original[1] == 0xff)
                {
                    bomLength = 2;
                    encoding = new UnicodeEncoding(true, false, true);
                }
                string text = encoding.GetString(original, bomLength, original.Length - bomLength);
                foreach (Match line in Lines.Matches(text))
                {
                    if (line.Length == 0) continue;
                    string ending = line.Groups[2].Value;
                    if (lines.Count == 0 && ending.Length != 0) lineEnding = ending;
                    lines.Add(new Line { Text = line.Groups[1].Value, Ending = ending });
                }
            }

            public string Value(string section, string key, char separator)
            {
                string value = null, current = null;
                Regex field = Field(key, separator);
                foreach (Line line in lines)
                {
                    Match heading = Section.Match(line.Text);
                    if (heading.Success) current = heading.Groups[1].Value;
                    if (section != null && !SameSection(current, section)) continue;
                    Match match = field.Match(line.Text);
                    if (match.Success) value = match.Groups[2].Value;
                }
                return value;
            }

            public void Set(string section, string key, char separator, string value)
            {
                Regex field = Field(key, separator);
                string current = null;
                int insert = lines.Count;
                bool found = false, hasSection = section == null;
                for (int index = 0; index < lines.Count; index++)
                {
                    Line line = lines[index];
                    Match heading = Section.Match(line.Text);
                    if (heading.Success) current = heading.Groups[1].Value;
                    if (section != null && !SameSection(current, section)) continue;
                    hasSection = true;
                    insert = index + 1;
                    Match match = field.Match(line.Text);
                    if (!match.Success) continue;
                    found = true;
                    if (match.Groups[2].Value == value) continue;
                    line.Text = match.Groups[1].Value + value + match.Groups[3].Value;
                    changed = true;
                }
                if (found) return;
                if (!hasSection)
                {
                    if (lines.Count > 0 && lines[lines.Count - 1].Text.Length > 0) Insert(lines.Count, String.Empty);
                    Insert(lines.Count, "[" + section + "]");
                    insert = lines.Count;
                }
                Insert(insert, key + (separator == ':' ? " : " : "=") + value);
            }

            private void Insert(int index, string text)
            {
                if (index > 0 && lines[index - 1].Ending.Length == 0) lines[index - 1].Ending = lineEnding;
                lines.Insert(index, new Line { Text = text, Ending = lineEnding });
                changed = true;
            }

            private static bool SameSection(string left, string right)
            {
                return String.Equals(left, right, StringComparison.OrdinalIgnoreCase);
            }

            private static Regex Field(string key, char separator)
            {
                string pattern = @"^([ \t]*" + Regex.Escape(key) + @"[ \t]*" + Regex.Escape(separator.ToString()) +
                    @"[ \t]*)([^;#]*?)([ \t]*(?:[;#].*)?)$";
                return new Regex(pattern, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
            }

            public byte[] Save()
            {
                if (!changed) return null;
                StringBuilder text = new StringBuilder();
                foreach (Line line in lines) text.Append(line.Text).Append(line.Ending);
                byte[] encoded = encoding.GetBytes(text.ToString());
                byte[] contents = encoded;
                if (bomLength != 0)
                {
                    contents = new byte[bomLength + encoded.Length];
                    Buffer.BlockCopy(original, 0, contents, 0, bomLength);
                    Buffer.BlockCopy(encoded, 0, contents, bomLength, encoded.Length);
                }
                RequireCurrentContents(original);
                WriteAtomic(contents, original != null);
                return contents;
            }

            public void Restore(byte[] justWritten)
            {
                RequireCurrentContents(justWritten);
                if (original == null) File.Delete(path);
                else WriteAtomic(original, true);
            }

            private void RequireCurrentContents(byte[] expected)
            {
                byte[] current = File.Exists(path) ? File.ReadAllBytes(path) : null;
                if (expected == null && current == null) return;
                if (current != null && expected != null && current.Length == expected.Length)
                {
                    int index = 0;
                    while (index < current.Length && current[index] == expected[index]) index++;
                    if (index == current.Length) return;
                }
                throw new IOException(Path.GetFileName(path) + " cambió mientras se preparaban los ajustes.");
            }

            private void WriteAtomic(byte[] contents, bool replace)
            {
                string staged = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
                try
                {
                    using (FileStream stream = new FileStream(staged, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    {
                        stream.Write(contents, 0, contents.Length);
                        stream.Flush(true);
                    }
                    if (replace) File.Replace(staged, path, null);
                    else File.Move(staged, path);
                }
                finally
                {
                    if (File.Exists(staged)) File.Delete(staged);
                }
            }
        }
    }
}
