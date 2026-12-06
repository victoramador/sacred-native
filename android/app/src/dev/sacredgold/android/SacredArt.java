package dev.sacredgold.android;

import android.graphics.Bitmap;
import android.graphics.Typeface;
import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.charset.StandardCharsets;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.zip.DataFormatException;
import java.util.zip.Inflater;

final class SacredArt {
    enum Icon {
        PLAY(618, "GUI_MAIN_01.TGA", 56, 68, 28, 29),
        HOST(618, "GUI_MAIN_01.TGA", 0, 68, 28, 29),
        JOIN(618, "GUI_MAIN_01.TGA", 103, 91, 18, 29),
        CONTROLS(630, "GUI_MAIN_06.TGA", 0, 68, 64, 64),
        IMPORT(618, "GUI_MAIN_01.TGA", 132, 95, 24, 22),
        VOICE(813, "GUI_MOVES_KRIEGSSCHREI.TGA", 0, 0, 64, 64),
        DISPLAY(618, "GUI_MAIN_01.TGA", 170, 0, 34, 34),
        AUDIO(),
        ONLINE(618, "GUI_MAIN_01.TGA", 185, 203, 34, 25),
        EMBLEM(220, "FX_SACREDLOGO.TGA", 0, 0, 256, 256),
        RUNE(602, "GUI_BOOK_CIRCLE.TGA", 0, 0, 256, 256),
        LOGO(331, "GUI_MAIN_LOGO.TGA", 27, 12, 187, 40),
        ORNAMENT(650, "GUI_MAIN_ORNAMENT.TGA", 0, 0, 256, 256);

        final int index;
        final String name;
        final int x, y, width, height;

        Icon() {
            this(-1, null, 0, 0, 0, 0);
        }

        Icon(int index, String name, int x, int y, int width, int height) {
            this.index = index;
            this.name = name;
            this.x = x;
            this.y = y;
            this.width = width;
            this.height = height;
        }

        boolean isBadge() {
            return this == PLAY || this == HOST || this == CONTROLS || this == DISPLAY || this == ONLINE;
        }
    }

    private static final int INDEX_START = 0x100;
    private static final int ENTRY_SIZE = 12;
    private static final int TEXTURE_HEADER = 0x50;
    private static final int MAX_TEXTURE_SIDE = 512;
    private static final int MAX_PAYLOAD = MAX_TEXTURE_SIDE * MAX_TEXTURE_SIDE * 4 + 0x4000;
    private static final Typeface FALLBACK_TITLE = Typeface.create("serif", Typeface.BOLD);
    private static final Typeface FALLBACK_TEXT = Typeface.create("serif", Typeface.NORMAL);

    final Typeface title;
    final Typeface text;
    private final Map<Icon, Bitmap> icons;

    private SacredArt(Typeface title, Typeface text, Map<Icon, Bitmap> icons) {
        this.title = title;
        this.text = text;
        this.icons = icons;
    }

    static SacredArt fallback() {
        return new SacredArt(FALLBACK_TITLE, FALLBACK_TEXT, new EnumMap<>(Icon.class));
    }

    // Load once per launcher instance or after data import. The caller can do archive I/O off the UI thread.
    static SacredArt load(File gameDirectory) {
        File font = child(gameDirectory, "font");
        Typeface title = font(child(font, "CAROLING.TTF"), FALLBACK_TITLE);
        Typeface text = font(child(font, "ANTQS__.TTF"), FALLBACK_TEXT);
        Map<Icon, Bitmap> icons = new EnumMap<>(Icon.class);
        File pak = child(child(gameDirectory, "PAK"), "texture.pak");
        if (pak != null && pak.isFile()) {
            try (RandomAccessFile file = new RandomAccessFile(pak, "r")) {
                readIcons(file, icons);
            } catch (IOException | SecurityException ignored) {
                // Fonts and any textures already decoded still work when an archive is incomplete.
            }
        }
        return new SacredArt(title, text, icons);
    }

    Bitmap icon(Icon icon) {
        return icons.get(icon);
    }

    private static File child(File directory, String name) {
        if (directory == null || !directory.isDirectory()) return null;
        File exact = new File(directory, name);
        if (exact.exists()) return exact;
        File[] matches = directory.listFiles((parent, candidate) -> name.equalsIgnoreCase(candidate));
        return matches != null && matches.length == 1 ? matches[0] : null;
    }

    private static Typeface font(File path, Typeface fallback) {
        if (path == null || !path.isFile() || path.length() < 12 || path.length() > 2 * 1024 * 1024) return fallback;
        try {
            return Typeface.createFromFile(path);
        } catch (RuntimeException invalidFont) {
            return fallback;
        }
    }

    private static final class Entry {
        final long offset;
        final int size;
        final String name;

        Entry(long offset, int size, String name) {
            this.offset = offset;
            this.size = size;
            this.name = name;
        }
    }

    // Mirrors the TEX\3 header and layout used by runtime/ddraw/texture_pak.cpp. Seek to each verified
    // GOG entry rather than opening the whole texture archive as a large bitmap or copying it to disk.
    private static Entry entry(RandomAccessFile file, int index, int count, long length) throws IOException {
        if (index >= count) return null;
        file.seek(INDEX_START + index * (long) ENTRY_SIZE + 4);
        long offset = Integer.toUnsignedLong(Integer.reverseBytes(file.readInt()));
        int size = Integer.reverseBytes(file.readInt());
        if (size <= 0 || size > MAX_PAYLOAD || offset < INDEX_START + count * (long) ENTRY_SIZE ||
                offset + TEXTURE_HEADER + size > length) return null;
        file.seek(offset);
        byte[] name = new byte[32];
        file.readFully(name);
        int end = 0;
        while (end < name.length && name[end] != 0) end++;
        return new Entry(offset, size, new String(name, 0, end, StandardCharsets.US_ASCII).toUpperCase(Locale.ROOT));
    }

    private static void readIcons(RandomAccessFile file, Map<Icon, Bitmap> icons) throws IOException {
        long length = file.length();
        if (length < INDEX_START || file.readInt() != 0x54455803) return;
        int count = Integer.reverseBytes(file.readInt());
        if (count < 1 || count > 100_000 || INDEX_START + count * (long) ENTRY_SIZE > length) return;

        Set<String> missing = new HashSet<>();
        for (Icon icon : Icon.values()) {
            if (icon.name != null) missing.add(icon.name);
        }
        Map<String, Sprite> sprites = new HashMap<>();
        for (Icon icon : Icon.values()) {
            if (!missing.contains(icon.name)) continue;
            Entry candidate = entry(file, icon.index, count, length);
            if (candidate != null && icon.name.equals(candidate.name)) decode(file, candidate, missing, sprites);
        }

        // The GUI atlas normally precedes the world textures. Bound fallback work if another edition
        // omits or renumbers a texture, and let the launcher show its neutral icon for absent assets.
        for (int index = 0; index < Math.min(count, 4096) && !missing.isEmpty(); index++) {
            Entry candidate = entry(file, index, count, length);
            if (candidate != null && missing.contains(candidate.name)) decode(file, candidate, missing, sprites);
        }
        for (Icon icon : Icon.values()) {
            Sprite sprite = sprites.get(icon.name);
            Bitmap bitmap = sprite == null ? null : sprite.crop(icon);
            if (bitmap != null) icons.put(icon, bitmap);
        }
    }

    private static void decode(RandomAccessFile file, Entry entry, Set<String> missing,
                               Map<String, Sprite> sprites) throws IOException {
        Sprite sprite = Sprite.read(file, entry);
        if (sprite != null) {
            sprites.put(entry.name, sprite);
            missing.remove(entry.name);
        }
    }

    private static final class Sprite {
        final int width, height, format;
        final byte[] pixels;

        Sprite(int width, int height, int format, byte[] pixels) {
            this.width = width;
            this.height = height;
            this.format = format;
            this.pixels = pixels;
        }

        static Sprite read(RandomAccessFile file, Entry entry) throws IOException {
            file.seek(entry.offset + 32);
            int width = Short.toUnsignedInt(Short.reverseBytes(file.readShort()));
            int height = Short.toUnsignedInt(Short.reverseBytes(file.readShort()));
            int format = file.readUnsignedByte();
            if (width < 1 || height < 1 || width > MAX_TEXTURE_SIDE || height > MAX_TEXTURE_SIDE ||
                    (format != 4 && format != 6)) return null;

            file.seek(entry.offset + TEXTURE_HEADER);
            byte[] data = new byte[entry.size];
            file.readFully(data);
            if (format == 4) {
                data = inflate(data, width * height * 2);
            } else if (data.length != width * height * 4) {
                return null;
            }
            return data == null ? null : new Sprite(width, height, format, data);
        }

        Bitmap crop(Icon icon) {
            if (icon.x + icon.width > width || icon.y + icon.height > height) return null;
            // These buttons are packed edge to edge. Give the sampler transparent pixels
            // around each badge so resized edges blend into the launcher background.
            int inset = icon.isBadge() ? 1 : 0;
            int bitmapWidth = icon.width + 2 * inset;
            int bitmapHeight = icon.height + 2 * inset;
            int[] argb = new int[bitmapWidth * bitmapHeight];
            for (int row = 0; row < icon.height; row++) {
                for (int column = 0; column < icon.width; column++) {
                    int source = (icon.y + row) * width + icon.x + column;
                    int pixel = format == 4 ? argb4444(source * 2) : argb8888(source * 4);
                    argb[(row + inset) * bitmapWidth + column + inset] = icon == Icon.EMBLEM ? liftBlack(pixel) : pixel;
                }
            }
            Bitmap bitmap = Bitmap.createBitmap(argb, bitmapWidth, bitmapHeight, Bitmap.Config.ARGB_8888);
            bitmap.setDensity(Bitmap.DENSITY_NONE);
            return bitmap;
        }

        private int argb4444(int offset) {
            int lo = pixels[offset] & 255;
            int hi = pixels[offset + 1] & 255;
            return ((hi >>> 4) * 17 << 24) | ((hi & 15) * 17 << 16) |
                   ((lo >>> 4) * 17 << 8) | ((lo & 15) * 17);
        }

        private int argb8888(int offset) {
            return ((pixels[offset + 3] & 255) << 24) | ((pixels[offset + 2] & 255) << 16) |
                   ((pixels[offset + 1] & 255) << 8) | (pixels[offset] & 255);
        }

        // This FX texture has an opaque black matte in the PAK. Convert its glow to alpha so it
        // can be composed over the launcher panel without the black square.
        private static int liftBlack(int pixel) {
            int red = (pixel >>> 16) & 255;
            int green = (pixel >>> 8) & 255;
            int blue = pixel & 255;
            int alpha = Math.max(red, Math.max(green, blue));
            if (alpha == 0) return 0;
            return (alpha << 24) | (red * 255 / alpha << 16) | (green * 255 / alpha << 8) | (blue * 255 / alpha);
        }

        private static byte[] inflate(byte[] packed, int size) {
            Inflater inflater = new Inflater();
            try {
                inflater.setInput(packed);
                byte[] raw = new byte[size];
                int offset = 0;
                while (offset < size && !inflater.finished()) {
                    int read = inflater.inflate(raw, offset, size - offset);
                    if (read == 0) break;
                    offset += read;
                }
                if (offset == size && !inflater.finished() && inflater.inflate(new byte[1]) != 0) return null;
                return offset == size && inflater.finished() ? raw : null;
            } catch (DataFormatException corrupt) {
                return null;
            } finally {
                inflater.end();
            }
        }
    }
}
