#import "Glance.h"
#import "Languages.h"

// Drawing shared by the menu, its pages and the welcome window.
static inline NSColor *rgb(unsigned c) {
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:1];
}
static inline NSBezierPath *roundBox(NSRect r, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius];
}
static inline NSDictionary *typeStyle(CGFloat size, NSFontWeight weight, NSColor *ink) {
    return @{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight], NSForegroundColorAttributeName:ink};
}
void drawSymbol(NSString *name, NSColor *ink, NSRect box);

@interface MenuAction : NSButton
@property(copy) NSString *shortcut, *symbol;
@property BOOL active, hovered, danger, centered, filled;
@property NSTrackingArea *hoverArea;
@end

@interface MenuPage : NSViewController
@property (readonly) NSSize menuSize;
// Most pages close when a session starts, because it locks what they change.
@property BOOL staysOpen;
- (void)makeView:(CGFloat)height;
- (void)makeView:(CGFloat)height title:(NSString *)title back:(id)target action:(SEL)action;
- (NSTextField *)text:(NSString *)label frame:(NSRect)frame size:(CGFloat)size color:(unsigned)c;
- (MenuAction *)button:(NSString *)text symbol:(NSString *)symbol frame:(NSRect)frame action:(Action)action;
- (NSBox *)divider:(CGFloat)y;
- (NSSwitch *)toggle:(NSString *)label in:(MenuPage *)page y:(CGFloat)y action:(SEL)action;
@end

// A searchable list. Your own languages come first, and no row moves when you
// pick it.
@interface LanguageList : NSView <NSSearchFieldDelegate>
@property(readonly) NSSearchField *search;
@property(copy) NSArray<NSString *> *codes, *suggested;
@property BOOL several; // Checkboxes instead of a single choice.
@property(nonatomic) BOOL enabled;
@property(copy) NSString *(^name)(NSString *code), *(^detail)(NSString *code);
@property(copy) BOOL (^chosen)(NSString *code);
@property(copy) void (^pick)(NSString *code);
- (void)reload;
- (void)refresh;
@end
// Every speech language, with the size of each pack that is still missing.
LanguageList *spokenList(NSRect frame);

@interface LanguagesPage : MenuPage
@property MenuAction *vocabulary, *downloads;
@property(copy) void (^changed)(void);
@property(copy) void (^finish)(BOOL download);
@end

@interface Downloads : MenuPage
@property(copy) void (^finish)(void);
@end

// First launch. Try the captions on a small stage while setting them up.
@interface Welcome : NSObject <NSWindowDelegate>
@property(copy) void (^chooseSource)(AudioSource source);
@property(copy) void (^fetch)(void);  // Save the languages and get their packs.
@property(copy) void (^cancel)(void); // Stop that download.
@property(copy) void (^toggle)(void); // Start or stop captions.
@property(copy) void (^closed)(void);
- (void)showWithSource:(AudioSource)source;
- (void)download:(LanguageDownload *)download error:(NSString *)error;
- (void)live:(BOOL)live starting:(BOOL)starting captions:(NSUInteger)count;
@end

// The shortcuts, and the permissions and models they need.
@interface SettingsPage : MenuPage
@property(copy) void (^changed)(void), (^finish)(void), (^configure)(void);
@end

@interface DictationPage : MenuPage
@property(copy) void (^changed)(void), (^finish)(void);
@property(copy) void (^fetch)(NSArray *packs);
- (void)download:(LanguageDownload *)download forDictation:(BOOL)own error:(NSString *)error;
@end

// Only distribution builds embed the updater and its signed feed configuration.
void prepareUpdates(MenuPage *page, CGFloat headerY, BOOL (^busy)(void), BOOL (^hasTranscript)(void));
