#pragma once

#import <UIKit/UIKit.h>

bool sacred_ios_drive_available();
bool sacred_ios_drive_linked();
bool sacred_ios_drive_busy();
NSString* sacred_ios_drive_status();
NSArray* sacred_ios_drive_conflicts();
void sacred_ios_drive_connect(UIViewController* presenter, NSURL* root, void (^finished)(void));
void sacred_ios_drive_disconnect();
void sacred_ios_drive_run(NSURL* root, bool uploadOnly, void (^finished)(void));
void sacred_ios_drive_choose(NSURL* root, NSDictionary* choice, NSString* hash, void (^finished)(void));
