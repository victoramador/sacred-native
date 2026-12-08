using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace SacredWindows
{
    sealed class SaveVersion
    {
        internal readonly string Slot, Hash, Parent, Id;
        internal readonly long Sequence;
        internal readonly string[] Parents;
        internal string Key { get { return Sequence.ToString(CultureInfo.InvariantCulture) + "." + Hash; } }

        internal SaveVersion(string slot, string hash, string parent, long sequence, string id,
            IEnumerable<string> mergeParents = null)
        {
            Slot = slot; Hash = hash; Parent = parent; Sequence = sequence; Id = id;
            Parents = (string.IsNullOrEmpty(parent) ? Enumerable.Empty<string>() : new[] { parent })
                .Concat(mergeParents ?? Enumerable.Empty<string>()).Distinct(StringComparer.Ordinal).ToArray();
        }
    }

    interface ISaveCloud
    {
        string Account { get; }
        IEnumerable<SaveVersion> List();
        byte[] Download(SaveVersion version);
        void Upload(SaveVersion version, byte[] payload);
    }

    sealed class SyncResult
    {
        internal int Sent, Received, Conflicts;
    }

    static class SaveSync
    {
        internal const int MaxSave = 32 * 1024 * 1024;
        internal const int MaxAdditionalParents = 25;
        internal static readonly Regex Slot = new Regex(
            @"^(GAME[0-9]{2}\.PAK|HERO[0-9]{2}\.PAX|SAVE[0-9]{2}\.PAK|GAMEF[0-9]\.PAK)$",
            RegexOptions.CultureInvariant | RegexOptions.IgnoreCase);
        internal static readonly Regex Hash = new Regex(@"^[0-9a-f]{64}$", RegexOptions.CultureInvariant);
        internal static readonly Regex Key = new Regex(@"^[1-9][0-9]{0,8}\.[0-9a-f]{64}$", RegexOptions.CultureInvariant);

        internal static string Digest(byte[] bytes)
        {
            using (var sha = SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
        }

        private static bool DescendsFrom(SaveVersion head, string anchor, Dictionary<string, SaveVersion> history)
        {
            var pending = new Queue<string>();
            var visited = new HashSet<string>(StringComparer.Ordinal);
            pending.Enqueue(head.Key);
            while (pending.Count != 0)
            {
                var key = pending.Dequeue();
                if (key == anchor) return true;
                SaveVersion version;
                if (visited.Add(key) && history.TryGetValue(key, out version))
                    foreach (var parent in version.Parents) pending.Enqueue(parent);
            }
            return false;
        }

        internal static bool ValidParent(string key, long sequence)
        {
            return Key.IsMatch(key ?? "") &&
                long.Parse(key.Substring(0, key.IndexOf('.')), CultureInfo.InvariantCulture) < sequence;
        }

        private static string Anchor(string path)
        {
            if (!File.Exists(path)) return "";
            var value = File.ReadAllText(path).Trim();
            return Key.IsMatch(value) ? value : "";
        }

        internal static byte[] ReadLimited(Stream stream, int limit)
        {
            using (var bytes = new MemoryStream())
            {
                var buffer = new byte[32768];
                int count;
                while ((count = stream.Read(buffer, 0, buffer.Length)) > 0)
                {
                    if (bytes.Length + count > limit) throw new IOException("Save or response exceeds the size limit.");
                    bytes.Write(buffer, 0, count);
                }
                return bytes.ToArray();
            }
        }

        internal static void WriteAtomic(string path, byte[] bytes)
        {
            string directory = Path.GetDirectoryName(path);
            Directory.CreateDirectory(directory);
            string temporary = Path.Combine(directory, Guid.NewGuid().ToString("N") + ".tmp");
            try
            {
                using (var file = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    file.Write(bytes, 0, bytes.Length);
                    file.Flush(true);
                }
                if (File.Exists(path)) File.Replace(temporary, path, null);
                else File.Move(temporary, path);
            }
            finally { if (File.Exists(temporary)) File.Delete(temporary); }
        }

        private static string RecoveryFileName(string slot, string hash)
        {
            int dot = slot.IndexOf('.');
            string stem = dot > 0 ? slot.Substring(0, dot) : slot;
            return stem + "-" + hash.Substring(0, Math.Min(16, hash.Length)) + ".bak";
        }

        private static string BackupPath(string state, string slot, string hash)
        {
            return Path.Combine(state, "recovery", RecoveryFileName(slot, hash));
        }

        private static bool PreferPath(string candidatePath, string currentPath)
        {
            string candidateDir = Path.GetFileName(Path.GetDirectoryName(candidatePath)) ?? "";
            string currentDir = Path.GetFileName(Path.GetDirectoryName(currentPath)) ?? "";
            if (string.Equals(candidateDir, "SAVE", StringComparison.OrdinalIgnoreCase)
                && !string.Equals(currentDir, "SAVE", StringComparison.OrdinalIgnoreCase)) return true;
            if (!string.Equals(candidateDir, "SAVE", StringComparison.OrdinalIgnoreCase)
                && string.Equals(currentDir, "SAVE", StringComparison.OrdinalIgnoreCase)) return false;
            return File.GetLastWriteTimeUtc(candidatePath) >= File.GetLastWriteTimeUtc(currentPath);
        }

        internal static string GameFolder(string saveFolderOrGame)
        {
            string leaf = Path.GetFileName(saveFolderOrGame.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
            if (string.Equals(leaf, "save", StringComparison.OrdinalIgnoreCase)
                || string.Equals(leaf, "SAVE", StringComparison.OrdinalIgnoreCase))
            {
                string parent = Path.GetDirectoryName(saveFolderOrGame);
                if (!string.IsNullOrEmpty(parent)) return parent;
            }
            return saveFolderOrGame;
        }

        internal static Dictionary<string, string> LocalFiles(string gameFolder)
        {
            gameFolder = GameFolder(gameFolder);
            var files = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (string folderName in new[] { "save", "SAVE" })
            {
                string folder = Path.Combine(gameFolder, folderName);
                if (!Directory.Exists(folder)) continue;
                foreach (string path in Directory.GetFiles(folder))
                {
                    var name = Path.GetFileName(path).ToUpperInvariant();
                    if (!Slot.IsMatch(name)) continue;
                    if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
                        throw new IOException("An ambiguous save file was found.");
                    string existing;
                    if (!files.TryGetValue(name, out existing) || PreferPath(path, existing))
                        files[name] = path;
                }
            }
            return files;
        }

        internal static string WriteFolder(string gameFolder)
        {
            gameFolder = GameFolder(gameFolder);
            string upper = Path.Combine(gameFolder, "SAVE");
            if (Directory.Exists(upper)) return upper;
            string lower = Path.Combine(gameFolder, "save");
            Directory.CreateDirectory(lower);
            return lower;
        }

        private static byte[] CheckedDownload(ISaveCloud store, SaveVersion version)
        {
            var bytes = store.Download(version);
            if (bytes.Length == 0 || bytes.Length > MaxSave || Digest(bytes) != version.Hash)
                throw new IOException("Drive returned a damaged save.");
            return bytes;
        }

        internal static SyncResult Run(ISaveCloud store, string saveFolder, string state, bool sendOnly)
        {
            Directory.CreateDirectory(state);
            using (var gate = new FileStream(Path.Combine(state, "sync.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None))
            {
                var result = new SyncResult();
                var account = Path.Combine(state, Digest(Encoding.UTF8.GetBytes(store.Account)));
                var cloud = store.List().GroupBy(item => item.Slot).ToDictionary(group => group.Key, group => group.ToList());
                var files = LocalFiles(saveFolder);
                string writeFolder = WriteFolder(saveFolder);

                foreach (string slot in files.Keys.Union(cloud.Keys).OrderBy(name => name, StringComparer.Ordinal))
                {
                    List<SaveVersion> versions;
                    if (!cloud.TryGetValue(slot, out versions)) versions = new List<SaveVersion>();
                    var history = versions.GroupBy(item => item.Key).ToDictionary(group => group.Key, group => group.First());
                    var parents = new HashSet<string>(versions.SelectMany(item => item.Parents));
                    var heads = history.Values.Where(item => !parents.Contains(item.Key)).ToList();
                    var distinct = heads.GroupBy(item => item.Hash).Select(group => group.OrderByDescending(item => item.Sequence).First()).ToList();
                    string path;
                    files.TryGetValue(slot, out path);
                    string anchorPath = Path.Combine(account, slot + ".txt");
                    string anchor = Anchor(anchorPath);
                    string anchorHash = anchor.Length > 0 ? anchor.Substring(anchor.IndexOf('.') + 1) : "";
                    byte[] local = null;
                    if (path != null)
                        using (var source = File.OpenRead(path)) local = ReadLimited(source, MaxSave);
                    if (local != null && local.Length == 0) throw new IOException("An empty save file was found.");
                    string localHash = local == null ? "" : Digest(local);
                    var match = distinct.FirstOrDefault(item => item.Hash == localHash);
                    if (match != null) WriteAtomic(anchorPath, Encoding.ASCII.GetBytes(match.Key));
                    else if (!sendOnly && distinct.Count == 1 && (local == null ||
                             (localHash == anchorHash && DescendsFrom(distinct[0], anchor, history))))
                    {
                        var remote = distinct[0];
                        byte[] incoming = CheckedDownload(store, remote);
                        if (local != null) WriteAtomic(BackupPath(state, slot, localHash), local);
                        WriteAtomic(path ?? Path.Combine(writeFolder, slot), incoming);
                        WriteAtomic(anchorPath, Encoding.ASCII.GetBytes(remote.Key));
                        result.Received++;
                        continue;
                    }
                    else if (local != null && (localHash != anchorHash || !history.ContainsKey(anchor)))
                    {
                        long sequence = anchor.Length == 0 ? 1 :
                            long.Parse(anchor.Substring(0, anchor.IndexOf('.')), CultureInfo.InvariantCulture) + 1;
                        if (sequence > 999999999) throw new IOException("Drive version count exceeded.");
                        var version = new SaveVersion(slot, localHash, anchor, sequence, "");
                        store.Upload(version, local);
                        WriteAtomic(anchorPath, Encoding.ASCII.GetBytes(version.Key));
                        result.Sent++;
                        distinct.RemoveAll(item => item.Key == anchor);
                        distinct.Add(version);
                    }
                    if (distinct.Count > 1)
                    {
                        result.Conflicts++;
                        foreach (var alternative in distinct.Where(item => item.Hash != localHash))
                        {
                            string backup = BackupPath(state, slot, alternative.Hash);
                            if (!File.Exists(backup)) WriteAtomic(backup, CheckedDownload(store, alternative));
                        }
                    }
                }
                return result;
            }
        }
    }
}
