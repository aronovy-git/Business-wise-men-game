package com.example.wifiboardgame.speech;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;
import java.util.ArrayList;
import java.util.List;

/**
 * Minimal read-only provider for diagnostic text log files in the app's
 * private files/cache directories. No androidx dependency: the game
 * shares one unzipped log file with WhatsApp through a content:// Uri and a
 * temporary read grant. Paths outside the app directories are refused.
 */
public class DiagnosticFileProvider extends ContentProvider {
    static File resolveAllowedFile(android.content.Context context, String relativePath) {
        if (context == null || relativePath == null || relativePath.isEmpty()) return null;
        List<File> roots = new ArrayList<>();
        roots.add(context.getFilesDir());
        roots.add(context.getCacheDir());
        File external = context.getExternalFilesDir(null);
        if (external != null) roots.add(external);
        for (File root : roots) {
            try {
                File rootCanonical = root.getCanonicalFile();
                File candidate = new File(rootCanonical, relativePath).getCanonicalFile();
                if (candidate.getPath().startsWith(rootCanonical.getPath() + File.separator)
                        && candidate.isFile()) {
                    return candidate;
                }
            } catch (Exception ignored) { }
        }
        return null;
    }

    static String relativeToAllowedRoot(android.content.Context context, File file) {
        List<File> roots = new ArrayList<>();
        roots.add(context.getFilesDir());
        roots.add(context.getCacheDir());
        File external = context.getExternalFilesDir(null);
        if (external != null) roots.add(external);
        for (File root : roots) {
            try {
                String rootPath = root.getCanonicalFile().getPath();
                String filePath = file.getCanonicalFile().getPath();
                if (filePath.startsWith(rootPath + File.separator)) {
                    return filePath.substring(rootPath.length() + 1);
                }
            } catch (Exception ignored) { }
        }
        return null;
    }

    private File fileForUri(Uri uri) {
        StringBuilder path = new StringBuilder();
        for (String segment : uri.getPathSegments()) {
            if (path.length() > 0) path.append('/');
            path.append(segment);
        }
        return resolveAllowedFile(getContext(), path.toString());
    }

    @Override public boolean onCreate() { return true; }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!"r".equals(mode)) throw new FileNotFoundException("read-only");
        File file = fileForUri(uri);
        if (file == null) throw new FileNotFoundException(uri.toString());
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection,
                        String[] selectionArgs, String sortOrder) {
        File file = fileForUri(uri);
        MatrixCursor cursor = new MatrixCursor(
                new String[]{OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE});
        if (file != null) cursor.addRow(new Object[]{file.getName(), file.length()});
        return cursor;
    }

    @Override public String getType(Uri uri) { return "text/plain"; }
    @Override public Uri insert(Uri uri, ContentValues values) { return null; }
    @Override public int delete(Uri uri, String s, String[] a) { return 0; }
    @Override public int update(Uri uri, ContentValues v, String s, String[] a) { return 0; }
}
