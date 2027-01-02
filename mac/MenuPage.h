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

@interface AudioSetup : MenuPage
@property(copy) void (^finish)(BOOL start);
- (void)refresh:(LanguageDownload *)download error:(NSString *)error;
@end

@interface LanguageSetup : MenuPage
@property BOOL firstLaunch;
@property(copy) void (^finish)(LanguageChoice *selection);
@end

@interface Downloads : MenuPage
@property(copy) void (^finish)(BOOL setup);
@end

// Model and permission status, and the shortcuts for quick actions.
@interface SettingsPage : MenuPage
@property(copy) void (^finish)(void);
@end

// Only distribution builds embed the updater and its signed feed configuration.
void prepareUpdates(MenuPage *page, CGFloat headerY, BOOL (^busy)(void), BOOL (^hasTranscript)(void));
