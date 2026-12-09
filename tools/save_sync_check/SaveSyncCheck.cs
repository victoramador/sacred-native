using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace SacredWindows
{
    // Runs the real Windows SaveSync against a fake Drive store. Compiled by tools/test_save_sync.py.
    static class SaveSyncCheck
    {
        static readonly Regex Recovery = new Regex(@"^(GAME|HERO|SAVE|GAMEF)[0-9]{1,2}-[0-9a-f]{16}\.bak$");

        sealed class FakeCloud : ISaveCloud
        {
            internal readonly List<SaveVersion> Versions = new List<SaveVersion>();
            internal readonly Dictionary<string, byte[]> Blobs = new Dictionary<string, byte[]>();
            internal bool FailUploads;

            public string Account { get { return "tester@example.com"; } }
            public IEnumerable<SaveVersion> List() { return Versions.ToList(); }

            public byte[] Download(SaveVersion version)
            {
                byte[] bytes;
                if (!Blobs.TryGetValue(version.Hash, out bytes)) throw new IOException("Missing blob.");
                return (byte[])bytes.Clone();
            }

            public void Upload(SaveVersion version, byte[] payload)
            {
                if (FailUploads) throw new IOException("Simulated Drive upload failure.");
                Versions.Add(version);
                Blobs[version.Hash] = (byte[])payload.Clone();
            }

            internal void Seed(string slot, string text, string parent, long sequence)
            {
                byte[] bytes = Encoding.UTF8.GetBytes(text);
                string hash = SaveSync.Digest(bytes);
                Versions.Add(new SaveVersion(slot, hash, parent, sequence, "seed-" + slot + sequence));
                Blobs[hash] = bytes;
            }

            internal string Slots()
            {
                return string.Join(",", Versions.Select(item => item.Slot).Distinct().OrderBy(item => item, StringComparer.Ordinal));
            }
        }

        static int failures;

        static void Check(bool condition, string message)
        {
            if (!condition) throw new Exception(message);
        }

        static void Put(string path, string text)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            File.WriteAllText(path, text);
        }

        static string Anchor(string state, FakeCloud cloud, string slot)
        {
            return Path.Combine(state, SaveSync.Digest(Encoding.UTF8.GetBytes(cloud.Account)), slot + ".txt");
        }

        static void Run(string name, Action<string> body)
        {
            string root = Path.Combine(Path.GetTempPath(), "sacred-sync-cs-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(root);
            try
            {
                body(root);
                Console.WriteLine("PASS " + name);
            }
            catch (Exception error)
            {
                failures++;
                Console.WriteLine("FAIL " + name + ": " + error.Message);
            }
            finally
            {
                Directory.Delete(root, true);
            }
        }

        static int Main()
        {
            Run("slot patterns are uploaded from the game's SAVE folder", root =>
            {
                string game = Path.Combine(root, "game"), state = Path.Combine(root, "state");
                foreach (string name in new[] { "GAME01.PAK", "HERO02.PAX", "SAVE03.PAK", "GAMEF1.PAK", "Settings.cfg", "GAME1.PAK" })
                    Put(Path.Combine(game, "SAVE", name), name);
                var cloud = new FakeCloud();
                var result = SaveSync.Run(cloud, Path.Combine(game, "save"), state, true);
                Check(result.Sent == 4, "sent " + result.Sent);
                Check(cloud.Slots() == "GAME01.PAK,GAMEF1.PAK,HERO02.PAX,SAVE03.PAK", cloud.Slots());
            });

            Run("game folder and save folder arguments resolve to the same slots", root =>
            {
                string game = Path.Combine(root, "game");
                Put(Path.Combine(game, "save", "GAME04.PAK"), "x");
                Check(SaveSync.LocalFiles(game).ContainsKey("GAME04.PAK"), "game folder not scanned");
                Check(SaveSync.LocalFiles(Path.Combine(game, "SAVE")).ContainsKey("GAME04.PAK"), "SAVE argument not normalized");
            });

            Run("Windows follows an Android resolution from either conflicting parent", root =>
            {
                string game = Path.Combine(root, "game"), state = Path.Combine(root, "state");
                string slot = Path.Combine(game, "save", "GAME01.PAK");
                var cloud = new FakeCloud();
                Put(slot, "mine");
                SaveSync.Run(cloud, game, state, true);
                var mine = cloud.Versions.Single();
                cloud.Seed("GAME01.PAK", "phone", "", 1);
                var phone = cloud.Versions.Last();
                cloud.Upload(new SaveVersion(phone.Slot, phone.Hash, phone.Key, 2, "merged", new[] { mine.Key }),
                    Encoding.UTF8.GetBytes("phone"));
                var received = SaveSync.Run(cloud, game, state, false);
                Check(received.Conflicts == 0 && received.Received == 1, "Windows did not follow the merged save");
                Check(File.ReadAllText(slot) == "phone", "Windows loaded a different version");
                Put(slot, "Windows progress");
                Check(SaveSync.Run(cloud, game, state, true).Sent == 1, "Windows did not publish the next change");
            });

            Run("cloud-only slot is written into the existing save folder", root =>
            {
                string game = Path.Combine(root, "game"), state = Path.Combine(root, "state");
                Directory.CreateDirectory(Path.Combine(game, "SAVE"));
                var cloud = new FakeCloud();
                cloud.Seed("GAME07.PAK", "remote", "", 1);
                var result = SaveSync.Run(cloud, Path.Combine(game, "save"), state, false);
                Check(result.Received == 1, "received " + result.Received);
                Check(File.ReadAllText(Path.Combine(game, "SAVE", "GAME07.PAK")) == "remote", "download not in SAVE");
                Check(Directory.GetDirectories(game).Length == 1, "a second save folder was created");
            });

            Run("conflict backups use short recovery names", root =>
            {
                string game = Path.Combine(root, "game"), state = Path.Combine(root, "state");
                Put(Path.Combine(game, "save", "GAME01.PAK"), "mine");
                var cloud = new FakeCloud();
                cloud.Seed("GAME01.PAK", "theirs", "", 1);
                var result = SaveSync.Run(cloud, Path.Combine(game, "save"), state, false);
                Check(result.Conflicts == 1, "conflicts " + result.Conflicts);
                string[] backups = Directory.GetFiles(Path.Combine(state, "recovery"));
                Check(backups.Length == 1, "expected one backup");
                Check(Recovery.IsMatch(Path.GetFileName(backups[0])), "long recovery name " + Path.GetFileName(backups[0]));
                Check(File.ReadAllText(backups[0]) == "theirs", "backup holds the wrong version");
                Check(File.ReadAllText(Path.Combine(game, "save", "GAME01.PAK")) == "mine", "local slot was overwritten");
            });

            Run("failed upload does not advance the anchor", root =>
            {
                string game = Path.Combine(root, "game"), state = Path.Combine(root, "state");
                string slot = Path.Combine(game, "save", "GAME01.PAK");
                Put(slot, "v1");
                var cloud = new FakeCloud();
                SaveSync.Run(cloud, Path.Combine(game, "save"), state, false);
                string anchor = Anchor(state, cloud, "GAME01.PAK");
                string before = File.ReadAllText(anchor);
                Check(before == "1." + SaveSync.Digest(Encoding.UTF8.GetBytes("v1")), "anchor " + before);
                Put(slot, "v2");
                cloud.FailUploads = true;
                bool threw = false;
                try { SaveSync.Run(cloud, Path.Combine(game, "save"), state, false); }
                catch (IOException) { threw = true; }
                Check(threw, "upload failure was swallowed");
                Check(File.ReadAllText(anchor) == before, "anchor advanced to " + File.ReadAllText(anchor));

                string fresh = Path.Combine(root, "fresh-state");
                try { SaveSync.Run(cloud, Path.Combine(game, "save"), fresh, false); }
                catch (IOException) { }
                Check(!File.Exists(Anchor(fresh, cloud, "GAME01.PAK")), "anchor written for a failed first upload");
            });

            if (failures != 0)
            {
                Console.WriteLine(failures + " Windows SaveSync check(s) failed");
                return 1;
            }
            return 0;
        }
    }
}
