using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Web;
using System.Web.Script.Serialization;

namespace SacredWindows
{
    sealed class GoogleDriveSaves : ISaveCloud
    {
        private const string Scope = "https://www.googleapis.com/auth/drive.file";
        private const string OAuthResource = "Sacred.DriveDesktop";
        private const string Api = "https://www.googleapis.com/drive/v3/";
        private const string Token = "https://oauth2.googleapis.com/token";
        private const string FolderType = "application/vnd.google-apps.folder";
        private const string RecordType = "sacred-native-saves-v2";
        private const int JsonLimit = 4 * 1024 * 1024;
        private readonly string access;
        private string saveFolder;
        internal static bool Configured { get { return typeof(GoogleDriveSaves).Assembly.GetManifestResourceInfo(OAuthResource) != null; } }
        internal static string Credentials(string directory) { return Path.Combine(directory, "google-drive-visible.dpapi"); }
        internal static string State(string directory, string game) { return Path.Combine(directory, "drive-saves", SaveSync.Digest(Encoding.UTF8.GetBytes(game.ToUpperInvariant()))); }
        public string Account { get; private set; }

        GoogleDriveSaves(string accessToken)
        {
            access = accessToken;
            Account = Field(Object(Json(Get("about?fields=user(permissionId)"))["user"]), "permissionId");
            if (String.IsNullOrEmpty(Account)) throw new IOException("Google Drive did not identify this account.");
        }

        static Dictionary<string, object> Object(object value)
        {
            return (Dictionary<string, object>)value;
        }

        static Dictionary<string, object> Json(byte[] bytes)
        {
            return Object(new JavaScriptSerializer { MaxJsonLength = JsonLimit }.DeserializeObject(Encoding.UTF8.GetString(bytes)));
        }

        static byte[] Encode(object value)
        {
            return Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(value));
        }

        static string Field(Dictionary<string, object> item, string name)
        {
            object value;
            return item.TryGetValue(name, out value) ? value as string : null;
        }

        static string Form(params string[] values)
        {
            var parts = new List<string>();
            for (int i = 0; i < values.Length; i += 2)
                parts.Add(Uri.EscapeDataString(values[i]) + "=" + Uri.EscapeDataString(values[i + 1]));
            return String.Join("&", parts);
        }

        static byte[] Request(string url, string accessToken, string type, byte[] payload, int limit)
        {
            var request = (HttpWebRequest)WebRequest.Create(url);
            request.AllowAutoRedirect = false;
            request.Timeout = 12000;
            request.ReadWriteTimeout = 12000;
            if (accessToken != null) request.Headers[HttpRequestHeader.Authorization] = "Bearer " + accessToken;
            if (payload != null)
            {
                request.Method = "POST";
                request.ContentType = type;
                request.ContentLength = payload.Length;
                using (var stream = request.GetRequestStream()) stream.Write(payload, 0, payload.Length);
            }
            using (var response = (HttpWebResponse)request.GetResponse())
            {
                if ((int)response.StatusCode < 200 || (int)response.StatusCode > 299)
                    throw new IOException("Unexpected Google Drive response.");
                using (var stream = response.GetResponseStream()) return SaveSync.ReadLimited(stream, limit);
            }
        }

        static Dictionary<string, object> Exchange(params string[] values)
        {
            return Json(Request(Token, null, "application/x-www-form-urlencoded", Encoding.ASCII.GetBytes(Form(values)), JsonLimit));
        }

        static string Base64Url(byte[] bytes)
        {
            return Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        }

        static string RandomCode()
        {
            var bytes = new byte[32];
            using (var rng = RandomNumberGenerator.Create()) rng.GetBytes(bytes);
            return Base64Url(bytes);
        }

        static string ReceiveCode(TcpListener listener, string state)
        {
            var deadline = Stopwatch.StartNew();
            while (deadline.Elapsed.TotalSeconds < 180)
            {
                if (!listener.Pending()) { System.Threading.Thread.Sleep(125); continue; }
                using (var connection = listener.AcceptTcpClient())
                using (var stream = connection.GetStream())
                {
                    stream.ReadTimeout = 2500;
                    stream.WriteTimeout = 2500;
                    var header = new byte[16384];
                    var requestDeadline = Stopwatch.StartNew();
                    int count = 0, firstLine = -1;
                    bool complete = false;
                    try
                    {
                        while (count < header.Length && requestDeadline.ElapsedMilliseconds < 2500)
                        {
                            int next = stream.ReadByte();
                            if (next < 0) break;
                            header[count++] = (byte)next;
                            if (next != '\n') continue;
                            if (firstLine < 0) firstLine = count - 1;
                            if (count >= 4 && header[count - 2] == '\r' &&
                                header[count - 3] == '\n' && header[count - 4] == '\r')
                            {
                                complete = true;
                                break;
                            }
                        }
                    }
                    catch (IOException) { continue; }
                    if (!complete) continue;
                    string request = Encoding.ASCII.GetString(header, 0, firstLine);
                    var parts = request.TrimEnd('\r').Split(' ');
                    Uri url;
                    if (parts.Length != 3 || parts[0] != "GET" || !parts[1].StartsWith("/oauth2callback?", StringComparison.Ordinal) ||
                        !Uri.TryCreate("http://127.0.0.1" + parts[1], UriKind.Absolute, out url)) continue;
                    var query = HttpUtility.ParseQueryString(url.Query);
                    if (!String.Equals(query["state"], state, StringComparison.Ordinal)) continue;
                    bool ok = !String.IsNullOrEmpty(query["code"]);
                    var html = Encoding.UTF8.GetBytes("<!doctype html><meta charset=utf-8><title>Sacred Native</title><p>" +
                        (ok ? "Vuelve a Sacred Native." : "Autorización cancelada. Vuelve a Sacred Native.") + "</p>");
                    var response = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n" +
                        "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\nContent-Length: " +
                        html.Length.ToString(CultureInfo.InvariantCulture) + "\r\n\r\n");
                    try { stream.Write(response, 0, response.Length); stream.Write(html, 0, html.Length); }
                    catch (IOException) { }
                    if (!ok) throw new OperationCanceledException();
                    return query["code"];
                }
            }
            throw new TimeoutException("Google authorization timed out.");
        }

        private static Dictionary<string, object> DesktopConfiguration()
        {
            using (var stream = typeof(GoogleDriveSaves).Assembly.GetManifestResourceStream(OAuthResource))
            {
                if (stream == null) throw new IOException("Google Drive is not configured in this build.");
                return Object(Json(SaveSync.ReadLimited(stream, 65536))["installed"]);
            }
        }

        internal static GoogleDriveSaves Connect(string directory)
        {
            var config = DesktopConfiguration();
            string client = Field(config, "client_id"), secret = Field(config, "client_secret");
            if (client == null || !Regex.IsMatch(client, @"^[A-Za-z0-9._-]{1,130}\.apps\.googleusercontent\.com$") ||
                String.IsNullOrEmpty(secret) || secret.Length > 256)
                throw new IOException("Invalid Google OAuth Desktop configuration.");
            string verifier = RandomCode(), state = RandomCode(), challenge;
            using (var sha = SHA256.Create()) challenge = Base64Url(sha.ComputeHash(Encoding.ASCII.GetBytes(verifier)));
            var listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            Dictionary<string, object> tokens;
            try
            {
                string redirect = "http://127.0.0.1:" + ((IPEndPoint)listener.LocalEndpoint).Port + "/oauth2callback";
                var url = "https://accounts.google.com/o/oauth2/v2/auth?" +
                    Form("client_id", client, "redirect_uri", redirect, "response_type", "code", "scope", Scope,
                         "state", state, "code_challenge", challenge, "code_challenge_method", "S256",
                         "access_type", "offline", "prompt", "consent select_account");
                Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
                tokens = Exchange("code", ReceiveCode(listener, state), "client_id", client, "client_secret", secret,
                    "redirect_uri", redirect, "code_verifier", verifier, "grant_type", "authorization_code");
            }
            finally { listener.Stop(); }
            string refresh = Field(tokens, "refresh_token");
            if (String.IsNullOrEmpty(refresh)) throw new IOException("Google did not issue offline authorization.");
            var drive = new GoogleDriveSaves(Field(tokens, "access_token"));
            var saved = Encode(new { client = client, refresh = refresh, account = drive.Account });
            drive.SaveDirectory();
            SaveSync.WriteAtomic(Credentials(directory), ProtectedData.Protect(saved, null, DataProtectionScope.CurrentUser));
            return drive;
        }

        internal static GoogleDriveSaves Open(string directory)
        {
            var saved = Json(ProtectedData.Unprotect(File.ReadAllBytes(Credentials(directory)), null, DataProtectionScope.CurrentUser));
            var config = DesktopConfiguration();
            if (Field(config, "client_id") != Field(saved, "client")) throw new IOException("Connect Google Drive again.");
            var tokens = Exchange("client_id", Field(config, "client_id"), "client_secret", Field(config, "client_secret"),
                "refresh_token", Field(saved, "refresh"), "grant_type", "refresh_token");
            var drive = new GoogleDriveSaves(Field(tokens, "access_token"));
            if (drive.Account != Field(saved, "account")) throw new IOException("The Google account has changed.");
            return drive;
        }

        internal static void Disconnect(string directory)
        {
            var path = Credentials(directory);
            if (File.Exists(path)) File.Delete(path);
        }

        byte[] Get(string route) { return Request(Api + route, access, null, null, JsonLimit); }

        private IEnumerable<Dictionary<string, object>> FilesInDrive(string query, string fields, string order = "")
        {
            string page = "";
            for (int i = 0; i < 100; i++)
            {
                var result = Json(Get("files?" + Form("spaces", "drive", "q", "trashed = false and " + query,
                    "pageSize", "100", "fields", "nextPageToken,files(" + fields + ")") +
                    (order.Length == 0 ? "" : "&" + Form("orderBy", order)) +
                    (page.Length == 0 ? "" : "&" + Form("pageToken", page))));
                foreach (var value in (object[])result["files"]) yield return Object(value);
                string next = Field(result, "nextPageToken");
                if (String.IsNullOrEmpty(next)) yield break;
                if (next == page) throw new IOException("Drive pagination repeated.");
                page = next;
            }
            throw new IOException("The Drive version list exceeds the supported size.");
        }

        private static bool ValidId(string id) { return Regex.IsMatch(id ?? "", @"^[A-Za-z0-9_-]+$"); }

        private static string Marker(string kind) { return "appProperties has { key='sacredNative' and value='" + kind + "' }"; }

        private string DirectoryId(string name, string kind, string parent)
        {
            var files = FilesInDrive("mimeType='" + FolderType + "' and '" + parent + "' in parents and " + Marker(kind),
                "id", "createdTime");
            string id = files.Select(file => Field(file, "id")).FirstOrDefault(ValidId);
            if (id != null) return id;
            var metadata = Encode(new { name = name, mimeType = FolderType, parents = new[] { parent },
                appProperties = new { sacredNative = kind } });
            id = Field(Json(Request(Api + "files?fields=id", access, "application/json; charset=UTF-8", metadata, JsonLimit)), "id");
            if (!ValidId(id)) throw new IOException("Drive did not create the save folder.");
            return id;
        }

        private string SaveDirectory()
        {
            if (saveFolder == null)
                saveFolder = DirectoryId("Guardados", "saves-v2", DirectoryId("Sacred Native", "root-v2", "root"));
            return saveFolder;
        }

        public IEnumerable<SaveVersion> List()
        {
            foreach (var file in FilesInDrive(Marker(RecordType), "id,appProperties"))
            {
                    object properties;
                    if (!file.TryGetValue("appProperties", out properties)) continue;
                    var record = Object(properties);
                    string id = Field(file, "id"), slot = Field(record, "slot"), hash = Field(record, "hash"),
                        parent = Field(record, "base") ?? "";
                    long seq;
                    if (!ValidId(id) || !SaveSync.Slot.IsMatch(slot ?? "") ||
                        !SaveSync.Hash.IsMatch(hash ?? "") ||
                        !long.TryParse(Field(record, "rev"), NumberStyles.None, CultureInfo.InvariantCulture, out seq) ||
                        seq < 1 || seq > 999999999 || (parent.Length > 0 && !SaveSync.ValidParent(parent, seq))) continue;
                    var merged = new List<string>();
                    for (int i = 0; i < SaveSync.MaxAdditionalParents; i++)
                    {
                        string other = Field(record, "merge" + i.ToString(CultureInfo.InvariantCulture));
                        if (SaveSync.ValidParent(other, seq)) merged.Add(other);
                    }
                    yield return new SaveVersion(slot.ToUpperInvariant(), hash, parent, seq, id, merged);
            }
        }

        public byte[] Download(SaveVersion version)
        {
            return Request(Api + "files/" + Uri.EscapeDataString(version.Id) + "?alt=media", access, null, null, SaveSync.MaxSave);
        }

        public void Upload(SaveVersion version, byte[] payload)
        {
            string boundary = "sacred-" + Guid.NewGuid().ToString("N");
            var properties = new Dictionary<string, string> { {"slot", version.Slot}, {"hash", version.Hash},
                {"rev", version.Sequence.ToString(CultureInfo.InvariantCulture)}, {"sacredNative", RecordType} };
            if (version.Parent.Length != 0) properties.Add("base", version.Parent);
            int merge = 0;
            foreach (var parent in version.Parents)
                if (parent != version.Parent) properties.Add("merge" + (merge++).ToString(CultureInfo.InvariantCulture), parent);
            string name = Path.GetFileNameWithoutExtension(version.Slot) + " - v" + properties["rev"] + " - " +
                version.Hash.Substring(0, 12) + Path.GetExtension(version.Slot);
            byte[] metadata = Encode(new { name = name, parents = new[] { SaveDirectory() }, appProperties = properties });
            using (var body = new MemoryStream())
            {
                foreach (var part in new[] {
                    Encoding.ASCII.GetBytes("--" + boundary + "\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n"), metadata,
                    Encoding.ASCII.GetBytes("\r\n--" + boundary + "\r\nContent-Type: application/octet-stream\r\n\r\n"), payload,
                    Encoding.ASCII.GetBytes("\r\n--" + boundary + "--\r\n") })
                    body.Write(part, 0, part.Length);
                Request("https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id",
                    access, "multipart/related; boundary=" + boundary, body.ToArray(), JsonLimit);
            }
        }
    }
}
