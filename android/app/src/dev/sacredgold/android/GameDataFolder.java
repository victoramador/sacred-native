package dev.sacredgold.android;

import android.content.ContentResolver;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import java.io.BufferedOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.HashSet;
import java.util.Set;

final class GameDataFolder {
    private static final String[] COLUMNS = {DocumentsContract.Document.COLUMN_DOCUMENT_ID,
        DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE};
    private final ContentResolver resolver;
    private final Uri tree;
    private final long maximumBytes;
    private final byte[] buffer = new byte[128 * 1024];
    private final Set<String> visited = new HashSet<>();
    private long bytes;

    static void copy(ContentResolver resolver, Uri tree, File destination, long maximumBytes) throws IOException {
        GameDataFolder transfer = new GameDataFolder(resolver, tree, maximumBytes);
        transfer.read(DocumentsContract.getTreeDocumentId(tree), destination, 0);
    }

    private GameDataFolder(ContentResolver resolver, Uri tree, long maximumBytes) {
        this.resolver = resolver;
        this.tree = tree;
        this.maximumBytes = maximumBytes;
    }

    private void read(String id, File destination, int depth) throws IOException {
        if (depth > 24 || !visited.add(id)) {
            throw new AppLanguage.LocalizedError(R.string.archive_path_error);
        }
        Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id);
        try (Cursor rows = resolver.query(children, COLUMNS, null, null, null)) {
            if (rows == null) throw new AppLanguage.LocalizedError(R.string.selected_file_open_error);
            while (rows.moveToNext()) {
                String child = rows.getString(0);
                String name = rows.getString(1);
                if (name == null || name.isEmpty() || name.equals(".") || name.equals("..") ||
                        name.indexOf('/') >= 0 || name.indexOf('\\') >= 0 || name.indexOf(0) >= 0) {
                    throw new AppLanguage.LocalizedError(R.string.archive_path_error);
                }
                if (depth == 0 && name.equalsIgnoreCase("save")) continue;
                File target = new File(destination, name);
                if (DocumentsContract.Document.MIME_TYPE_DIR.equals(rows.getString(2))) {
                    if (!target.mkdir()) throw new AppLanguage.LocalizedError(R.string.archive_duplicate_error);
                    read(child, target, depth + 1);
                } else {
                    if (!visited.add(child) || !target.createNewFile()) {
                        throw new AppLanguage.LocalizedError(R.string.archive_duplicate_error);
                    }
                    transfer(DocumentsContract.buildDocumentUriUsingTree(tree, child), target);
                }
                if (visited.size() > 3000) throw new AppLanguage.LocalizedError(R.string.archive_entries_error);
            }
        }
    }

    private void transfer(Uri source, File destination) throws IOException {
        try (InputStream input = resolver.openInputStream(source);
             BufferedOutputStream output = new BufferedOutputStream(new FileOutputStream(destination))) {
            if (input == null) throw new AppLanguage.LocalizedError(R.string.selected_file_open_error);
            int count;
            while ((count = input.read(buffer)) != -1) {
                bytes += count;
                if (bytes > maximumBytes) throw new AppLanguage.LocalizedError(R.string.archive_size_error);
                output.write(buffer, 0, count);
            }
        }
    }
}
