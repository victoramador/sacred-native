package dev.sacredgold.android;

import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.zip.DeflaterOutputStream;

final class PrivateGame implements AutoCloseable {
    static final String HOST = "private_game_host";
    static final String PORT = "private_game_port";
    static final String DIFFICULTY = "private_game_difficulty";
    static final int DEFAULT_PORT = 2006;
    private static final int LAN_PORT = 2005;
    private static final int ANNOUNCEMENT_SIZE = 0xae;
    private static final int GOG_228_LAN_VERSION = 56504;
    private static final int GOG_228_CAMPAIGN = 0x18;
    private static final int[] DIFFICULTY_FLAGS = {0, 0x100, 0x200, 0x400, 0x800};

    private final ScheduledExecutorService announcer = Executors.newSingleThreadScheduledExecutor();
    private byte[] packet;

    PrivateGame(String host, int port, int difficulty, String name, Runnable onError) {
        announcer.scheduleWithFixedDelay(() -> {
            try {
                if (packet == null) {
                    packet = announcement(resolve(host), port, DIFFICULTY_FLAGS[difficulty], name);
                }

                // Feed the original LAN list on this device. The guest opens the real TCP session on selection.
                try (DatagramSocket socket = new DatagramSocket()) {
                    InetAddress loopback = InetAddress.getByAddress(new byte[] {127, 0, 0, 1});
                    socket.send(new DatagramPacket(packet, packet.length, loopback, LAN_PORT));
                }
            } catch (IOException error) {
                Log.w("SacredPrivateGame", "Could not register the private server", error);
                onError.run();
                close();
            }
        }, 0, 1500, TimeUnit.MILLISECONDS);
    }

    private static Inet4Address resolve(String host) throws UnknownHostException {
        for (InetAddress address : InetAddress.getAllByName(host)) {
            if (address instanceof Inet4Address && !address.isAnyLocalAddress() && !address.isMulticastAddress()) {
                return (Inet4Address) address;
            }
        }

        throw new UnknownHostException("No IPv4 address");
    }

    private static byte[] announcement(Inet4Address address, int port, int difficultyFlag, String name) throws IOException {
        ByteBuffer data = ByteBuffer.allocate(ANNOUNCEMENT_SIZE).order(ByteOrder.LITTLE_ENDIAN);
        data.putShort((short) GOG_228_LAN_VERSION);
        data.putShort((short) port);
        // The guest stores the address in host byte order before converting it for connect().
        data.putInt(ByteBuffer.wrap(address.getAddress()).getInt());
        data.putInt(GOG_228_CAMPAIGN | difficultyFlag);
        data.put((byte) 0).put((byte) 4);
        data.put(name.getBytes(StandardCharsets.UTF_16LE));

        ByteArrayOutputStream wire = new ByteArrayOutputStream();
        wire.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(ANNOUNCEMENT_SIZE).array());
        try (DeflaterOutputStream compressed = new DeflaterOutputStream(wire)) {
            compressed.write(data.array());
        }
        return wire.toByteArray();
    }

    @Override
    public void close() {
        announcer.shutdown();
    }
}
