#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include <SDL.h>
#include <SDL_syswm.h>
#import "SDL_uikitappdelegate.h"
#include <mach-o/loader.h>
#include <TargetConditionals.h>
#include <cstdio>
#include <cstring>
#include <string>

#include "platform/digest.h"
#include "runtime/process/loader.h"
#include "mobile_ui.h"
#include "launcher_theme.h"
#include "drive_auth.h"
#include "game_invitation.h"
#include "private_game.h"

@interface SacredAppDelegate : SDLUIKitDelegate
@end

@implementation SacredAppDelegate
- (BOOL)application:(UIApplication*)app didFinishLaunchingWithOptions:(NSDictionary<UIApplicationLaunchOptionsKey, id>*)options {
    const BOOL launched = [super application:app didFinishLaunchingWithOptions:options];
    sacred_ios_accept_invitation(options[UIApplicationLaunchOptionsURLKey]);
    return launched;
}

- (BOOL)application:(UIApplication*)app openURL:(NSURL*)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id>*)options {
    return sacred_ios_accept_invitation(url) || [super application:app openURL:url options:options];
}

- (BOOL)application:(__unused UIApplication*)app continueUserActivity:(NSUserActivity*)activity
    restorationHandler:(__unused void (^)(NSArray<id<UIUserActivityRestoring>>*))restore {
    return [activity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb]
        && sacred_ios_accept_invitation(activity.webpageURL);
}
@end

// SDL2 exposes this class method as its UIKit app delegate selection hook.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"
@implementation SDLUIKitDelegate (SacredAppDelegateSelection)
+ (NSString*)getAppDelegateClassName { return NSStringFromClass(SacredAppDelegate.class); }
@end
#pragma clang diagnostic pop

namespace {
using namespace sacred_menu;

NSString* const errorDomain = @"dev.sacredgold.ios.import";
#if TARGET_OS_SIMULATOR
NSString* const moduleName = @"libsacred_game.dylib";
constexpr bool canImportModule = true;
constexpr uint32_t modulePlatform = PLATFORM_IOSSIMULATOR;
#else
NSString* const moduleName = @"SacredGame";
constexpr bool canImportModule = false;
constexpr uint32_t modulePlatform = PLATFORM_IOS;
#endif
constexpr char scRed1Digest[] = "531212e4a3a649c01899777982a08ee79323e2f627a79e64c58a45acdb386da8";

NSError* import_error(NSString* message) {
    return [NSError errorWithDomain:errorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

NSString* game_error(NSURL* folder) {
    try {
        for (const auto& spec : sacred::sacred_modules) {
            const bool executable = spec.name == "sacred.exe";
            NSURL* file = [folder URLByAppendingPathComponent:executable ? @"Sacred.exe" : @(spec.name.c_str())];
            const auto digest = sacred::sha256(sacred::read_image(file.fileSystemRepresentation));
            if (digest != spec.sha256 && (!executable || digest != scRed1Digest)) {
                return [NSString stringWithFormat:@"This edition's %s is unsupported. Select the original SCRED1 2.0.2.58 folder.", spec.name.c_str()];
            }
        }
    } catch (const std::exception&) {
        return @"Select the folder containing Sacred.exe, granny.dll and tincat2.dll.";
    }
    NSURL* data = [folder URLByAppendingPathComponent:@"PAK" isDirectory:YES];
    BOOL directory = NO;
    if (![NSFileManager.defaultManager fileExistsAtPath:data.path isDirectory:&directory] || !directory) {
        data = [folder URLByAppendingPathComponent:@"pak" isDirectory:YES];
        if (![NSFileManager.defaultManager fileExistsAtPath:data.path isDirectory:&directory] || !directory) {
            return @"The PAK folder is missing. Select the full original game installation.";
        }
    }
    return nil;
}

bool regular_file(NSURL* url) {
    NSNumber* regular = nil;
    NSNumber* symlink = nil;
    return [url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nullptr] && regular.boolValue &&
           [url getResourceValue:&symlink forKey:NSURLIsSymbolicLinkKey error:nullptr] && !symlink.boolValue;
}

NSString* module_error(NSURL* file, NSURL* game) {
    if (!regular_file(file) || ![file.lastPathComponent isEqualToString:moduleName]) {
        return canImportModule ? @"Select the private libsacred_game.dylib built for the iOS Simulator."
                               : sacred_ios_text(@"ios_device_module_required");
    }
    NSData* data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nullptr];
    if (data.length < sizeof(mach_header_64)) return @"The selected module is incomplete.";
    mach_header_64 header{};
    [data getBytes:&header length:sizeof(header)];
    if (header.magic != MH_MAGIC_64 || header.cputype != CPU_TYPE_ARM64 || header.filetype != MH_DYLIB ||
        header.sizeofcmds > data.length - sizeof(header)) {
        return @"The game module is not an ARM64 iOS library.";
    }
    const auto* cursor = static_cast<const uint8_t*>(data.bytes) + sizeof(header);
    uint32_t remaining = header.sizeofcmds;
    for (uint32_t i = 0; i < header.ncmds && remaining >= sizeof(load_command); ++i) {
        load_command command{};
        memcpy(&command, cursor, sizeof(command));
        if (command.cmdsize < sizeof(command) || command.cmdsize > remaining) break;
        if (command.cmd == LC_BUILD_VERSION && command.cmdsize >= sizeof(build_version_command)) {
            build_version_command version{};
            memcpy(&version, cursor, sizeof(version));
            if (version.platform != modulePlatform) break;
            try {
                const auto digest = sacred::sha256(
                    sacred::read_image([game URLByAppendingPathComponent:@"Sacred.exe"].fileSystemRepresentation));
                NSData* match = [NSData dataWithBytes:digest.c_str() length:digest.size() + 1];
                if ([data rangeOfData:match options:0 range:NSMakeRange(0, data.length)].location == NSNotFound) {
                    return @"The module was built from a different Sacred.exe.";
                }
            } catch (const std::exception&) {
                return @"Import your game folder before selecting its module.";
            }
            return nil;
        }
        cursor += command.cmdsize;
        remaining -= command.cmdsize;
    }
    return @"The game module targets a different iOS platform.";
}

bool copy_game_folder(NSURL* source, NSURL* target, void (^progress)(int), NSError** error) {
    NSFileManager* files = NSFileManager.defaultManager;
    __block NSError* listingError = nil;
    NSArray* properties = @[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey, NSURLFileSizeKey];
    NSDirectoryEnumerator<NSURL*>* entries = [files enumeratorAtURL:source includingPropertiesForKeys:properties
        options:0 errorHandler:^BOOL(__unused NSURL* url, NSError* failure) {
            listingError = failure;
            return NO;
        }];
    NSMutableArray<NSURL*>* paths = [NSMutableArray array];
    NSMutableArray<NSDictionary*>* info = [NSMutableArray array];
    uint64_t total = 0;
    for (NSURL* entry in entries) {
        NSDictionary* metadata = [entry resourceValuesForKeys:properties error:error];
        if (!metadata) return false;
        if ([metadata[NSURLIsSymbolicLinkKey] boolValue]) {
            [entries skipDescendants];
            continue;
        }
        [paths addObject:entry];
        [info addObject:metadata];
        total += [metadata[NSURLFileSizeKey] unsignedLongLongValue];
    }
    if (listingError) {
        *error = listingError;
        return false;
    }
    if (![files createDirectoryAtURL:target withIntermediateDirectories:YES attributes:nil error:error]) return false;
    progress(0);
    uint64_t copied = 0;
    int displayed = 0;
    NSUInteger prefix = source.path.pathComponents.count;
    for (NSUInteger index = 0; index < paths.count; index++) {
        NSURL* entry = paths[index];
        NSArray<NSString*>* parts = entry.path.pathComponents;
        if (parts.count <= prefix) {
            *error = import_error(sacred_ios_text(@"game_import_prompt"));
            return false;
        }
        NSArray* relative = [parts subarrayWithRange:NSMakeRange(prefix, parts.count - prefix)];
        NSString* path = [NSString pathWithComponents:relative];
        BOOL isDirectory = [info[index][NSURLIsDirectoryKey] boolValue];
        NSURL* destination = [target URLByAppendingPathComponent:path isDirectory:isDirectory];
        if (isDirectory) {
            if (![files createDirectoryAtURL:destination withIntermediateDirectories:YES attributes:nil error:error]) return false;
        } else if (![files copyItemAtURL:entry toURL:destination error:error]) {
            return false;
        }
        copied += [info[index][NSURLFileSizeKey] unsignedLongLongValue];
        int percent = total ? int(100.0 * copied / total) : 0;
        if (percent > displayed && percent < 100) progress(displayed = percent);
    }
    return true;
}

NSError* copy_import(NSURL* source, NSURL* destination, NSURL* game, BOOL directory, void (^progress)(int)) {
    NSFileManager* files = NSFileManager.defaultManager;
    NSError* error = nil;
    NSURL* parent = destination.URLByDeletingLastPathComponent;
    if (![files createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:&error]) return error;
    NSURL* staging = [parent URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:directory];
    BOOL access = [source startAccessingSecurityScopedResource];
    __block NSError* result = nil;
    NSFileCoordinator* coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:source options:NSFileCoordinatorReadingWithoutChanges error:&error
        byAccessor:^(NSURL* selection) {
            NSError* io = nil;
            if ([selection.URLByResolvingSymlinksInPath.path isEqualToString:destination.URLByResolvingSymlinksInPath.path]) {
                return;
            }
            if (directory) {
                NSString* message = game_error(selection);
                if (message) {
                    result = import_error(message);
                    return;
                }
            }
            NSURL* stagedItem = staging;
            if (!directory) {
                if (!regular_file(selection) || ![selection.lastPathComponent isEqualToString:moduleName]) {
                    result = import_error(@"Select the private libsacred_game.dylib for this copy.");
                    return;
                }
                if (![files createDirectoryAtURL:staging withIntermediateDirectories:NO attributes:nil error:&io]) {
                    result = io;
                    return;
                }
                stagedItem = [staging URLByAppendingPathComponent:moduleName];
            }
            const bool copied = directory ? copy_game_folder(selection, stagedItem, progress, &io)
                                          : [files copyItemAtURL:selection toURL:stagedItem error:&io];
            if (!copied) {
                result = io;
                return;
            }
            if (!directory) {
                NSString* message = module_error(stagedItem, game);
                if (message) {
                    result = import_error(message);
                    return;
                }
            }
            if ([files fileExistsAtPath:destination.path]) {
                [files replaceItemAtURL:destination withItemAtURL:stagedItem backupItemName:nil
                               options:0 resultingItemURL:nullptr error:&io];
            } else {
                [files moveItemAtURL:stagedItem toURL:destination error:&io];
            }
            result = io;
        }];
    if (access) [source stopAccessingSecurityScopedResource];
    [files removeItemAtURL:staging error:nullptr];
    return result ?: error;
}
}

@interface SacredImport : NSObject <UIDocumentPickerDelegate>
@property(nonatomic, weak) UIViewController* presenter;
@property(nonatomic, strong) NSURL* root;
@property(nonatomic, strong) NSURL* game;
@property(nonatomic, strong) NSURL* module;
@property(nonatomic, strong) UIView* panel;
@property(nonatomic, strong) UILabel* status;
@property(nonatomic, strong) UIStackView* form;
@property(nonatomic, strong) UIProgressView* progressBar;
@property(nonatomic, strong) UILabel* percentageLabel;
@property(nonatomic, copy) NSString* feedback;
@property(nonatomic) BOOL pickingFolder;
@property(nonatomic) BOOL gameImported;
@property(nonatomic) BOOL ready;
@property(nonatomic) BOOL play;
@property(nonatomic) BOOL busy;
@property(nonatomic) int percent;
- (void)pick:(BOOL)folder;
- (void)join;
- (void)updateProgress:(int)percent;
- (BOOL)beginLaunch;
- (void)processInvitation;
@end

@implementation SacredImport
- (void)inspectInstallation {
    self.gameImported = !game_error(self.game);
    self.ready = self.gameImported && !module_error(self.module, self.game);
}

- (UIView*)cover {
    UIView* view = gradient(@[color(0x293a2c), color(0x172822), color(0x111c1a)], YES);
    view.layer.cornerRadius = 22;
    view.layer.borderWidth = 1;
    view.layer.borderColor = color(0x5d6750).CGColor;
    view.clipsToBounds = YES;
    UIImageView* rune = [[UIImageView alloc] initWithImage:icon(@"RUNE")];
    rune.alpha = .24;
    rune.tintColor = tone(@"GOLD");
    rune.contentMode = UIViewContentModeScaleAspectFit;
    rune.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:rune];
    UIImageView* crest = [[UIImageView alloc] initWithImage:icon(@"EMBLEM")];
    crest.contentMode = UIViewContentModeScaleAspectFit;
    crest.tintColor = tone(@"GOLD");
    UIView* crestRow = [[UIView alloc] init];
    crest.translatesAutoresizingMaskIntoConstraints = NO;
    [crestRow addSubview:crest];
    NSString* state = self.ready ? @"game_ready" : !self.gameImported ? @"game_import_prompt"
        : canImportModule ? @"ios_module_import_prompt" : @"ios_device_module_required";
    self.status = note(self.feedback ?: sacred_ios_text(state), 14);
    UILabel* title = heading(sacred_ios_text(@"app_name"), 43);
    title.shadowColor = [UIColor.blackColor colorWithAlphaComponent:.65];
    title.shadowOffset = CGSizeMake(0, 1);
    UIStackView* words = [[UIStackView alloc] initWithArrangedSubviews:@[crestRow, title, self.status]];
    words.axis = UILayoutConstraintAxisVertical;
    words.spacing = 6;
    if (self.percent >= 0) {
        self.progressBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        self.progressBar.progressTintColor = tone(@"GOLD");
        self.progressBar.trackTintColor = color(0x48594b);
        self.progressBar.accessibilityLabel = sacred_ios_text(@"game_importing");
        self.percentageLabel = note(@"", 14);
        self.percentageLabel.textAlignment = NSTextAlignmentRight;
        self.percentageLabel.textColor = tone(@"GOLD");
        [words addArrangedSubview:self.progressBar];
        [words addArrangedSubview:self.percentageLabel];
        [self updateProgress:self.percent];
    }
    words.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:words];
    [NSLayoutConstraint activateConstraints:@[
        [rune.widthAnchor constraintEqualToConstant:180],
        [rune.heightAnchor constraintEqualToConstant:180],
        [rune.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:35],
        [rune.centerYAnchor constraintEqualToAnchor:view.centerYAnchor],
        [crestRow.heightAnchor constraintEqualToConstant:44],
        [crest.widthAnchor constraintEqualToConstant:44],
        [crest.heightAnchor constraintEqualToConstant:44],
        [crest.leadingAnchor constraintEqualToAnchor:crestRow.leadingAnchor],
        [crest.centerYAnchor constraintEqualToAnchor:crestRow.centerYAnchor],
        [words.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:19],
        [words.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-16],
        [words.topAnchor constraintEqualToAnchor:view.topAnchor constant:25],
        [words.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-22]
    ]];
    return view;
}

- (void)updateProgress:(int)percent {
    self.percent = percent;
    [self.progressBar setProgress:percent / 100.f animated:YES];
    self.percentageLabel.text = [NSString stringWithFormat:sacred_ios_text(@"percent_value"), percent];
}

- (void)render {
    for (UIView* old in self.form.arrangedSubviews.copy) {
        [self.form removeArrangedSubview:old];
        [old removeFromSuperview];
    }
    self.progressBar = nil;
    self.percentageLabel = nil;
    [self.form addArrangedSubview:[self cover]];
    __weak SacredImport* controller = self;
    NSString* primaryKey = self.ready ? @"play" : self.gameImported && canImportModule ? @"module_choose" : @"choose_game_data";
    UIButton* primary = action(sacred_ios_text(primaryKey), self.ready ? @"PLAY" : @"IMPORT", ^{
        if (controller.ready) [controller beginLaunch];
        else [controller pick:!controller.gameImported || !canImportModule];
    }, ButtonStyle::Primary);
    primary.accessibilityIdentifier = self.ready ? @"sacred.import.play"
        : self.gameImported && canImportModule ? @"sacred.import.module" : @"sacred.import.folder";
    primary.enabled = !self.busy;
    [self.form addArrangedSubview:primary];
    [self.form setCustomSpacing:16 afterView:primary];
    [self.form addArrangedSubview:heading(sacred_ios_text(@"multiplayer"), 25)];
    UIButton* host = action(sacred_ios_text(@"host_game"), @"HOST", ^{
        sacred_ios_host_game(controller.presenter, ^bool { return [controller beginLaunch]; });
    });
    host.enabled = self.ready && !self.busy;
    host.accessibilityIdentifier = @"sacred.import.host";
    UIButton* join = action(sacred_ios_text(@"join_address"), @"JOIN", ^{ [controller join]; });
    join.enabled = self.ready && !self.busy;
    UIStackView* multiplayer = row(@[host, join], 9);
    [self.form addArrangedSubview:multiplayer];
    [self.form setCustomSpacing:16 afterView:multiplayer];
    [self.form addArrangedSubview:heading(sacred_ios_text(@"settings"), 25)];
    NSArray<NSDictionary*>* sections = catalog()[@"sections"];
    NSMutableArray<UIView*>* buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < sections.count; i++) {
        NSDictionary* section = sections[i];
        UIButton* button = action(sacred_ios_text(section[@"label"]), section[@"icon"], ^{
            void (^replaceModule)(void) = nil;
            if (canImportModule && controller.gameImported) replaceModule = ^{ [controller pick:NO]; };
            sacred_ios_show_settings(controller.presenter, i, replaceModule);
        });
        button.accessibilityIdentifier = [@"sacred.home." stringByAppendingString:section[@"label"]];
        button.enabled = !self.busy;
        [buttons addObject:button];
        if (buttons.count == 2) {
            [self.form addArrangedSubview:row(buttons, 9)];
            [buttons removeAllObjects];
        }
    }
}

- (void)appearanceChanged:(__unused NSNotification*)notification { [self render]; }

- (void)mount {
    UIView* parent = self.presenter.view;
    self.panel = [[UIView alloc] initWithFrame:parent.bounds];
    self.panel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.panel.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [parent addSubview:self.panel];
    self.form = page(self.panel);
    self.percent = -1;
    [self inspectInstallation];
    NSNotificationCenter* events = NSNotificationCenter.defaultCenter;
    [events addObserver:self selector:@selector(appearanceChanged:) name:artworkChanged object:nil];
    [events addObserver:self selector:@selector(appearanceChanged:) name:languageChanged object:nil];
    [self render];
    loadArtwork(self.gameImported ? self.game : nil);
}

- (void)pick:(BOOL)folder {
    self.pickingFolder = folder;
    UIDocumentPickerViewController* picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[folder ? UTTypeFolder : UTTypeData] asCopy:NO];
    picker.delegate = self;
    [self.presenter presentViewController:picker animated:YES completion:nil];
}

- (void)join {
    if (!self.ready || self.busy) return;
    __weak SacredImport* controller = self;
    sacred_ios_join_game(self.presenter, ^bool {
        return [controller beginLaunch];
    });
}

- (void)processInvitation {
    if (!sacred_ios_has_invitation() || self.busy || self.play || self.presenter.presentedViewController) return;
    if (!self.ready) {
        if (!self.feedback) self.status.text = sacred_ios_text(@"ios_invite_prepare");
        return;
    }
    SacredGameInvitation* invite = sacred_ios_take_invitation();
    __weak SacredImport* controller = self;
    sacred_ios_join_invitation(self.presenter, invite, ^bool { return [controller beginLaunch]; });
}

- (BOOL)beginLaunch {
    if (!self.ready || self.busy || sacred_ios_drive_busy()) return NO;
    if (!sacred_ios_commit_game_options()) {
        self.status.text = sacred_ios_text(@"profile_save_error");
        return NO;
    }
    self.busy = YES;
    self.feedback = sacred_ios_drive_linked() ? sacred_ios_text(@"drive_working") : nil;
    [self render];
    sacred_ios_drive_run(self.root, false, ^{ self.play = YES; });
    return YES;
}

- (void)documentPicker:(UIDocumentPickerViewController*)controller didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls {
    (void)controller;
    NSURL* selection = urls.firstObject;
    if (!selection) return;
    const BOOL folder = self.pickingFolder;
    NSURL* destination = folder ? self.game : self.module;
    self.busy = YES;
    self.feedback = sacred_ios_text(@"game_importing");
    self.percent = folder ? 0 : -1;
    [self render];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError* error = copy_import(selection, destination, self.game, folder, ^(int percent) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self updateProgress:percent]; });
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            self.percent = -1;
            self.feedback = error.localizedDescription;
            [self inspectInstallation];
            [self render];
            if (!error && folder) loadArtwork(self.gameImported ? self.game : nil);
            if (!error) std::fprintf(stderr, "IOS_IMPORT %s imported\n", folder ? "folder" : "module");
        });
    });
}
@end

#if !TARGET_OS_SIMULATOR
std::string sacred_ios_embedded_module_path() {
    @autoreleasepool {
        return [NSBundle.mainBundle.bundleURL
            URLByAppendingPathComponent:@"Frameworks/SacredGame.framework/SacredGame"].fileSystemRepresentation;
    }
}
#endif

bool sacred_ios_import(bool after_game) {
    @autoreleasepool {
        SDL_SetHint(SDL_HINT_ORIENTATIONS, "Portrait LandscapeLeft LandscapeRight");
        if (SDL_Init(SDL_INIT_VIDEO) != 0) return false;
        char* pref = SDL_GetPrefPath("Sacred Native", "Sacred Gold");
        if (!pref) return false;
        NSURL* root = [NSURL fileURLWithPath:@(pref) isDirectory:YES];
        SDL_free(pref);
        SDL_Window* window = SDL_CreateWindow("Sacred Native", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
                                             390, 844, SDL_WINDOW_FULLSCREEN | SDL_WINDOW_ALLOW_HIGHDPI);
        if (!window) return false;
        SDL_SysWMinfo info{};
        SDL_VERSION(&info.version);
        if (!SDL_GetWindowWMInfo(window, &info) || info.subsystem != SDL_SYSWM_UIKIT ||
            !info.info.uikit.window.rootViewController) {
            SDL_DestroyWindow(window);
            return false;
        }
        SacredImport* controller = [[SacredImport alloc] init];
        controller.presenter = info.info.uikit.window.rootViewController;
        controller.root = root;
        controller.game = [root URLByAppendingPathComponent:@"game" isDirectory:YES];
#if TARGET_OS_SIMULATOR
        controller.module = [root URLByAppendingPathComponent:@"game-modules/libsacred_game.dylib"];
#else
        const auto modulePath = sacred_ios_embedded_module_path();
        controller.module = [NSURL fileURLWithFileSystemRepresentation:modulePath.c_str() isDirectory:NO relativeToURL:nil];
#endif
        [controller mount];
        if (after_game && sacred_ios_drive_linked()) {
            controller.busy = YES;
            controller.feedback = sacred_ios_text(@"drive_working");
            [controller render];
            sacred_ios_drive_run(root, true, ^{
                controller.busy = NO;
                controller.feedback = sacred_ios_drive_status();
                [controller render];
            });
        }
        std::fprintf(stderr, "IOS_IMPORT ready\n");
        bool quit = false;
        while (!controller.play && !quit) {
            @autoreleasepool {
                SDL_Event event{};
                while (SDL_PollEvent(&event)) quit |= event.type == SDL_QUIT;
                if (!quit) [controller processInvitation];
            }
            SDL_Delay(16);
        }
        [controller.panel removeFromSuperview];
        SDL_DestroyWindow(window);
        return controller.play;
    }
}
