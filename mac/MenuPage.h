#import "Glance.h"
#import "Languages.h"

@interface MenuAction : NSButton
@property(copy) NSString *shortcut, *symbol;
@property BOOL active, hovered, danger;
@property NSTrackingArea *hoverArea;
@end

@interface MenuPage : NSViewController
@property (readonly) NSSize menuSize;
- (void)makeView:(CGFloat)height;
- (NSTextField *)text:(NSString *)label frame:(NSRect)frame size:(CGFloat)size color:(unsigned)c;
- (MenuAction *)button:(NSString *)text symbol:(NSString *)symbol frame:(NSRect)frame action:(Action)action;
- (NSBox *)divider:(CGFloat)y;
- (void)fillMenu:(NSPopUpButton *)menu codes:(NSArray *)codes spoken:(BOOL)spoken;
@end

@interface LanguageSetup : MenuPage
@property(copy) void (^finish)(LanguageChoice *selection);
@end

@interface Downloads : MenuPage
@property(copy) void (^finish)(BOOL setup);
@end
