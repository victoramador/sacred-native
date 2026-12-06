using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace SacredWindows
{
    internal static class PadBindings
    {
        internal const string Section = "Controller.Remap";
        internal const string Default = "default";

        internal static readonly string[] Buttons =
            { "A", "B", "X", "Y", "LB", "RB", "LT", "RT", "L3", "R3", "BACK", "START", "UP", "DOWN", "LEFT", "RIGHT" };
        private static readonly string[] ButtonLabels =
            { "A / ✕", "B / ○", "X / □", "Y / △", "LB / L1", "RB / R1", "LT / L2", "RT / R2",
              "LS / L3", "RS / R3", "View / Create", "Menu / Options", "↑", "↓", "←", "→" };

        private static readonly string[] CommonActions =
            { Default, "none", "left-click", "right-click", "heal", "concentration", "antidote", "heal-hirelings",
              "overview", "world-map", "inventory", "collect", "back", "pause", "stand-still", "show-items",
              "nav-up", "nav-down", "nav-left", "nav-right", "previous-tab", "next-tab", "left-window", "right-window" };
        internal static readonly string[] Actions = CommonActions
            .Concat(Enumerable.Range(1, 5).Select(slot => "weapon-" + slot))
            .Concat(Enumerable.Range(1, 5).Select(slot => "art-" + slot)).ToArray();
        private static readonly HashSet<string> Valid = new HashSet<string>(Actions, StringComparer.Ordinal);

        internal static string Key(string button) { return "pad:" + button; }

        internal static string ReadAction(string value)
        {
            string action = (value ?? "").Trim().ToLowerInvariant();
            return Valid.Contains(action) ? action : Default;
        }

        internal static string ButtonLabel(int index, Func<string, string> translate)
        {
            return index < 12 ? ButtonLabels[index] : String.Format(translate("pad_dpad"), ButtonLabels[index]);
        }

        internal static string ActionLabel(string action, Func<string, string> translate)
        {
            if (action.StartsWith("weapon-", StringComparison.Ordinal) || action.StartsWith("art-", StringComparison.Ordinal))
            {
                int separator = action.IndexOf('-');
                int slot = Int32.Parse(action.Substring(separator + 1), CultureInfo.InvariantCulture);
                return String.Format(translate("pad_" + action.Substring(0, separator)), slot);
            }
            switch (action)
            {
                case "heal-hirelings": return translate("pad_hirelings");
                case "stand-still": return translate("pad_still");
                default: return translate("pad_" + action.Replace('-', '_'));
            }
        }
    }
}
