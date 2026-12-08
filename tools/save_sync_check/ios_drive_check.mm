#include "../../ios/drive_save.mm"

#include <cstdio>

namespace {
struct FixtureStore {
    NSString* account = @"test-drive-account";
    NSMutableDictionary* records = [NSMutableDictionary dictionary];
    NSMutableDictionary* payloads = [NSMutableDictionary dictionary];
    bool failUpload = false;

    NSDictionary* list() { return records; }
    NSData* download(NSDictionary* version) { return payloads[version[@"key"]]; }
    void upload(NSDictionary* version, NSData* bytes) {
        if (failUpload) throw std::runtime_error("Fixture upload failed");
        NSString* slot = version[@"slot"], *key = version[@"key"];
        if (!records[slot]) records[slot] = [NSMutableDictionary dictionary];
        records[slot][key] = version;
        payloads[key] = bytes;
    }
};

void check(bool condition, const char* message) {
    if (!condition) throw std::runtime_error(message);
}

void run(NSURL* root) {
    NSURL* first = [root URLByAppendingPathComponent:@"first" isDirectory:YES];
    NSURL* second = [root URLByAppendingPathComponent:@"second" isDirectory:YES];
    NSURL* firstSave = [first URLByAppendingPathComponent:@"profile/SAVE/GAME01.PAK"];
    NSURL* secondSave = [second URLByAppendingPathComponent:@"profile/SAVE/GAME01.PAK"];
    FixtureStore store;
    write(firstSave, utf8(@"first save"));
    check([sync(store, first, false)[@"sent"] intValue] == 1, "Initial upload failed");
    check([sync(store, second, false)[@"received"] intValue] == 1, "Initial download failed");

    write(secondSave, utf8(@"same slot, second device advanced"));
    check([sync(store, second, true)[@"sent"] intValue] == 1, "An overwritten save was not uploaded");
    check([sync(store, first, false)[@"received"] intValue] == 1, "The overwritten save did not reach the first device");
    check([readSave(firstSave) isEqualToData:readSave(secondSave)], "The incoming save bytes were different");

    write(firstSave, utf8(@"same slot, first device advanced"));
    store.failUpload = true;
    check(!sync(store, first, true), "A failed upload was marked as successful");
    store.failUpload = false;
    check([sync(store, first, true)[@"sent"] intValue] == 1, "Failed upload prevented a retry");
    check([sync(store, second, false)[@"received"] intValue] == 1, "The overwrite did not sync in the other direction");
    check([readSave(firstSave) isEqualToData:readSave(secondSave)], "The return trip changed save bytes");

    write(firstSave, utf8(@"parallel progress on first"));
    write(secondSave, utf8(@"parallel progress on second"));
    check([sync(store, first, true)[@"sent"] intValue] == 1, "First conflicting branch was not uploaded");
    NSArray* choices = sync(store, second, false)[@"choices"];
    check(choices.count == 1, "Both changed versions were not presented as a conflict");
    NSString* chosen = sha256(readSave(secondSave));
    NSDictionary* resolved = resolve(store, second, choices.firstObject, chosen);
    check(resolved && ![resolved[@"changed"] boolValue], "Could not choose a conflicting version");
    check([sync(store, first, false)[@"received"] intValue] == 1, "The first branch did not follow the merged version");
    check([readSave(firstSave) isEqualToData:readSave(secondSave)], "Devices did not converge after choosing a version");
    check(sacred_ios_drive_has_backups(first), "The replaced save had no backup");
}
}

int main() {
    @autoreleasepool {
        NSFileManager* files = NSFileManager.defaultManager;
        NSURL* root = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        int result = 0;
        try {
            run(root);
            std::puts("PASS overwritten saves in both directions, retry, conflict selection and recovery");
        } catch (const std::exception& error) {
            std::fprintf(stderr, "%s\n", error.what());
            result = 1;
        }
        [files removeItemAtURL:root error:nullptr];
        return result;
    }
}
