#pragma once

@class NSArray;
@class NSString;
@class NSURL;

bool sacred_ios_valid_language(NSURL* source);
bool sacred_ios_import_language(NSURL* source, NSURL* profile, NSString* code);
NSInteger sacred_ios_import_heroes(NSArray* sources, NSURL* profile);
