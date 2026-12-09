#include "game_invitation.h"

#include <cassert>

int main() {
    @autoreleasepool {
        NSString* voice = @"0123456789abcdef0123456789abcdef";
        NSString* native = [@"sacrednative://join/v1/100.100.20.30/23456/2/" stringByAppendingString:voice];
        NSString* web = [@"https://victoramador.github.io/sacred-native-invite/#v1/100.100.20.30/23456/2/"
            stringByAppendingString:voice];
        for (NSString* link in @[native, web]) {
            SacredGameInvitation* invite = [SacredGameInvitation parse:[@"Sacred invitation\r\n" stringByAppendingString:link]];
            assert([invite.host isEqualToString:@"100.100.20.30"]);
            assert(invite.port == 23456 && invite.difficulty == 2 && [invite.voiceKey isEqualToString:voice]);
            assert(sacred_ios_accept_invitation([NSURL URLWithString:link]));
            assert(sacred_ios_has_invitation());
            assert([sacred_ios_take_invitation().voiceKey isEqualToString:voice]);
            assert(!sacred_ios_has_invitation());
        }
        NSURL* shared = [SacredGameInvitation cardWithHost:@"192.168.1.40" port:2006 difficulty:0];
        assert([shared.absoluteString isEqualToString:@"https://victoramador.github.io/sacred-native-invite/#v1/192.168.1.40/2006/0"]);
        assert([SacredGameInvitation parse:shared.absoluteString].voiceKey == nil);
        assert(![SacredGameInvitation cardWithHost:@"127.0.0.1" port:2006 difficulty:0]);
        assert(![SacredGameInvitation cardWithHost:@"192.168.1.40" port:0 difficulty:0]);
        assert(![SacredGameInvitation parse:@"sacrednative://join/v1/100.100.020.30/2006/0"]);
        assert(![SacredGameInvitation parse:@"sacrednative://join/v1/100.100.20.30/2006/5"]);
        assert(![SacredGameInvitation parse:@"sacrednative://join/v1/100.100.20.30/65536/0"]);
        assert(![SacredGameInvitation parse:@"sacrednative://join/v1/100.100.20.30/2006/0/badkey"]);
        assert(![SacredGameInvitation parse:@"https://example.test/sacred-native-invite/#v1/100.100.20.30/2006/0"]);
        assert(![SacredGameInvitation parse:[NSString stringWithFormat:@"%@\n%@", web, native]]);
    }
}
