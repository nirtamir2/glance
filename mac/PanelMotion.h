#import <AppKit/AppKit.h>

// Pointer presentations share one timing curve and interruptible exit.
// The anchor is in the content view's coordinates.
@interface PanelMotion : NSObject
@property(readonly) BOOL closing;
@property BOOL pointerOnly;
- (BOOL)shouldAnimate;
- (void)show:(NSView *)view from:(NSPoint)anchor;
- (void)dismiss:(NSView *)view completion:(void (^)(void))completion;
- (void)reset:(NSView *)view;
@end
