#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

#include <SDL.h>
#include <SDL_syswm.h>
#include <algorithm>
#include <cmath>

#include "mobile_ui.h"
#include "launcher_theme.h"
#include "drive_auth.h"
#include "drive_save.h"
#include "private_game.h"
#include "profile_import.h"
#include "proximity_voice.h"
#include "texture_pack.h"
#include "platform/android_input.h"
#include <utility>
#include "runtime/ddraw/android_hud.h"

namespace {
using namespace sacred_menu;

constexpr int movementStick = 261, pointerStick = 262;
constexpr NSUInteger maxControls = 24;
const void* attachedControls = &attachedControls;

NSUserDefaults* preferences() { return NSUserDefaults.standardUserDefaults; }

NSString* language() {
    NSString* chosen = [preferences() stringForKey:@"launcher_language"];
    if (!chosen.length || [chosen isEqualToString:@"system"]) {
        chosen = [NSLocale.preferredLanguages.firstObject componentsSeparatedByString:@"-"].firstObject;
    }
    return catalog()[@"strings"][chosen ?: @"en"] ? chosen : @"en";
}

UIColor* gold() { return tone(@"GOLD"); }
UIColor* panelColor() { return tone(@"PANEL"); }

NSString* const layoutKeys[] = {@"touch_game", @"touch_inventory", @"touch_menus"};
NSString* const layoutLabels[] = {@"touch_layout_game", @"touch_layout_inventory", @"touch_layout_menus"};

bool stick(int code) { return code == movementStick || code == pointerStick; }
bool modifier(int code) { return code >= 16 && code <= 18; }

NSDictionary* control(int action, double x, double y) {
    return @{@"action": @(action), @"second": @0, @"x": @(x), @"y": @(y),
             @"size": stick(action) ? @96 : @52, @"opacity": @82};
}

NSArray<NSDictionary*>* defaults() {
    return catalog()[@"touch_layout"] ?: @[];
}

double inventoryPosition(int action) {
    switch (action) {
    case 27: return .19;
    case 258: return .39;
    case 257: return .59;
    case 256: return .79;
    case pointerStick: return .74;
    default: return 0;
    }
}

bool menuAction(int action) {
    return action == pointerStick || (action >= 256 && action <= 260) || action == 27 ||
           action == 13 || action == 9 || action == 8 || (action >= 33 && action <= 40);
}

NSArray<NSDictionary*>* layout(int mode) {
    NSArray* saved = [preferences() arrayForKey:layoutKeys[mode]];
    if (saved) return saved;
    if (!mode) return defaults();
    NSMutableArray* inherited = [NSMutableArray array];
    NSMutableSet* included = [NSMutableSet set];
    for (NSDictionary* button in layout(0)) {
        int action = [button[@"action"] intValue];
        if (mode == 2) {
            if (![button[@"second"] intValue] && menuAction(action)) [inherited addObject:button];
            continue;
        }
        double y = inventoryPosition(action);
        if (!y || [included containsObject:@(action)]) continue;
        [included addObject:@(action)];
        NSMutableDictionary* adjusted = button.mutableCopy;
        adjusted[@"x"] = stick(action) ? @0.22 : @0.08;
        adjusted[@"y"] = @(y);
        if (!stick(action)) adjusted[@"size"] = @(std::min(52, [button[@"size"] intValue]));
        [inherited addObject:adjusted];
    }
    return inherited;
}

NSDictionary<NSNumber*, NSArray<NSString*>*>* actionLabels() {
    return @{@261: @[@"✥", @"touch_move_stick"], @262: @[@"↖", @"touch_cursor_stick"],
             @263: @[@"✦", @"touch_auto_ability"], @264: @[@"⚔", @"touch_target_attack"],
             @256: @[@"LMB", @"pad_left_click"], @257: @[@"RMB", @"pad_right_click"],
             @258: @[@"MMB", @"touch_middle_click"], @259: @[@"↑ +", @"zoom_in"], @260: @[@"↓ −", @"zoom_out"],
             @32: @[@"Space", @"pad_heal"], @27: @[@"Esc", @"pad_back"], @13: @[@"Enter", @"touch_confirm"],
             @9: @[@"Tab", @"pad_overview"], @73: @[@"I", @"pad_inventory"], @77: @[@"M", @"touch_world_map"],
             @82: @[@"R", @"pad_concentration"], @69: @[@"E", @"pad_antidote"], @66: @[@"B", @"pad_hirelings"],
             @65: @[@"A", @"pad_collect"], @17: @[@"Ctrl", @"pad_still"], @18: @[@"Alt", @"pad_show_items"],
             @16: @[@"Shift"], @37: @[@"←"], @38: @[@"↑"], @39: @[@"→"], @40: @[@"↓"],
             @8: @[@"Backspace"], @19: @[@"Pause"], @33: @[@"Page Up"], @34: @[@"Page Down"],
             @35: @[@"End"], @36: @[@"Home"], @45: @[@"Insert"], @46: @[@"Delete"],
             @106: @[@"Num *"], @107: @[@"Num +"], @109: @[@"Num −"], @110: @[@"Num ."], @111: @[@"Num /"],
             @186: @[@";"], @187: @[@"="], @188: @[@","], @189: @[@"-"], @190: @[@"."], @191: @[@"/"],
             @192: @[@"`"], @219: @[@"["], @220: @[@"\\"], @221: @[@"]"], @222: @[@"'"]};
}

NSArray<NSNumber*>* actions() {
    NSMutableOrderedSet* values = [NSMutableOrderedSet orderedSetWithArray:
        @[@261, @262, @263, @264, @256, @257, @258, @259, @260, @32, @27, @13, @9, @73, @77, @82,
          @69, @66, @65, @17, @18, @16, @37, @38, @39, @40, @8, @19, @33, @34, @35, @36, @45, @46]];
    for (int digit = 1; digit <= 10; digit++) [values addObject:@('0' + digit % 10)];
    for (int letter = 'A'; letter <= 'Z'; letter++) [values addObject:@(letter)];
    for (int i = 112; i < 124; i++) [values addObject:@(i)];
    for (int i = 96; i < 106; i++) [values addObject:@(i)];
    [values addObjectsFromArray:@[@106, @107, @109, @110, @111, @186, @187, @188, @189, @190,
                                  @191, @192, @219, @220, @221, @222]];
    return values.array;
}

NSString* actionName(int code, bool full) {
    NSArray<NSString*>* entry = actionLabels()[@(code)];
    if (entry.count) {
        if (!full || entry.count < 2) return entry.firstObject;
        if (stick(code)) return sacred_ios_text(entry[1]);
        return [NSString stringWithFormat:@"%@ · %@", entry[0], sacred_ios_text(entry[1])];
    }
    if (code >= 112 && code < 124) return [NSString stringWithFormat:@"F%d", code - 111];
    if (code >= 96 && code < 106) return [NSString stringWithFormat:@"Num %d", code - 96];
    return [NSString stringWithFormat:@"%C", unichar(code)];
}

int encodedControl(NSDictionary* item) {
    int action = [item[@"action"] intValue], second = [item[@"second"] intValue];
    if (second && modifier(second) && !modifier(action)) std::swap(action, second);
    return action | (second << sacred::android_control_bits);
}
}

NSString* sacred_ios_text(NSString* key) {
    NSDictionary* all = catalog()[@"strings"];
    return all[language()][key] ?: all[@"en"][key] ?: key;
}

@interface SacredMobileButton : UIControl
@property(nonatomic, copy) NSDictionary* settings;
@property(nonatomic) BOOL editing;
@property(nonatomic) BOOL selectedForEditing;
@property(nonatomic) BOOL active;
@property(nonatomic) CGPoint stickPosition;
- (void)resetInput;
@end

@implementation SacredMobileButton
- (void)setSettings:(NSDictionary*)settings {
    [self resetInput];
    _settings = settings.copy;
    int code = [settings[@"action"] intValue], second = [settings[@"second"] intValue];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = second ? [NSString stringWithFormat:@"%@ + %@", actionName(code, true), actionName(second, true)]
                                      : actionName(code, true);
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    [self setNeedsDisplay];
}

- (void)setSelectedForEditing:(BOOL)selected {
    _selectedForEditing = selected;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)area {
    (void)area;
    CGContextRef context = UIGraphicsGetCurrentContext();
    const CGFloat opacity = std::clamp([self.settings[@"opacity"] doubleValue] / 100.0, 0.0, 1.0);
    CGContextSaveGState(context);
    CGContextSetAlpha(context, self.editing ? std::max(.25, opacity) : opacity);
    CGContextBeginTransparencyLayer(context, nullptr);
    [self drawControl];
    CGContextEndTransparencyLayer(context);
    CGContextRestoreGState(context);
}

- (void)drawControl {
    CGRect ring = CGRectInset(self.bounds, 2, 2);
    UIBezierPath* bezel = [UIBezierPath bezierPathWithOvalInRect:ring];
    [(self.active || self.selectedForEditing ? [gold() colorWithAlphaComponent:.33] : [panelColor() colorWithAlphaComponent:.84]) setFill];
    [bezel fill];
    [gold() setStroke];
    bezel.lineWidth = self.selectedForEditing ? 3 : 1.5;
    [bezel stroke];
    int code = [self.settings[@"action"] intValue], second = [self.settings[@"second"] intValue];
    if (stick(code)) {
        CGFloat side = self.bounds.size.width;
        CGPoint center = CGPointMake(side * .5 + self.stickPosition.x * side * .31,
                                     side * .5 + self.stickPosition.y * side * .31);
        UIBezierPath* knob = [UIBezierPath bezierPathWithArcCenter:center radius:side * .19 startAngle:0
                                                        endAngle:2 * M_PI clockwise:YES];
        [[gold() colorWithAlphaComponent:.76] setFill];
        [knob fill];
        return;
    }
    NSString* text = second ? [NSString stringWithFormat:@"%@+%@", actionName(code, false), actionName(second, false)]
                             : actionName(code, false);
    CGFloat size = self.bounds.size.width * (text.length > 4 ? .17 : .31);
    NSDictionary* attributes = @{
        NSForegroundColorAttributeName: gold(), NSFontAttributeName: [UIFont boldSystemFontOfSize:size]
    };
    CGSize dimensions = [text sizeWithAttributes:attributes];
    [text drawAtPoint:CGPointMake((self.bounds.size.width - dimensions.width) * .5,
                                  (self.bounds.size.height - dimensions.height) * .5) withAttributes:attributes];
}

- (void)moveStick:(UITouch*)touch {
    CGPoint p = [touch locationInView:self];
    CGFloat center = self.bounds.size.width * .5, radius = self.bounds.size.width * (15.0 / 48.0);
    if (radius <= 0) return;
    const double x = (p.x - center) / radius, y = (p.y - center) / radius;
    const double divisor = std::max(1.0, std::hypot(x, y));
    self.stickPosition = CGPointMake(x / divisor, y / divisor);
    sacred::send_touch_stick([self.settings[@"action"] intValue] == movementStick ? 0 : 1,
                            self.stickPosition.x, self.stickPosition.y, true);
    [self setNeedsDisplay];
}

- (BOOL)beginTrackingWithTouch:(UITouch*)touch withEvent:(UIEvent*)event {
    (void)event;
    if (self.editing) return YES;
    int code = [self.settings[@"action"] intValue];
    self.active = stick(code) || sacred::send_touch_control(encodedControl(self.settings), int(sacred::AndroidControlPhase::Press));
    if (stick(code)) [self moveStick:touch];
    else if (self.active && [preferences() boolForKey:@"haptic_controls"]) {
        UIImpactFeedbackGenerator* feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback impactOccurred];
    }
    [self setNeedsDisplay];
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch*)touch withEvent:(UIEvent*)event {
    (void)event;
    if (self.active && stick([self.settings[@"action"] intValue])) [self moveStick:touch];
    return YES;
}

- (void)endInput:(sacred::AndroidControlPhase)phase {
    if (!self.active) return;
    int code = [self.settings[@"action"] intValue];
    if (stick(code)) sacred::send_touch_stick(code == movementStick ? 0 : 1, 0, 0, false);
    else sacred::send_touch_control(encodedControl(self.settings), int(phase));
    self.active = NO;
    self.stickPosition = CGPointZero;
    [self setNeedsDisplay];
}

- (void)endTrackingWithTouch:(UITouch*)touch withEvent:(UIEvent*)event {
    (void)touch;
    (void)event;
    [self endInput:sacred::AndroidControlPhase::Release];
}

- (void)cancelTrackingWithEvent:(UIEvent*)event {
    (void)event;
    [self resetInput];
}
- (void)resetInput { [self endInput:sacred::AndroidControlPhase::Cancel]; }
@end

@interface SacredTouchCanvas : UIView
@property(nonatomic) int mode;
@property(nonatomic) BOOL editing;
@property(nonatomic, copy) void (^selected)(NSUInteger);
@property(nonatomic, copy) void (^positioned)(NSUInteger, double, double);
@property(nonatomic) NSUInteger highlighted;
- (void)loadMode:(int)mode;
- (void)startWatchingGame;
- (void)cancelGameTouches;
@end

static void showGameSettings(SacredTouchCanvas* canvas);

@implementation SacredTouchCanvas {
    NSTimer* timer_;
    UIButton* talk_;
    UIButton* invitation_;
    UIButton* settings_;
}
- (void)loadMode:(int)mode {
    self.mode = mode;
    for (UIView* view in self.subviews.copy) {
        if (![view isKindOfClass:SacredMobileButton.class]) continue;
        SacredMobileButton* old = (SacredMobileButton*)view;
        [old resetInput];
        [old removeFromSuperview];
    }
    NSUInteger index = 0;
    for (NSDictionary* item in layout(mode)) {
        SacredMobileButton* button = [[SacredMobileButton alloc] init];
        button.settings = item;
        button.tag = index++;
        button.editing = self.editing;
        if (self.editing) {
            [button addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
            [button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
        }
        button.selectedForEditing = self.editing && NSUInteger(button.tag) == self.highlighted;
        [self addSubview:button];
    }
    if (talk_) [self bringSubviewToFront:talk_];
    if (invitation_) [self bringSubviewToFront:invitation_];
    if (settings_) {
        settings_.hidden = mode == 2;
        [self bringSubviewToFront:settings_];
    }
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    for (UIView* view in self.subviews) {
        if (![view isKindOfClass:SacredMobileButton.class]) continue;
        SacredMobileButton* button = (SacredMobileButton*)view;
        const CGFloat size = std::min([button.settings[@"size"] doubleValue],
                                      std::min(self.bounds.size.width, self.bounds.size.height));
        if (size <= 0) continue;
        CGFloat x = std::clamp([button.settings[@"x"] doubleValue] * self.bounds.size.width,
                               size * .5, self.bounds.size.width - size * .5);
        CGFloat y = std::clamp([button.settings[@"y"] doubleValue] * self.bounds.size.height,
                               size * .5, self.bounds.size.height - size * .5);
        button.bounds = CGRectMake(0, 0, size, size);
        button.center = CGPointMake(x, y);
    }
    const CGFloat center = CGRectGetMidX(self.bounds), top = self.safeAreaInsets.top + 6;
    if (settings_) settings_.frame = CGRectMake(center - 24, top, 48, 48);
    if (talk_) talk_.frame = CGRectMake(center - 128, top + 3, 96, 42);
    if (invitation_) {
        invitation_.frame = CGRectMake(center + 32, top + 2, 44, 44);
    }
}
- (UIView*)hitTest:(CGPoint)point withEvent:(UIEvent*)event {
    UIView* hit = [super hitTest:point withEvent:event];
    return hit == self && !self.editing ? nil : hit;
}
- (void)choose:(SacredMobileButton*)button {
    self.highlighted = NSUInteger(button.tag);
    for (SacredMobileButton* sibling in self.subviews) sibling.selectedForEditing = sibling == button;
    if (self.selected) self.selected(self.highlighted);
}
- (void)drag:(UIPanGestureRecognizer*)gesture {
    SacredMobileButton* button = (SacredMobileButton*)gesture.view;
    if (gesture.state == UIGestureRecognizerStateBegan) [self choose:button];
    if (gesture.state != UIGestureRecognizerStateChanged && gesture.state != UIGestureRecognizerStateEnded) return;
    CGPoint delta = [gesture translationInView:self];
    [gesture setTranslation:CGPointZero inView:self];
    CGFloat radius = button.bounds.size.width * .5;
    if (self.bounds.size.width <= 2 * radius || self.bounds.size.height <= 2 * radius) return;
    double x = std::clamp(button.center.x + delta.x, radius, self.bounds.size.width - radius);
    double y = std::clamp(button.center.y + delta.y, radius, self.bounds.size.height - radius);
    button.center = CGPointMake(x, y);
    if (gesture.state == UIGestureRecognizerStateEnded && self.positioned) {
        self.positioned(NSUInteger(button.tag), x / self.bounds.size.width, y / self.bounds.size.height);
    }
}
- (void)startWatchingGame {
    UIButtonConfiguration* settingsStyle = UIButtonConfiguration.filledButtonConfiguration;
    settingsStyle.image = [UIImage systemImageNamed:@"gearshape"];
    settingsStyle.baseForegroundColor = gold();
    settingsStyle.baseBackgroundColor = panelColor();
    settingsStyle.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    settings_ = [UIButton buttonWithConfiguration:settingsStyle primaryAction:nil];
    settings_.accessibilityLabel = sacred_ios_text(@"in_game_settings");
    settings_.accessibilityIdentifier = @"sacred.game.settings";
    settings_.hidden = self.mode == 2;
    [settings_ addTarget:self action:@selector(openGameSettings) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:settings_];
    [self setNeedsLayout];

    if (sacred_ios_voice_enabled() && sacred_ios_voice_mode() == VoiceMode::PushToTalk) {
        UIButtonConfiguration* appearance = UIButtonConfiguration.filledButtonConfiguration;
        appearance.title = sacred_ios_text(@"talk");
        appearance.baseForegroundColor = UIColor.blackColor;
        appearance.baseBackgroundColor = gold();
        talk_ = [UIButton buttonWithConfiguration:appearance primaryAction:nil];
        talk_.accessibilityHint = sacred_ios_text(@"hold_to_talk");
        talk_.hidden = YES;
        [talk_ addTarget:self action:@selector(talkPress) forControlEvents:UIControlEventTouchDown];
        [talk_ addTarget:self action:@selector(talkRelease) forControlEvents:
            UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [self addSubview:talk_];
        [self setNeedsLayout];
    }
    if (sacred_ios_host_requested()) {
        UIButtonConfiguration* appearance = UIButtonConfiguration.filledButtonConfiguration;
        appearance.image = [UIImage systemImageNamed:@"person.badge.plus"];
        appearance.baseForegroundColor = color(0x291d0b);
        appearance.baseBackgroundColor = gold();
        invitation_ = [UIButton buttonWithConfiguration:appearance primaryAction:nil];
        invitation_.accessibilityLabel = sacred_ios_text(@"invite_label");
        invitation_.hidden = YES;
        [invitation_ addTarget:self action:@selector(showInvitation) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:invitation_];
        [self setNeedsLayout];
    }
    __weak SacredTouchCanvas* weakCanvas = self;
    timer_ = [NSTimer timerWithTimeInterval:.12 repeats:YES block:^(NSTimer* timer) {
        SacredTouchCanvas* canvas = weakCanvas;
        if (!canvas || !canvas.superview) { [timer invalidate]; return; }
        const int mode = std::clamp(sacred::current_mobile_ui_mode(), 0, 2);
        if (mode != canvas.mode) [canvas loadMode:mode];
        if (canvas->talk_) {
            const bool available = sacred_ios_voice_ready();
            if (!available) sacred_ios_voice_pressed(false);
            canvas->talk_.hidden = !available;
        }
        if (canvas->invitation_) canvas->invitation_.hidden = !sacred_ios_host_port();
    }];
    [NSRunLoop.mainRunLoop addTimer:timer_ forMode:NSRunLoopCommonModes];
}
- (void)talkPress { sacred_ios_voice_pressed(true); }
- (void)talkRelease { sacred_ios_voice_pressed(false); }
- (void)showInvitation { sacred_ios_show_invitation(self.window.rootViewController); }
- (void)openGameSettings { showGameSettings(self); }
- (void)showGameSettings:(UIScreenEdgePanGestureRecognizer*)gesture {
    if (gesture.state == UIGestureRecognizerStateRecognized) [self openGameSettings];
}
- (void)cancelGameTouches {
    for (UIView* view in self.subviews) {
        if ([view isKindOfClass:SacredMobileButton.class]) [(SacredMobileButton*)view resetInput];
    }
    if (talk_) sacred_ios_voice_pressed(false);
}
- (void)willMoveToSuperview:(UIView*)newSuperview {
    if (!newSuperview) {
        [timer_ invalidate];
        [self cancelGameTouches];
    }
    [super willMoveToSuperview:newSuperview];
}
@end

void sacred_ios_attach_controls(SDL_Window* window) {
    SDL_SysWMinfo info{};
    SDL_VERSION(&info.version);
    if (!SDL_GetWindowWMInfo(window, &info) || info.subsystem != SDL_SYSWM_UIKIT) return;
    UIView* parent = info.info.uikit.window.rootViewController.view;
    if (!parent || objc_getAssociatedObject(parent, attachedControls)) return;
    SacredTouchCanvas* overlay = [[SacredTouchCanvas alloc] initWithFrame:parent.bounds];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    overlay.highlighted = NSNotFound;
    [overlay loadMode:2];
    [parent addSubview:overlay];
    UIScreenEdgePanGestureRecognizer* back = [[UIScreenEdgePanGestureRecognizer alloc]
        initWithTarget:overlay action:@selector(showGameSettings:)];
    back.edges = UIRectEdgeLeft;
    [parent addGestureRecognizer:back];
    [overlay startWatchingGame];
    objc_setAssociatedObject(parent, attachedControls, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

namespace {
UIButton* choiceButton(NSString* title, NSArray<UIAction*>* choices, ButtonStyle style = ButtonStyle::Normal) {
    UIButton* button = action(title, nil, nil, style);
    button.menu = [UIMenu menuWithTitle:title children:choices];
    button.showsMenuAsPrimaryAction = YES;
    return button;
}

void clearStack(UIStackView* stack) {
    for (UIView* view in stack.arrangedSubviews.copy) {
        [stack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
}

UIButton* taskButton(NSString* title, void (^callback)()) {
    return action(title, nil, callback);
}

void addMeter(UIStackView* stack, NSString* name, int min, int max, int selected, void (^changed)(int),
              int step = 1, NSString* display = @"%d") {
    UILabel* amount = note([NSString stringWithFormat:display, selected], 15);
    amount.textColor = gold();
    [amount setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [amount setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView* values = [[UIStackView alloc] initWithArrangedSubviews:@[caption(name), amount]];
    values.alignment = UIStackViewAlignmentCenter;
    values.spacing = 8;
    UISlider* slider = [[UISlider alloc] init];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.value = selected;
    slider.accessibilityLabel = name;
    slider.minimumTrackTintColor = gold();
    slider.maximumTrackTintColor = tone(@"LINE");
    slider.thumbTintColor = gold();
    [slider.heightAnchor constraintGreaterThanOrEqualToConstant:34].active = YES;
    __weak UISlider* weakSlider = slider;
    [slider addAction:[UIAction actionWithHandler:^(__unused UIAction* action) {
        const int value = int(std::lround(weakSlider.value / step)) * step;
        amount.text = [NSString stringWithFormat:display, value];
        weakSlider.accessibilityValue = amount.text;
        changed(value);
    }] forControlEvents:UIControlEventValueChanged];
    slider.accessibilityValue = amount.text;
    [stack addArrangedSubview:values];
    [stack addArrangedSubview:slider];
}

void addSwitch(UIStackView* stack, NSString* name, BOOL enabled, void (^changed)(UISwitch*)) {
    UIStackView* row = [[UIStackView alloc] init];
    row.spacing = 8;
    row.alignment = UIStackViewAlignmentCenter;
    [row addArrangedSubview:caption(name)];
    UISwitch* toggle = [[UISwitch alloc] init];
    toggle.on = enabled;
    toggle.onTintColor = tone(@"LINE");
    toggle.thumbTintColor = enabled ? gold() : tone(@"MUTED");
    toggle.accessibilityLabel = name;
    __weak UISwitch* weakToggle = toggle;
    [toggle addAction:[UIAction actionWithHandler:^(__unused UIAction* action) {
        changed(weakToggle);
        weakToggle.thumbTintColor = weakToggle.on ? gold() : tone(@"MUTED");
    }] forControlEvents:UIControlEventValueChanged];
    [row addArrangedSubview:toggle];
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    [stack addArrangedSubview:row];
}

void addToggle(UIStackView* stack, NSString* name, NSString* key, BOOL defaultValue) {
    addSwitch(stack, name, [preferences() objectForKey:key] ? [preferences() boolForKey:key] : defaultValue,
              ^(UISwitch* toggle) { [preferences() setBool:toggle.on forKey:key]; });
}
}

@interface SacredControlEditor : UIViewController
@property(nonatomic, strong) SacredTouchCanvas* canvas;
@property(nonatomic, strong) UIStackView* controls;
@property(nonatomic, strong) UIScrollView* editorPanel;
@property(nonatomic, strong) UIStackView* editorToolbar;
@property(nonatomic) int mode;
@property(nonatomic) NSUInteger selection;
@property(nonatomic, copy) void (^finished)(void);
- (void)reloadLayout;
- (void)update:(NSUInteger)index fields:(NSDictionary*)fields;
- (void)showSecondAction;
- (void)refreshEditor;
@end

@implementation SacredControlEditor
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeRight; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = color(0x11151c);
    self.selection = layout(0).count ? 0 : NSNotFound;
    self.canvas = [[SacredTouchCanvas alloc] init];
    self.canvas.editing = YES;
    self.canvas.translatesAutoresizingMaskIntoConstraints = NO;
    UIScrollView* panel = [[UIScrollView alloc] init];
    panel.backgroundColor = color(0x232936);
    panel.layer.cornerRadius = 14;
    panel.translatesAutoresizingMaskIntoConstraints = NO;
    self.editorPanel = panel;
    self.controls = scrollContent(panel, 12, 700);
    self.editorToolbar = [[UIStackView alloc] init];
    self.editorToolbar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.canvas];
    [self.view addSubview:panel];
    [self.view addSubview:self.editorToolbar];
    UILayoutGuide* safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.canvas.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.canvas.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.canvas.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [self.canvas.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.editorToolbar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [self.editorToolbar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [self.editorToolbar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:4],
        [panel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [panel.topAnchor constraintEqualToAnchor:self.editorToolbar.bottomAnchor constant:4],
        [panel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
        [panel.widthAnchor constraintEqualToConstant:260]
    ]];
    __weak SacredControlEditor* weakEditor = self;
    [self refreshToolbar];
    self.canvas.selected = ^(NSUInteger index) {
        weakEditor.selection = index;
        [weakEditor refreshEditor];
    };
    self.canvas.positioned = ^(NSUInteger index, double x, double y) {
        [weakEditor update:index fields:@{@"x": @(x), @"y": @(y)}];
    };
    [self reloadLayout];
}

- (void)refreshToolbar {
    clearStack(self.editorToolbar);
    __weak SacredControlEditor* editor = self;
    [self.editorToolbar addArrangedSubview:taskButton(sacred_ios_text(self.editorPanel.hidden ? @"show_settings" : @"hide_settings"), ^{
        editor.editorPanel.hidden = !editor.editorPanel.hidden;
        [editor refreshToolbar];
    })];
    [self.editorToolbar addArrangedSubview:[[UIView alloc] init]];
    [self.editorToolbar addArrangedSubview:taskButton(sacred_ios_text(@"done"), ^{
        [editor dismissViewControllerAnimated:YES completion:editor.finished];
    })];
}

- (void)reloadLayout {
    self.canvas.highlighted = self.selection;
    [self.canvas loadMode:self.mode];
    [self refreshEditor];
}

- (void)update:(NSUInteger)index fields:(NSDictionary*)fields {
    NSMutableArray* buttons = [layout(self.mode) mutableCopy];
    if (index >= buttons.count) return;
    NSMutableDictionary* item = [buttons[index] mutableCopy];
    [item addEntriesFromDictionary:fields];
    buttons[index] = item;
    [preferences() setObject:buttons forKey:layoutKeys[self.mode]];
}

- (void)addAction:(int)action combo:(BOOL)combo {
    NSMutableArray* buttons = [layout(self.mode) mutableCopy];
    if (buttons.count >= maxControls) return;
    if (stick(action)) {
        for (NSDictionary* item in buttons) if ([item[@"action"] intValue] == action) return;
    }
    double x = action == movementStick ? .22 : action == pointerStick ? .78 : .8;
    double y = stick(action) ? .73 : .19;
    if (!stick(action)) {
        for (NSUInteger i = 0; i < maxControls; i++) {
            BOOL freeSpot = YES;
            for (NSDictionary* existing in buttons) {
                if (std::abs([existing[@"x"] doubleValue] - x) < .09 && std::abs([existing[@"y"] doubleValue] - y) < .13) {
                    freeSpot = NO;
                    break;
                }
            }
            if (freeSpot) break;
            y += .15;
            if (y > .9) { y = .19; x -= .11; }
        }
    }
    [buttons addObject:control(action, x, y)];
    self.selection = buttons.count - 1;
    [preferences() setObject:buttons forKey:layoutKeys[self.mode]];
    [self reloadLayout];
    if (combo) [self showSecondAction];
}

- (NSArray<UIAction*>*)options:(BOOL)combination excluding:(int)excluded handler:(void (^)(int))handler {
    NSMutableArray* result = [NSMutableArray array];
    for (NSNumber* number in actions()) {
        const int code = number.intValue;
        if (code == excluded || (combination && code > sacred::android_middle_click)) continue;
        [result addObject:[UIAction actionWithTitle:actionName(code, true) image:nil identifier:nil
                                              handler:^(__unused UIAction* action) { handler(code); }]];
    }
    return result;
}

- (void)showSecondAction {
    NSArray* buttons = layout(self.mode);
    if (self.selection >= buttons.count) return;
    const int first = [buttons[self.selection][@"action"] intValue];
    if (first > sacred::android_middle_click) return;
    UIAlertController* picker = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"touch_second_action")
                                                                     message:nil preferredStyle:UIAlertControllerStyleAlert];
    __weak SacredControlEditor* editor = self;
    for (NSNumber* item in @[@17, @18, @16, @256, @257, @258]) {
        if (item.intValue == first) continue;
        [picker addAction:[UIAlertAction actionWithTitle:actionName(item.intValue, true) style:UIAlertActionStyleDefault
                                                  handler:^(__unused UIAlertAction* confirm) {
            [editor update:editor.selection fields:@{@"second": item}];
            [editor reloadLayout];
        }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)refreshEditor {
    clearStack(self.controls);
    __weak SacredControlEditor* editor = self;
    NSArray* buttons = layout(self.mode);
    NSString* selectionName = sacred_ios_text(@"touch_controls");
    if (self.selection < buttons.count) {
        NSDictionary* selected = buttons[self.selection];
        selectionName = actionName([selected[@"action"] intValue], true);
        const int second = [selected[@"second"] intValue];
        if (second) selectionName = [selectionName stringByAppendingFormat:@" + %@", actionName(second, false)];
    }
    [self.controls addArrangedSubview:caption(selectionName)];
    [self.controls addArrangedSubview:note(sacred_ios_text(@"control_editor_instruction"))];
    NSMutableArray* layouts = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        [layouts addObject:[UIAction actionWithTitle:sacred_ios_text(layoutLabels[i]) image:nil identifier:nil
                                               handler:^(__unused UIAction* action) {
            editor.mode = i;
            editor.selection = layout(i).count ? 0 : NSNotFound;
            [editor reloadLayout];
        }]];
    }
    [self.controls addArrangedSubview:choiceButton(sacred_ios_text(layoutLabels[self.mode]), layouts)];
    [self.controls addArrangedSubview:choiceButton(sacred_ios_text(@"touch_add"),
        [self options:NO excluding:0 handler:^(int code) { [editor addAction:code combo:NO]; }])];
    [self.controls addArrangedSubview:choiceButton(sacred_ios_text(@"touch_add_combination"),
        [self options:YES excluding:0 handler:^(int code) { [editor addAction:code combo:YES]; }])];
    if (self.selection < buttons.count) {
        NSDictionary* item = buttons[self.selection];
        const int first = [item[@"action"] intValue];
        const int second = [item[@"second"] intValue];
        [self.controls addArrangedSubview:choiceButton(sacred_ios_text(@"touch_assign"),
            [self options:NO excluding:0 handler:^(int code) {
                [editor update:editor.selection fields:@{@"action": @(code), @"second":
                    code <= sacred::android_middle_click && code != second ? @(second) : @0,
                    @"size": stick(code) ? @96 : @52}];
                [editor reloadLayout];
            }])];
        if (first <= sacred::android_middle_click) {
            NSMutableArray* secondary = [[self options:YES excluding:first handler:^(int code) {
                [editor update:editor.selection fields:@{@"second": @(code)}];
                [editor reloadLayout];
            }] mutableCopy];
            [secondary insertObject:[UIAction actionWithTitle:sacred_ios_text(@"pad_none") image:nil identifier:nil
                                                       handler:^(__unused UIAction* sender) {
                [editor update:editor.selection fields:@{@"second": @0}];
                [editor reloadLayout];
            }] atIndex:0];
            NSString* caption = second ? actionName(second, true) : sacred_ios_text(@"touch_second_action");
            [self.controls addArrangedSubview:choiceButton(caption, secondary)];
        }
        addMeter(self.controls, sacred_ios_text(@"control_size"), 42, 110, [item[@"size"] intValue], ^(int value) {
            [editor update:editor.selection fields:@{@"size": @(value)}];
            [editor.canvas loadMode:editor.mode];
        }, 1, sacred_ios_text(@"control_size_value"));
        addMeter(self.controls, sacred_ios_text(@"control_opacity"), 0, 100, [item[@"opacity"] intValue], ^(int value) {
            [editor update:editor.selection fields:@{@"opacity": @(value)}];
            [editor.canvas loadMode:editor.mode];
        }, 1, sacred_ios_text(@"percent_value"));
        [self.controls addArrangedSubview:taskButton(sacred_ios_text(@"touch_remove"), ^{
            NSMutableArray* remaining = [layout(editor.mode) mutableCopy];
            if (editor.selection >= remaining.count) return;
            [remaining removeObjectAtIndex:editor.selection];
            [preferences() setObject:remaining forKey:layoutKeys[editor.mode]];
            editor.selection = remaining.count ? 0 : NSNotFound;
            [editor reloadLayout];
        })];
    }
    addToggle(self.controls, sacred_ios_text(@"touch_cursor_only"), @"cursor_only", NO);
    [self.controls addArrangedSubview:taskButton(sacred_ios_text(@"reset"), ^{
        UIAlertController* confirm = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"touch_reset_layout")
                                                                         message:nil preferredStyle:UIAlertControllerStyleAlert];
        [confirm addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
        [confirm addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"reset") style:UIAlertActionStyleDefault
                                                   handler:^(__unused UIAlertAction* sender) {
            [preferences() removeObjectForKey:layoutKeys[editor.mode]];
            editor.selection = layout(editor.mode).count ? 0 : NSNotFound;
            [editor reloadLayout];
        }]];
        [editor presentViewController:confirm animated:YES completion:nil];
    })];
}
@end

namespace {
NSString* intLabel(NSNumber* number, NSString* format) {
    return [NSString stringWithFormat:format, number.intValue];
}

NSInteger storedInt(NSString* key, NSInteger fallback) {
    return [preferences() objectForKey:key] ? [preferences() integerForKey:key] : fallback;
}

void addChoice(UIStackView* stack, NSString* labelKey, NSString* storage, NSArray<NSNumber*>* values,
               NSArray<NSString*>* labels, void (^refresh)()) {
    if (!values.count || values.count != labels.count) return;
    NSInteger saved = storedInt(storage, values[0].integerValue);
    NSMutableArray* actions = [NSMutableArray arrayWithCapacity:values.count];
    for (NSUInteger i = 0; i < values.count; i++) {
        UIAction* option = [UIAction actionWithTitle:labels[i] image:nil identifier:nil handler:^(__unused UIAction* sender) {
            [preferences() setObject:values[i] forKey:storage];
            refresh();
        }];
        option.state = saved == values[i].integerValue ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:option];
    }
    NSUInteger index = [values indexOfObject:@(saved)];
    [stack addArrangedSubview:caption(sacred_ios_text(labelKey))];
    UIButton* button = choiceButton(labels[index == NSNotFound ? 0 : index], actions, ButtonStyle::Dropdown);
    button.accessibilityIdentifier = [@"sacred.option." stringByAppendingString:storage];
    button.accessibilityLabel = sacred_ios_text(labelKey);
    button.accessibilityValue = labels[index == NSNotFound ? 0 : index];
    [stack addArrangedSubview:button];
}

void addRadios(UIStackView* stack, NSArray<NSString*>* names, NSUInteger selected, void (^change)(NSUInteger)) {
    UIStackView* group = [[UIStackView alloc] init];
    group.axis = UILayoutConstraintAxisVertical;
    for (NSUInteger i = 0; i < names.count; i++) {
        const bool active = i == selected;
        UIButton* option = action(names[i], active ? @"RADIO_ON" : @"RADIO_OFF", ^{ change(i); }, ButtonStyle::Radio);
        if (active) option.accessibilityTraits |= UIAccessibilityTraitSelected;
        [group addArrangedSubview:option];
    }
    [stack addArrangedSubview:group];
}

NSArray<NSString*>* textKeys(NSArray<NSString*>* keys) {
    NSMutableArray* values = [NSMutableArray arrayWithCapacity:keys.count];
    for (NSString* key in keys) [values addObject:sacred_ios_text(key)];
    return values;
}

NSDictionary* padButtons() {
    return @{@"A": @"A / ✕", @"B": @"B / ○", @"X": @"X / □", @"Y": @"Y / △",
             @"LB": @"LB / L1", @"RB": @"RB / R1", @"LT": @"LT / L2", @"RT": @"RT / R2",
             @"L3": @"LS / L3", @"R3": @"RS / R3", @"BACK": @"View / Create", @"START": @"Menu / Options",
             @"UP": @"D-pad ↑", @"DOWN": @"D-pad ↓", @"LEFT": @"D-pad ←", @"RIGHT": @"D-pad →"};
}

NSArray<NSString*>* padButtonOrder() {
    return @[@"A", @"B", @"X", @"Y", @"LB", @"RB", @"LT", @"RT", @"L3", @"R3", @"BACK", @"START",
             @"UP", @"DOWN", @"LEFT", @"RIGHT"];
}

NSString* padLabel(NSDictionary* action) {
    NSString* format = sacred_ios_text(action[@"label"]);
    NSNumber* slot = action[@"slot"];
    return slot.intValue ? intLabel(slot, format) : format;
}

NSURL* storageRoot() {
    char* path = SDL_GetPrefPath("Sacred Native", "Sacred Gold");
    if (!path) return nil;
    NSURL* root = [NSURL fileURLWithPath:@(path) isDirectory:YES];
    SDL_free(path);
    return root;
}

NSString* configuredValue(NSString* text, NSString* name, NSString* defaultValue) {
    NSRegularExpression* expression = [NSRegularExpression
        regularExpressionWithPattern:[NSString stringWithFormat:@"(?mi)^[ \\t]*%@[ \\t]*:[ \\t]*([^\\r\\n]*)", name]
                             options:0 error:nullptr];
    NSString* value = defaultValue;
    for (NSTextCheckingResult* match in [expression matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        value = [[text substringWithRange:[match rangeAtIndex:1]] stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceCharacterSet];
    }
    return value;
}

NSURL* findNamedChild(NSURL* root, NSString* name) {
    NSArray<NSURL*>* entries = [NSFileManager.defaultManager contentsOfDirectoryAtURL:root includingPropertiesForKeys:nil
                                                                             options:0 error:nullptr];
    NSURL* found = nil;
    for (NSURL* entry in entries) {
        if ([entry.lastPathComponent caseInsensitiveCompare:name] != NSOrderedSame) continue;
        if (found) return nil;
        found = entry;
    }
    return found;
}

NSArray<NSString*>* gameLanguages() { return @[@"US", @"FR", @"DE", @"IT", @"SP"]; }
NSArray<NSString*>* gameLanguageLabels() { return @[@"English", @"Français", @"Deutsch", @"Italiano", @"Español"]; }

bool languageAvailable(NSURL* root, NSString* code) {
    if (!root || ![gameLanguages() containsObject:code]) return false;
    NSURL* game = [root URLByAppendingPathComponent:@"game" isDirectory:YES];
    NSURL* scripts = findNamedChild(game, @"scripts");
    NSURL* regional = scripts ? findNamedChild(scripts, code) : nil;
    NSURL* builtin = regional ? findNamedChild(regional, @"global.res") : nil;
    NSURL* imported = [root URLByAppendingPathComponent:[NSString stringWithFormat:@"profile/translations/%@.res", code]];
    return (builtin && sacred_ios_valid_language(builtin)) || sacred_ios_valid_language(imported);
}

BOOL saveGameProfileOptions() {
    NSURL* root = storageRoot();
    if (!root) return NO;
    NSFileManager* files = NSFileManager.defaultManager;
    NSURL* profile = [root URLByAppendingPathComponent:@"profile" isDirectory:YES];
    NSURL* config = [profile URLByAppendingPathComponent:@"Settings.cfg"];
    if (![files createDirectoryAtURL:profile withIntermediateDirectories:YES attributes:nil error:nullptr]) return NO;
    NSString* original = [NSString stringWithContentsOfURL:config encoding:NSISOLatin1StringEncoding error:nullptr];
    if (!original) {
        NSURL* inherited = [root URLByAppendingPathComponent:@"game/Settings.cfg"];
        original = [NSString stringWithContentsOfURL:inherited encoding:NSISOLatin1StringEncoding error:nullptr] ?: @"";
    }
    NSMutableDictionary* changes = [NSMutableDictionary dictionary];
    NSDictionary* toggles = @{@"autosave": @"AUTOSAVE", @"show_potions": @"SHOWPOTIONS",
                              @"auto_pickup": @"AUTO_PICKUP", @"physical_controller": @"GAMEPAD"};
    for (NSString* key in toggles) {
        if ([preferences() objectForKey:key]) changes[toggles[key]] = [preferences() boolForKey:key] ? @"1" : @"0";
    }
    NSString* chosen = [preferences() stringForKey:@"game_language"];
    NSString* originalLanguage = configuredValue(original, @"NATIVE_ORIGINAL_LANGUAGE",
        configuredValue(original, @"LANGUAGE", @"US"));
    if (chosen) {
        if (!languageAvailable(root, chosen)) chosen = @"0";
        changes[@"NATIVE_ORIGINAL_LANGUAGE"] = originalLanguage;
        changes[@"NATIVE_GAME_LANGUAGE"] = chosen;
        changes[@"LANGUAGE"] = [chosen isEqualToString:@"0"] ? originalLanguage : chosen;
    }
    if (!changes.count) return YES;
    NSMutableString* text = original.mutableCopy;
    for (NSString* key in changes) {
        NSRegularExpression* expression = [NSRegularExpression
            regularExpressionWithPattern:[NSString stringWithFormat:@"(?mi)^[ \\t]*%@[ \\t]*:[^\\r\\n]*", key]
                                 options:0 error:nullptr];
        NSString* line = [NSString stringWithFormat:@"%@ : %@", key, changes[key]];
        NSUInteger replaced = [expression replaceMatchesInString:text options:0 range:NSMakeRange(0, text.length)
                                                     withTemplate:[NSRegularExpression escapedTemplateForString:line]];
        if (!replaced) [text appendFormat:@"\r\n%@\r\n", line];
    }
    return [text writeToURL:config atomically:YES encoding:NSISOLatin1StringEncoding error:nullptr];
}

bool profileValue(NSString* key, NSString* field, BOOL fallback) {
    if ([preferences() objectForKey:key]) return [preferences() boolForKey:key];
    NSURL* root = storageRoot();
    NSString* text = [NSString stringWithContentsOfURL:[root URLByAppendingPathComponent:@"profile/Settings.cfg"]
                                            encoding:NSISOLatin1StringEncoding error:nullptr];
    if (!text) text = [NSString stringWithContentsOfURL:[root URLByAppendingPathComponent:@"game/Settings.cfg"]
                                               encoding:NSISOLatin1StringEncoding error:nullptr];
    return text ? configuredValue(text, field, fallback ? @"1" : @"0").boolValue : fallback;
}

void addProfileToggle(UIStackView* group, NSString* labelKey, NSString* key, NSString* field, BOOL fallback,
                      void (^failed)()) {
    addSwitch(group, sacred_ios_text(labelKey), profileValue(key, field, fallback), ^(UISwitch* toggle) {
        id previous = [preferences() objectForKey:key];
        [preferences() setBool:toggle.on forKey:key];
        if (saveGameProfileOptions()) return;
        [preferences() setObject:previous forKey:key];
        toggle.on = profileValue(key, field, fallback);
        failed();
    });
}

UITextField* addNetworkField(UIStackView* group, NSString* key, NSString* value, UIKeyboardType keyboard) {
    [group addArrangedSubview:caption(sacred_ios_text(key))];
    UITextField* field = [[UITextField alloc] init];
    field.text = value;
    field.accessibilityLabel = sacred_ios_text(key);
    field.accessibilityIdentifier = [@"sacred.option." stringByAppendingString:key];
    field.textColor = tone(@"TEXT");
    field.tintColor = gold();
    field.borderStyle = UITextBorderStyleRoundedRect;
    field.backgroundColor = tone(@"INK");
    field.keyboardType = keyboard;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    [field.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [group addArrangedSubview:field];
    return field;
}
}

enum class ProfileImport { Heroes, Language, TexturePack };
enum class Detail { None, OnlineGuide, Bindings };

@interface SacredMobileSettings : UIViewController <UIDocumentPickerDelegate>
@property(nonatomic, strong) UIStackView* form;
@property(nonatomic) NSInteger section;
@property(nonatomic) Detail detail;
@property(nonatomic, copy) void (^replaceModule)(void);
@property(nonatomic, copy) void (^finishGameSettings)(void);
@property(nonatomic) BOOL importingProfile;
@property(nonatomic) ProfileImport importKind;
@property(nonatomic, copy) NSString* importLanguage;
@property(nonatomic, strong) NSURL* exportedBackup;
- (void)render;
- (void)chooseDriveConflict;
- (void)chooseDriveVersion:(NSDictionary*)conflict;
- (void)confirmDriveVersion:(NSDictionary*)conflict hash:(NSString*)hash;
- (void)exportDriveBackups;
@end

@implementation SacredMobileSettings
- (void)viewDidLoad {
    [super viewDidLoad];
    self.form = page(self.view);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appearanceChanged:) name:artworkChanged object:nil];
    [self render];
}

- (void)appearanceChanged:(__unused NSNotification*)notification { [self render]; }

- (void)openDetail:(Detail)detail {
    self.detail = detail;
    [self render];
    [(UIScrollView*)self.form.superview setContentOffset:CGPointZero animated:NO];
}

- (void)finishBackupExport {
    if (self.exportedBackup) {
        [NSFileManager.defaultManager removeItemAtURL:self.exportedBackup.URLByDeletingLastPathComponent error:nullptr];
        self.exportedBackup = nil;
    }
    self.importingProfile = NO;
    [self render];
}

- (void)exportDriveBackups {
    if (self.importingProfile || sacred_ios_drive_busy()) return;
    self.importingProfile = YES;
    [self render];
    NSURL* root = storageRoot();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL* archive = sacred_ios_drive_backup_zip(root);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (archive) {
                self.exportedBackup = archive;
                UIDocumentPickerViewController* picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[archive] asCopy:YES];
                picker.delegate = self;
                [self presentViewController:picker animated:YES completion:nil];
                return;
            }
            [self finishBackupExport];
            UIAlertController* notice = [UIAlertController alertControllerWithTitle:nil message:sacred_ios_text(@"drive_export_error")
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [notice addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"close") style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:notice animated:YES completion:nil];
        });
    });
}

- (void)chooseDriveConflict {
    UIAlertController* picker = [UIAlertController alertControllerWithTitle:sacred_ios_text(@"drive_resolve") message:nil
                                                             preferredStyle:UIAlertControllerStyleAlert];
    for (NSDictionary* conflict in sacred_ios_drive_conflicts()) {
        [picker addAction:[UIAlertAction actionWithTitle:conflict[@"slot"] style:UIAlertActionStyleDefault
                                                 handler:^(__unused UIAlertAction* option) { [self chooseDriveVersion:conflict]; }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)chooseDriveVersion:(NSDictionary*)conflict {
    NSString* title = [NSString stringWithFormat:[sacred_ios_text(@"drive_resolve_slot") stringByReplacingOccurrencesOfString:
        @"%1$s" withString:@"%1$@"], conflict[@"slot"]];
    UIAlertController* picker = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    NSString* local = conflict[@"local"];
    if (local.length) {
        [picker addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"drive_version_device") style:UIAlertActionStyleDefault
                                                 handler:^(__unused UIAlertAction* option) { [self confirmDriveVersion:conflict hash:local]; }]];
    }
    NSArray* versions = [conflict[@"choices"] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary* a, NSDictionary* b) {
        const NSComparisonResult order = [b[@"rev"] compare:a[@"rev"]];
        return order == NSOrderedSame ? [a[@"hash"] compare:b[@"hash"]] : order;
    }];
    for (NSDictionary* version in versions) {
        NSString* hash = version[@"hash"];
        if ([local isEqualToString:hash]) continue;
        NSString* format = [sacred_ios_text(@"drive_version_remote") stringByReplacingOccurrencesOfString:@"%2$s" withString:@"%2$@"];
        NSString* name = [NSString stringWithFormat:format, [version[@"rev"] intValue], [hash substringToIndex:8]];
        [picker addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault
                                                 handler:^(__unused UIAlertAction* option) { [self confirmDriveVersion:conflict hash:hash]; }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)confirmDriveVersion:(NSDictionary*)conflict hash:(NSString*)hash {
    UIAlertController* confirmation = [UIAlertController alertControllerWithTitle:conflict[@"slot"]
        message:sacred_ios_text(@"drive_resolve_confirm") preferredStyle:UIAlertControllerStyleAlert];
    [confirmation addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [confirmation addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"drive_resolve") style:UIAlertActionStyleDefault
                                                   handler:^(__unused UIAlertAction* option) {
        sacred_ios_drive_choose(storageRoot(), conflict, hash, ^{ [self render]; });
        [self render];
    }]];
    [self presentViewController:confirmation animated:YES completion:nil];
}

- (void)chooseProfileFiles:(ProfileImport)kind language:(NSString*)languageCode {
    if (self.importingProfile) return;
    self.importKind = kind;
    self.importLanguage = languageCode;
    UIDocumentPickerViewController* picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[kind == ProfileImport::TexturePack ? UTTypeZIP : UTTypeData] asCopy:NO];
    picker.allowsMultipleSelection = kind == ProfileImport::Heroes;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(__unused UIDocumentPickerViewController*)picker didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls {
    if (self.exportedBackup) { [self finishBackupExport]; return; }
    if (!urls.count || self.importingProfile) return;
    self.importingProfile = YES;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    NSString* code = self.importLanguage;
    const ProfileImport kind = self.importKind;
    NSURL* root = storageRoot();
    NSURL* profile = [root URLByAppendingPathComponent:@"profile" isDirectory:YES];
    [self render];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSInteger outcome = -1;
        NSString* textureError = nil;
        switch (kind) {
        case ProfileImport::Language: outcome = sacred_ios_import_language(urls.firstObject, profile, code) ? 1 : -1; break;
        case ProfileImport::Heroes: outcome = sacred_ios_import_heroes(urls, profile); break;
        case ProfileImport::TexturePack: textureError = sacred_ios_install_pack(urls.firstObject, root); break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.importingProfile = NO;
            self.navigationItem.rightBarButtonItem.enabled = YES;
            if (code && outcome > 0) [preferences() setObject:code forKey:@"game_language"];
            [self render];
            NSString* result = nil;
            switch (kind) {
            case ProfileImport::Language:
                result = sacred_ios_text(outcome > 0 ? @"game_language_imported" : @"game_language_bad_file");
                break;
            case ProfileImport::Heroes:
                result = outcome >= 0 ? intLabel(@(outcome), sacred_ios_text(@"underworld_heroes_imported"))
                                     : sacred_ios_text(@"underworld_heroes_error");
                break;
            case ProfileImport::TexturePack:
                result = sacred_ios_text(textureError ?: @"pack_installed");
                break;
            }
            UIAlertController* notice = [UIAlertController alertControllerWithTitle:nil message:result
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [notice addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"close") style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:notice animated:YES completion:nil];
        });
    });
}

- (void)documentPickerWasCancelled:(__unused UIDocumentPickerViewController*)picker {
    if (self.exportedBackup) [self finishBackupExport];
}

- (void)showDisplay {
    __weak SacredMobileSettings* settings = self;
    void (^refresh)() = ^{ [settings render]; };
    NSDictionary* list = catalog()[@"choices"];
    UIStackView* group = panel(self.form, sacred_ios_text(@"render_resolution"));
    addChoice(group, @"render_height", @"render_height", list[@"HEIGHTS"],
        @[sacred_ios_text(@"height_default"), @"900p", @"1080p", @"1200p", @"1440p", @"1600p", @"1800p",
          @"2160p · UHD", sacred_ios_text(@"height_native")], refresh);
    addChoice(group, @"aspect_ratio", @"render_aspect", list[@"ASPECTS"],
        @[sacred_ios_text(@"aspect_auto"), @"16:9", @"16:10", @"21:9", sacred_ios_text(@"aspect_classic"), @"32:9"], refresh);
    [group addArrangedSubview:note(sacred_ios_text(@"render_note"))];
    rule(group);
    [group addArrangedSubview:heading(sacred_ios_text(@"game_interface"))];
    addChoice(group, @"hud_scale", @"ui_scale", list[@"UI_SCALES"],
        textKeys(@[@"scale_auto", @"scale_original", @"scale_small", @"scale_large", @"scale_very_large"]), refresh);
    [group addArrangedSubview:note(sacred_ios_text(@"scale_note"))];
    rule(group);
    [group addArrangedSubview:heading(sacred_ios_text(@"performance"))];
    addChoice(group, @"fps_limit", @"frame_limit", list[@"FRAME_LIMITS"],
        @[sacred_ios_text(@"fps_default"), @"30 FPS", @"45 FPS", @"90 FPS", @"120 FPS"], refresh);
    addToggle(group, sacred_ios_text(@"show_fps"), @"show_fps", NO);
    [group addArrangedSubview:note(sacred_ios_text(@"online_fps_note"))];

    UIStackView* textures = panel(self.form, sacred_ios_text(@"textures"));
    addChoice(textures, @"texture_scale", @"texture_scale", list[@"TEXTURE_SCALES"],
        textKeys(@[@"original", @"enhanced_2", @"enhanced_3", @"enhanced_4"]), refresh);
    [textures addArrangedSubview:note(sacred_ios_text(@"texture_scale_note"))];
    if (sacred_ios_installed_pack(storageRoot())) {
        int count = int(storedInt(@"texture_pack_count", 0)), largest = int(storedInt(@"texture_pack_largest", 0));
        [textures addArrangedSubview:note([NSString stringWithFormat:sacred_ios_text(@"pack_details"), count, largest])];
        addToggle(textures, sacred_ios_text(@"use_texture_pack"), @"texture_pack_enabled", YES);
    }
    const BOOL importing = self.importingProfile && self.importKind == ProfileImport::TexturePack;
    UIButton* pack = action(sacred_ios_text(importing ? @"importing_pack" : @"import_4k_pack"), @"IMPORT", ^{
        [settings chooseProfileFiles:ProfileImport::TexturePack language:nil];
    });
    pack.enabled = !importing;
    [textures addArrangedSubview:pack];
    [textures addArrangedSubview:note(sacred_ios_text(@"pack_format_note"))];
}

- (void)showSound {
    UIStackView* group = panel(self.form, sacred_ios_text(@"volumes"));
    for (NSString* key in @[@"game_volume", @"voice_volume", @"mic_gain"]) {
        int maximum = [key isEqualToString:@"mic_gain"] ? 200 : 100;
        addMeter(group, sacred_ios_text(key), 0, maximum, int(storedInt(key, 100)), ^(int value) {
            [preferences() setInteger:value forKey:key];
        }, 5, sacred_ios_text(@"percent_value"));
    }
    [group addArrangedSubview:note(sacred_ios_text(@"mic_zero_note"))];
    rule(group);
    [group addArrangedSubview:heading(sacred_ios_text(@"proximity_voice"))];
    __weak SacredMobileSettings* settings = self;
    addRadios(group, textKeys(@[@"voice_off", @"push_to_talk", @"voice_always"]), storedInt(@"voice_mode", 0), ^(NSUInteger index) {
        [preferences() setInteger:index forKey:@"voice_mode"];
        [settings render];
    });
    [group addArrangedSubview:note(sacred_ios_text(@"voice_modes_note"))];
}

- (void)showOnline {
    __weak SacredMobileSettings* settings = self;
    UIStackView* network = panel(self.form, sacred_ios_text(@"private_network"));
    [network addArrangedSubview:action(sacred_ios_text(@"online_guide"), @"ONLINE", ^{ [settings openDetail:Detail::OnlineGuide]; })];
    NSString* vpnAddress = sacred_ios_vpn_address();
    [network addArrangedSubview:caption(sacred_ios_text(vpnAddress ? @"tailscale_online" : @"tailscale_offline"))];
    if (vpnAddress) {
        [network addArrangedSubview:note([NSString stringWithFormat:sacred_ios_text(@"phone_address"), vpnAddress], 14)];
        [network addArrangedSubview:taskButton(sacred_ios_text(@"copy_address"), ^{
            UIPasteboard.generalPasteboard.string = vpnAddress;
        })];
    }
    UIStackView* defaults = panel(self.form, sacred_ios_text(@"join_address"));
    UITextField* host = addNetworkField(defaults, @"server_address_hint", sacred_ios_saved_host(), UIKeyboardTypeURL);
    UITextField* port = addNetworkField(defaults, @"tcp_port", sacred_ios_saved_port(), UIKeyboardTypeNumberPad);
    NSArray<NSString*>* names = sacred_ios_difficulties();
    __block NSUInteger difficulty = sacred_ios_saved_difficulty();
    [defaults addArrangedSubview:caption(sacred_ios_text(@"guest_difficulty"))];
    UIButton* guest = action(names[difficulty], nil, nil, ButtonStyle::Dropdown);
    guest.accessibilityLabel = sacred_ios_text(@"guest_difficulty");
    guest.accessibilityValue = names[difficulty];
    guest.showsMenuAsPrimaryAction = YES;
    __weak UIButton* weakGuest = guest;
    NSMutableArray<UIAction*>* choices = [NSMutableArray array];
    for (NSUInteger i = 0; i < names.count; i++) {
        UIAction* option = [UIAction actionWithTitle:names[i] image:nil identifier:nil handler:^(__unused UIAction* sender) {
            difficulty = i;
            UIButton* button = weakGuest;
            if (!button) return;
            UIButtonConfiguration* selection = button.configuration;
            selection.title = names[i];
            button.configuration = selection;
            button.accessibilityValue = names[i];
            NSArray<UIMenuElement*>* options = button.menu.children;
            for (NSUInteger index = 0; index < options.count; index++) {
                ((UIAction*)options[index]).state = index == i ? UIMenuElementStateOn : UIMenuElementStateOff;
            }
            button.menu = [UIMenu menuWithTitle:@"" children:options];
        }];
        option.state = i == difficulty ? UIMenuElementStateOn : UIMenuElementStateOff;
        [choices addObject:option];
    }
    guest.menu = [UIMenu menuWithTitle:@"" children:choices];
    [defaults addArrangedSubview:guest];
    UILabel* result = note(@"");
    [defaults addArrangedSubview:taskButton(sacred_ios_text(@"save_connection"), ^{
        NSString* error = sacred_ios_save_connection(host.text, port.text, static_cast<unsigned>(difficulty));
        result.text = sacred_ios_text(error ?: @"connection_saved");
        result.textColor = tone(error ? @"ERROR" : @"MUTED");
        if (!error) {
            host.text = sacred_ios_saved_host();
            port.text = sacred_ios_saved_port();
            [settings.view endEditing:YES];
        } else {
            [([error isEqualToString:@"invalid_address"] ? host : port) becomeFirstResponder];
        }
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, result.text);
    })];
    [defaults addArrangedSubview:result];
    rule(defaults);
    [defaults addArrangedSubview:caption(sacred_ios_text(@"host_difficulty"))];
    [defaults addArrangedSubview:note(sacred_ios_text(@"ios_host_instructions"))];
}

- (void)showOnlineGuide {
    [self.form addArrangedSubview:heading(sacred_ios_text(@"online_guide"), 30)];
    for (NSString* key in @[@"online_guide_local", @"online_guide_remote", @"online_guide_troubleshoot"]) {
        UIStackView* block = panel(self.form, sacred_ios_text([key stringByAppendingString:@"_title"]));
        UILabel* instructions = note(sacred_ios_text(key), 15);
        instructions.textColor = tone(@"TEXT");
        [block addArrangedSubview:instructions];
    }
}

- (void)profileError {
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:nil message:sacred_ios_text(@"profile_save_error")
                                                             preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:sacred_ios_text(@"close") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showControls {
    UIStackView* group = panel(self.form, sacred_ios_text(@"touch_controls"));
    [group addArrangedSubview:note(sacred_ios_text(@"control_editor_note"))];
    __weak SacredMobileSettings* settings = self;
    [group addArrangedSubview:action(sacred_ios_text(@"customize_controls"), @"CONTROLS", ^{
        SacredControlEditor* editor = [[SacredControlEditor alloc] init];
        editor.modalPresentationStyle = UIModalPresentationFullScreen;
        editor.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        [settings presentViewController:editor animated:YES completion:nil];
    })];
    addToggle(group, sacred_ios_text(@"control_vibration"), @"haptic_controls", NO);
    rule(group);
    [group addArrangedSubview:heading(@"Xbox / PlayStation")];
    addProfileToggle(group, @"physical_controller", @"physical_controller", @"GAMEPAD", NO, ^{ [settings profileError]; });
    [group addArrangedSubview:note(sacred_ios_text(@"pad_sticks"))];
    [group addArrangedSubview:action(sacred_ios_text(@"pad_bindings"), @"CONTROLS", ^{ [settings openDetail:Detail::Bindings]; })];
}

- (void)showBindings {
    [self.form addArrangedSubview:heading(sacred_ios_text(@"pad_bindings"), 30)];
    UIStackView* group = panel(self.form);
    [group addArrangedSubview:note(sacred_ios_text(self.finishGameSettings ? @"in_game_input_hint" : @"pad_bindings_hint"))];
    __weak SacredMobileSettings* settings = self;
    [group addArrangedSubview:taskButton(sacred_ios_text(@"pad_reset"), ^{
        [preferences() removeObjectForKey:@"pad_bindings"];
        [settings render];
    })];
    NSArray* bindingActions = catalog()[@"bindings"];
    NSDictionary* saved = [preferences() dictionaryForKey:@"pad_bindings"];
    for (NSString* buttonId in padButtonOrder()) {
        NSMutableArray* choices = [NSMutableArray array];
        NSString* selected = sacred_ios_text(@"pad_default");
        NSString* binding = saved[buttonId] ?: @"default";
        for (NSDictionary* mapping in bindingActions) {
            NSString* value = mapping[@"value"];
            const bool active = [value isEqualToString:binding];
            if (active) selected = padLabel(mapping);
            UIAction* option = [UIAction actionWithTitle:padLabel(mapping) image:nil identifier:nil
                                               handler:^(__unused UIAction* sender) {
                NSMutableDictionary* updated = [[preferences() dictionaryForKey:@"pad_bindings"] mutableCopy]
                    ?: [NSMutableDictionary dictionary];
                if ([value isEqualToString:@"default"]) [updated removeObjectForKey:buttonId];
                else updated[buttonId] = value;
                [preferences() setObject:updated forKey:@"pad_bindings"];
                [settings render];
            }];
            option.state = active ? UIMenuElementStateOn : UIMenuElementStateOff;
            [choices addObject:option];
        }
        [group addArrangedSubview:caption(padButtons()[buttonId])];
        UIButton* button = choiceButton(selected, choices, ButtonStyle::Dropdown);
        button.accessibilityLabel = padButtons()[buttonId];
        button.accessibilityValue = selected;
        button.accessibilityIdentifier = [@"sacred.pad." stringByAppendingString:buttonId];
        [group addArrangedSubview:button];
    }
}

- (void)addDriveButton:(UIStackView*)group key:(NSString*)key action:(void (^)())callback {
    UIButton* button = action(sacred_ios_text(key), @"IMPORT", callback);
    button.enabled = sacred_ios_drive_available() && !sacred_ios_drive_busy();
    button.accessibilityIdentifier = [@"sacred.option." stringByAppendingString:key];
    [group addArrangedSubview:button];
}

- (void)showGameplay {
    UIStackView* group = panel(self.form, sacred_ios_text(@"combat"));
    addToggle(group, sacred_ios_text(@"tap_attack"), @"tap_attack", YES);
    [group addArrangedSubview:note(sacred_ios_text(@"tap_attack_note"))];
    addToggle(group, sacred_ios_text(@"auto_defense"), @"auto_defense", YES);
    [group addArrangedSubview:note(sacred_ios_text(@"auto_defense_note"))];
    rule(group);
    [group addArrangedSubview:heading(sacred_ios_text(@"game_options"))];
    __weak SacredMobileSettings* settings = self;
    void (^profileFailed)() = ^{ [settings profileError]; };
    addProfileToggle(group, @"autosave", @"autosave", @"AUTOSAVE", YES, profileFailed);
    addProfileToggle(group, @"show_potions", @"show_potions", @"SHOWPOTIONS", YES, profileFailed);
    addProfileToggle(group, @"pickup_loot", @"auto_pickup", @"AUTO_PICKUP", NO, profileFailed);
    [group addArrangedSubview:note(sacred_ios_text(@"loot_note"))];
    rule(group);
    [group addArrangedSubview:heading(sacred_ios_text(@"underworld_heroes"))];
    [group addArrangedSubview:note(sacred_ios_text(@"underworld_heroes_note"))];
    [group addArrangedSubview:action(sacred_ios_text(@"underworld_heroes_import"), @"IMPORT", ^{
        [settings chooseProfileFiles:ProfileImport::Heroes language:nil];
    })];
    rule(group);
    [group addArrangedSubview:heading(sacred_ios_text(@"drive_title"))];
    [group addArrangedSubview:note(sacred_ios_text(@"drive_note"))];
    const bool drive = sacred_ios_drive_available();
    [group addArrangedSubview:note(drive ? sacred_ios_drive_status() : sacred_ios_text(@"ios_drive_unavailable"))];
    void (^refresh)() = ^{ [settings render]; };
    if (drive && sacred_ios_drive_linked()) {
        [self addDriveButton:group key:@"drive_sync" action:^{
            sacred_ios_drive_run(storageRoot(), false, refresh);
            refresh();
        }];
        if (sacred_ios_drive_conflicts().count) {
            [self addDriveButton:group key:@"drive_resolve" action:^{ [settings chooseDriveConflict]; }];
        }
        [self addDriveButton:group key:@"drive_disconnect" action:^{
            sacred_ios_drive_disconnect();
            refresh();
        }];
    } else {
        [self addDriveButton:group key:@"drive_connect" action:^{
            sacred_ios_drive_connect(settings, storageRoot(), refresh);
            refresh();
        }];
    }
    if (sacred_ios_drive_has_backups(storageRoot())) {
        UIButton* backupButton = action(sacred_ios_text(@"drive_export"), @"IMPORT", ^{ [settings exportDriveBackups]; });
        backupButton.enabled = !sacred_ios_drive_busy() && !self.importingProfile;
        [group addArrangedSubview:backupButton];
    }
    if (self.replaceModule) {
        void (^replace)(void) = self.replaceModule;
        [group addArrangedSubview:action(sacred_ios_text(@"module_choose"), @"IMPORT", ^{
            [settings dismissViewControllerAnimated:YES completion:replace];
        })];
    }
}

- (void)showLanguages {
    UIStackView* group = panel(self.form, sacred_ios_text(@"launcher_language"));
    NSArray* values = @[@"system", @"en", @"fr", @"de", @"it", @"es"];
    NSArray* names = @[sacred_ios_text(@"language_system"), @"English", @"Français", @"Deutsch", @"Italiano", @"Español"];
    NSString* selected = [preferences() stringForKey:@"launcher_language"] ?: @"system";
    NSUInteger selectedIndex = [values indexOfObject:selected];
    __weak SacredMobileSettings* settings = self;
    addRadios(group, names, selectedIndex == NSNotFound ? 0 : selectedIndex, ^(NSUInteger index) {
        [preferences() setObject:values[index] forKey:@"launcher_language"];
        [NSNotificationCenter.defaultCenter postNotificationName:languageChanged object:nil];
        [settings render];
    });
    [group addArrangedSubview:heading(sacred_ios_text(@"game_language"))];
    NSURL* root = storageRoot();
    NSMutableArray* available = [NSMutableArray arrayWithObject:@"0"];
    NSMutableArray* gameNames = [NSMutableArray arrayWithObject:sacred_ios_text(@"game_language_original")];
    NSArray* codes = gameLanguages();
    NSArray* descriptions = gameLanguageLabels();
    NSMutableArray* imports = [NSMutableArray array];
    for (NSUInteger i = 0; i < codes.count; i++) {
        NSString* code = codes[i];
        [imports addObject:[UIAction actionWithTitle:descriptions[i] image:nil identifier:nil
                                             handler:^(__unused UIAction* sender) {
            [settings chooseProfileFiles:ProfileImport::Language language:code];
        }]];
        if (languageAvailable(root, code)) {
            [available addObject:code];
            [gameNames addObject:descriptions[i]];
        }
    }
    NSUInteger gameSelected = [available indexOfObject:([preferences() stringForKey:@"game_language"] ?: @"0")];
    addRadios(group, gameNames, gameSelected == NSNotFound ? 0 : gameSelected, ^(NSUInteger index) {
        id previous = [preferences() objectForKey:@"game_language"];
        [preferences() setObject:available[index] forKey:@"game_language"];
        if (!saveGameProfileOptions()) {
            [preferences() setObject:previous forKey:@"game_language"];
            [settings profileError];
        }
        [settings render];
    });
    [group addArrangedSubview:note(sacred_ios_text(@"game_language_note"))];
    UIButton* importLanguage = action(sacred_ios_text(@"game_language_import"), @"IMPORT");
    importLanguage.menu = [UIMenu menuWithTitle:sacred_ios_text(@"game_language_import") children:imports];
    importLanguage.showsMenuAsPrimaryAction = YES;
    [group addArrangedSubview:importLanguage];
}

- (void)render {
    clearStack(self.form);
    NSArray<NSDictionary*>* sections = catalog()[@"sections"];
    __weak SacredMobileSettings* settings = self;
    if (self.detail != Detail::None) {
        backButton(self.form, sacred_ios_text(sections[self.section][@"label"]), ^{
            [settings openDetail:Detail::None];
        });
        if (self.detail == Detail::OnlineGuide) [self showOnlineGuide];
        else [self showBindings];
        return;
    }
    if (self.finishGameSettings) {
        if (self.section < 0) {
            backButton(self.form, sacred_ios_text(@"done"), ^{
                [settings dismissViewControllerAnimated:YES completion:settings.finishGameSettings];
            });
            UIStackView* group = panel(self.form, sacred_ios_text(@"in_game_settings"));
            [group addArrangedSubview:action(sacred_ios_text(@"customize_controls"), @"CONTROLS", ^{
                SacredControlEditor* editor = [[SacredControlEditor alloc] init];
                editor.finished = settings.finishGameSettings;
                editor.modalPresentationStyle = UIModalPresentationFullScreen;
                [settings presentViewController:editor animated:YES completion:nil];
            })];
            [group addArrangedSubview:action(sacred_ios_text(@"pad_bindings"), nil, ^{
                settings.section = 3;
                [settings openDetail:Detail::None];
            })];
            [group addArrangedSubview:action(sacred_ios_text(@"section_display"), @"DISPLAY", ^{
                settings.section = 0;
                [settings openDetail:Detail::None];
            })];
            [group addArrangedSubview:action(sacred_ios_text(@"in_game_original_menu"), nil, ^{
                void (^finished)(void) = settings.finishGameSettings;
                [settings dismissViewControllerAnimated:YES completion:^{
                    if (finished) finished();
                    sacred::send_touch_control(27, 2);
                }];
            })];
            return;
        }
        backButton(self.form, sacred_ios_text(@"in_game_settings"), ^{
            if (settings.finishGameSettings) settings.finishGameSettings();
            settings.section = -1;
            [settings openDetail:Detail::None];
        });
        if (self.section == 0) {
            UIStackView* group = panel(self.form, sacred_ios_text(@"section_display"));
            NSDictionary* choices = catalog()[@"choices"];
            [group addArrangedSubview:note(sacred_ios_text(@"in_game_display_next_launch"))];
            addChoice(group, @"render_height", @"render_height", choices[@"HEIGHTS"],
                      @[sacred_ios_text(@"height_default"), @"900p", @"1080p", @"1200p", @"1440p",
                        @"1600p", @"1800p", @"2160p", sacred_ios_text(@"height_native")], ^{ [settings render]; });
            addChoice(group, @"aspect_ratio", @"render_aspect", choices[@"ASPECTS"],
                      @[sacred_ios_text(@"aspect_auto"), @"16:9", @"16:10", @"21:9", @"4:3", @"32:9"],
                      ^{ [settings render]; });
        } else {
            [self showBindings];
        }
        return;
    }
    backButton(self.form, sacred_ios_text(@"home"), ^{
        if (!settings.importingProfile && !sacred_ios_drive_busy()) [settings dismissViewControllerAnimated:YES completion:nil];
    });
    [self.form addArrangedSubview:heading(sacred_ios_text(@"settings"), 32)];
    NSMutableArray<UIView*>* tabs = [NSMutableArray array];
    for (NSUInteger i = 0; i < sections.count; i++) {
        NSString* labelKey = sections[i][@"label"];
        UIButton* tab = action(sacred_ios_text(labelKey), nil, ^{
            settings.section = i;
            [settings openDetail:Detail::None];
        }, ButtonStyle::Tab);
        tab.selected = NSInteger(i) == self.section;
        if (tab.selected) tab.accessibilityTraits |= UIAccessibilityTraitSelected;
        tab.accessibilityIdentifier = [@"sacred.tab." stringByAppendingString:labelKey];
        [tabs addObject:tab];
        if (tabs.count == 3) {
            [self.form addArrangedSubview:row(tabs, 5)];
            [tabs removeAllObjects];
        }
    }
    switch (self.section) {
    case 0: [self showDisplay]; break;
    case 1: [self showSound]; break;
    case 2: [self showOnline]; break;
    case 3: [self showControls]; break;
    case 4: [self showGameplay]; break;
    case 5: [self showLanguages]; break;
    default: break;
    }
}
@end

static void showGameSettings(SacredTouchCanvas* canvas) {
    UIViewController* presenter = canvas.window.rootViewController;
    if (!presenter || presenter.presentedViewController) return;
    [canvas cancelGameTouches];
    __weak SacredTouchCanvas* weakCanvas = canvas;
    void (^apply)(void) = ^{
        SacredTouchCanvas* current = weakCanvas;
        if (current) [current loadMode:current.mode];
        std::string bindings;
        NSDictionary* saved = [preferences() dictionaryForKey:@"pad_bindings"];
        for (NSString* button in padButtonOrder()) {
            NSString* action = saved[button];
            if (!action) continue;
            if (!bindings.empty()) bindings += '\n';
            bindings += std::string(button.UTF8String) + ":" + action.UTF8String;
        }
        sacred::request_mobile_input_settings({[preferences() boolForKey:@"cursor_only"], std::move(bindings)});
    };
    SacredMobileSettings* settings = [[SacredMobileSettings alloc] init];
    settings.section = -1;
    settings.finishGameSettings = apply;
    settings.modalPresentationStyle = UIModalPresentationFullScreen;
    settings.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [presenter presentViewController:settings animated:YES completion:nil];
}

void sacred_ios_show_settings(UIViewController* presenter, NSInteger section, void (^replaceModule)(void)) {
    SacredMobileSettings* settings = [[SacredMobileSettings alloc] init];
    settings.section = section;
    settings.replaceModule = replaceModule;
    settings.modalPresentationStyle = UIModalPresentationFullScreen;
    settings.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [presenter presentViewController:settings animated:YES completion:nil];
}

std::vector<std::string> sacred_ios_option_arguments() {
    std::vector<std::string> arguments;
    auto addValue = [&](const char* argument, NSInteger value) {
        arguments.emplace_back(argument);
        arguments.push_back(std::to_string(value));
    };
    addValue("--android-texture-scale", storedInt(@"texture_scale", 0));
    if (storedInt(@"texture_pack_enabled", NO)) {
        NSURL* pack = sacred_ios_installed_pack(storageRoot());
        if (pack) {
            arguments.emplace_back("--android-texture-pack");
            arguments.emplace_back(pack.fileSystemRepresentation);
        }
    }
    addValue("--android-render-height", storedInt(@"render_height", 0));
    addValue("--android-render-aspect", storedInt(@"render_aspect", 0));
    addValue("--android-ui-scale", storedInt(@"ui_scale", 0));
    addValue("--android-fps-limit", storedInt(@"frame_limit", 0));
    addValue("--android-game-volume", storedInt(@"game_volume", 100));
    addValue("--android-show-fps", storedInt(@"show_fps", 0));
    if (!storedInt(@"tap_attack", YES)) arguments.emplace_back("--android-no-tap-attack");
    if (!storedInt(@"auto_defense", YES)) arguments.emplace_back("--android-no-auto-defense");
    if (storedInt(@"cursor_only", NO)) arguments.emplace_back("--android-touch-cursor-only");
    bool needsGamepad = false;
    for (int mode = 0; mode < 3; mode++) {
        for (NSDictionary* control in layout(mode)) {
            const int action = [control[@"action"] intValue];
            if (stick(action) || action == sacred::android_auto_ability || action == sacred::android_target_attack) {
                needsGamepad = true;
            }
        }
    }
    if (needsGamepad) arguments.emplace_back("--android-touch-sticks");
    NSDictionary* bindings = [preferences() dictionaryForKey:@"pad_bindings"];
    for (NSString* buttonId in padButtonOrder()) {
        NSString* action = bindings[buttonId];
        if (action) arguments.push_back(std::string("--android-pad-bind=") + buttonId.UTF8String + ":" + action.UTF8String);
    }
    return arguments;
}

bool sacred_ios_commit_game_options() { return saveGameProfileOptions(); }
