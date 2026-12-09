#include "game_invitation.h"

#include <arpa/inet.h>
#include <cstdio>

namespace {
NSString* const cardPrefix = @"https://victoramador.github.io/sacred-native-invite/#v1/";
SacredGameInvitation* pendingInvitation;
}

@implementation SacredGameInvitation
+ (instancetype)parse:(NSString*)text {
    if (!text.length || text.length > 4096) return nil;
    NSString* normalized = [[text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSRegularExpression* code = [NSRegularExpression regularExpressionWithPattern:
        @"(?m)^(?:sacrednative://join/v1/|https?://victoramador\\.github\\.io/sacred-native-invite/#v1/)"
        @"([0-9]{1,3}(?:\\.[0-9]{1,3}){3})/([0-9]{1,5})/([0-4])(?:/([a-fA-F0-9]{32}))?[ \\t]*$"
        options:0 error:nullptr];
    NSArray<NSTextCheckingResult*>* matches = [code matchesInString:normalized options:0
        range:NSMakeRange(0, normalized.length)];
    if (matches.count != 1) return nil;
    NSTextCheckingResult* match = matches.firstObject;
    NSString* host = [normalized substringWithRange:[match rangeAtIndex:1]];
    const NSInteger port = [normalized substringWithRange:[match rangeAtIndex:2]].integerValue;
    in_addr ipv4{};
    if (inet_pton(AF_INET, host.UTF8String, &ipv4) != 1 || port < 1 || port > 65535) return nil;
    char written[INET_ADDRSTRLEN]{};
    if (!inet_ntop(AF_INET, &ipv4, written, sizeof(written)) || ![host isEqualToString:@(written)]) return nil;
    const unsigned firstOctet = ntohl(ipv4.s_addr) >> 24;
    if (!firstOctet || firstOctet == 127 || firstOctet >= 224) return nil;

    SacredGameInvitation* invite = [self new];
    invite->_host = host;
    invite->_port = static_cast<uint16_t>(port);
    invite->_difficulty = static_cast<unsigned>([normalized substringWithRange:[match rangeAtIndex:3]].integerValue);
    const NSRange voice = [match rangeAtIndex:4];
    if (voice.location != NSNotFound) invite->_voiceKey = [normalized substringWithRange:voice];
    return invite;
}

+ (NSURL*)cardWithHost:(NSString*)host port:(uint16_t)port difficulty:(unsigned)difficulty {
    NSString* card = [NSString stringWithFormat:@"%@%@/%u/%u", cardPrefix, host, unsigned(port), difficulty];
    return [self parse:card] ? [NSURL URLWithString:card] : nil;
}
@end

bool sacred_ios_accept_invitation(NSURL* url) {
    SacredGameInvitation* invite = [SacredGameInvitation parse:url.absoluteString];
    if (!invite) return false;
    pendingInvitation = invite;
    std::fprintf(stderr, "IOS_INVITATION accepted\n");
    return true;
}

bool sacred_ios_has_invitation() { return pendingInvitation != nil; }

SacredGameInvitation* sacred_ios_take_invitation() {
    SacredGameInvitation* invite = pendingInvitation;
    pendingInvitation = nil;
    return invite;
}
