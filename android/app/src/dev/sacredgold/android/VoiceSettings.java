package dev.sacredgold.android;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.LinkAddress;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.net.SocketException;
import java.security.SecureRandom;
import java.util.Enumeration;

final class VoiceSettings {
    static final int OFF = 0;
    static final int PUSH_TO_TALK = 1;
    static final int ALWAYS = 2;
    static final String KEY_EXTRA = "proximity_voice_key";
    static final String HOST_EXTRA = "proximity_voice_host";

    private static final String PREFS = "proximity_voice";
    private static final String MODE = "mode";
    private static final int KEY_BYTES = 16;
    private static final SecureRandom RANDOM = new SecureRandom();

    private VoiceSettings() {}

    static int mode(Context context) {
        int mode = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(MODE, OFF);
        return mode == PUSH_TO_TALK || mode == ALWAYS ? mode : OFF;
    }

    static void setMode(Context context, int mode) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putInt(MODE, mode).apply();
    }

    static String newKey() {
        byte[] key = new byte[KEY_BYTES];
        RANDOM.nextBytes(key);
        StringBuilder text = new StringBuilder(KEY_BYTES * 2);
        for (byte value : key) {
            text.append(Character.forDigit((value >>> 4) & 15, 16));
            text.append(Character.forDigit(value & 15, 16));
        }
        return text.toString();
    }

    static byte[] parseKey(String text) {
        if (text == null || !text.matches("[0-9a-fA-F]{32}")) {
            return null;
        }
        byte[] key = new byte[KEY_BYTES];
        for (int i = 0; i < key.length; i++) {
            int offset = i * 2;
            key[i] = (byte) Integer.parseInt(text.substring(offset, offset + 2), 16);
        }
        return key;
    }

    @SuppressWarnings("deprecation") // The VPN can be separate from the active physical network.
    static InetAddress vpnAddress(Context context) {
        ConnectivityManager manager = context.getSystemService(ConnectivityManager.class);
        if (manager != null) {
            for (Network network : manager.getAllNetworks()) {
                NetworkCapabilities capabilities = manager.getNetworkCapabilities(network);
                LinkProperties properties = manager.getLinkProperties(network);
                if (capabilities == null || !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
                        || properties == null) {
                    continue;
                }
                for (LinkAddress link : properties.getLinkAddresses()) {
                    if (VoiceProtocol.isVpnAddress(link.getAddress())) {
                        return link.getAddress();
                    }
                }
            }
        }
        try {
            Enumeration<NetworkInterface> interfaces = NetworkInterface.getNetworkInterfaces();
            while (interfaces != null && interfaces.hasMoreElements()) {
                NetworkInterface network = interfaces.nextElement();
                if (!network.isUp() || !(network.getName().startsWith("tun")
                        || network.getName().startsWith("tailscale"))) {
                    continue;
                }
                for (Enumeration<InetAddress> addresses = network.getInetAddresses(); addresses.hasMoreElements();) {
                    InetAddress address = addresses.nextElement();
                    if (VoiceProtocol.isVpnAddress(address)) {
                        return address;
                    }
                }
            }
        } catch (SocketException unavailable) {
            return null;
        }
        return null;
    }
}
