package dev.sacredgold.android;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.AudioTrack;
import android.media.MediaRecorder;
import android.os.SystemClock;
import android.util.Log;
import java.io.IOException;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.SocketTimeoutException;
import java.nio.ByteBuffer;
import java.util.ArrayDeque;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;

import static dev.sacredgold.android.VoiceProtocol.*;

final class ProximityVoice implements AutoCloseable {
    private static final String TAG = "SacredVoice";
    private static final int RATE = 8000, FRAME_MS = 20, POSITION_MS = 100;
    private static final int FRAME_BYTES = SAMPLES * Short.BYTES;
    private static final int GUESTS = 3;
    private static final byte[] EMPTY = new byte[0];
    private static ProximityVoice positionOwner;

    static native int[] readPlayerPosition();
    private static native void setExpectedGamePeer(int ipv4NetworkOrder, int gameTcpPort);

    private static final class Peer {
        final InetSocketAddress endpoint;
        final long id;
        long sequence, lastPosition;
        int[] position;

        Peer(InetSocketAddress endpoint, long id) {
            this.endpoint = endpoint;
            this.id = id;
        }
    }

    private static final class Stream {
        final ArrayDeque<short[]> frames = new ArrayDeque<>();
        long lastFrame, sequence;
    }

    private final Context context;
    private final String remoteHost;
    private final int gamePort, mode;
    private final VoiceProtocol protocol;
    private final Thread worker;
    private volatile boolean foreground, pressed, microphoneAllowed, closed;
    private volatile int microphoneGain = 100;
    private volatile int voiceVolume = 100;
    private String status = "Esperando a entrar en la partida";

    // Socket, audio devices and session state belong to the worker.
    private DatagramSocket socket;
    private InetSocketAddress endpoint;
    private int[] local;
    private long id, sequence, serverId, serverSequence, lastReady;
    private long nextPosition, nextPlayback, nextRecordAttempt;
    private boolean published;
    private final Map<Long, Peer> peers = new HashMap<>();
    private final Map<Long, Stream> streams = new HashMap<>();
    private final DatagramPacket input = new DatagramPacket(new byte[MAX_PACKET + 1], MAX_PACKET + 1);
    private AudioRecord record;
    private AudioTrack track;
    private final short[] capture = new short[SAMPLES];
    private final byte[] encoded = new byte[SAMPLES];
    private int captured;
    private final int[] mixed = new int[SAMPLES];
    private final short[] playback = new short[SAMPLES];

    ProximityVoice(Context context, String remoteHostOrNull, int gameTcpPort, byte[] key, int mode) {
        this.context = context.getApplicationContext();
        remoteHost = remoteHostOrNull;
        gamePort = gameTcpPort;
        this.mode = mode;
        protocol = new VoiceProtocol(key);
        worker = new Thread(this::run, "sacred-proximity-voice");
        worker.setDaemon(true);
        worker.start();
    }

    void setForeground(boolean active) {
        if (!active) {
            pressed = false;
        } else if (!foreground) {
            microphoneGain = AppSettings.micGain(context);
            voiceVolume = AppSettings.voiceVolume(context);
        }
        foreground = active;
    }

    void setPressed(boolean active) {
        pressed = active && foreground && !closed;
    }

    void setMicrophoneAllowed(boolean allowed) {
        microphoneAllowed = allowed;
    }

    @Override public void close() {
        closed = true;
        foreground = false;
        pressed = false;
        worker.interrupt();
    }

    private void run() {
        while (!closed) {
            try {
                if (!foreground || mode == VoiceSettings.OFF) {
                    closeSession();
                    Thread.sleep(100);
                    continue;
                }
                if (socket == null) {
                    openSession();
                }
                tick();
            } catch (InterruptedException stopped) {
                break;
            } catch (IOException error) {
                updateStatus("Voz sin conexión. Comprueba Tailscale.");
                Log.w(TAG, "Voice socket unavailable", error);
                closeSession();
                try {
                    Thread.sleep(2000);
                } catch (InterruptedException stopped) {
                    break;
                }
            }
        }
        closeSession();
    }

    private void openSession() throws IOException {
        InetAddress localAddress = VoiceSettings.vpnAddress(context);
        if (localAddress == null) {
            throw new IOException("No local Tailscale IPv4 address");
        }
        InetAddress gameAddress = null;
        if (remoteHost == null) {
            gameAddress = InetAddress.getByAddress(new byte[] {127, 0, 0, 1});
        } else {
            for (InetAddress address : InetAddress.getAllByName(remoteHost)) {
                if (isVpnAddress(address)) {
                    gameAddress = address;
                    break;
                }
            }
            if (gameAddress == null) {
                throw new IOException("No Tailscale IPv4 address");
            }
        }
        // The native publisher independently checks the actual Sacred TCP connection.
        socket = new DatagramSocket(new InetSocketAddress(localAddress, remoteHost == null ? PORT : 0));
        socket.setSoTimeout(5);
        if (remoteHost != null) {
            endpoint = new InetSocketAddress(gameAddress, PORT);
            socket.connect(endpoint);
        }
        synchronized (ProximityVoice.class) {
            if (!closed && foreground) {
                setExpectedGamePeer(ByteBuffer.wrap(gameAddress.getAddress()).getInt(), gamePort);
                positionOwner = this;
            }
        }
        id = nonce();
        sequence = 0;
        nextPosition = nextPlayback = 0;
    }

    private void tick() throws IOException, InterruptedException {
        long now = SystemClock.elapsedRealtime();
        if (now >= nextPosition) {
            nextPosition = now + POSITION_MS;
            int[] position = readPlayerPosition();
            updatePosition(validPosition(position) && foreground ? position : null, now);
        }
        if (local == null || !foreground) {
            stopCapture();
            stopPlayback();
            discardInput();
            Thread.sleep(20);
            return;
        }
        try {
            input.setLength(input.getData().length);
            socket.receive(input);
            if (isVpnAddress(input.getAddress()) && foreground && !closed) {
                Packet packet = protocol.decode(input.getData(), input.getLength());
                if (packet != null) {
                    receive(packet, (InetSocketAddress) input.getSocketAddress(), SystemClock.elapsedRealtime());
                }
            }
        } catch (SocketTimeoutException idle) {
            // Capture and playout still need to run when the room is quiet.
        }
        now = SystemClock.elapsedRealtime();
        processCapture(now);
        processPlayback(now);
    }

    private void discardInput() throws IOException {
        try {
            for (int i = 0; i < 32; i++) {
                input.setLength(input.getData().length);
                socket.receive(input);
            }
        } catch (SocketTimeoutException idle) {
            // The socket has no queued room messages.
        }
    }

    private void updateStatus(String next) {
        if (!status.equals(next)) {
            status = next;
            Log.i(TAG, next);
        }
    }

    private void updatePosition(int[] position, long now) throws IOException {
        local = position;
        if (position == null) {
            updateStatus("Esperando a entrar en la partida");
            if (published) {
                send(endpoint, BYE, EMPTY);
                published = false;
            }
            peers.clear();
            resetServer();
            return;
        }

        expirePeers(now);
        if (endpoint != null) {
            if (!serverReady(now)) {
                resetServer();
            }
            ByteBuffer data = ByteBuffer.allocate(5 * Integer.BYTES);
            for (int value : position) {
                data.putInt(value);
            }
            send(endpoint, POS, data.array());
            published = true;
            updateStatus(serverReady(now) ? "Voz conectada" : "Esperando al anfitrión de voz");
        } else {
            updateStatus(peers.isEmpty() ? "Esperando invitados de voz" : "Voz conectada");
        }
    }

    private void expirePeers(long now) {
        Iterator<Peer> iterator = peers.values().iterator();
        while (iterator.hasNext()) {
            Peer peer = iterator.next();
            if (now - peer.lastPosition >= EXPIRY_MS || peer.position[0] == local[0]) {
                iterator.remove();
                streams.remove(peer.id);
            } else if (gain(peer.position, local) == 0) {
                streams.remove(peer.id);
            }
        }
    }

    private boolean serverReady(long now) {
        return serverId != 0 && now - lastReady < EXPIRY_MS;
    }

    private void resetServer() {
        serverId = serverSequence = lastReady = 0;
        streams.clear();
    }

    private void receive(Packet packet, InetSocketAddress sender, long now) throws IOException {
        if (endpoint == null) {
            receiveAsHost(packet, sender, now);
        } else if (endpoint.equals(sender)) {
            receiveAsGuest(packet, now);
        }
    }

    private void receiveAsHost(Packet packet, InetSocketAddress sender, long now) throws IOException {
        if (packet.sender == id) {
            return;
        }
        Peer peer = peers.get(packet.sender);
        if (peer != null && (!peer.endpoint.equals(sender) || packet.sequence <= peer.sequence)) {
            return;
        }
        if (packet.type == POS) {
            ByteBuffer data = ByteBuffer.wrap(packet.payload);
            int[] position = {data.getInt(), data.getInt(), data.getInt(), data.getInt(), data.getInt()};
            if (!validPosition(position) || position[0] == local[0]) {
                return;
            }
            for (Peer other : peers.values()) {
                if (other != peer && other.position[0] == position[0]) {
                    return;
                }
            }
            if (peer == null) {
                if (peers.size() >= GUESTS) {
                    return;
                }
                peer = new Peer(sender, packet.sender);
                peers.put(packet.sender, peer);
            }
            peer.position = position;
            peer.lastPosition = now;
            peer.sequence = packet.sequence;
            send(sender, READY, ByteBuffer.allocate(Long.BYTES).putLong(packet.sender).array());
        } else if (peer != null && packet.type == BYE) {
            peers.remove(peer.id);
            streams.remove(peer.id);
        } else if (peer != null && packet.type == AUDIO && now - peer.lastPosition < EXPIRY_MS) {
            peer.sequence = packet.sequence;
            queueAudio(peer.id, packet.sequence, gain(peer.position, local), packet.payload, 0, now);
            forward(peer.id, packet.sequence, peer.position, packet.payload, now);
        }
    }

    private void receiveAsGuest(Packet packet, long now) {
        if (packet.type == READY && ByteBuffer.wrap(packet.payload).getLong() == id) {
            if (!serverReady(now) || (serverId == packet.sender && packet.sequence > serverSequence)) {
                serverId = packet.sender;
                serverSequence = packet.sequence;
                lastReady = now;
            }
        } else if (packet.type == RELAY && serverReady(now) && packet.sender == serverId
                && packet.sequence > serverSequence) {
            serverSequence = packet.sequence;
            ByteBuffer data = ByteBuffer.wrap(packet.payload);
            long source = data.getLong();
            long audioSequence = Integer.toUnsignedLong(data.getInt());
            int gain = data.get() & 0xff;
            if (source != 0 && source != id) {
                queueAudio(source, audioSequence, gain, packet.payload, RELAY_HEADER, now);
            }
        }
    }

    private void forward(long source, long sourceSequence, int[] position, byte[] audio, long now)
            throws IOException {
        for (Peer peer : peers.values()) {
            if (peer.id == source || now - peer.lastPosition >= EXPIRY_MS) {
                continue;
            }
            int gain = gain(position, peer.position);
            if (gain > 0) {
                byte[] relay = ByteBuffer.allocate(RELAY_HEADER + SAMPLES).putLong(source)
                    .putInt((int) sourceSequence).put((byte) gain).put(audio).array();
                send(peer.endpoint, RELAY, relay);
            }
        }
    }

    private void send(InetSocketAddress target, int type, byte[] data) throws IOException {
        byte[] wire = protocol.encode(type, id, ++sequence, data);
        socket.send(new DatagramPacket(wire, wire.length, target));
    }

    private boolean wantsMicrophone(long now) {
        return foreground && !closed && microphoneAllowed && microphoneGain > 0 && local != null
            && (mode == VoiceSettings.ALWAYS || (mode == VoiceSettings.PUSH_TO_TALK && pressed))
            && (endpoint == null || serverReady(now));
    }

    private void processCapture(long now) throws IOException {
        if (!wantsMicrophone(now)) {
            stopCapture();
            return;
        }
        try {
            if (record == null && now >= nextRecordAttempt) {
                int minimum = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT);
                record = new AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION, RATE,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                    Math.max(minimum, FRAME_BYTES * 3));
                record.startRecording();
                if (record.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
                    throw new IllegalStateException("Microphone did not start");
                }
            }
            if (record == null) {
                return;
            }
            int count = record.read(capture, captured, SAMPLES - captured, AudioRecord.READ_NON_BLOCKING);
            if (count < 0) {
                nextRecordAttempt = now + 2000;
                stopCapture();
                return;
            }
            captured += count;
            if (captured < SAMPLES) {
                return;
            }
            captured = 0;
        } catch (RuntimeException error) {
            nextRecordAttempt = now + 2000;
            stopCapture();
            Log.w(TAG, "Microphone unavailable", error);
            return;
        }

        if (wantsMicrophone(SystemClock.elapsedRealtime())) {
            int gain = microphoneGain;
            for (int i = 0; i < SAMPLES; i++) {
                encoded[i] = encodeSample(scalePcm(capture[i], gain));
            }
            if (endpoint == null) {
                forward(id, ++sequence, local, encoded, now);
            } else {
                send(endpoint, AUDIO, encoded);
            }
        }
    }

    private void queueAudio(long source, long audioSequence, int gain, byte[] audio, int offset, long now) {
        if (gain == 0 || voiceVolume == 0) {
            streams.remove(source);
            return;
        }
        Stream stream = streams.get(source);
        if (stream == null) {
            if (streams.size() >= GUESTS) {
                return;
            }
            stream = new Stream();
            streams.put(source, stream);
        }
        if (audioSequence <= stream.sequence) {
            return;
        }
        stream.sequence = audioSequence;
        stream.lastFrame = now;
        if (stream.frames.size() == 3) {
            stream.frames.removeFirst();
        }
        short[] frame = new short[SAMPLES];
        for (int i = 0; i < SAMPLES; i++) {
            frame[i] = (short) (decodeSample(audio[offset + i]) * gain / 255);
        }
        stream.frames.addLast(frame);
    }

    private void processPlayback(long now) {
        int volume = voiceVolume;
        if (!foreground || closed || volume == 0) {
            stopPlayback();
            return;
        }
        if (now < nextPlayback) {
            return;
        }
        Arrays.fill(mixed, 0);
        boolean hasFrame = false;
        Iterator<Stream> iterator = streams.values().iterator();
        while (iterator.hasNext()) {
            Stream stream = iterator.next();
            if (now - stream.lastFrame >= 120) {
                iterator.remove();
                continue;
            }
            short[] frame = stream.frames.pollFirst();
            if (frame != null) {
                hasFrame = true;
                for (int i = 0; i < SAMPLES; i++) {
                    mixed[i] += frame[i];
                }
            }
        }
        if (!hasFrame) {
            return;
        }
        nextPlayback = nextPlayback == 0 || now - nextPlayback >= FRAME_MS
            ? now + FRAME_MS : nextPlayback + FRAME_MS;
        for (int i = 0; i < SAMPLES; i++) {
            playback[i] = scalePcm(mixed[i], volume);
        }
        try {
            if (track == null) {
                int minimum = AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT);
                track = new AudioTrack.Builder()
                    .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                    .setAudioFormat(new AudioFormat.Builder().setSampleRate(RATE)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                    .setBufferSizeInBytes(Math.max(minimum, FRAME_BYTES * 3))
                    .setTransferMode(AudioTrack.MODE_STREAM).build();
                track.play();
            }
            if (track.write(playback, 0, playback.length, AudioTrack.WRITE_NON_BLOCKING) < 0) {
                stopPlayback();
            }
        } catch (RuntimeException error) {
            stopPlayback();
            Log.w(TAG, "Voice playback unavailable", error);
        }
    }

    private static short scalePcm(int sample, int percent) {
        int scaled = sample * percent / 100;
        return (short) Math.max(Short.MIN_VALUE, Math.min(Short.MAX_VALUE, scaled));
    }

    private void stopCapture() {
        captured = 0;
        if (record != null) {
            record.release();
            record = null;
        }
    }

    private void stopPlayback() {
        streams.clear();
        if (track != null) {
            track.release();
            track = null;
        }
    }

    private void closeSession() {
        synchronized (ProximityVoice.class) {
            if (positionOwner == this) {
                setExpectedGamePeer(0, 0);
                positionOwner = null;
            }
        }
        if (socket != null) {
            if (published) {
                try {
                    send(endpoint, BYE, EMPTY);
                } catch (IOException ignored) {
                    // The host expires the last position after a short timeout.
                }
                published = false;
            }
            socket.close();
            socket = null;
        }
        endpoint = null;
        local = null;
        peers.clear();
        resetServer();
        stopCapture();
        stopPlayback();
    }
}
