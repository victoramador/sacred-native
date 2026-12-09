#import <UIKit/UIKit.h>

#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netdb.h>
#include <unistd.h>
#include <zlib.h>

#include <array>
#include <atomic>
#include <cstdio>
#include <cstdint>
#include <cstring>

#include "mobile_ui.h"
#include "game_invitation.h"
#include "private_game.h"
#include "proximity_voice.h"

namespace {
constexpr uint16_t defaultPort = 2006;
constexpr uint16_t lanPort = 2005;
constexpr uint32_t announcementSize = 0xae;
constexpr uint16_t gameVersion = 56504;
constexpr std::array<uint32_t, 5> difficultyFlags{0, 0x100, 0x200, 0x400, 0x800};
dispatch_source_t announcer;
std::atomic<bool> hostRequested{false};
std::atomic<uint16_t> hostPort{0};

NSString* lanAddress() {
    ifaddrs* interfaces = nullptr;
    if (getifaddrs(&interfaces)) return nil;
    NSString* chosen = nil;
    for (const ifaddrs* entry = interfaces; entry; entry = entry->ifa_next) {
        if (!entry->ifa_addr || entry->ifa_addr->sa_family != AF_INET || !(entry->ifa_flags & IFF_UP) ||
            (entry->ifa_flags & IFF_LOOPBACK) || std::strncmp(entry->ifa_name, "en", 2) != 0) continue;
        const auto* address = reinterpret_cast<const sockaddr_in*>(entry->ifa_addr);
        char buffer[INET_ADDRSTRLEN]{};
        if (!inet_ntop(AF_INET, &address->sin_addr, buffer, sizeof buffer)) continue;
        chosen = @(buffer);
        if (std::strcmp(entry->ifa_name, "en0") == 0) break;
    }
    freeifaddrs(interfaces);
    return chosen;
}

in_addr resolve(NSString* host) {
    addrinfo hints{};
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    addrinfo* addresses = nullptr;
    in_addr result{};
    if (getaddrinfo(host.UTF8String, nullptr, &hints, &addresses) != 0) return result;
    for (auto* entry = addresses; entry; entry = entry->ai_next) {
        const auto* address = reinterpret_cast<const sockaddr_in*>(entry->ai_addr);
        const auto value = ntohl(address->sin_addr.s_addr);
        if (value != INADDR_ANY && value != INADDR_BROADCAST && !IN_MULTICAST(value)) {
            result = address->sin_addr;
            break;
        }
    }
    freeaddrinfo(addresses);
    return result;
}

NSData* announcement(in_addr address, uint16_t port, NSUInteger difficulty, NSString* name) {
    std::array<uint8_t, announcementSize> message{};
    const uint16_t version = CFSwapInt16HostToLittle(gameVersion);
    const uint16_t wirePort = CFSwapInt16HostToLittle(port);
    const uint32_t ipv4 = CFSwapInt32HostToLittle(ntohl(address.s_addr));
    const uint32_t flags = CFSwapInt32HostToLittle(0x18 | difficultyFlags[difficulty]);
    std::memcpy(message.data(), &version, sizeof(version));
    std::memcpy(message.data() + 2, &wirePort, sizeof(wirePort));
    std::memcpy(message.data() + 4, &ipv4, sizeof(ipv4));
    std::memcpy(message.data() + 8, &flags, sizeof(flags));
    message[13] = 4;
    NSData* encoded = [name dataUsingEncoding:NSUTF16LittleEndianStringEncoding];
    if (encoded.length <= message.size() - 16) {
        std::memcpy(message.data() + 14, encoded.bytes, encoded.length);
    }
    unsigned long compressed = compressBound(message.size());
    const uint32_t length = CFSwapInt32HostToLittle(announcementSize);
    NSMutableData* packet = [NSMutableData dataWithLength:sizeof(length) + compressed];
    auto* bytes = static_cast<uint8_t*>(packet.mutableBytes);
    std::memcpy(bytes, &length, sizeof(length));
    if (compress(bytes + sizeof(length), &compressed, message.data(), message.size()) != Z_OK) return nil;
    packet.length = sizeof(length) + compressed;
    return packet;
}

void startAnnouncing(NSData* packet) {
    if (announcer) dispatch_source_cancel(announcer);
    // Sacred reads this unicast through its usual LAN browser and connects to the actual host on selection.
    announcer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                       dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    dispatch_source_set_timer(announcer, DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(announcer, ^{
        const int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        if (fd < 0) return;
        sockaddr_in loopback{};
        loopback.sin_len = sizeof(loopback);
        loopback.sin_family = AF_INET;
        loopback.sin_port = htons(lanPort);
        loopback.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        sendto(fd, packet.bytes, packet.length, 0, reinterpret_cast<const sockaddr*>(&loopback), sizeof(loopback));
        close(fd);
    });
    dispatch_resume(announcer);
}

void message(UIViewController* presenter, NSString* text) {
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:nil message:text
                                                             preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"close") style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

void rememberConnection(NSString* host, uint16_t port, NSUInteger difficulty) {
    NSUserDefaults* preferences = NSUserDefaults.standardUserDefaults;
    [preferences setObject:host forKey:@"private_game_host"];
    [preferences setInteger:port forKey:@"private_game_port"];
    [preferences setInteger:difficulty forKey:@"private_game_difficulty"];
}

NSString* endpoint(NSString* address, NSString* portText, bool allowBlank, NSString** host, uint16_t& port) {
    NSCharacterSet* space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString* server = [address stringByTrimmingCharactersInSet:space] ?: @"";
    NSString* number = [portText stringByTrimmingCharactersInSet:space] ?: @"";
    NSRange separator = [server rangeOfString:@":"];
    if (separator.location != NSNotFound && separator.location > 0) {
        number = [server substringFromIndex:separator.location + 1];
        server = [server substringToIndex:separator.location];
    }
    if (!(allowBlank && !server.length) && [server rangeOfString:@"^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$"
       options:NSRegularExpressionSearch].location == NSNotFound) return @"invalid_address";
    const NSInteger value = number.integerValue;
    if (value < 1 || value > 65535 ||
        [number rangeOfString:@"^[0-9]{1,5}$" options:NSRegularExpressionSearch].location == NSNotFound) {
        return @"invalid_port";
    }
    *host = server;
    port = static_cast<uint16_t>(value);
    return nil;
}

void joinConnection(UIViewController* presenter, NSString* host, uint16_t port, NSUInteger difficulty,
                    NSString* code, bool (^launch)(void)) {
    NSString* name = sacred_ios_text(@"private_game_name");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        const in_addr address = resolve(host);
        NSData* packet = address.s_addr ? announcement(address, port, difficulty, name) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!packet) {
                message(presenter, sacred_ios_text(@"invalid_address"));
                return;
            }
            if (!launch()) return;
            rememberConnection(host, port, difficulty);
            startAnnouncing(packet);
            if (code.length) sacred_ios_start_voice(ntohl(address.s_addr), port, code);
        });
    });
}

void chooseDifficulty(UIViewController* presenter, NSString* host, uint16_t port, NSString* code,
                      bool (^launch)(void)) {
    UIAlertController* choice = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"server_difficulty")
                                                                   message:sacred_ios_text(@"game_join_hint")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    NSArray<NSString*>* names = sacred_ios_difficulties();
    const unsigned remembered = sacred_ios_saved_difficulty();
    for (NSUInteger index = 0; index < names.count; ++index) {
        NSString* label = names[index];
        if (index == remembered) label = [@"✓ " stringByAppendingString:label];
        [choice addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault
                                                  handler:^(__unused UIAlertAction* action) {
            joinConnection(presenter, host, port, index, code, launch);
        }]];
    }
    [choice addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:choice animated:YES completion:nil];
}

}

NSString* sacred_ios_saved_host() {
    return [NSUserDefaults.standardUserDefaults stringForKey:@"private_game_host"] ?: @"";
}

NSString* sacred_ios_saved_port() {
    const NSInteger port = [NSUserDefaults.standardUserDefaults integerForKey:@"private_game_port"];
    return [NSString stringWithFormat:@"%ld", static_cast<long>(port >= 1 && port <= 65535 ? port : defaultPort)];
}

unsigned sacred_ios_saved_difficulty() {
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:@"private_game_difficulty"];
    return value >= 0 && value < NSInteger(difficultyFlags.size()) ? static_cast<unsigned>(value) : 0;
}

NSArray* sacred_ios_difficulties() {
    return @[sacred_ios_text(@"difficulty_bronze"), sacred_ios_text(@"difficulty_silver"),
             sacred_ios_text(@"difficulty_gold"), sacred_ios_text(@"difficulty_platinum"), sacred_ios_text(@"difficulty_niobium")];
}

NSString* sacred_ios_save_connection(NSString* address, NSString* portText, unsigned difficulty) {
    NSString* host = nil;
    uint16_t port = 0;
    NSString* error = endpoint(address, portText, true, &host, port);
    if (!error) rememberConnection(host, port, difficulty < difficultyFlags.size() ? difficulty : 0);
    return error;
}

void sacred_ios_join_game(UIViewController* presenter, bool (^launch)(void)) {
    UIAlertController* prompt = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"join_address") message:nil
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [prompt addTextFieldWithConfigurationHandler:^(UITextField* field) {
        field.placeholder = sacred_ios_text(@"server_address_hint");
        field.text = sacred_ios_saved_host();
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.keyboardType = UIKeyboardTypeURL;
    }];
    [prompt addTextFieldWithConfigurationHandler:^(UITextField* field) {
        field.placeholder = sacred_ios_text(@"tcp_port");
        field.text = sacred_ios_saved_port();
        field.keyboardType = UIKeyboardTypeNumberPad;
    }];
    if (sacred_ios_voice_mode() != VoiceMode::Off) {
        [prompt addTextFieldWithConfigurationHandler:^(UITextField* field) {
            field.placeholder = sacred_ios_text(@"voice_code_hint");
            field.secureTextEntry = YES;
            field.autocapitalizationType = UITextAutocapitalizationTypeNone;
            field.autocorrectionType = UITextAutocorrectionTypeNo;
        }];
    }
    __weak UIAlertController* weakPrompt = prompt;
    [prompt addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"enter") style:UIAlertActionStyleDefault
                                               handler:^(__unused UIAlertAction* action) {
        NSArray<UITextField*>* fields = weakPrompt.textFields;
        NSString* host = nil;
        uint16_t port = 0;
        NSString* portText = fields.count >= 2 ? fields[1].text : nil;
        NSString* code = fields.count == 3 ? [fields.lastObject.text stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
        NSString* error = endpoint(fields.firstObject.text, portText, false, &host, port);
        if (error) {
            message(presenter, sacred_ios_text(error));
        } else if (code.length && (code.length != 32 || [code rangeOfString:@"[^0-9a-fA-F]"
                                                   options:NSRegularExpressionSearch].location != NSNotFound)) {
            message(presenter, sacred_ios_text(@"voice_code_invalid"));
        } else {
            chooseDifficulty(presenter, host, port, code, launch);
        }
    }]];
    [prompt addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"ios_paste_invite") style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction* action) {
            SacredGameInvitation* invite = [SacredGameInvitation parse:UIPasteboard.generalPasteboard.string];
            if (invite) sacred_ios_join_invitation(presenter, invite, launch);
            else message(presenter, sacred_ios_text(@"ios_invite_invalid"));
        }]];
    [prompt addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:prompt animated:YES completion:nil];
}

void sacred_ios_join_invitation(UIViewController* presenter, SacredGameInvitation* invite, bool (^launch)(void)) {
    NSString* summary = [NSString stringWithFormat:sacred_ios_text(@"ios_invite_connection"),
        invite.host, unsigned(invite.port), sacred_ios_difficulties()[invite.difficulty]];
    if (invite.voiceKey.length) {
        NSString* voice = sacred_ios_text(sacred_ios_voice_mode() == VoiceMode::Off
            ? @"voice_enable_hint" : @"ios_invite_voice_loaded");
        summary = [summary stringByAppendingFormat:@"\n%@", voice];
    }
    summary = [summary stringByAppendingFormat:@"\n\n%@", sacred_ios_text(@"game_join_hint")];
    UIAlertController* prompt = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"invite_label")
        message:summary preferredStyle:UIAlertControllerStyleAlert];
    prompt.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [prompt addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [prompt addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"open_game") style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction* action) {
            joinConnection(presenter, invite.host, invite.port, invite.difficulty, invite.voiceKey, launch);
        }]];
    [presenter presentViewController:prompt animated:YES completion:nil];
}

void sacred_ios_host_game(UIViewController* presenter, bool (^launch)(void)) {
    UIAlertController* instructions = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"host_game")
        message:sacred_ios_text(@"ios_host_instructions") preferredStyle:UIAlertControllerStyleAlert];
    instructions.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [instructions addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [instructions addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"play") style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction* action) {
            if (launch()) hostRequested.store(true);
        }]];
    [presenter presentViewController:instructions animated:YES completion:nil];
}

bool sacred_ios_host_requested() { return hostRequested.load(); }
uint16_t sacred_ios_host_port() { return hostRequested.load() ? hostPort.load() : 0; }

void sacred_ios_host_listener(uint16_t port) {
    hostPort.store(port);
    std::fprintf(stderr, "IOS_LAN_LISTEN port=%u\n", unsigned(port));
}

void sacred_ios_host_listener_closed(uint16_t port) {
    hostPort.compare_exchange_strong(port, 0);
}

void sacred_ios_show_invitation(UIViewController* presenter) {
    const uint16_t port = sacred_ios_host_port();
    if (!port || !presenter || presenter.presentedViewController) return;
    NSString* address = sacred_ios_vpn_address() ?: lanAddress();
    if (!address) {
        message(presenter, sacred_ios_text(@"ios_invite_no_address"));
        return;
    }
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"ios_share_invite")
        message:sacred_ios_text(@"ios_invite_host_difficulty") preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [alert addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"close") style:UIAlertActionStyleCancel handler:nil]];
    NSArray<NSString*>* names = sacred_ios_difficulties();
    for (unsigned index = 0; index < names.count; ++index) {
        [alert addAction:[UIAlertAction actionWithTitle:names[index] style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction* action) {
                NSURL* card = [SacredGameInvitation cardWithHost:address port:port difficulty:index];
                if (!card || sacred_ios_host_port() != port) {
                    message(presenter, sacred_ios_text(@"ios_invite_no_address"));
                    return;
                }
                UIActivityViewController* sheet = [[UIActivityViewController alloc] initWithActivityItems:@[card]
                                                                                 applicationActivities:nil];
                sheet.popoverPresentationController.sourceView = presenter.view;
                const CGRect bounds = presenter.view.bounds;
                sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds), 1, 1);
                [presenter presentViewController:sheet animated:YES completion:nil];
            }]];
    }
    [presenter presentViewController:alert animated:YES completion:nil];
}

void sacred_ios_stop_private_game() {
    if (announcer) dispatch_source_cancel(announcer);
    announcer = nullptr;
    hostRequested.store(false);
    hostPort.store(0);
}
