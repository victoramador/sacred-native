#import <AVFoundation/AVFoundation.h>
#import <CommonCrypto/CommonHMAC.h>
#import <UIKit/UIKit.h>

#include <SDL.h>
#include <algorithm>
#include <arpa/inet.h>
#include <array>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <ifaddrs.h>
#include <optional>
#include <unistd.h>

#include "proximity_voice.h"

void sacred_ios_expect_voice_peer(uint32_t address, uint16_t port);
std::array<int32_t, 5> sacred_ios_voice_position();

namespace {
constexpr uint16_t voicePort = 24606;
constexpr uint32_t magic = 0x53475631; // SGV1
constexpr size_t headerLength = 20, tagLength = 16, samples = 160, relayHeader = 13;
constexpr uint64_t expiryMs = 1500;
enum PacketType : uint8_t { Position = 1, Audio = 2, Bye = 3, Relay = 4, Ready = 5 };
using Secret = std::array<uint8_t, 16>;
using Frame = std::array<int16_t, samples>;
using Wire = std::array<uint8_t, headerLength + relayHeader + samples + tagLength>;

template<class Value> void put(uint8_t* bytes, Value value) {
    for (size_t i = sizeof(value); i; --i) {
        bytes[i - 1] = static_cast<uint8_t>(value & 255);
        value >>= 8;
    }
}

template<class Value> Value get(const uint8_t* bytes) {
    Value value = 0;
    for (size_t index = 0; index < sizeof(Value); ++index) value = (value << 8) | bytes[index];
    return value;
}

std::optional<Secret> parse(NSString* key) {
    if (key.length != 32 || [key rangeOfString:@"[^0-9a-fA-F]" options:NSRegularExpressionSearch].location != NSNotFound) {
        return std::nullopt;
    }
    Secret bytes{};
    for (NSUInteger i = 0; i < bytes.size(); ++i) {
        const auto digit = [](unichar c) { return c <= '9' ? c - '0' : (c | 0x20) - 'a' + 10; };
        bytes[i] = static_cast<uint8_t>(16 * digit([key characterAtIndex:2 * i]) + digit([key characterAtIndex:2 * i + 1]));
    }
    return bytes;
}

void tag(const Secret& secret, const uint8_t* bytes, size_t length, uint8_t* out) {
    std::array<uint8_t, 32> hmac{};
    CCHmac(kCCHmacAlgSHA256, secret.data(), secret.size(), bytes, length, hmac.data());
    std::memcpy(out, hmac.data(), tagLength);
}

uint8_t encode(int16_t sample) {
    const unsigned amplitude = std::min(32635, std::abs(int(sample))) + 132;
    const unsigned exponent = 24u - unsigned(__builtin_clz(amplitude));
    return static_cast<uint8_t>(~((sample < 0 ? 128u : 0u) | (exponent << 4) | ((amplitude >> (exponent + 3)) & 15)));
}

int decode(uint8_t sample) {
    const unsigned code = ~sample & 0xff;
    const int magnitude = int((((code & 15) << 3) + 132) << ((code >> 4) & 7));
    return code & 128 ? 132 - magnitude : magnitude - 132;
}

bool vpnAddress(uint32_t address) { return (address & 0xffc00000u) == 0x64400000u; }

uint32_t vpnLocalAddress() {
    ifaddrs* entries = nullptr;
    if (getifaddrs(&entries) != 0) return 0;
    uint32_t local = 0;
    for (const ifaddrs* entry = entries; entry; entry = entry->ifa_next) {
        if (!entry->ifa_addr || entry->ifa_addr->sa_family != AF_INET || std::strncmp(entry->ifa_name, "utun", 4)) continue;
        const uint32_t address = reinterpret_cast<const sockaddr_in*>(entry->ifa_addr)->sin_addr.s_addr;
        if (vpnAddress(ntohl(address))) { local = address; break; }
    }
    freeifaddrs(entries);
    return local;
}

int setting(NSString* key, int fallback = 100, int maximum = 100) {
    NSUserDefaults* preferences = NSUserDefaults.standardUserDefaults;
    return [preferences objectForKey:key] ? std::clamp(int([preferences integerForKey:key]), 0, maximum) : fallback;
}

class GuestVoice {
public:
    GuestVoice(uint32_t host, uint16_t port, Secret secret) : host_(host), port_(port), secret_(secret) {}
    ~GuestVoice() { disconnect(); }

    void tick(bool foreground) {
        const uint64_t now = SDL_GetTicks64();
        if (!foreground) {
            if (fd_ >= 0) disconnect();
            pressed = false;
            return;
        }
        if (fd_ < 0) {
            if (now < nextRetry_) return;
            nextRetry_ = now + 2000;
            if (!connectSocket()) return;
        }
        const auto point = sacred_ios_voice_position();
        if (point[0] < 1 || point[0] > 16 || point[3] < 0 || point[3] > 255 || point[4] < 1 || point[4] > 65535) {
            stopAudio();
            if (published_) send(Bye, nullptr, 0);
            published_ = false;
            serverId_ = 0;
            for (int i = 0; i < 32; ++i) {
                Wire discard{};
                if (recv(fd_, discard.data(), discard.size(), MSG_DONTWAIT) <= 0) break;
            }
            return;
        }
        if (now >= nextPosition_) {
            std::array<uint8_t, 20> data{};
            for (size_t i = 0; i < point.size(); ++i) put(data.data() + 4*i, uint32_t(point[i]));
            send(Position, data.data(), data.size());
            published_ = true;
            nextPosition_ = now + 100;
        }
        if (!ready(now)) serverId_ = 0;
        receive(now);
        if (ready(now)) {
            const auto mode = sacred_ios_voice_mode();
            if (microphoneAllowed && (mode == VoiceMode::Always || (mode == VoiceMode::PushToTalk && pressed))) capture(now);
            else stopCapture();
        } else {
            stopAudio();
        }
    }

    bool ready(uint64_t now) const { return published_ && serverId_ && now - lastReady_ < expiryMs; }
    bool pressed = false;
    bool microphoneAllowed = false;

private:
    bool connectSocket() {
        const uint32_t local = vpnLocalAddress();
        if (!local) return false;
        const int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        if (fd < 0) return false;
        sockaddr_in from{}, to{};
        from.sin_len = to.sin_len = sizeof(from);
        from.sin_family = to.sin_family = AF_INET;
        from.sin_addr.s_addr = local;
        to.sin_addr.s_addr = htonl(host_);
        to.sin_port = htons(voicePort);
        if (bind(fd, reinterpret_cast<const sockaddr*>(&from), sizeof(from)) ||
            connect(fd, reinterpret_cast<const sockaddr*>(&to), sizeof(to))) {
            close(fd);
            return false;
        }
        fd_ = fd;
        do { arc4random_buf(&id_, sizeof(id_)); } while (!id_);
        sequence_ = 0;
        serverId_ = 0;
        nextPosition_ = 0;
        sacred_ios_expect_voice_peer(host_, port_);
        return true;
    }

    void send(PacketType type, const uint8_t* payload, size_t count) {
        Wire wire{};
        put(wire.data(), magic);
        wire[4] = type;
        put(wire.data() + 8, id_);
        put(wire.data() + 16, ++sequence_);
        if (count) std::memcpy(wire.data() + headerLength, payload, count);
        const size_t content = headerLength + count;
        tag(secret_, wire.data(), content, wire.data() + content);
        ::send(fd_, wire.data(), content + tagLength, MSG_DONTWAIT);
    }

    void receive(uint64_t now) {
        std::array<int32_t, samples> mix{};
        bool mixed = false;
        for (int i = 0; i < 12; ++i) {
            std::array<uint8_t, Wire{}.size() + 1> wire{};
            const ssize_t length = recv(fd_, wire.data(), wire.size(), MSG_DONTWAIT);
            if (length <= 0) break;
            if (length < ssize_t(headerLength + tagLength) || get<uint32_t>(wire.data()) != magic || wire[5] || wire[6] || wire[7]) continue;
            const auto type = wire[4];
            if ((type != Ready || length != ssize_t(headerLength + tagLength + 8)) &&
                (type != Relay || length != ssize_t(headerLength + tagLength + relayHeader + samples))) continue;
            const size_t content = size_t(length) - tagLength;
            std::array<uint8_t, tagLength> expected{};
            tag(secret_, wire.data(), content, expected.data());
            uint8_t difference = 0;
            for (size_t offset = 0; offset < expected.size(); ++offset) difference |= expected[offset] ^ wire[content + offset];
            if (difference) continue;
            const uint64_t sender = get<uint64_t>(wire.data() + 8);
            const uint32_t sequence = get<uint32_t>(wire.data() + 16);
            if (!sender || !sequence) continue;
            const uint8_t* payload = wire.data() + headerLength;
            if (type == Ready && get<uint64_t>(payload) == id_) {
                if (!ready(now) || (serverId_ == sender && sequence > serverSequence_)) {
                    serverId_ = sender;
                    serverSequence_ = sequence;
                    lastReady_ = now;
                }
            } else if (type == Relay && ready(now) && serverId_ == sender && sequence > serverSequence_) {
                serverSequence_ = sequence;
                const uint64_t source = get<uint64_t>(payload);
                const int gain = payload[12] * setting(@"voice_volume");
                if (!source || source == id_ || !gain) continue;
                mixed = true;
                for (size_t sample = 0; sample < samples; ++sample) mix[sample] += decode(payload[relayHeader + sample]) * gain / 25500;
            }
        }
        if (!mixed) return;
        if (!out_) out_ = openAudio(false);
        if (!out_) return;
        Frame frame{};
        for (size_t i = 0; i < frame.size(); ++i) frame[i] = int16_t(std::clamp(mix[i], -32768, 32767));
        if (SDL_GetQueuedAudioSize(out_) > 3 * sizeof(frame)) SDL_ClearQueuedAudio(out_);
        SDL_QueueAudio(out_, frame.data(), sizeof(frame));
    }

    SDL_AudioDeviceID openAudio(bool recording) {
        if (!(SDL_WasInit(SDL_INIT_AUDIO) & SDL_INIT_AUDIO) && SDL_InitSubSystem(SDL_INIT_AUDIO)) return 0;
        SDL_AudioSpec desired{};
        desired.freq = 8000;
        desired.format = AUDIO_S16SYS;
        desired.channels = 1;
        desired.samples = 256;
        const auto device = SDL_OpenAudioDevice(nullptr, recording, &desired, nullptr, 0);
        if (device) SDL_PauseAudioDevice(device, 0);
        return device;
    }

    void capture(uint64_t now) {
        const int gain = setting(@"mic_gain", 100, 200);
        if (!gain) { stopCapture(); return; }
        if (!in_ && now >= nextCapture_) {
            in_ = openAudio(true);
            nextCapture_ = now + 2000;
        }
        if (!in_) return;
        Frame frame{};
        if (SDL_GetQueuedAudioSize(in_) > 5 * sizeof(frame)) SDL_ClearQueuedAudio(in_);
        if (SDL_GetQueuedAudioSize(in_) < sizeof(frame) || SDL_DequeueAudio(in_, frame.data(), sizeof(frame)) != sizeof(frame)) return;
        std::array<uint8_t, samples> encoded{};
        for (size_t i = 0; i < frame.size(); ++i) encoded[i] = encode(int16_t(std::clamp(int(frame[i]) * gain / 100, -32768, 32767)));
        send(Audio, encoded.data(), encoded.size());
    }

    void stopCapture() { if (in_) { SDL_CloseAudioDevice(in_); in_ = 0; } }
    void stopAudio() { stopCapture(); if (out_) { SDL_CloseAudioDevice(out_); out_ = 0; } }
    void disconnect() {
        stopAudio();
        if (fd_ >= 0) {
            if (published_) send(Bye, nullptr, 0);
            close(fd_);
            fd_ = -1;
        }
        published_ = false;
        serverId_ = 0;
        sacred_ios_expect_voice_peer(0, 0);
    }

    uint32_t host_;
    uint16_t port_;
    Secret secret_;
    int fd_ = -1;
    SDL_AudioDeviceID in_ = 0, out_ = 0;
    uint64_t id_ = 0, serverId_ = 0, lastReady_ = 0, nextPosition_ = 0, nextCapture_ = 0, nextRetry_ = 0;
    uint32_t sequence_ = 0, serverSequence_ = 0;
    bool published_ = false;
};

std::optional<GuestVoice> guest;
NSTimer* timer;
NSUInteger permissionRequest = 0;
}

VoiceMode sacred_ios_voice_mode() { return VoiceMode(setting(@"voice_mode", 0, 2)); }
NSString* sacred_ios_vpn_address() {
    in_addr address{vpnLocalAddress()};
    std::array<char, INET_ADDRSTRLEN> text{};
    return address.s_addr && inet_ntop(AF_INET, &address, text.data(), text.size()) ? @(text.data()) : nil;
}
bool sacred_ios_voice_enabled() { return guest.has_value(); }
bool sacred_ios_voice_ready() { return guest && guest->ready(SDL_GetTicks64()); }
void sacred_ios_voice_pressed(bool active) { if (guest) guest->pressed = active; }

void sacred_ios_start_voice(uint32_t host, uint16_t gamePort, NSString* code) {
    const auto key = parse(code);
    if (!key || !vpnAddress(host) || sacred_ios_voice_mode() == VoiceMode::Off) return;
    sacred_ios_stop_voice();
    guest.emplace(host, gamePort, *key);
    const NSUInteger request = ++permissionRequest;
    [AVAudioSession.sharedInstance requestRecordPermission:^(BOOL allowed) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (guest && request == permissionRequest) {
                guest->microphoneAllowed = allowed;
                if (allowed) SDL_SetHint(SDL_HINT_AUDIO_CATEGORY, "playandrecord");
            }
        });
    }];
    timer = [NSTimer timerWithTimeInterval:.02 repeats:YES block:^(__unused NSTimer* tick) {
        if (guest) guest->tick(UIApplication.sharedApplication.applicationState == UIApplicationStateActive);
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

void sacred_ios_stop_voice() {
    ++permissionRequest;
    [timer invalidate];
    timer = nil;
    if (guest) guest.reset();
}
