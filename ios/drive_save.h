#pragma once

#import <Foundation/Foundation.h>

NSDictionary* sacred_ios_drive_sync(NSString* token, NSURL* root, bool uploadOnly);
NSDictionary* sacred_ios_drive_resolve(NSString* token, NSURL* root, NSDictionary* choice, NSString* hash);
NSData* sacred_ios_http(NSURLRequest* request, NSUInteger limit, NSInteger* status = nullptr);
