using System;
using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Xml;

namespace SacredVoice
{
    public enum VoiceMode { Off, PushToTalk, Always }

    public sealed class VoicePreferences
    {
        public const string ProfileDirectoryVariable = "SACRED_PC_LAUNCHER_PROFILE";
        public VoiceMode Mode { get; set; }
        public int MicrophoneGain { get; set; }
        public int ReceiveVolume { get; set; }

        internal VoicePreferences()
        {
            MicrophoneGain = ReceiveVolume = 100;
        }

        public static VoicePreferences Load(string profileDirectory = null)
        {
            return Read(PreferencesPath(profileDirectory));
        }

        public static VoicePreferences Update(string profileDirectory, Action<VoicePreferences> edit)
        {
            if (edit == null) throw new ArgumentNullException("edit");
            string path = PreferencesPath(profileDirectory);
            byte[] fingerprint;
            using (var hash = SHA256.Create())
                fingerprint = hash.ComputeHash(Encoding.UTF8.GetBytes(path.ToUpperInvariant()));
            using (var gate = new Mutex(false, @"Local\SacredGoldVoice-" + BitConverter.ToString(fingerprint).Replace("-", "")))
            {
                bool acquired = false;
                try
                {
                    try { acquired = gate.WaitOne(TimeSpan.FromSeconds(2)); }
                    catch (AbandonedMutexException) { acquired = true; }
                    if (!acquired) throw new IOException("The voice settings are busy.");
                    VoicePreferences result = Read(path);
                    edit(result);
                    if ((int)result.Mode < 0 || result.Mode > VoiceMode.Always) result.Mode = VoiceMode.Off;
                    result.MicrophoneGain = Math.Max(0, Math.Min(200, result.MicrophoneGain));
                    result.ReceiveVolume = Math.Max(0, Math.Min(100, result.ReceiveVolume));
                    result.Save(path);
                    return result;
                }
                finally { if (acquired) gate.ReleaseMutex(); }
            }
        }

        private static string PreferencesPath(string directory)
        {
            if (String.IsNullOrWhiteSpace(directory))
                directory = Environment.GetEnvironmentVariable(ProfileDirectoryVariable);
            if (String.IsNullOrWhiteSpace(directory))
                directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SacredGoldLauncher");
            return Path.GetFullPath(Path.Combine(directory, "voice.xml"));
        }

        private static VoicePreferences Read(string path)
        {
            var result = new VoicePreferences();
            if (!File.Exists(path)) return result;
            try
            {
                using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete))
                using (var reader = XmlReader.Create(stream, new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit }))
                {
                    if (reader.MoveToContent() != XmlNodeType.Element || reader.Name != "voice") return result;
                    result.Mode = (VoiceMode)ReadInt(reader.GetAttribute("mode"), 0, (int)VoiceMode.Always);
                    result.MicrophoneGain = ReadInt(reader.GetAttribute("micGain"), 100, 200);
                    result.ReceiveVolume = ReadInt(reader.GetAttribute("receiveVolume"), 100, 100);
                    reader.Skip();
                    if (reader.MoveToContent() != XmlNodeType.None) return new VoicePreferences();
                }
            }
            catch (XmlException) { return new VoicePreferences(); }
            catch (FileNotFoundException) { return new VoicePreferences(); }
            return result;
        }

        private static int ReadInt(string value, int fallback, int maximum)
        {
            int parsed;
            return Int32.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out parsed) && parsed <= maximum
                ? parsed : fallback;
        }

        private void Save(string path)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string staged = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try
            {
                using (var writer = XmlWriter.Create(staged))
                {
                    writer.WriteStartElement("voice");
                    writer.WriteAttributeString("mode", ((int)Mode).ToString(CultureInfo.InvariantCulture));
                    writer.WriteAttributeString("micGain", MicrophoneGain.ToString(CultureInfo.InvariantCulture));
                    writer.WriteAttributeString("receiveVolume", ReceiveVolume.ToString(CultureInfo.InvariantCulture));
                    writer.WriteEndElement();
                }
                if (File.Exists(path)) File.Replace(staged, path, null);
                else File.Move(staged, path);
            }
            finally { if (File.Exists(staged)) File.Delete(staged); }
        }
    }
}
