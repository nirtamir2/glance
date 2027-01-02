#import <AppKit/AppKit.h>

static const CGFloat shoulder = 12;
// Room for the base to settle without resizing the window or moving text.
static const CGFloat notchBleed = 2;
typedef NS_ENUM(NSInteger, NotchState) { NotchClosed, NotchListening, NotchExpanded };

// Five recent input levels occupy the same space as the static waveform.
@interface InputBars : NSObject
- (BOOL)sample:(float)level;
- (void)drawAt:(NSPoint)origin;
@end

@interface CaptionSurface : NSView
@property InputBars *meter;
@property BOOL docked, revealMenu, floating;
@property BOOL reviewing, showHint, replyButton, showModeWhenQuiet;
@property uint64_t secondsBehind;
// The notch at full size. The view can extend past it, so the captions have
// room to stretch away and floating controls have a place to sit.
@property NSRect canvas;
@property CGFloat menuHeight, cameraWidth;
@property CGFloat trailing; // Width of the buttons at the right end of the header.
@property(nonatomic) NSPoint pull; // How far right and down the captions are stretched.
@property(copy) NSString *mode, *languages;
@property(weak) NSView *captionBody;
@property(readonly) NotchState notchState;
- (void)showNotch:(NotchState)state animated:(BOOL)animated completion:(void (^)(void))completion;
- (void)attach;
@end

NSDictionary *languageStyle(CGFloat alpha);
NSBezierPath *notchPath(NSRect bounds);
