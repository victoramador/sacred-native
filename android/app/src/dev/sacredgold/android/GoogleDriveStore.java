package dev.sacredgold.android;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

final class GoogleDriveStore implements SaveSync.Store {
    static final String SCOPE = "https://www.googleapis.com/auth/drive.file";
    private static final String API = "https://www.googleapis.com/drive/v3/";
    private static final String UPLOAD = "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart";
    private static final String FOLDER_TYPE = "application/vnd.google-apps.folder";
    private static final String RECORD_TYPE = "sacred-native-saves-v2";
    private final String token, account;
    private String saveFolder;

    GoogleDriveStore(String token) throws IOException {
        this.token = token;
        JSONObject user = json(API + "about?fields=user(permissionId)").optJSONObject("user");
        account = user == null ? "" : user.optString("permissionId");
        if (account.isEmpty()) throw new IOException("Missing Drive user ID.");
    }

    @Override public String account() { return account; }

    private HttpURLConnection connect(String address) throws IOException {
        HttpURLConnection connection = (HttpURLConnection) new URL(address).openConnection();
        connection.setInstanceFollowRedirects(false);
        connection.setConnectTimeout(10000);
        connection.setReadTimeout(15000);
        connection.setRequestProperty("Authorization", "Bearer " + token);
        return connection;
    }

    private byte[] request(String address, int limit) throws IOException {
        return request(address, limit, null);
    }

    private byte[] request(String address, int limit, byte[] body) throws IOException {
        HttpURLConnection connection = connect(address);
        try {
            if (body != null) {
                connection.setRequestMethod("POST");
                connection.setRequestProperty("Content-Type", "application/json; charset=UTF-8");
                connection.setDoOutput(true);
                connection.setFixedLengthStreamingMode(body.length);
                try (OutputStream output = connection.getOutputStream()) { output.write(body); }
            }
            try (InputStream input = connection.getInputStream()) { return SaveSync.read(input, limit); }
        } finally {
            connection.disconnect();
        }
    }

    private JSONObject json(String address) throws IOException {
        try {
            return new JSONObject(new String(request(address, 2 * 1024 * 1024), StandardCharsets.UTF_8));
        } catch (JSONException error) {
            throw new IOException("Invalid Drive response.", error);
        }
    }

    private static String encode(String value) throws IOException {
        return URLEncoder.encode(value, "UTF-8");
    }

    private static String marker(String kind) {
        return "appProperties has { key='sacredNative' and value='" + kind + "' }";
    }

    private JSONObject page(String query, String fields, String token, String order) throws IOException {
        return json(API + "files?spaces=drive&pageSize=100"
                + "&q=" + encode("trashed=false and " + query)
                + "&fields=" + encode("nextPageToken,files(" + fields + ")")
                + (token.isEmpty() ? "" : "&pageToken=" + encode(token))
                + (order.isEmpty() ? "" : "&orderBy=" + encode(order)));
    }

    private String directoryId(String name, String kind, String parent) throws IOException {
        String query = "mimeType='" + FOLDER_TYPE + "' and '" + parent + "' in parents and " + marker(kind);
        String token = "";
        for (int count = 0; count < 100; count++) {
            JSONObject reply = page(query, "id", token, "createdTime");
            JSONArray files = reply.optJSONArray("files");
            if (files == null) throw new IOException("Missing Drive folder list.");
            for (int i = 0; i < files.length(); i++) {
                JSONObject file = files.optJSONObject(i);
                String id = file == null ? "" : file.optString("id");
                if (id.matches("[A-Za-z0-9_-]+")) return id;
            }
            String next = reply.optString("nextPageToken");
            if (next.isEmpty()) break;
            if (next.equals(token) || count == 99) throw new IOException("Could not finish listing Drive folders.");
            token = next;
        }
        try {
            JSONObject metadata = new JSONObject().put("name", name).put("mimeType", FOLDER_TYPE)
                    .put("parents", new JSONArray().put(parent))
                    .put("appProperties", new JSONObject().put("sacredNative", kind));
            String id = new JSONObject(new String(request(API + "files?fields=id", 65536,
                    metadata.toString().getBytes(StandardCharsets.UTF_8)), StandardCharsets.UTF_8)).optString("id");
            if (id.matches("[A-Za-z0-9_-]+")) return id;
        } catch (JSONException error) {
            throw new IOException("Invalid Drive folder metadata.", error);
        }
        throw new IOException("Drive did not create the save folder.");
    }

    void prepare() throws IOException {
        if (saveFolder == null)
            saveFolder = directoryId("Guardados", "saves-v2", directoryId("Sacred Native", "root-v2", "root"));
    }

    @Override public List<SaveSync.Version> list() throws IOException {
        List<SaveSync.Version> records = new ArrayList<>();
        String page = "";
        for (int count = 0; count < 100; count++) {
            JSONObject reply = page(marker(RECORD_TYPE), "id,modifiedTime,appProperties", page, "");
            JSONArray files = reply.optJSONArray("files");
            if (files == null) throw new IOException("Missing Drive file list.");
            for (int i = 0; i < files.length(); i++) {
                JSONObject file = files.optJSONObject(i);
                JSONObject data = file == null ? null : file.optJSONObject("appProperties");
                if (data == null) continue;
                String id = file.optString("id"), name = data.optString("slot");
                String hash = data.optString("hash"), parent = data.optString("base");
                long rev = data.optLong("rev", 0);
                if (!id.matches("[A-Za-z0-9_-]+") || !SaveSync.SLOT.matcher(name).matches()
                        || !SaveSync.HASH.matcher(hash).matches() || rev < 1 || rev > 999999999
                        || (!parent.isEmpty() && !SaveSync.validParent(parent, rev))) continue;
                List<String> merged = new ArrayList<>();
                for (int j = 0; j < SaveSync.MAX_ADDITIONAL_PARENTS; j++) {
                    String other = data.optString("merge" + j);
                    if (SaveSync.validParent(other, rev) && !other.equals(parent) && !merged.contains(other)) {
                        merged.add(other);
                    }
                }
                records.add(new SaveSync.Version(name.toUpperCase(java.util.Locale.ROOT), hash, parent, rev, id,
                        file.optString("modifiedTime"), merged));
            }
            String next = reply.optString("nextPageToken");
            if (next.isEmpty()) return records;
            if (next.equals(page)) throw new IOException("Drive pagination repeated.");
            page = next;
        }
        throw new IOException("The Drive version list exceeds the supported size.");
    }

    @Override public byte[] download(SaveSync.Version version) throws IOException {
        return request(API + "files/" + encode(version.id) + "?alt=media", SaveSync.MAX_SAVE);
    }

    @Override public void upload(SaveSync.Version version, byte[] payload) throws IOException {
        prepare();
        String boundary = UUID.randomUUID().toString();
        HttpURLConnection connection = connect(UPLOAD);
        try {
            JSONObject fields = new JSONObject().put("slot", version.slot).put("hash", version.hash)
                    .put("rev", Long.toString(version.sequence)).put("sacredNative", RECORD_TYPE);
            if (!version.parent.isEmpty()) fields.put("base", version.parent);
            int index = 0;
            for (String parent : version.parents) {
                if (!parent.equals(version.parent)) fields.put("merge" + index++, parent);
            }
            int extension = version.slot.lastIndexOf('.');
            String name = version.slot.substring(0, extension) + " - v" + version.sequence + " - "
                    + version.hash.substring(0, 12) + version.slot.substring(extension);
            JSONObject metadata = new JSONObject().put("name", name)
                    .put("parents", new JSONArray().put(saveFolder)).put("appProperties", fields);
            byte[] start = ("--" + boundary + "\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n"
                    + metadata + "\r\n--" + boundary + "\r\nContent-Type: application/octet-stream\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8);
            byte[] end = ("\r\n--" + boundary + "--\r\n").getBytes(StandardCharsets.UTF_8);
            connection.setRequestMethod("POST");
            connection.setDoOutput(true);
            connection.setRequestProperty("Content-Type", "multipart/related; boundary=" + boundary);
            connection.setFixedLengthStreamingMode(start.length + payload.length + end.length);
            try (OutputStream output = connection.getOutputStream()) {
                output.write(start);
                output.write(payload);
                output.write(end);
            }
            int code = connection.getResponseCode();
            if (code < 200 || code >= 300) throw new IOException("Drive refused to upload a save.");
        } catch (JSONException error) {
            throw new IOException("Could not encode the Drive save.", error);
        } finally {
            connection.disconnect();
        }
    }
}
