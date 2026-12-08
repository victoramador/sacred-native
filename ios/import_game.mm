#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include <SDL.h>
#include <SDL_syswm.h>
#include <mach-o/loader.h>
#include <cstdio>
#include <cstring>

#include "platform/digest.h"
#include "runtime/process/loader.h"
#include "mobile_ui.h"
#include "drive_auth.h"
#include "private_game.h"

namespace {
NSString* const errorDomain = @"dev.sacredgold.ios.import";
NSString* const moduleName = @"libsacred_game.dylib";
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
        return @"Select the private libsacred_game.dylib built for the iOS Simulator.";
    }
    NSData* data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nullptr];
    if (data.length < sizeof(mach_header_64)) return @"The selected module is incomplete.";
    mach_header_64 header{};
    [data getBytes:&header length:sizeof(header)];
    if (header.magic != MH_MAGIC_64 || header.cputype != CPU_TYPE_ARM64 || header.filetype != MH_DYLIB ||
        header.sizeofcmds > data.length - sizeof(header)) {
        return @"The selected module is not an ARM64 iOS Simulator library.";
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
            if (version.platform != PLATFORM_IOSSIMULATOR) break;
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
    return @"The module must target the ARM64 iOS Simulator.";
}

NSError* copy_import(NSURL* source, NSURL* destination, NSURL* game, BOOL directory) {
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
            if (![files copyItemAtURL:selection toURL:stagedItem error:&io]) {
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
@property(nonatomic, strong) UIButton* folderButton;
@property(nonatomic, strong) UIButton* moduleButton;
@property(nonatomic, strong) UIButton* playButton;
@property(nonatomic, strong) UIButton* joinButton;
@property(nonatomic, strong) UIButton* settingsButton;
@property(nonatomic) BOOL pickingFolder;
@property(nonatomic) BOOL ready;
@property(nonatomic) BOOL play;
- (BOOL)beginLaunch;
@end

@implementation SacredImport
- (UIButton*)button:(NSString*)title action:(SEL)action {
    UIButtonConfiguration* configuration = UIButtonConfiguration.filledButtonConfiguration;
    configuration.title = title;
    configuration.baseBackgroundColor = [UIColor colorWithRed:0.80 green:0.63 blue:0.32 alpha:1];
    configuration.baseForegroundColor = UIColor.blackColor;
    UIButton* button = [UIButton buttonWithConfiguration:configuration primaryAction:nil];
    button.isAccessibilityElement = YES;
    button.accessibilityLabel = title;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)refresh:(NSString*)message {
    NSString* gameError = game_error(self.game);
    NSString* moduleError = gameError ? nil : module_error(self.module, self.game);
    self.ready = !gameError && !moduleError;
    self.folderButton.enabled = YES;
    self.moduleButton.enabled = !gameError;
    self.playButton.enabled = self.ready;
    self.joinButton.enabled = self.ready;
    self.status.text = message ?: (gameError ? @"Choose your original SCRED1 game folder."
        : moduleError ? @"Game folder imported. Select its private iOS Simulator module."
        : @"The game folder and module are ready.");
}

- (void)mount {
    UIView* parent = self.presenter.view;
    self.panel = [[UIView alloc] init];
    self.panel.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.11 alpha:1];
    UILabel* title = [[UILabel alloc] init];
    title.text = @"Sacred Native";
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle1];
    title.textColor = UIColor.whiteColor;
    title.textAlignment = NSTextAlignmentCenter;
    self.status = [[UILabel alloc] init];
    self.status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.status.textColor = UIColor.lightGrayColor;
    self.status.numberOfLines = 0;
    self.status.textAlignment = NSTextAlignmentCenter;
    self.folderButton = [self button:@"Choose SCRED1 folder" action:@selector(pickFolder)];
    self.moduleButton = [self button:@"Choose module" action:@selector(pickModule)];
    self.playButton = [self button:sacred_ios_text(@"play") action:@selector(start)];
    self.joinButton = [self button:sacred_ios_text(@"join_address") action:@selector(join)];
    self.folderButton.accessibilityIdentifier = @"sacred.import.folder";
    self.moduleButton.accessibilityIdentifier = @"sacred.import.module";
    self.playButton.accessibilityIdentifier = @"sacred.import.play";
    self.settingsButton = [self button:sacred_ios_text(@"settings") action:@selector(openSettings)];
    UIStackView* stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        title, self.status, self.folderButton, self.moduleButton, self.playButton, self.joinButton, self.settingsButton
    ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    self.panel.translatesAutoresizingMaskIntoConstraints = NO;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [parent addSubview:self.panel];
    [self.panel addSubview:stack];
    UILayoutGuide* safe = self.panel.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.panel.topAnchor constraintEqualToAnchor:parent.topAnchor],
        [self.panel.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor],
        [self.panel.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor],
        [self.panel.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor],
        [stack.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:safe.leadingAnchor constant:24],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:safe.trailingAnchor constant:-24],
        [stack.widthAnchor constraintLessThanOrEqualToConstant:440]
    ]];
    [self refresh:nil];
}

- (void)pick:(BOOL)folder {
    self.pickingFolder = folder;
    UIDocumentPickerViewController* picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[folder ? UTTypeFolder : UTTypeData] asCopy:NO];
    picker.delegate = self;
    [self.presenter presentViewController:picker animated:YES completion:nil];
}

- (void)pickFolder { [self pick:YES]; }
- (void)pickModule { [self pick:NO]; }
- (void)openSettings { sacred_ios_show_settings(self.presenter); }
- (void)join {
    if (!self.ready) return;
    __weak SacredImport* controller = self;
    sacred_ios_join_game(self.presenter, ^bool {
        return [controller beginLaunch];
    });
}
- (void)start { [self beginLaunch]; }
- (BOOL)beginLaunch {
    if (!self.ready || sacred_ios_drive_busy()) return NO;
    if (!sacred_ios_commit_game_options()) {
        self.status.text = sacred_ios_text(@"profile_save_error");
        return NO;
    }
    self.folderButton.enabled = self.moduleButton.enabled = self.playButton.enabled = self.joinButton.enabled = self.settingsButton.enabled = NO;
    if (sacred_ios_drive_linked()) self.status.text = sacred_ios_text(@"drive_working");
    sacred_ios_drive_run(self.root, false, ^{ self.play = YES; });
    return YES;
}

- (void)documentPicker:(UIDocumentPickerViewController*)controller didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls {
    (void)controller;
    NSURL* selection = urls.firstObject;
    if (!selection) return;
    const BOOL folder = self.pickingFolder;
    NSURL* destination = folder ? self.game : self.module;
    self.folderButton.enabled = self.moduleButton.enabled = self.playButton.enabled = self.joinButton.enabled = NO;
    self.status.text = @"Importing…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError* error = copy_import(selection, destination, self.game, folder);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refresh:error.localizedDescription];
            if (!error) std::fprintf(stderr, "IOS_IMPORT %s imported\n", folder ? "folder" : "module");
        });
    });
}
@end

bool sacred_ios_import(bool after_game) {
    @autoreleasepool {
        if (SDL_Init(SDL_INIT_VIDEO) != 0) return false;
        char* pref = SDL_GetPrefPath("Sacred Native", "Sacred Gold");
        if (!pref) return false;
        NSURL* root = [NSURL fileURLWithPath:@(pref) isDirectory:YES];
        SDL_free(pref);
        SDL_Window* window = SDL_CreateWindow("Sacred Native", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
                                             1280, 720, SDL_WINDOW_FULLSCREEN | SDL_WINDOW_ALLOW_HIGHDPI);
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
        controller.module = [root URLByAppendingPathComponent:@"game-modules/libsacred_game.dylib"];
        [controller mount];
        if (after_game && sacred_ios_drive_linked()) {
            controller.playButton.enabled = controller.joinButton.enabled = controller.settingsButton.enabled = NO;
            controller.status.text = sacred_ios_text(@"drive_working");
            sacred_ios_drive_run(root, true, ^{
                controller.settingsButton.enabled = YES;
                [controller refresh:sacred_ios_drive_status()];
            });
        }
        std::fprintf(stderr, "IOS_IMPORT ready\n");
        bool quit = false;
        while (!controller.play && !quit) {
            @autoreleasepool {
                SDL_Event event{};
                while (SDL_PollEvent(&event)) quit |= event.type == SDL_QUIT;
            }
            SDL_Delay(16);
        }
        [controller.panel removeFromSuperview];
        SDL_DestroyWindow(window);
        return controller.play;
    }
}
