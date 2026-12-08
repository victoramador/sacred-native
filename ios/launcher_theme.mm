#import "launcher_theme.h"
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>

#include "runtime/ddraw/texture_pak.h"
#include <algorithm>
#include <cmath>
#include <cstdio>

@interface SacredLauncherGradient : UIView
@end

@implementation SacredLauncherGradient
+ (Class)layerClass { return CAGradientLayer.class; }
@end

namespace sacred_menu {
NSNotificationName const artworkChanged = @"SacredLauncherArtworkChanged";
NSNotificationName const languageChanged = @"SacredLauncherLanguageChanged";

namespace {
NSString* titleFont;
NSString* bodyFont;
NSDictionary<NSString*, UIImage*>* images;
NSUInteger artworkRequest;

NSURL* child(NSURL* folder, NSString* name) {
    if (!folder) return nil;
    NSFileManager* files = NSFileManager.defaultManager;
    NSURL* exact = [folder URLByAppendingPathComponent:name];
    if ([files fileExistsAtPath:exact.path]) return exact;
    NSURL* found = nil;
    for (NSURL* entry in [files contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nullptr]) {
        if ([entry.lastPathComponent caseInsensitiveCompare:name] != NSOrderedSame) continue;
        if (found) return nil;
        found = entry;
    }
    return found;
}

NSString* fontName(NSURL* url) {
    NSNumber* length = nil;
    if (![url getResourceValue:&length forKey:NSURLFileSizeKey error:nullptr] ||
        length.unsignedLongLongValue < 12 || length.unsignedLongLongValue > 2 * 1024 * 1024) return nil;
    CGDataProviderRef data = CGDataProviderCreateWithURL((__bridge CFURLRef)url);
    if (!data) return nil;
    CGFontRef font = CGFontCreateWithDataProvider(data);
    CGDataProviderRelease(data);
    if (!font) return nil;
    NSString* name = CFBridgingRelease(CGFontCopyPostScriptName(font));
    if (!CTFontManagerRegisterGraphicsFont(font, nullptr) && ![UIFont fontWithName:name size:16]) name = nil;
    CGFontRelease(font);
    return name;
}

UIFont* gameFont(NSString* text, CGFloat size, bool title) {
    NSCharacterSet* letters = NSCharacterSet.letterCharacterSet;
    for (NSUInteger i = 0; title && i < text.length; i++) {
        unichar character = [text characterAtIndex:i];
        // Android switches headings containing accented letters to Antiqua after importing the game.
        if (character > 127 && [letters characterIsMember:character]) title = false;
    }
    NSString* name = title ? titleFont : bodyFont;
    UIFont* imported = name ? [UIFont fontWithName:name size:size] : nil;
    if (imported) return imported;
    return [UIFont fontWithName:title ? @"NotoSerif-Bold" : @"NotoSerif" size:size] ?: [UIFont systemFontOfSize:size];
}

UIFont* systemText(CGFloat size) {
    return [UIFont fontWithName:@"RobotoStatic-Regular" size:size] ?: [UIFont systemFontOfSize:size];
}

UIImage* croppedImage(NSString* key, NSDictionary* spec, const sacred::PixelImage& image) {
    NSArray<NSNumber*>* crop = spec[@"crop"];
    const int x = crop[0].intValue, y = crop[1].intValue, width = crop[2].intValue, height = crop[3].intValue;
    if (x + width > int(image.width) || y + height > int(image.height)) return nil;
    const int inset = [spec[@"border"] boolValue] ? 1 : 0;
    const int outputWidth = width + 2 * inset, outputHeight = height + 2 * inset;
    const auto rgba = sacred::unpack(image, {x, y, x + width, y + height});
    std::vector<uint8_t> pixels(size_t(outputWidth) * outputHeight * 4);
    const bool emblem = [key isEqualToString:@"EMBLEM"];
    for (int row = 0; row < height; row++) {
        for (int column = 0; column < width; column++) {
            const uint8_t* source = &rgba[(row * width + column) * 4];
            uint8_t* target = &pixels[((row + inset) * outputWidth + column + inset) * 4];
            // A black-backed emblem on the Android cover uses RGB for opacity. Its premultiplied RGB is unchanged.
            target[3] = emblem ? std::max({source[0], source[1], source[2]}) : source[3];
            for (int channel = 0; channel < 3; channel++) {
                target[channel] = emblem ? source[channel] : uint8_t((source[channel] * source[3] + 127) / 255);
            }
        }
    }
    NSData* bitmap = [NSData dataWithBytes:pixels.data() length:pixels.size()];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)bitmap);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGImageRef cg = CGImageCreate(outputWidth, outputHeight, 8, 32, outputWidth * 4, space,
                                  kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big,
                                  provider, nullptr, true, kCGRenderingIntentDefault);
    UIImage* result = cg ? [UIImage imageWithCGImage:cg] : nil;
    if (cg) CGImageRelease(cg);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return result;
}

NSDictionary<NSString*, UIImage*>* readIcons(NSURL* game) {
    NSURL* pak = child(child(game, @"PAK"), @"texture.pak");
    if (!pak) return @{};
    NSDictionary<NSString*, NSDictionary*>* specs = catalog()[@"icons"];
    NSMutableDictionary<NSString*, NSMutableArray<NSString*>*>* keysByTexture = [NSMutableDictionary dictionary];
    for (NSString* key in specs) {
        NSString* texture = specs[key][@"name"];
        if (!keysByTexture[texture]) keysByTexture[texture] = [NSMutableArray array];
        [keysByTexture[texture] addObject:key];
    }
    NSMutableDictionary<NSString*, UIImage*>* decoded = [NSMutableDictionary dictionary];
    sacred::TexturePakSelection selection{4096, [keysByTexture](const char* name, unsigned width,
                                                               unsigned height, unsigned size) {
        if (!width || !height || width > 512 || height > 512 || size > 512 * 512 * 4 + 0x4000) return false;
        NSString* texture = [[NSString stringWithUTF8String:name] uppercaseString];
        return texture && keysByTexture[texture] != nil;
    }};
    sacred::TexturePakStats stats;
    sacred::texture_pak_read(pak.fileSystemRepresentation,
        [specs, keysByTexture, decoded](unsigned index, const char* name, const sacred::PixelImage& image, unsigned) {
            NSString* texture = [[NSString stringWithUTF8String:name] uppercaseString];
            for (NSString* key in keysByTexture[texture]) {
                NSDictionary* spec = specs[key];
                if (decoded[key] && index != [spec[@"index"] unsignedIntValue]) continue;
                UIImage* bitmap = croppedImage(key, spec, image);
                if (bitmap) decoded[key] = bitmap;
            }
        }, stats, nullptr, false, &selection);
    return decoded.copy;
}

UIImage* fallback(NSString* key, CGFloat size) {
    if (!key.length) return nil;
    if ([key isEqualToString:@"EMBLEM"] || [key isEqualToString:@"RUNE"]) {
        return [[UIImage imageNamed:@"sacred-native-256"] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    NSDictionary* symbols = @{
        @"PLAY": @"play.fill", @"HOST": @"plus.circle.fill", @"JOIN": @"arrow.turn.up.right",
        @"CONTROLS": @"gamecontroller.fill", @"IMPORT": @"square.and.arrow.down.fill", @"DISPLAY": @"display",
        @"ONLINE": @"network", @"VOICE": @"mic.fill",
        @"CHEVRON": @"chevron.down", @"RADIO_ON": @"largecircle.fill.circle", @"RADIO_OFF": @"circle"
    };
    NSString* name = symbols[key];
    if (!name) return nil;
    UIImageSymbolConfiguration* configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightMedium];
    return [UIImage systemImageNamed:name withConfiguration:configuration];
}

UIImage* speakerIcon() {
    UIGraphicsImageRenderer* renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(25, 25)];
    UIImage* image = [renderer imageWithActions:^(UIGraphicsImageRendererContext* context) {
        CGContextRef canvas = context.CGContext;
        CGContextScaleCTM(canvas, 25.0 / 24, 25.0 / 24);
        UIColor* gold = tone(@"GOLD");
        CGContextSetFillColorWithColor(canvas, gold.CGColor);
        CGContextSetStrokeColorWithColor(canvas, gold.CGColor);
        CGContextSetLineWidth(canvas, 1.7);
        CGContextSetLineCap(canvas, kCGLineCapRound);
        CGContextMoveToPoint(canvas, 3, 8.5);
        CGContextAddLineToPoint(canvas, 6.7, 8.5);
        CGContextAddLineToPoint(canvas, 11, 4.8);
        CGContextAddQuadCurveToPoint(canvas, 12, 4, 12, 5.3);
        CGContextAddLineToPoint(canvas, 12, 18.7);
        CGContextAddQuadCurveToPoint(canvas, 12, 20, 11, 19.2);
        CGContextAddLineToPoint(canvas, 6.7, 15.5);
        CGContextAddLineToPoint(canvas, 3, 15.5);
        CGContextAddQuadCurveToPoint(canvas, 2, 15.5, 2, 14.5);
        CGContextAddLineToPoint(canvas, 2, 9.5);
        CGContextAddQuadCurveToPoint(canvas, 2, 8.5, 3, 8.5);
        CGContextClosePath(canvas);
        CGContextFillPath(canvas);
        const CGFloat angles[] = {43, 48};
        const CGFloat widths[] = {7, 11};
        const CGFloat heights[] = {6, 10};
        for (int i = 0; i < 2; i++) {
            CGAffineTransform ellipse = CGAffineTransformMake(widths[i], 0, 0, heights[i], 11, 12);
            CGMutablePathRef arc = CGPathCreateMutable();
            CGFloat angle = angles[i] * M_PI / 180;
            CGPathAddArc(arc, &ellipse, 0, 0, 1, -angle, angle, false);
            CGContextAddPath(canvas, arc);
            CGContextStrokePath(canvas);
            CGPathRelease(arc);
        }
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

UIImage* buttonIcon(NSString* key, bool primary) {
    if ([key isEqualToString:@"AUDIO"]) return speakerIcon();
    UIImage* source = key.length ? images[key] : nil;
    if (!source) return [fallback(key, 19) imageWithTintColor:primary ? color(0x291d0b) : tone(@"GOLD")
                                               renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGFloat scale = 25.0 / std::max(source.size.width, source.size.height);
    CGSize size = CGSizeMake(std::ceil(source.size.width * scale), std::ceil(source.size.height * scale));
    UIGraphicsImageRenderer* renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [[renderer imageWithActions:^(__unused UIGraphicsImageRendererContext* context) {
        [source drawInRect:CGRectMake(0, 0, size.width, size.height)];
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

UILabel* textLabel(NSString* text, UIFont* font, UIColor* tint) {
    UILabel* label = [[UILabel alloc] init];
    label.text = text;
    label.textColor = tint;
    label.numberOfLines = 0;
    label.font = font;
    return label;
}
}

NSDictionary* catalog() {
    static NSDictionary* value;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL* resource = [NSBundle.mainBundle URLForResource:@"MobileCatalog" withExtension:@"json"];
        NSData* data = resource ? [NSData dataWithContentsOfURL:resource] : nil;
        value = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nullptr] : @{};
    });
    return value;
}

void loadArtwork(NSURL* game) {
    const NSUInteger request = ++artworkRequest;
    if (!game) {
        images = nil;
        titleFont = bodyFont = nil;
        [NSNotificationCenter.defaultCenter postNotificationName:artworkChanged object:nil];
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURL* fonts = child(game, @"font");
        NSString* display = fontName(child(fonts, @"CAROLING.TTF"));
        NSString* body = fontName(child(fonts, @"ANTQS__.TTF"));
        NSDictionary* art = readIcons(game);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (request != artworkRequest) return;
            titleFont = display;
            bodyFont = body;
            images = art;
            std::fprintf(stderr, "IOS_ARTWORK title=%d body=%d icons=%lu emblem=%d\n",
                         display != nil, body != nil, (unsigned long)art.count, art[@"EMBLEM"] != nil);
            [NSNotificationCenter.defaultCenter postNotificationName:artworkChanged object:nil];
        });
    });
}

UIColor* color(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0
                            blue:(rgb & 255) / 255.0 alpha:1];
}

UIColor* tone(NSString* key) { return color([catalog()[@"palette"][key] unsignedIntValue]); }

UIImage* icon(NSString* key) { return images[key] ?: fallback(key, 32); }

UIView* gradient(NSArray<UIColor*>* colors, BOOL diagonal) {
    SacredLauncherGradient* view = [[SacredLauncherGradient alloc] init];
    CAGradientLayer* layer = (CAGradientLayer*)view.layer;
    NSMutableArray* values = [NSMutableArray arrayWithCapacity:colors.count];
    for (UIColor* tint in colors) [values addObject:(__bridge id)tint.CGColor];
    layer.colors = values;
    layer.startPoint = CGPointMake(diagonal ? 0 : .5, 0);
    layer.endPoint = CGPointMake(diagonal ? 1 : .5, 1);
    view.translatesAutoresizingMaskIntoConstraints = NO;
    return view;
}

UIStackView* scrollContent(UIScrollView* scroll, CGFloat padding, CGFloat maxWidth) {
    UIStackView* stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    UILayoutGuide* frame = scroll.frameLayoutGuide;
    UILayoutGuide* content = scroll.contentLayoutGuide;
    const CGFloat horizontalMargins = 2 * padding;
    NSLayoutConstraint* fullWidth = [stack.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-horizontalMargins];
    fullWidth.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        fullWidth,
        [stack.widthAnchor constraintLessThanOrEqualToAnchor:frame.widthAnchor constant:-horizontalMargins],
        [stack.widthAnchor constraintLessThanOrEqualToConstant:maxWidth - horizontalMargins],
        [stack.centerXAnchor constraintEqualToAnchor:frame.centerXAnchor],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:padding],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-padding - 4],
        [content.widthAnchor constraintEqualToAnchor:frame.widthAnchor]
    ]];
    return stack;
}

UIStackView* page(UIView* parent) {
    UIView* backdrop = gradient(@[color(0x111e1a), tone(@"INK")], NO);
    [parent addSubview:backdrop];
    UIScrollView* scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [parent addSubview:scroll];
    UILayoutGuide* safe = parent.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [backdrop.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor],
        [backdrop.topAnchor constraintEqualToAnchor:parent.topAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor]
    ]];
    return scrollContent(scroll, 20, 700);
}

UIStackView* row(NSArray<UIView*>* children, CGFloat spacing) {
    UIStackView* row = [[UIStackView alloc] initWithArrangedSubviews:children];
    row.spacing = spacing;
    row.distribution = UIStackViewDistributionFillEqually;
    return row;
}

UIStackView* panel(UIStackView* page, NSString* title) {
    UIStackView* group = [[UIStackView alloc] init];
    group.axis = UILayoutConstraintAxisVertical;
    group.spacing = 8;
    group.layoutMarginsRelativeArrangement = YES;
    group.layoutMargins = UIEdgeInsetsMake(15, 16, 15, 16);
    group.backgroundColor = tone(@"PANEL");
    group.layer.cornerRadius = 18;
    group.layer.borderWidth = 1;
    group.layer.borderColor = tone(@"LINE").CGColor;
    if (title) [group addArrangedSubview:heading(title)];
    [page addArrangedSubview:group];
    return group;
}

UILabel* heading(NSString* text, CGFloat size) {
    UILabel* result = textLabel(text, gameFont(text, size, true), tone(@"GOLD"));
    result.accessibilityTraits |= UIAccessibilityTraitHeader;
    return result;
}

UILabel* caption(NSString* text) { return textLabel(text, gameFont(text, 16, false), tone(@"TEXT")); }
UILabel* note(NSString* text, CGFloat size) { return textLabel(text, systemText(size), tone(@"MUTED")); }

void rule(UIStackView* group) {
    UIView* line = [[UIView alloc] init];
    line.backgroundColor = tone(@"LINE");
    [line.heightAnchor constraintEqualToConstant:1].active = YES;
    if (UIView* previous = group.arrangedSubviews.lastObject) [group setCustomSpacing:13 afterView:previous];
    [group addArrangedSubview:line];
    [group setCustomSpacing:13 afterView:line];
}

UIButton* action(NSString* title, NSString* symbol, void (^callback)(), ButtonStyle style) {
    const bool primary = style == ButtonStyle::Primary;
    const bool tab = style == ButtonStyle::Tab;
    const bool radio = style == ButtonStyle::Radio;
    const bool dropdown = style == ButtonStyle::Dropdown;
    UIFont* font = radio || dropdown ? systemText(15) : gameFont(title, primary ? 22 : tab ? 13 : 16, false);
    UIImage* artwork = radio
        ? [fallback(symbol, 17) imageWithTintColor:tone([symbol isEqualToString:@"RADIO_ON"] ? @"GOLD" : @"MUTED")
                                    renderingMode:UIImageRenderingModeAlwaysOriginal]
        : buttonIcon(symbol, primary);
    UIButtonConfiguration* configuration = UIButtonConfiguration.plainButtonConfiguration;
    configuration.title = title;
    configuration.titleLineBreakMode = NSLineBreakByWordWrapping;
    configuration.imagePadding = 9;
    configuration.contentInsets = tab ? NSDirectionalEdgeInsetsMake(7, 4, 7, 4)
        : NSDirectionalEdgeInsetsMake(9, dropdown || radio ? 4 : 13, 9, dropdown || radio ? 4 : 13);
    configuration.imagePlacement = dropdown ? NSDirectionalRectEdgeTrailing : NSDirectionalRectEdgeLeading;
    configuration.titleAlignment = tab ? UIButtonConfigurationTitleAlignmentCenter : UIButtonConfigurationTitleAlignmentLeading;
    UIButton* button = [UIButton buttonWithConfiguration:configuration primaryAction:nil];
    button.contentHorizontalAlignment = tab ? UIControlContentHorizontalAlignmentCenter : UIControlContentHorizontalAlignmentLeading;
    button.accessibilityLabel = title;
    button.configurationUpdateHandler = ^(UIButton* updated) {
        UIButtonConfiguration* next = updated.configuration;
        UIColor* foreground = updated.enabled ? (primary ? color(0x291d0b) : tone(@"TEXT")) : tone(@"MUTED");
        next.baseForegroundColor = foreground;
        next.attributedTitle = [[NSAttributedString alloc] initWithString:next.title ?: title attributes:@{
            NSFontAttributeName: font, NSForegroundColorAttributeName: foreground
        }];
        next.image = dropdown ? fallback(@"CHEVRON", 12) : artwork;
        UIBackgroundConfiguration* background = UIBackgroundConfiguration.clearConfiguration;
        background.cornerRadius = 12;
        background.backgroundColor = UIColor.clearColor;
        if (!radio && !dropdown) {
            background.strokeWidth = 1;
            background.strokeColor = updated.selected && updated.enabled ? tone(@"GOLD")
                : primary && updated.enabled ? color(0xf6d697) : tone(@"LINE");
            background.backgroundColor = !updated.enabled ? tone(@"PANEL") : updated.selected ? color(0x2b382a)
                : primary ? color(0xe1b866) : updated.highlighted ? color(0x2b382a) : color(0x1d2c27);
        }
        next.background = background;
        updated.configuration = next;
    };
    [button setNeedsUpdateConfiguration];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:primary ? 62 : tab || radio ? 48 : dropdown ? 46 : 54].active = YES;
    if (callback) [button addAction:[UIAction actionWithHandler:^(__unused UIAction* sender) { callback(); }]
                   forControlEvents:UIControlEventTouchUpInside];
    return button;
}

void backButton(UIStackView* container, NSString* title, void (^callback)()) {
    UIStackView* row = [[UIStackView alloc] initWithArrangedSubviews:@[action(title, nil, callback), [[UIView alloc] init]]];
    [container addArrangedSubview:row];
}
}
