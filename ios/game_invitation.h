#pragma once

#import <Foundation/Foundation.h>
#include <cstdint>

@interface SacredGameInvitation : NSObject
@property(nonatomic, strong, readonly) NSString* host;
@property(nonatomic, readonly) uint16_t port;
@property(nonatomic, readonly) unsigned difficulty;
@property(nonatomic, strong, readonly) NSString* voiceKey;
+ (instancetype)parse:(NSString*)text;
+ (NSURL*)cardWithHost:(NSString*)host port:(uint16_t)port difficulty:(unsigned)difficulty;
@end

// Used on the UIKit main thread, including when the game is already running.
bool sacred_ios_accept_invitation(NSURL* url);
bool sacred_ios_has_invitation();
SacredGameInvitation* sacred_ios_take_invitation();
