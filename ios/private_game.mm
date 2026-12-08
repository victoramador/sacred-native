#import <UIKit/UIKit.h>

#include <arpa/inet.h>
#include <netdb.h>
#include <unistd.h>
#include <zlib.h>

#include <array>
#include <cstdint>
#include <cstring>

#include "mobile_ui.h"
#include "private_game.h"
#include "proximity_voice.h"

namespace {
constexpr uint16_t defaultPort = 2006;
constexpr uint16_t lanPort = 2005;
constexpr uint32_t announcementSize = 0xae;
constexpr uint16_t gameVersion = 56504;
constexpr std::array<uint32_t, 5> difficultyFlags{0, 0x100, 0x200, 0x400, 0x800};
dispatch_source_t announcer;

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

void chooseDifficulty(UIViewController* presenter, NSString* host, uint16_t port, NSString* code,
                      bool (^launch)(void), void (^saved)(void)) {
    UIAlertController* choice = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"server_difficulty")
                                                                   message:launch ? sacred_ios_text(@"game_join_hint") : nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    NSArray<NSString*>* keys = @[@"difficulty_bronze", @"difficulty_silver", @"difficulty_gold",
                                @"difficulty_platinum", @"difficulty_niobium"];
    const NSInteger remembered = [NSUserDefaults.standardUserDefaults integerForKey:@"private_game_difficulty"];
    for (NSUInteger index = 0; index < keys.count; ++index) {
        NSString* label = sacred_ios_text(keys[index]);
        if (NSInteger(index) == remembered) label = [@"✓ " stringByAppendingString:label];
        [choice addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault
                                                  handler:^(__unused UIAlertAction* action) {
            if (!launch) {
                rememberConnection(host, port, index);
                if (saved) saved();
                return;
            }
            NSString* name = sacred_ios_text(@"private_game_name");
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                const in_addr address = resolve(host);
                NSData* packet = address.s_addr ? announcement(address, port, index, name) : nil;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!packet) {
                        message(presenter, sacred_ios_text(@"invalid_address"));
                        return;
                    }
                    if (!launch()) return;
                    rememberConnection(host, port, index);
                    startAnnouncing(packet);
                    if (code.length) sacred_ios_start_voice(ntohl(address.s_addr), port, code);
                });
            });
        }]];
    }
    [choice addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:choice animated:YES completion:nil];
}

void addressDialog(UIViewController* presenter, bool (^launch)(void), void (^saved)(void)) {
    NSUserDefaults* preferences = NSUserDefaults.standardUserDefaults;
    UIAlertController* prompt = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"join_address") message:nil
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [prompt addTextFieldWithConfigurationHandler:^(UITextField* field) {
        field.placeholder = sacred_ios_text(@"server_address_hint");
        field.text = [preferences stringForKey:@"private_game_host"];
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.keyboardType = UIKeyboardTypeURL;
    }];
    [prompt addTextFieldWithConfigurationHandler:^(UITextField* field) {
        field.placeholder = sacred_ios_text(@"tcp_port");
        const NSInteger remembered = [preferences integerForKey:@"private_game_port"];
        field.text = [NSString stringWithFormat:@"%ld", static_cast<long>(remembered > 0 ? remembered : defaultPort)];
        field.keyboardType = UIKeyboardTypeNumberPad;
    }];
    if (launch && sacred_ios_voice_mode() != VoiceMode::Off) {
        [prompt addTextFieldWithConfigurationHandler:^(UITextField* field) {
            field.placeholder = sacred_ios_text(@"voice_code_hint");
            field.secureTextEntry = YES;
            field.autocapitalizationType = UITextAutocapitalizationTypeNone;
            field.autocorrectionType = UITextAutocorrectionTypeNo;
        }];
    }
    __weak UIAlertController* weakPrompt = prompt;
    [prompt addAction:[UIAlertAction actionWithTitle:sacred_ios_text(launch ? @"enter" : @"save_connection") style:UIAlertActionStyleDefault
                                               handler:^(__unused UIAlertAction* action) {
        NSArray<UITextField*>* fields = weakPrompt.textFields;
        NSString* host = [fields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString* portText = fields.count >= 2 ? fields[1].text : nil;
        NSString* code = fields.count == 3 ? [fields.lastObject.text stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
        const NSInteger port = portText.integerValue;
        NSCharacterSet* hostCharacters = [NSCharacterSet characterSetWithCharactersInString:
            @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-."];
        if (!host.length || host.length > 253 || [host rangeOfCharacterFromSet:hostCharacters.invertedSet].location != NSNotFound) {
            message(presenter, sacred_ios_text(@"invalid_address"));
        } else if (port < 1 || port > 65535 || [portText rangeOfCharacterFromSet:
                NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) {
            message(presenter, sacred_ios_text(@"invalid_port"));
        } else if (code.length && (code.length != 32 || [code rangeOfString:@"[^0-9a-fA-F]"
                                                   options:NSRegularExpressionSearch].location != NSNotFound)) {
            message(presenter, sacred_ios_text(@"voice_code_invalid"));
        } else {
            chooseDifficulty(presenter, host, static_cast<uint16_t>(port), code, launch, saved);
        }
    }]];
    [prompt addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:prompt animated:YES completion:nil];
}
}

void sacred_ios_join_game(UIViewController* presenter, bool (^launch)(void)) { addressDialog(presenter, launch, nil); }

void sacred_ios_configure_join(UIViewController* presenter, void (^saved)(void)) { addressDialog(presenter, nil, saved); }

void sacred_ios_stop_private_game() {
    if (announcer) dispatch_source_cancel(announcer);
    announcer = nullptr;
}
