#pragma once

#include <cstdint>

@class UIViewController;
@class NSString;
@class NSArray;
@class SacredGameInvitation;

void sacred_ios_join_game(UIViewController* presenter, bool (^launch)(void));
void sacred_ios_join_invitation(UIViewController* presenter, SacredGameInvitation* invite, bool (^launch)(void));
void sacred_ios_host_game(UIViewController* presenter, bool (^launch)(void));
void sacred_ios_show_invitation(UIViewController* presenter);
bool sacred_ios_host_requested();
uint16_t sacred_ios_host_port();
void sacred_ios_host_listener(uint16_t port);
void sacred_ios_host_listener_closed(uint16_t port);
NSString* sacred_ios_saved_host();
NSString* sacred_ios_saved_port();
unsigned sacred_ios_saved_difficulty();
NSArray* sacred_ios_difficulties();
NSString* sacred_ios_save_connection(NSString* host, NSString* port, unsigned difficulty);
void sacred_ios_stop_private_game();
