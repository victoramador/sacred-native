#pragma once

#import <UIKit/UIKit.h>

namespace sacred_menu {

extern NSNotificationName const artworkChanged;
extern NSNotificationName const languageChanged;

NSDictionary* catalog();
void loadArtwork(NSURL* game);
UIColor* color(uint32_t rgb);
UIColor* tone(NSString* key);
UIImage* icon(NSString* key);
UIView* gradient(NSArray<UIColor*>* colors, BOOL diagonal);
UIStackView* page(UIView* parent);
UIStackView* scrollContent(UIScrollView* scroll, CGFloat padding, CGFloat maxWidth);
UIStackView* row(NSArray<UIView*>* children, CGFloat spacing);
UIStackView* panel(UIStackView* page, NSString* title = nil);
UILabel* heading(NSString* text, CGFloat size = 24);
UILabel* caption(NSString* text);
UILabel* note(NSString* text, CGFloat size = 13);
void rule(UIStackView* group);

enum class ButtonStyle { Normal, Primary, Tab, Dropdown, Radio };
UIButton* action(NSString* title, NSString* symbol, void (^callback)() = nil,
                 ButtonStyle style = ButtonStyle::Normal);
void backButton(UIStackView* container, NSString* title, void (^callback)());

}
