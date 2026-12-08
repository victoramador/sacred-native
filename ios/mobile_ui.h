#pragma once

#include <string>
#include <vector>

std::vector<std::string> sacred_ios_option_arguments();
bool sacred_ios_commit_game_options();

#ifdef __OBJC__
#import <Foundation/Foundation.h>
@class NSString;
@class UIViewController;
NSString* sacred_ios_text(NSString* key);
void sacred_ios_show_settings(UIViewController* presenter, NSInteger section, void (^replaceModule)(void));
#endif
