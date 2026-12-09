#include "drive_auth.h"
#include "drive_save.h"
#include "mobile_ui.h"

#import <AuthenticationServices/AuthenticationServices.h>
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>

#include <array>

namespace {
NSString* const service = @"dev.sacredgold.ios.drive";
NSString* const tokenAccount = @"refresh-token";
NSString* const tokenURL = @"https://oauth2.googleapis.com/token";
NSString* const scope = @"https://www.googleapis.com/auth/drive.file";
NSString* const callbackPath = @"/oauth2redirect";
NSString* status;
NSArray* conflicts;
bool busy = false;

NSString* clientID() { return [NSBundle.mainBundle objectForInfoDictionaryKey:@"SacredGoogleClientID"]; }

NSString* callbackScheme() {
    NSString* client = clientID();
    NSString* suffix = @".apps.googleusercontent.com";
    if (![client hasSuffix:suffix] || client.length <= suffix.length) return nil;
    return [@"com.googleusercontent.apps." stringByAppendingString:[client substringToIndex:client.length - suffix.length]];
}

NSDictionary* keychainQuery() {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: service, (__bridge id)kSecAttrAccount: tokenAccount};
}

NSString* linkedToken() {
    NSMutableDictionary* request = [keychainQuery() mutableCopy];
    request[(__bridge id)kSecReturnData] = @YES;
    request[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = nullptr;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)request, &result) != errSecSuccess) return nil;
    return [[NSString alloc] initWithData:CFBridgingRelease(result) encoding:NSUTF8StringEncoding];
}

bool writeToken(NSString* token) {
    NSData* secret = [token dataUsingEncoding:NSUTF8StringEncoding];
    if (!secret.length) return false;
    NSDictionary* identity = keychainQuery();
    NSDictionary* change = @{(__bridge id)kSecValueData: secret};
    const OSStatus updated = SecItemUpdate((__bridge CFDictionaryRef)identity, (__bridge CFDictionaryRef)change);
    if (updated != errSecItemNotFound) return updated == errSecSuccess;
    NSMutableDictionary* item = [identity mutableCopy];
    [item addEntriesFromDictionary:change];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)item, nullptr) == errSecSuccess;
}

NSString* base64URL(NSData* data) {
    NSString* base = [data base64EncodedStringWithOptions:0];
    return [[[base stringByReplacingOccurrencesOfString:@"+" withString:@"-"]
                   stringByReplacingOccurrencesOfString:@"/" withString:@"_"] stringByReplacingOccurrencesOfString:@"=" withString:@""];
}

NSString* randomValue() {
    std::array<uint8_t, 32> bytes{};
    if (SecRandomCopyBytes(kSecRandomDefault, bytes.size(), bytes.data()) != errSecSuccess) return nil;
    return base64URL([NSData dataWithBytes:bytes.data() length:bytes.size()]);
}

NSString* challenge(NSString* verifier) {
    NSData* data = [verifier dataUsingEncoding:NSUTF8StringEncoding];
    std::array<uint8_t, CC_SHA256_DIGEST_LENGTH> digest{};
    CC_SHA256(data.bytes, CC_LONG(data.length), digest.data());
    return base64URL([NSData dataWithBytes:digest.data() length:digest.size()]);
}

NSString* formValue(NSString* value) {
    NSCharacterSet* allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [value stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}

NSString* tokenField(NSDictionary* response, NSString* key) {
    id token = response[key];
    return [token isKindOfClass:NSString.class] && [token length] ? token : nil;
}

NSDictionary* exchange(NSDictionary<NSString*, NSString*>* fields) {
    NSMutableArray* form = [NSMutableArray arrayWithCapacity:fields.count + 1];
    [form addObject:[@"client_id=" stringByAppendingString:formValue(clientID())]];
    for (NSString* key in fields) {
        [form addObject:[NSString stringWithFormat:@"%@=%@", formValue(key), formValue(fields[key])]];
    }
    NSMutableURLRequest* request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:tokenURL]];
    request.HTTPMethod = @"POST";
    request.HTTPBody = [[form componentsJoinedByString:@"&"] dataUsingEncoding:NSUTF8StringEncoding];
    [request setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    NSData* data = sacred_ios_http(request, 65536);
    id reply = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nullptr] : nil;
    return [reply isKindOfClass:NSDictionary.class] ? reply : nil;
}

NSString* refresh(NSString* stored) {
    if (!stored.length) return nil;
    NSDictionary* response = exchange(@{@"grant_type": @"refresh_token", @"refresh_token": stored});
    NSString* updated = tokenField(response, @"refresh_token");
    if (updated && !writeToken(updated)) return nil;
    return tokenField(response, @"access_token");
}

void finish(NSDictionary* result, NSString* failureKey, void (^finished)(void)) {
    if (result) {
        conflicts = result[@"choices"];
        const int sent = [result[@"sent"] intValue], received = [result[@"received"] intValue];
        status = conflicts.count ? [NSString stringWithFormat:sacred_ios_text(@"drive_conflict"), sent, received, int(conflicts.count)]
                                 : [NSString stringWithFormat:sacred_ios_text(@"drive_result"), sent, received];
    } else {
        status = sacred_ios_text(failureKey ?: @"drive_error");
    }
    busy = false;
    if (finished) finished();
}
}

@interface SacredDrivePresentation : NSObject <ASWebAuthenticationPresentationContextProviding>
@property(nonatomic, weak) UIWindow* window;
@end

@implementation SacredDrivePresentation
- (ASPresentationAnchor)presentationAnchorForWebAuthenticationSession:(__unused ASWebAuthenticationSession*)session {
    return self.window;
}
@end

namespace {
ASWebAuthenticationSession* webSession;
SacredDrivePresentation* presentation;
}

bool sacred_ios_drive_available() { return callbackScheme() != nil; }
bool sacred_ios_drive_linked() { return sacred_ios_drive_available() && linkedToken().length; }
bool sacred_ios_drive_busy() { return busy; }
NSArray* sacred_ios_drive_conflicts() { return conflicts ?: @[]; }
NSString* sacred_ios_drive_status() {
    if (busy) return sacred_ios_text(@"drive_working");
    return status ?: sacred_ios_text(sacred_ios_drive_linked() ? @"drive_linked" : @"drive_unlinked");
}

void sacred_ios_drive_connect(UIViewController* presenter, NSURL* root, void (^finished)(void)) {
    NSString* scheme = callbackScheme();
    if (busy || !scheme) return;
    NSString* verifier = randomValue(), *state = randomValue();
    if (!verifier || !state) { finish(nil, nil, finished); return; }
    NSString* redirect = [NSString stringWithFormat:@"%@:%@", scheme, callbackPath];
    NSURLComponents* authorization = [NSURLComponents componentsWithString:@"https://accounts.google.com/o/oauth2/v2/auth"];
    NSDictionary* params = @{@"client_id": clientID(), @"redirect_uri": redirect, @"response_type": @"code",
        @"scope": scope, @"state": state, @"code_challenge": challenge(verifier), @"code_challenge_method": @"S256",
        @"access_type": @"offline", @"prompt": @"consent select_account"};
    NSMutableArray* query = [NSMutableArray arrayWithCapacity:params.count];
    for (NSString* key in params) [query addObject:[NSURLQueryItem queryItemWithName:key value:params[key]]];
    authorization.queryItems = query;
    busy = true;
    presentation = [[SacredDrivePresentation alloc] init];
    presentation.window = presenter.view.window;
    webSession = [[ASWebAuthenticationSession alloc] initWithURL:authorization.URL callbackURLScheme:scheme
                                              completionHandler:^(NSURL* response, NSError* error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            webSession = nil;
            presentation = nil;
            if (error || !response) {
                finish(nil, error.code == ASWebAuthenticationSessionErrorCodeCanceledLogin ? @"drive_cancelled" : nil, finished);
                return;
            }
            NSURLComponents* fields = [NSURLComponents componentsWithURL:response resolvingAgainstBaseURL:NO];
            NSString* code = nil, *returnedState = nil;
            for (NSURLQueryItem* item in fields.queryItems) {
                if ([item.name isEqualToString:@"code"]) code = code ? @"" : item.value;
                if ([item.name isEqualToString:@"state"]) returnedState = returnedState ? @"" : item.value;
            }
            if (!code.length || ![returnedState isEqualToString:state] || ![fields.scheme isEqualToString:scheme] ||
                ![fields.path isEqualToString:callbackPath] || fields.host.length) {
                finish(nil, nil, finished);
                return;
            }
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                NSDictionary* response = exchange(@{@"code": code, @"code_verifier": verifier,
                    @"grant_type": @"authorization_code", @"redirect_uri": redirect});
                NSString* token = tokenField(response, @"access_token"), *renewal = tokenField(response, @"refresh_token");
                NSDictionary* result = token && renewal && writeToken(renewal) ? sacred_ios_drive_sync(token, root, false) : nil;
                dispatch_async(dispatch_get_main_queue(), ^{ finish(result, nil, finished); });
            });
        });
    }];
    webSession.presentationContextProvider = presentation;
    if (![webSession start]) { webSession = nil; presentation = nil; finish(nil, nil, finished); }
}

void sacred_ios_drive_disconnect() {
    if (busy) return;
    NSDictionary* identity = keychainQuery();
    const OSStatus removed = SecItemDelete((__bridge CFDictionaryRef)identity);
    status = removed == errSecSuccess || removed == errSecItemNotFound ? nil : sacred_ios_text(@"drive_error");
    conflicts = nil;
}

void sacred_ios_drive_run(NSURL* root, bool uploadOnly, void (^finished)(void)) {
    if (busy) return;
    NSString* stored = sacred_ios_drive_available() ? linkedToken() : nil;
    if (!stored) { if (finished) finished(); return; }
    busy = true;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString* token = refresh(stored);
        NSDictionary* result = token ? sacred_ios_drive_sync(token, root, uploadOnly) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ finish(result, nil, finished); });
    });
}

void sacred_ios_drive_choose(NSURL* root, NSDictionary* choice, NSString* hash, void (^finished)(void)) {
    if (busy) return;
    NSString* stored = sacred_ios_drive_available() ? linkedToken() : nil;
    if (!stored) return;
    busy = true;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString* token = refresh(stored);
        NSDictionary* resolved = token ? sacred_ios_drive_resolve(token, root, choice, hash) : nil;
        const bool changed = [resolved[@"changed"] boolValue];
        NSDictionary* result = resolved && !changed ? sacred_ios_drive_sync(token, root, false) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ finish(result, changed ? @"drive_conflict_changed" : nil, finished); });
    });
}
