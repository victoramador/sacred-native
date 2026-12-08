#include "drive_save.h"

#import <CommonCrypto/CommonDigest.h>

#include <array>
#include <stdexcept>

@interface SacredHTTP : NSObject <NSURLSessionDataDelegate>
@property(nonatomic, strong) NSMutableData* body;
@property(nonatomic, strong) dispatch_semaphore_t finished;
@property(nonatomic) NSUInteger limit;
@property(nonatomic) NSInteger status;
@property(nonatomic) BOOL complete;
@end

@implementation SacredHTTP
- (void)URLSession:(__unused NSURLSession*)session task:(__unused NSURLSessionTask*)task
    willPerformHTTPRedirection:(__unused NSHTTPURLResponse*)response newRequest:(__unused NSURLRequest*)request
            completionHandler:(void (^)(NSURLRequest*))allow {
    allow(nil);
}
- (void)URLSession:(__unused NSURLSession*)session dataTask:(__unused NSURLSessionDataTask*)task
        didReceiveResponse:(NSURLResponse*)response completionHandler:(void (^)(NSURLSessionResponseDisposition))allow {
    self.status = [(NSHTTPURLResponse*)response statusCode];
    const long long length = response.expectedContentLength;
    allow(length < 0 || uint64_t(length) <= self.limit ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}
- (void)URLSession:(__unused NSURLSession*)session dataTask:(NSURLSessionDataTask*)task didReceiveData:(NSData*)data {
    if (data.length > self.limit - self.body.length) [task cancel];
    else [self.body appendData:data];
}
- (void)URLSession:(__unused NSURLSession*)session task:(__unused NSURLSessionTask*)task didCompleteWithError:(NSError*)error {
    self.complete = !error;
    dispatch_semaphore_signal(self.finished);
}
@end

NSData* sacred_ios_http(NSURLRequest* request, NSUInteger limit, NSInteger* status) {
    SacredHTTP* response = [[SacredHTTP alloc] init];
    response.body = [NSMutableData data];
    response.finished = dispatch_semaphore_create(0);
    response.limit = limit;
    NSURLSessionConfiguration* config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForRequest = 15;
    config.timeoutIntervalForResource = 25;
    NSURLSession* session = [NSURLSession sessionWithConfiguration:config delegate:response delegateQueue:nil];
    [[session dataTaskWithRequest:request] resume];
    const bool success = dispatch_semaphore_wait(response.finished, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)) == 0;
    [session invalidateAndCancel];
    if (!success || !response.complete) return nil;
    if (status) *status = response.status;
    return response.status >= 200 && response.status < 300 ? response.body : nil;
}

namespace {
constexpr NSUInteger maxSave = 32 * 1024 * 1024;
constexpr NSInteger maxRevision = 999999999;
constexpr NSUInteger maxMergedParents = 25;
NSString* const endpoint = @"https://www.googleapis.com/drive/v3/";
NSString* const uploadEndpoint = @"https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart";
NSString* const folderMime = @"application/vnd.google-apps.folder";
NSString* const recordKind = @"sacred-native-saves-v2";

[[noreturn]] void fail(const char* reason) { throw std::runtime_error(reason); }

NSString* string(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
NSDictionary* dictionary(id value) { return [value isKindOfClass:NSDictionary.class] ? value : @{}; }
NSData* utf8(NSString* value) { return [value dataUsingEncoding:NSUTF8StringEncoding]; }
bool matches(NSString* value, NSString* expression) {
    return value.length && [value rangeOfString:expression options:NSRegularExpressionSearch].location != NSNotFound;
}
bool slotName(NSString* slot) { return matches(slot, @"^(GAME[0-9]{2}\\.PAK|HERO[0-9]{2}\\.PAX|SAVE[0-9]{2}\\.PAK|GAMEF[0-9]\\.PAK)$"); }
bool validHash(NSString* hash) { return matches(hash, @"^[0-9a-f]{64}$"); }
bool validId(NSString* value) { return matches(value, @"^[A-Za-z0-9_-]+$"); }
bool validKey(NSString* key) { return matches(key, @"^[1-9][0-9]{0,8}\\.[0-9a-f]{64}$"); }
bool validParent(NSString* key, NSInteger revision) { return validKey(key) && key.integerValue < revision; }

NSString* sha256(NSData* data) {
    std::array<unsigned char, CC_SHA256_DIGEST_LENGTH> digest{};
    CC_SHA256(data.bytes, CC_LONG(data.length), digest.data());
    char text[CC_SHA256_DIGEST_LENGTH * 2 + 1]{};
    constexpr char digits[] = "0123456789abcdef";
    for (size_t i = 0; i < digest.size(); ++i) {
        text[i*2] = digits[digest[i] >> 4];
        text[i*2 + 1] = digits[digest[i] & 15];
    }
    return @(text);
}

NSData* json(id value) {
    NSData* body = [NSJSONSerialization dataWithJSONObject:value options:0 error:nullptr];
    if (!body) fail("Could not encode the Drive request");
    return body;
}

NSString* versionKey(NSInteger revision, NSString* hash) {
    return [NSString stringWithFormat:@"%ld.%@", long(revision), hash];
}

NSString* queryURL(NSString* url, NSDictionary<NSString*, NSString*>* query) {
    NSURLComponents* parts = [NSURLComponents componentsWithString:url];
    NSMutableArray* items = [NSMutableArray arrayWithCapacity:query.count];
    for (NSString* key in query) [items addObject:[NSURLQueryItem queryItemWithName:key value:query[key]]];
    parts.queryItems = items;
    return parts.string;
}

class DriveStore {
public:
    explicit DriveStore(NSString* token) : token_(token) {
        NSString* about = queryURL([endpoint stringByAppendingString:@"about"], @{@"fields": @"user(permissionId)"});
        account = string(dictionary(object(about)[@"user"])[@"permissionId"]);
        if (!account.length) fail("Missing Drive user ID");
    }

    NSDictionary* page(NSString* query, NSString* fields, NSString* cursor, NSString* order) {
        NSMutableDictionary* parameters = [@{@"spaces": @"drive", @"pageSize": @"100",
            @"q": [@"trashed=false and " stringByAppendingString:query],
            @"fields": [NSString stringWithFormat:@"nextPageToken,files(%@)", fields]} mutableCopy];
        if (cursor.length) parameters[@"pageToken"] = cursor;
        if (order.length) parameters[@"orderBy"] = order;
        return object(queryURL([endpoint stringByAppendingString:@"files"], parameters));
    }

    NSDictionary<NSString*, NSMutableDictionary*>* list() {
        NSMutableDictionary<NSString*, NSMutableDictionary*>* records = [NSMutableDictionary dictionary];
        NSString* cursor = @"";
        for (int count = 0; count < 100; ++count) {
            NSDictionary* reply = page(marker(recordKind), @"id,modifiedTime,appProperties", cursor, nil);
            for (id value in files(reply)) {
                NSDictionary* file = dictionary(value), *properties = dictionary(file[@"appProperties"]);
                NSString* identifier = string(file[@"id"]), *slot = string(properties[@"slot"]).uppercaseString;
                NSString* hash = string(properties[@"hash"]), *parent = string(properties[@"base"]);
                const NSInteger revision = string(properties[@"rev"]).integerValue;
                if (!validId(identifier) || !slotName(slot) || !validHash(hash) || revision < 1 || revision > maxRevision ||
                    (parent.length && !validParent(parent, revision))) continue;
                NSMutableOrderedSet* parents = [NSMutableOrderedSet orderedSet];
                if (parent.length) [parents addObject:parent];
                for (NSUInteger i = 0; i < maxMergedParents; ++i) {
                    NSString* other = string(properties[[NSString stringWithFormat:@"merge%lu", (unsigned long)i]]);
                    if (validParent(other, revision)) [parents addObject:other];
                }
                if (!records[slot]) records[slot] = [NSMutableDictionary dictionary];
                NSString* key = versionKey(revision, hash);
                if (!records[slot][key]) records[slot][key] = @{@"slot": slot, @"id": identifier, @"hash": hash,
                    @"rev": @(revision), @"parent": parent, @"parents": parents.array, @"key": key,
                    @"modified": string(file[@"modifiedTime"])};
            }
            NSString* next = string(reply[@"nextPageToken"]);
            if (!next.length) return records;
            if ([next isEqualToString:cursor]) fail("Drive version pagination repeated");
            cursor = next;
        }
        fail("Drive version list is too large");
    }

    NSData* download(NSDictionary* version) {
        NSString* path = [NSString stringWithFormat:@"files/%@?alt=media", version[@"id"]];
        NSData* data = request([endpoint stringByAppendingString:path], maxSave);
        if (!data.length || ![sha256(data) isEqualToString:version[@"hash"]]) fail("Drive returned a damaged save");
        return data;
    }

    void upload(NSDictionary* version, NSData* payload) {
        if (!folder_) folder_ = directory(@"Guardados", @"saves-v2", directory(@"Sacred Native", @"root-v2", @"root"));
        NSString* slot = version[@"slot"], *hash = version[@"hash"], *base = version[@"parent"];
        NSString* revision = [version[@"rev"] stringValue];
        NSMutableDictionary* properties = [@{@"slot": slot, @"hash": hash, @"rev": revision, @"sacredNative": recordKind} mutableCopy];
        if (base.length) properties[@"base"] = base;
        NSUInteger index = 0;
        for (NSString* parent in version[@"parents"]) {
            if (![parent isEqualToString:base]) properties[[NSString stringWithFormat:@"merge%lu", (unsigned long)index++]] = parent;
        }
        NSString* name = [NSString stringWithFormat:@"%@ - v%@ - %@.%@", slot.stringByDeletingPathExtension, revision,
            [hash substringToIndex:12], slot.pathExtension];
        NSString* boundary = NSUUID.UUID.UUIDString;
        NSMutableData* body = [NSMutableData dataWithCapacity:payload.length + 4096];
        [body appendData:utf8([NSString stringWithFormat:@"--%@\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n", boundary])];
        [body appendData:json(@{@"name": name, @"parents": @[folder_], @"appProperties": properties})];
        [body appendData:utf8([NSString stringWithFormat:@"\r\n--%@\r\nContent-Type: application/octet-stream\r\n\r\n", boundary])];
        [body appendData:payload];
        [body appendData:utf8([NSString stringWithFormat:@"\r\n--%@--\r\n", boundary])];
        request(uploadEndpoint, 65536, body, [@"multipart/related; boundary=" stringByAppendingString:boundary]);
    }

    NSString* account;

private:
    static NSString* marker(NSString* kind) {
        return [NSString stringWithFormat:@"appProperties has { key='sacredNative' and value='%@' }", kind];
    }

    static NSArray* files(NSDictionary* reply) {
        if (![reply[@"files"] isKindOfClass:NSArray.class]) fail("Missing Drive file list");
        return reply[@"files"];
    }

    NSData* request(NSString* url, NSUInteger maximum, NSData* body = nil, NSString* contentType = nil) {
        NSMutableURLRequest* request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
        [request setValue:[@"Bearer " stringByAppendingString:token_] forHTTPHeaderField:@"Authorization"];
        if (body) {
            request.HTTPMethod = @"POST";
            request.HTTPBody = body;
            [request setValue:contentType ?: @"application/json; charset=UTF-8" forHTTPHeaderField:@"Content-Type"];
        }
        NSData* result = sacred_ios_http(request, maximum);
        if (!result) fail("Drive request failed");
        return result;
    }

    NSDictionary* object(NSString* url, NSData* body = nil) {
        id value = [NSJSONSerialization JSONObjectWithData:request(url, 2 * 1024 * 1024, body) options:0 error:nullptr];
        if (![value isKindOfClass:NSDictionary.class]) fail("Invalid Drive response");
        return value;
    }

    NSString* directory(NSString* name, NSString* kind, NSString* parent) {
        NSString* query = [NSString stringWithFormat:@"mimeType='%@' and '%@' in parents and %@", folderMime, parent, marker(kind)];
        NSString* cursor = @"";
        for (int count = 0; count < 100; ++count) {
            NSDictionary* reply = page(query, @"id", cursor, @"createdTime");
            for (id entry in files(reply)) {
                NSString* identifier = string(dictionary(entry)[@"id"]);
                if (validId(identifier)) return identifier;
            }
            NSString* next = string(reply[@"nextPageToken"]);
            if (!next.length) break;
            if ([next isEqualToString:cursor] || count == 99) fail("Drive folder pagination repeated");
            cursor = next;
        }
        NSDictionary* metadata = @{@"name": name, @"mimeType": folderMime, @"parents": @[parent],
                                   @"appProperties": @{@"sacredNative": kind}};
        NSString* identifier = string(object([endpoint stringByAppendingString:@"files?fields=id"], json(metadata))[@"id"]);
        if (!validId(identifier)) fail("Drive did not create its save folder");
        return identifier;
    }

    NSString* token_;
    NSString* folder_ = nil;
};

void write(NSURL* destination, NSData* data) {
    if (![NSFileManager.defaultManager createDirectoryAtURL:destination.URLByDeletingLastPathComponent
                              withIntermediateDirectories:YES attributes:nil error:nullptr] ||
        ![data writeToURL:destination options:NSDataWritingAtomic error:nullptr]) fail("Could not write a save or its history");
}

NSData* readSave(NSURL* file) {
    if (!file) return nil;
    NSNumber* length = nil;
    if (![file getResourceValue:&length forKey:NSURLFileSizeKey error:nullptr] ||
        !length.unsignedLongLongValue || length.unsignedLongLongValue > maxSave) fail("Invalid local save size");
    NSData* bytes = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nullptr];
    if (!bytes.length || bytes.length > maxSave) fail("Could not read the local save");
    return bytes;
}

NSURL* saves(NSURL* root) {
    NSURL* profile = [root URLByAppendingPathComponent:@"profile" isDirectory:YES];
    for (NSURL* entry in [NSFileManager.defaultManager contentsOfDirectoryAtURL:profile includingPropertiesForKeys:nil options:0 error:nullptr]) {
        if ([entry.lastPathComponent caseInsensitiveCompare:@"SAVE"] == NSOrderedSame) return entry;
    }
    return [profile URLByAppendingPathComponent:@"SAVE" isDirectory:YES];
}

NSDictionary<NSString*, NSURL*>* localSaves(NSURL* directory) {
    NSMutableDictionary* slots = [NSMutableDictionary dictionary];
    NSFileManager* files = NSFileManager.defaultManager;
    if (![files fileExistsAtPath:directory.path]) return slots;
    NSArray<NSURL*>* entries = [files contentsOfDirectoryAtURL:directory
        includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey] options:0 error:nullptr];
    if (!entries) fail("Could not enumerate the save folder");
    for (NSURL* entry in entries) {
        NSString* name = entry.lastPathComponent.uppercaseString;
        if (!slotName(name)) continue;
        NSNumber* regular = nil, *symlink = nil;
        if (![entry getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nullptr] ||
            ![entry getResourceValue:&symlink forKey:NSURLIsSymbolicLinkKey error:nullptr] ||
            symlink.boolValue || slots[name]) fail("An ambiguous save file was found");
        if (regular.boolValue) slots[name] = entry;
    }
    return slots;
}

NSDictionary* heads(NSDictionary* history) {
    NSMutableDictionary* result = [history mutableCopy];
    for (NSDictionary* version in [history allValues]) {
        for (NSString* parent in version[@"parents"]) [result removeObjectForKey:parent];
    }
    return result;
}

NSDictionary* byHash(NSDictionary* candidates) {
    NSMutableDictionary* distinct = [NSMutableDictionary dictionary];
    for (NSDictionary* version in [candidates allValues]) {
        NSString* hash = version[@"hash"];
        if (!distinct[hash] || [version[@"rev"] compare:distinct[hash][@"rev"]] == NSOrderedDescending) distinct[hash] = version;
    }
    return distinct;
}

bool descends(NSDictionary* version, NSString* anchor, NSDictionary* history) {
    NSMutableArray* pending = [NSMutableArray arrayWithObject:version[@"key"]];
    NSMutableSet* seen = [NSMutableSet set];
    while (pending.count) {
        NSString* key = pending.lastObject;
        [pending removeLastObject];
        if ([key isEqualToString:anchor]) return true;
        if (!history[key] || [seen containsObject:key]) continue;
        [seen addObject:key];
        [pending addObjectsFromArray:history[key][@"parents"]];
    }
    return false;
}

NSURL* accountDirectory(NSURL* root, NSString* account) {
    NSURL* state = [root URLByAppendingPathComponent:@"drive-sync" isDirectory:YES];
    return [state URLByAppendingPathComponent:sha256(utf8(account)) isDirectory:YES];
}

NSURL* recovery(NSURL* account, NSString* slot, NSString* hash) {
    NSString* name = [NSString stringWithFormat:@"recovery/%@-%@.bak", slot.stringByDeletingPathExtension, [hash substringToIndex:16]];
    return [account URLByAppendingPathComponent:name];
}

NSArray<NSURL*>* recoveryFiles(NSURL* root) {
    if (!root) return @[];
    NSFileManager* files = NSFileManager.defaultManager;
    NSMutableArray* result = [NSMutableArray array];
    NSURL* state = [root URLByAppendingPathComponent:@"drive-sync" isDirectory:YES];
    for (NSURL* account in [files contentsOfDirectoryAtURL:state includingPropertiesForKeys:nil options:0 error:nullptr]) {
        if (!validHash(account.lastPathComponent)) continue;
        NSURL* directory = [account URLByAppendingPathComponent:@"recovery" isDirectory:YES];
        NSArray* entries = [files contentsOfDirectoryAtURL:directory
            includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey] options:0 error:nullptr];
        for (NSURL* file in entries) {
            if (!matches(file.lastPathComponent, @"^(GAME[0-9]{2}|HERO[0-9]{2}|SAVE[0-9]{2}|GAMEF[0-9])-[0-9a-f]{16}\\.bak$")) continue;
            NSNumber* regular = nil, *symlink = nil;
            if ([file getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nullptr] && regular.boolValue &&
                [file getResourceValue:&symlink forKey:NSURLIsSymbolicLinkKey error:nullptr] && !symlink.boolValue) [result addObject:file];
        }
    }
    return result;
}

NSDictionary* revision(NSString* slot, NSString* hash, NSInteger number, NSString* parent, NSArray* parents) {
    if (number > maxRevision || parents.count > maxMergedParents + 1) fail("Drive version history is too large");
    return @{@"slot": slot, @"hash": hash, @"rev": @(number), @"parent": parent, @"parents": parents,
             @"key": versionKey(number, hash)};
}
template<class Store>
NSDictionary* sync(Store& store, NSURL* root, bool uploadOnly) {
    try {
        NSDictionary* cloud = store.list();
        NSURL* directory = saves(root), *account = accountDirectory(root, store.account);
        NSDictionary* files = localSaves(directory);
        NSMutableSet* slots = [NSMutableSet setWithArray:files.allKeys];
        [slots addObjectsFromArray:cloud.allKeys];
        NSMutableArray* choices = [NSMutableArray array];
        int sent = 0, received = 0;
        for (NSString* slot in [slots.allObjects sortedArrayUsingSelector:@selector(compare:)]) {
            @autoreleasepool {
                NSMutableDictionary* history = cloud[slot] ? [cloud[slot] mutableCopy] : [NSMutableDictionary dictionary];
                NSDictionary* latest = heads(history), *distinct = byHash(latest);
                NSURL* localFile = files[slot], *anchorFile = [account URLByAppendingPathComponent:[slot stringByAppendingPathExtension:@"txt"]];
                NSString* anchor = [NSString stringWithContentsOfURL:anchorFile encoding:NSASCIIStringEncoding error:nullptr];
                if (!validKey(anchor)) anchor = @"";
                NSString* anchorHash = anchor.length ? [anchor componentsSeparatedByString:@"."].lastObject : @"";
                NSData* local = readSave(localFile);
                NSString* localHash = local ? sha256(local) : @"";
                NSDictionary* match = distinct[localHash], *head = distinct.count == 1 ? distinct.allValues.firstObject : nil;
                if (match) {
                    write(anchorFile, utf8(match[@"key"]));
                } else if (!uploadOnly && head && (!local || ([localHash isEqualToString:anchorHash] && descends(head, anchor, history)))) {
                    NSData* payload = store.download(head);
                    if (local) write(recovery(account, slot, localHash), local);
                    write(localFile ?: [directory URLByAppendingPathComponent:slot], payload);
                    write(anchorFile, utf8(head[@"key"]));
                    ++received;
                    continue;
                } else if (local && (![localHash isEqualToString:anchorHash] || !history[anchor])) {
                    NSDictionary* newer = revision(slot, localHash, anchor.integerValue + 1, anchor, anchor.length ? @[anchor] : @[]);
                    store.upload(newer, local);
                    write(anchorFile, utf8(newer[@"key"]));
                    history[newer[@"key"]] = newer;
                    latest = heads(history);
                    distinct = byHash(latest);
                    ++sent;
                }
                if (distinct.count > 1) {
                    for (NSDictionary* value in distinct.allValues) {
                        if ([value[@"hash"] isEqualToString:localHash]) continue;
                        NSURL* backup = recovery(account, slot, value[@"hash"]);
                        if (![NSFileManager.defaultManager fileExistsAtPath:backup.path]) write(backup, store.download(value));
                    }
                    [choices addObject:@{@"slot": slot, @"local": localHash, @"choices": distinct.allValues,
                                         @"heads": [NSSet setWithArray:latest.allKeys]}];
                }
            }
        }
        return @{@"sent": @(sent), @"received": @(received), @"choices": choices};
    } catch (const std::exception&) {
        return nil;
    }
}

template<class Store>
NSDictionary* resolve(Store& store, NSURL* root, NSDictionary* choice, NSString* hash) {
    try {
        NSString* slot = choice[@"slot"];
        if (!validHash(hash) || !slotName(slot)) return nil;
        NSDictionary* latest = heads(store.list()[slot] ?: @{}), *distinct = byHash(latest);
        if (distinct.count < 2 || ![[NSSet setWithArray:latest.allKeys] isEqualToSet:choice[@"heads"]]) return @{@"changed": @YES};
        NSURL* directory = saves(root), *localFile = localSaves(directory)[slot], *account = accountDirectory(root, store.account);
        NSData* local = readSave(localFile);
        NSString* localHash = local ? sha256(local) : @"";
        if (![localHash isEqualToString:choice[@"local"]]) return @{@"changed": @YES};
        const bool same = [localHash isEqualToString:hash];
        NSDictionary* selected = distinct[hash];
        if (!same && !selected) return @{@"changed": @YES};
        NSData* payload = same ? local : store.download(selected);
        NSArray* ordered = [latest.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString* a, NSString* b) {
            NSComparisonResult result = [latest[a][@"rev"] compare:latest[b][@"rev"]];
            return result == NSOrderedSame ? [a compare:b] : result;
        }];
        NSString* base = ordered.lastObject;
        NSDictionary* merged = revision(slot, hash, base.integerValue + 1, base, ordered);
        if (local && !same) write(recovery(account, slot, localHash), local);
        store.upload(merged, payload);
        if (!same) write(localFile ?: [directory URLByAppendingPathComponent:slot], payload);
        write([account URLByAppendingPathComponent:[slot stringByAppendingPathExtension:@"txt"]], utf8(merged[@"key"]));
        return @{};
    } catch (const std::exception&) {
        return nil;
    }
}
}

NSDictionary* sacred_ios_drive_sync(NSString* token, NSURL* root, bool uploadOnly) {
    if (!token.length || !root) return nil;
    try {
        DriveStore store(token);
        return sync(store, root, uploadOnly);
    } catch (const std::exception&) {
        return nil;
    }
}

NSDictionary* sacred_ios_drive_resolve(NSString* token, NSURL* root, NSDictionary* choice, NSString* hash) {
    if (!token.length || !root) return nil;
    try {
        DriveStore store(token);
        return resolve(store, root, choice, hash);
    } catch (const std::exception&) {
        return nil;
    }
}

bool sacred_ios_drive_has_backups(NSURL* root) { return recoveryFiles(root).count != 0; }

NSURL* sacred_ios_drive_backup_zip(NSURL* root) {
    NSArray<NSURL*>* backups = recoveryFiles(root);
    if (!backups.count) return nil;
    NSFileManager* files = NSFileManager.defaultManager;
    NSURL* temporary = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    NSURL* staging = [temporary URLByAppendingPathComponent:@"Sacred Gold Save Backups" isDirectory:YES];
    auto remove = [&] { [files removeItemAtURL:temporary error:nullptr]; };
    if (![files createDirectoryAtURL:staging withIntermediateDirectories:YES attributes:nil error:nullptr]) return nil;
    for (NSURL* backup in backups) {
        NSString* account = backup.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent.lastPathComponent;
        NSURL* folder = [staging URLByAppendingPathComponent:account isDirectory:YES];
        if (![files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nullptr] ||
            ![files copyItemAtURL:backup toURL:[folder URLByAppendingPathComponent:backup.lastPathComponent] error:nullptr]) {
            remove();
            return nil;
        }
    }
    NSURL* zip = [temporary URLByAppendingPathComponent:@"Sacred-Gold-save-backups.zip"];
    __block BOOL copied = NO;
    NSFileCoordinator* coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:staging options:NSFileCoordinatorReadingForUploading error:nullptr
                                 byAccessor:^(NSURL* archive) { copied = [files copyItemAtURL:archive toURL:zip error:nullptr]; }];
    if (!copied) { remove(); return nil; }
    [files removeItemAtURL:staging error:nullptr];
    return zip;
}
