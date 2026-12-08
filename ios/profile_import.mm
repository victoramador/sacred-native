#import <Foundation/Foundation.h>

#include <cstdint>
#include <optional>

#include "profile_import.h"

namespace {
constexpr uint64_t languageLimit = 64ull << 20;
constexpr uint64_t heroLimit = 32ull << 20;
constexpr uint32_t directoryBit = 0x80000000u;

NSData* readBounded(NSURL* file, uint64_t maximum) {
    NSNumber* length = nil;
    if (![file getResourceValue:&length forKey:NSURLFileSizeKey error:nullptr] ||
        !length || !length.unsignedLongLongValue || length.unsignedLongLongValue > maximum) return nil;
    NSData* data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nullptr];
    return data.length && data.length <= maximum ? data : nil;
}

uint16_t word(const uint8_t* bytes, uint64_t offset) {
    return uint16_t(bytes[offset]) | uint16_t(bytes[offset + 1]) << 8;
}

uint32_t integer(const uint8_t* bytes, uint64_t offset) {
    return uint32_t(word(bytes, offset)) | uint32_t(word(bytes, offset + 2)) << 16;
}

bool validTable(NSData* table) {
    const uint64_t size = table.length;
    if (size < 20 || size > languageLimit || size % 2) return false;
    const auto* bytes = static_cast<const uint8_t*>(table.bytes);
    const uint32_t count = integer(bytes, 0);
    if (!count || count > (size - 4) / 16) return false;
    uint32_t previous = 0;
    for (uint32_t index = 0; index < count; ++index) {
        const uint64_t entry = 4ull + 16ull * index;
        const uint32_t id = integer(bytes, entry);
        if ((index && id <= previous) || 4ull + integer(bytes, entry + 4) + integer(bytes, entry + 12) > size) return false;
        previous = id;
    }
    return true;
}

NSData* extractTextTable(NSData* image) {
    const uint64_t size = image.length;
    if (size < 208) return nil;
    const auto* bytes = static_cast<const uint8_t*>(image.bytes);
    const uint32_t pe = integer(bytes, 60);
    if (pe < 64 || pe > size - 144 || word(bytes, 0) != 0x5a4d || integer(bytes, pe) != 0x4550 ||
        word(bytes, pe + 24) != 0x10b || word(bytes, pe + 20) < 120) return nil;
    const uint64_t sections = uint64_t(pe) + 24 + word(bytes, pe + 20);
    const uint16_t sectionCount = word(bytes, pe + 6);
    if (sections + 40ull * sectionCount > size) return nil;
    auto fileOffset = [&](uint32_t rva, uint32_t length) -> std::optional<uint64_t> {
        if (!length) return {};
        for (uint16_t index = 0; index < sectionCount; ++index) {
            const uint64_t section = sections + 40ull * index;
            const uint32_t base = integer(bytes, section + 12);
            if (rva < base) continue;
            const uint64_t delta = rva - base;
            const uint64_t start = integer(bytes, section + 20) + delta;
            if (delta + length <= integer(bytes, section + 16) && start + length <= size) return start;
        }
        return {};
    };
    const uint32_t resourceSize = integer(bytes, pe + 140);
    const auto root = fileOffset(integer(bytes, pe + 136), resourceSize);
    if (!root) return nil;
    auto directory = [&](uint32_t offset, uint32_t id, NSString* name) -> std::optional<uint32_t> {
        if (uint64_t(offset) + 16 > resourceSize) return {};
        const uint64_t start = *root + offset;
        const uint32_t count = uint32_t(word(bytes, start + 12)) + word(bytes, start + 14);
        if (uint64_t(offset) + 16ull + count * 8ull > resourceSize) return {};
        for (uint32_t index = 0; index < count; ++index) {
            const uint64_t entry = start + 16ull + 8ull * index;
            const uint32_t key = integer(bytes, entry);
            const uint32_t child = integer(bytes, entry + 4);
            if (!(child & directoryBit)) continue;
            if (!name && key == id) return child & ~directoryBit;
            const uint32_t nameOffset = key & ~directoryBit;
            if (!name || !(key & directoryBit) || uint64_t(nameOffset) + 2 + name.length * 2 > resourceSize ||
                word(bytes, *root + nameOffset) != name.length) continue;
            NSString* label = [[NSString alloc] initWithBytes:bytes + *root + nameOffset + 2
                                                      length:name.length * 2 encoding:NSUTF16LittleEndianStringEncoding];
            if (label && [label caseInsensitiveCompare:name] == NSOrderedSame) return child & ~directoryBit;
        }
        return {};
    };
    const auto type = directory(0, 0, @"BINARY");
    const auto name = type ? directory(*type, 107, nil) : std::nullopt;
    if (!name || uint64_t(*name) + 24 > resourceSize) return nil;
    const uint64_t language = *root + *name;
    if (!word(bytes, language + 12) && !word(bytes, language + 14)) return nil;
    const uint32_t leaf = integer(bytes, language + 20);
    if (uint64_t(leaf) + 16 > resourceSize) return nil;
    const uint64_t entry = *root + leaf;
    const uint32_t length = integer(bytes, entry + 4);
    if (length < 20 || length > languageLimit || length % 2) return nil;
    const auto start = fileOffset(integer(bytes, entry), length);
    if (!start) return nil;
    NSMutableData* decoded = [NSMutableData dataWithLength:length];
    auto* out = static_cast<uint8_t*>(decoded.mutableBytes);
    uint16_t previous = 0x45ad;
    for (uint32_t index = 0; index < length; index += 2) {
        const uint16_t current = word(bytes, *start + index);
        const uint16_t value = current ^ previous;
        out[index] = static_cast<uint8_t>(value);
        out[index + 1] = static_cast<uint8_t>(value >> 8);
        previous = current;
    }
    return decoded;
}
}

bool sacred_ios_valid_language(NSURL* source) { return validTable(readBounded(source, languageLimit)); }

bool sacred_ios_import_language(NSURL* source, NSURL* profile, NSString* code) {
    const BOOL scoped = [source startAccessingSecurityScopedResource];
    NSData* text = readBounded(source, languageLimit);
    if (!validTable(text)) text = extractTextTable(text);
    NSURL* directory = [profile URLByAppendingPathComponent:@"translations" isDirectory:YES];
    const bool saved = validTable(text) && [NSFileManager.defaultManager createDirectoryAtURL:directory
        withIntermediateDirectories:YES attributes:nil error:nullptr] &&
        [text writeToURL:[directory URLByAppendingPathComponent:[code stringByAppendingPathExtension:@"res"]]
                 options:NSDataWritingAtomic error:nullptr];
    if (scoped) [source stopAccessingSecurityScopedResource];
    return saved;
}

NSInteger sacred_ios_import_heroes(NSArray* sources, NSURL* profile) {
    NSFileManager* files = NSFileManager.defaultManager;
    NSURL* directory = [profile URLByAppendingPathComponent:@"SAVE" isDirectory:YES];
    NSArray<NSURL*>* profileEntries = [files contentsOfDirectoryAtURL:profile includingPropertiesForKeys:nil options:0 error:nullptr];
    for (NSURL* entry in profileEntries) {
        if ([entry.lastPathComponent caseInsensitiveCompare:@"SAVE"] == NSOrderedSame) {
            directory = entry;
            if ([entry.lastPathComponent isEqualToString:@"SAVE"]) break;
        }
    }
    if (![files createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nullptr]) return -1;
    NSArray<NSString*>* entries = [files contentsOfDirectoryAtPath:directory.path error:nullptr];
    if (!entries) return -1;
    NSMutableSet<NSString*>* occupied = [NSMutableSet setWithArray:[entries valueForKey:@"uppercaseString"]];
    NSURL* staging = [directory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    if (![files createDirectoryAtURL:staging withIntermediateDirectories:NO attributes:nil error:nullptr]) return -1;
    NSMutableArray<NSURL*>* staged = [NSMutableArray array];
    NSInteger imported = 0;
    for (NSURL* source in sources) {
        @autoreleasepool {
            NSString* name = source.lastPathComponent.uppercaseString;
            if ([name rangeOfString:@"^HERO[0-9]{2}\\.PAX$" options:NSRegularExpressionSearch].location == NSNotFound) {
                imported = -1;
                break;
            }
            if ([occupied containsObject:name]) continue;
            [occupied addObject:name];
            const BOOL scoped = [source startAccessingSecurityScopedResource];
            NSURL* temporary = [staging URLByAppendingPathComponent:name];
            const bool saved = [readBounded(source, heroLimit) writeToURL:temporary options:NSDataWritingAtomic error:nullptr];
            if (scoped) [source stopAccessingSecurityScopedResource];
            if (!saved) {
                imported = -1;
                break;
            }
            [staged addObject:temporary];
        }
    }
    if (imported == 0) {
        for (NSURL* temporary in staged) {
            NSURL* target = [directory URLByAppendingPathComponent:temporary.lastPathComponent];
            if ([files moveItemAtURL:temporary toURL:target error:nullptr]) ++imported;
        }
    }
    [files removeItemAtURL:staging error:nullptr];
    return imported;
}
