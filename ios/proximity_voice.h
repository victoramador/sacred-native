#pragma once

#import <Foundation/Foundation.h>
#include <cstdint>

enum class VoiceMode { Off, PushToTalk, Always };

VoiceMode sacred_ios_voice_mode();
NSString* sacred_ios_vpn_address();
bool sacred_ios_voice_enabled();
bool sacred_ios_voice_ready();
void sacred_ios_voice_pressed(bool active);
void sacred_ios_start_voice(uint32_t host, uint16_t gamePort, NSString* key);
void sacred_ios_stop_voice();
