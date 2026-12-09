#include "texture_pack.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <memory>
#include <mz.h>
#include <mz_strm.h>
#include <mz_zip.h>
#include <mz_zip_rw.h>

namespace {
constexpr int64_t fileLimit = 72ll << 20;
constexpr int64_t packLimit = 1536ll << 20;
constexpr int64_t metadataLimit = 8ll << 20;
constexpr int entryLimit = 24000;
constexpr uint32_t maxSide = 4096;
constexpr size_t headerLength = 24;

struct Reader {
    void* handle = mz_zip_reader_create();
    ~Reader() { if (handle) mz_zip_reader_delete(&handle); }
};

NSURL* packDirectory(NSURL* root) { return [root URLByAppendingPathComponent:@"texture-packs" isDirectory:YES]; }

uint32_t imageSide(const uint8_t* header) {
    constexpr uint8_t prefix[]{0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 'I', 'H', 'D', 'R'};
    if (std::memcmp(header, prefix, sizeof(prefix))) return 0;
    auto big = [&](size_t offset) {
        return uint32_t(header[offset]) << 24 | uint32_t(header[offset + 1]) << 16 |
               uint32_t(header[offset + 2]) << 8 | uint32_t(header[offset + 3]);
    };
    const uint32_t width = big(16), height = big(20);
    return width && height ? std::max(width, height) : 0;
}

NSString* extract(NSURL* archive, NSURL* stage, int& count, uint32_t& largest) {
    Reader reader;
    if (!reader.handle || mz_zip_reader_open_file(reader.handle, archive.fileSystemRepresentation) != MZ_OK) {
        return @"pack_open_error";
    }
    NSRegularExpression* pngName = [NSRegularExpression
        regularExpressionWithPattern:@"(?i)^(?:.*_)?([0-9a-f]{16})\\.png$" options:0 error:nullptr];
    NSMutableSet<NSString*>* seen = [NSMutableSet set];
    std::array<uint8_t, 32768> buffer{};
    int entries = 0;
    int64_t total = 0, metadata = 0;
    auto next = mz_zip_reader_goto_first_entry(reader.handle);
    for (; next == MZ_OK; next = mz_zip_reader_goto_next_entry(reader.handle)) {
        @autoreleasepool {
            if (++entries > entryLimit) return @"pack_entries_error";
            mz_zip_file* info = nullptr;
            if (mz_zip_reader_entry_get_info(reader.handle, &info) != MZ_OK || !info || !info->filename ||
                info->filename_size > 512 || std::strlen(info->filename) != info->filename_size) return @"pack_path_error";
            NSString* path = [[NSString alloc] initWithUTF8String:info->filename];
            path = [path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
            if (!path.length || [path hasPrefix:@"/"] || [path containsString:@":"] ||
                [[path componentsSeparatedByString:@"/"] containsObject:@".."]) return @"pack_path_error";
            if (mz_zip_reader_entry_is_dir(reader.handle) == MZ_OK) continue;
            NSString* name = path.lastPathComponent;
            NSTextCheckingResult* match = [pngName firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
            int64_t& aggregate = match ? total : metadata;
            const int64_t limit = match ? std::min(fileLimit, packLimit - total) : metadataLimit - metadata;
            if (info->uncompressed_size < 0 || info->uncompressed_size > limit) return @"pack_size_error";
            std::unique_ptr<std::FILE, decltype(&std::fclose)> output(nullptr, std::fclose);
            if (match) {
                NSString* identifier = [name substringWithRange:[match rangeAtIndex:1]].lowercaseString;
                if ([seen containsObject:identifier]) return @"pack_duplicate_error";
                [seen addObject:identifier];
                NSURL* target = [stage URLByAppendingPathComponent:[identifier stringByAppendingPathExtension:@"png"]];
                output.reset(std::fopen(target.fileSystemRepresentation, "wb"));
                if (!output) return @"pack_save_error";
            }
            if (mz_zip_reader_entry_open(reader.handle) != MZ_OK) return @"pack_open_error";
            std::array<uint8_t, headerLength> header{};
            int64_t read = 0;
            int32_t slice = 0;
            while ((slice = mz_zip_reader_entry_read(reader.handle, buffer.data(), int32_t(buffer.size()))) > 0) {
                if (read + slice > limit) return @"pack_size_error";
                if (output) {
                    if (read < int64_t(header.size())) {
                        std::memcpy(header.data() + read, buffer.data(), std::min<size_t>(header.size() - read, slice));
                    }
                    if (std::fwrite(buffer.data(), 1, slice, output.get()) != size_t(slice)) return @"pack_save_error";
                }
                read += slice;
            }
            if (slice < 0 || read != info->uncompressed_size || mz_zip_reader_entry_close(reader.handle) != MZ_OK) {
                return @"pack_open_error";
            }
            if (output) {
                if (read < int64_t(header.size())) return @"pack_png_truncated";
                const uint32_t side = imageSide(header.data());
                if (!side) return @"pack_header_error";
                if (side > maxSide) return @"pack_dimensions_error";
                if (std::fclose(output.release())) return @"pack_save_error";
                largest = std::max(largest, side);
                ++count;
            }
            aggregate += read;
        }
    }
    if (next != MZ_END_OF_LIST) return @"pack_open_error";
    return count ? nil : @"pack_hash_error";
}
}

NSURL* sacred_ios_installed_pack(NSURL* root) {
    if (!root) return nil;
    NSString* identifier = [NSUserDefaults.standardUserDefaults stringForKey:@"texture_pack_folder"];
    if (!identifier || [identifier rangeOfString:@"^pack-[0-9A-Fa-f-]{36}$"
                                         options:NSRegularExpressionSearch].location == NSNotFound) return nil;
    NSURL* folder = [packDirectory(root) URLByAppendingPathComponent:identifier isDirectory:YES];
    BOOL directory = NO;
    return [NSFileManager.defaultManager fileExistsAtPath:folder.path isDirectory:&directory] && directory ? folder : nil;
}

NSString* sacred_ios_install_pack(NSURL* source, NSURL* root) {
    if (!root) return @"pack_save_error";
    NSFileManager* files = NSFileManager.defaultManager;
    NSURL* previous = sacred_ios_installed_pack(root);
    NSString* identifier = [@"pack-" stringByAppendingString:NSUUID.UUID.UUIDString];
    NSURL* stage = [packDirectory(root) URLByAppendingPathComponent:identifier isDirectory:YES];
    if (![files createDirectoryAtURL:stage withIntermediateDirectories:YES attributes:nil error:nullptr]) {
        return @"pack_save_error";
    }
    const BOOL scoped = [source startAccessingSecurityScopedResource];
    __block NSString* problem = @"pack_open_error";
    __block int count = 0;
    __block uint32_t largest = 0;
    NSFileCoordinator* coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:source options:NSFileCoordinatorReadingWithoutChanges error:nullptr
                                 byAccessor:^(NSURL* selection) { problem = extract(selection, stage, count, largest); }];
    if (scoped) [source stopAccessingSecurityScopedResource];
    if (problem) {
        [files removeItemAtURL:stage error:nullptr];
        return problem;
    }
    NSUserDefaults* preferences = NSUserDefaults.standardUserDefaults;
    [preferences setInteger:count forKey:@"texture_pack_count"];
    [preferences setInteger:largest forKey:@"texture_pack_largest"];
    [preferences setBool:YES forKey:@"texture_pack_enabled"];
    [preferences setObject:identifier forKey:@"texture_pack_folder"];
    if (previous) [files removeItemAtURL:previous error:nullptr];
    return nil;
}
