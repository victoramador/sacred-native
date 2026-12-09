package dev.sacredgold.android;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class GameInvitation {
    private static final String PREFIX = "sacrednative://join/v1/";
    private static final String CARD_ROUTE = "://victoramador.github.io/sacred-native-invite/#v1/";
    private static final Pattern CODE = Pattern.compile("(?m)^(?:" + Pattern.quote(PREFIX) + "|https?" + Pattern.quote(CARD_ROUTE)
        + ")([0-9]{1,3}(?:\\.[0-9]{1,3}){3})/([0-9]{1,5})/([0-4])(?:/([a-fA-F0-9]{32}))?[ \\t]*$");

    final String host;
    final int port;
    final int difficulty;
    final String voiceKey;

    GameInvitation(String host, int port, int difficulty, String voiceKey) {
        this.host = host;
        this.port = port;
        this.difficulty = difficulty;
        this.voiceKey = voiceKey;
    }

    String code() {
        return PREFIX + payload();
    }

    String card() {
        return "https" + CARD_ROUTE + payload();
    }

    private String payload() {
        return host + "/" + port + "/" + difficulty + (voiceKey == null ? "" : "/" + voiceKey);
    }

    static GameInvitation parse(String sharedText) {
        if (sharedText == null || sharedText.length() > 4096) return null;
        Matcher match = CODE.matcher(sharedText.replace("\r\n", "\n").trim());
        if (!match.find()) return null;
        String host = match.group(1);
        int port = Integer.parseInt(match.group(2));
        int difficulty = Integer.parseInt(match.group(3));
        String key = match.group(4);
        if (match.find() || port < 1 || port > 65535) return null;
        String[] parts = host.split("\\.");
        int first = Integer.parseInt(parts[0]);
        if (first == 0 || first == 127 || first >= 224) return null;
        for (String part : parts) {
            if (Integer.parseInt(part) > 255 || (part.length() > 1 && part.charAt(0) == '0')) return null;
        }
        return new GameInvitation(host, port, difficulty, key);
    }
}
