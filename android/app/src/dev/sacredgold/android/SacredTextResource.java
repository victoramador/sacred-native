package dev.sacredgold.android;

import java.io.File;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/** Reads the text table from a user's original 32-bit Sacred executable without launching it. */
final class SacredTextResource {
    private final ByteBuffer image;
    private final int sectionStart;
    private final int sections;
    private final int root;
    private final int resourceSize;

    static byte[] read(File file, int maximum) throws IOException {
        if (file.length() < 64 || file.length() > maximum) return null;
        try {
            return new SacredTextResource(Files.readAllBytes(file.toPath())).table(maximum);
        } catch (IllegalArgumentException | IndexOutOfBoundsException invalid) {
            return null;
        }
    }

    private SacredTextResource(byte[] bytes) {
        image = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
        int pe = image.getInt(60);
        if (pe < 64 || pe > image.limit() - 140 || word(0) != 0x5a4d ||
            image.getInt(pe) != 0x4550 || word(pe + 24) != 0x10b || word(pe + 20) < 120) {
            throw new IllegalArgumentException();
        }
        sectionStart = pe + 24 + word(pe + 20);
        sections = word(pe + 6);
        if (sectionStart + 40L * sections > image.limit()) throw new IllegalArgumentException();
        resourceSize = image.getInt(pe + 140);
        root = fileOffset(u32(pe + 136), resourceSize);
    }

    private byte[] table(int maximum) {
        int type = directoryEntry(0, -1, "BINARY");
        int name = directoryEntry(type, 107, null);
        int languageNode = resourceOffset(name, 24);
        if (word(languageNode + 12) + word(languageNode + 14) == 0) return null;
        int leaf = image.getInt(languageNode + 20);
        int entry = resourceOffset(leaf, 16);
        int size = image.getInt(entry + 4);
        if (size < 20 || size > maximum || size % 2 != 0) return null;
        int start = fileOffset(u32(entry), size);
        byte[] decoded = new byte[size];
        int previous = 0x45ad;
        for (int i = 0; i < size; i += 2) {
            int current = word(start + i);
            int value = current ^ previous;
            decoded[i] = (byte)value;
            decoded[i + 1] = (byte)(value >>> 8);
            previous = current;
        }
        return decoded;
    }

    private int directoryEntry(int offset, int number, String text) {
        int directory = resourceOffset(offset, 16);
        int count = word(directory + 12) + word(directory + 14);
        resourceOffset(offset, 16 + 8 * count);
        for (int i = 0; i < count; i++) {
            int position = directory + 16 + 8 * i;
            int key = image.getInt(position);
            int child = image.getInt(position + 4);
            if (child >= 0) continue;
            if (text == null ? key == number : hasName(key, text)) return child & Integer.MAX_VALUE;
        }
        throw new IllegalArgumentException();
    }

    private boolean hasName(int value, String text) {
        if (value >= 0) return false;
        int offset = value & Integer.MAX_VALUE;
        int start = resourceOffset(offset, 2);
        int size = 2 * word(start);
        resourceOffset(offset, 2 + size);
        return size == 2 * text.length() &&
            text.equalsIgnoreCase(new String(image.array(), start + 2, size, StandardCharsets.UTF_16LE));
    }

    private int resourceOffset(int offset, int size) {
        if (offset < 0 || (long)offset + size > resourceSize) throw new IllegalArgumentException();
        return root + offset;
    }

    private int fileOffset(long rva, int length) {
        if (length <= 0) throw new IllegalArgumentException();
        for (int i = 0; i < sections; i++) {
            int section = sectionStart + 40 * i;
            long delta = rva - u32(section + 12);
            long end = delta + length;
            long start = u32(section + 20) + delta;
            if (delta >= 0 && end <= u32(section + 16) && start + length <= image.limit()) return (int)start;
        }
        throw new IllegalArgumentException();
    }

    private int word(int offset) { return Short.toUnsignedInt(image.getShort(offset)); }
    private long u32(int offset) { return Integer.toUnsignedLong(image.getInt(offset)); }
}
