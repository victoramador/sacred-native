package dev.sacredgold.android;

import java.net.InetAddress;
import java.nio.ByteBuffer;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Arrays;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

final class VoiceProtocol {
    static final int PORT = 24606;
    static final int SAMPLES = 160;
    static final int POS = 1, AUDIO = 2, BYE = 3, RELAY = 4, READY = 5;
    static final int RELAY_HEADER = 13;
    static final int MAX_PACKET = 20 + RELAY_HEADER + SAMPLES + 16;
    static final long EXPIRY_MS = 1500;
    private static final int MAGIC = 0x53475631; // SGV1
    private static final int HEADER = 20, TAG = 16;
    private static final SecureRandom RANDOM = new SecureRandom();
    private final Mac mac;

    static final class Packet {
        final int type;
        final long sender;
        final long sequence;
        final byte[] payload;

        Packet(int type, long sender, long sequence, byte[] payload) {
            this.type = type;
            this.sender = sender;
            this.sequence = sequence;
            this.payload = payload;
        }
    }

    VoiceProtocol(byte[] key) {
        if (key.length != 16) {
            throw new IllegalArgumentException("Invalid voice key");
        }
        try {
            mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(key, "HmacSHA256"));
        } catch (GeneralSecurityException error) {
            throw new IllegalStateException("HMAC-SHA256 unavailable", error);
        }
    }

    static long nonce() {
        long value;
        do {
            value = RANDOM.nextLong();
        } while (value == 0);
        return value;
    }

    static boolean isVpnAddress(InetAddress address) {
        byte[] bytes = address.getAddress();
        return bytes.length == 4 && bytes[0] == 100 && (bytes[1] & 0xc0) == 0x40;
    }

    private static int payloadSize(int type) {
        switch (type) {
            case POS: return 5 * Integer.BYTES;
            case AUDIO: return SAMPLES;
            case BYE: return 0;
            case RELAY: return RELAY_HEADER + SAMPLES;
            case READY: return Long.BYTES;
            default: return -1;
        }
    }

    byte[] encode(int type, long sender, long sequence, byte[] payload) {
        ByteBuffer data = ByteBuffer.allocate(HEADER + payload.length + TAG);
        data.putInt(MAGIC).putInt(type << 24).putLong(sender).putInt((int) sequence).put(payload);
        mac.update(data.array(), 0, data.position());
        data.put(mac.doFinal(), 0, TAG);
        return data.array();
    }

    Packet decode(byte[] wire, int length) {
        if (length < HEADER + TAG || length > MAX_PACKET) {
            return null;
        }
        ByteBuffer data = ByteBuffer.wrap(wire, 0, length);
        if (data.getInt() != MAGIC) {
            return null;
        }
        int flags = data.getInt();
        int type = flags >>> 24;
        int size = payloadSize(type);
        if (size < 0 || (flags & 0xffffff) != 0 || length != HEADER + size + TAG) {
            return null;
        }
        long sender = data.getLong();
        long sequence = Integer.toUnsignedLong(data.getInt());
        if (sender == 0 || sequence == 0) {
            return null;
        }
        mac.update(wire, 0, length - TAG);
        if (!MessageDigest.isEqual(Arrays.copyOf(mac.doFinal(), TAG),
                Arrays.copyOfRange(wire, length - TAG, length))) {
            return null;
        }
        return new Packet(type, sender, sequence, Arrays.copyOfRange(wire, HEADER, length - TAG));
    }

    static boolean validPosition(int[] point) {
        return point != null && point.length == 5 && point[0] >= 1 && point[0] <= 16
            && point[3] >= 0 && point[3] <= 255 && point[4] > 0 && point[4] <= 65535;
    }

    // Sacred's outdoor coordinates are global. For interiors also require the same sector.
    static int gain(int[] source, int[] listener) {
        if (source == null || listener == null || source[3] != listener[3]
                || (source[3] != 0 && source[4] != listener[4])) {
            return 0;
        }
        double distance = Math.hypot((double) source[1] - listener[1], (double) source[2] - listener[2]);
        return (int) Math.round(255 * Math.max(0, Math.min(1, (540 - distance) / 430)));
    }

    static byte encodeSample(short sample) {
        int magnitude = Math.min(32635, Math.abs((int) sample)) + 132;
        int exponent = 24 - Integer.numberOfLeadingZeros(magnitude);
        int mantissa = (magnitude >> (exponent + 3)) & 15;
        return (byte) ~((sample < 0 ? 128 : 0) | (exponent << 4) | mantissa);
    }

    static short decodeSample(byte sample) {
        int code = ~sample & 0xff;
        int magnitude = (((code & 15) << 3) + 132) << ((code >>> 4) & 7);
        return (short) ((code & 128) == 0 ? magnitude - 132 : 132 - magnitude);
    }
}
