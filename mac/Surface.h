#import <AppKit/AppKit.h>

static const CGFloat shoulder = 12;
// Room for the base to settle without resizing the window or moving text.
static const CGFloat notchBleed = 2;
typedef NS_ENUM(NSInteger, NotchState) { NotchClosed, NotchListening, NotchExpanded };

@interface CaptionSurface : NSView
@property BOOL docked, revealMenu, floating;
@property BOOL reviewing, showHint, replyButton;
@property uint64_t secondsBehind;
@property CGFloat menuHeight, cameraWidth;
@property(copy) NSString *mode, *languages;
@property(weak) NSView *captionBody;
@property(readonly) NotchState notchState;
- (void)showNotch:(NotchState)state animated:(BOOL)animated completion:(void (^)(void))completion;
@end
