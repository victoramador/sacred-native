#pragma once

@class UIViewController;
@class NSString;
@class NSArray;

void sacred_ios_join_game(UIViewController* presenter, bool (^launch)(void));
NSString* sacred_ios_saved_host();
NSString* sacred_ios_saved_port();
unsigned sacred_ios_saved_difficulty();
NSArray* sacred_ios_difficulties();
NSString* sacred_ios_save_connection(NSString* host, NSString* port, unsigned difficulty);
void sacred_ios_stop_private_game();
