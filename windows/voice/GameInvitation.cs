using System;
using System.Globalization;
using System.Net;
using System.Text.RegularExpressions;

namespace SacredVoice
{
    internal sealed class GameInvitation
    {
        internal const string EnvironmentKey = "SACRED_JOIN_INVITATION";
        internal const string Protocol = "sacrednative";
        private static readonly Regex CodePattern = new Regex(
            @"^(?:sacrednative://join/v1/|https?://victoramador\.github\.io/sacred-native-invite/#v1/)([0-9]{1,3}(?:\.[0-9]{1,3}){3})/([0-9]{1,5})/([0-4])(?:/([a-fA-F0-9]{32}))?[ \t]*$",
            RegexOptions.Multiline | RegexOptions.CultureInvariant);

        internal string Host { get; private set; }
        internal string Port { get; private set; }
        internal string Difficulty { get; private set; }
        internal string VoiceKey { get; private set; }
        internal string Code { get; private set; }

        internal static GameInvitation Parse(string text)
        {
            if (text == null || text.Length > 4096) return null;
            var matches = CodePattern.Matches(text.Replace("\r\n", "\n").Trim());
            if (matches.Count != 1) return null;
            var match = matches[0];
            var host = match.Groups[1].Value;
            IPAddress address;
            if (!IPAddress.TryParse(host, out address) || address.ToString() != host) return null;
            var firstByte = address.GetAddressBytes()[0];
            if (firstByte == 0 || firstByte == 127 || firstByte >= 224) return null;
            int port = int.Parse(match.Groups[2].Value, CultureInfo.InvariantCulture);
            if (port < 1 || port > 65535) return null;
            return new GameInvitation { Host = host, Port = port.ToString(CultureInfo.InvariantCulture),
                Difficulty = match.Groups[3].Value, VoiceKey = match.Groups[4].Value, Code = match.Value.TrimEnd() };
        }
    }
}
