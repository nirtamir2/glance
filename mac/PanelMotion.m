#import "PanelMotion.h"
#import <QuartzCore/QuartzCore.h>

@implementation PanelMotion {
    NSTimer *fade;
    NSPoint origin;
}

// Transient popovers can be dismissed by AppKit without a mouse event.
// The caption overlay also appears on speech, so only animate explicit clicks there.
- (BOOL)shouldAnimate {
    NSEventType type = NSApp.currentEvent.type;
    if (type == NSEventTypeKeyDown || type == NSEventTypeKeyUp || type == NSEventTypeFlagsChanged) return NO;
    return !_pointerOnly || type == NSEventTypeLeftMouseDown || type == NSEventTypeLeftMouseUp ||
           type == NSEventTypeRightMouseDown || type == NSEventTypeRightMouseUp;
}

- (void)reset:(NSView *)view {
    [fade invalidate];
    fade = nil;
    _closing = NO;
    [view.layer removeAnimationForKey:@"presentation"];
    view.window.alphaValue = 1;
    view.window.ignoresMouseEvents = NO;
}

- (void)show:(NSView *)view from:(NSPoint)anchor {
    origin = anchor;
    BOOL interrupted = _closing;
    _closing = NO;
    view.window.ignoresMouseEvents = NO;
    if (![self shouldAnimate]) { [self reset:view]; return; }
    if (!interrupted) view.window.alphaValue = 0;
    [self animate:view completion:nil];
}

- (void)dismiss:(NSView *)view completion:(void (^)(void))completion {
    if (_closing) return;
    if (![self shouldAnimate]) { [self reset:view]; completion(); return; }
    _closing = YES;
    view.window.ignoresMouseEvents = YES;
    [self animate:view completion:completion];
}

- (void)animate:(NSView *)view completion:(void (^)(void))completion {
    [fade invalidate];
    NSWindow *window = view.window;
    NSTimeInterval duration = _closing ? .15 : .2;
    CAMediaTimingFunction *curve = [CAMediaTimingFunction functionWithControlPoints:.23 :1 :.32 :1];
    CALayer *layer = view.layer;
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion && layer) {
        CATransform3D small = CATransform3DMakeScale(.95,.95,1);
        small.m41 = .05 * (origin.x - NSMidX(view.bounds));
        small.m42 = .05 * (origin.y - NSMidY(view.bounds));
        CATransform3D start = _closing ? CATransform3DIdentity : small;
        if ([layer animationForKey:@"presentation"] && layer.presentationLayer)
            start = ((CALayer *)layer.presentationLayer).transform;
        CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform"];
        scale.fromValue = [NSValue valueWithCATransform3D:start];
        scale.toValue = [NSValue valueWithCATransform3D:_closing ? small : CATransform3DIdentity];
        scale.duration = duration;
        scale.timingFunction = curve;
        scale.fillMode = kCAFillModeForwards;
        scale.removedOnCompletion = !_closing;
        [layer addAnimation:scale forKey:@"presentation"];
    }
    // NSWindow's animator can finish an obsolete fade-out after an immediate
    // reopen. Keep one cancellable clock, starting at the actual opacity.
    CGFloat start = window.alphaValue, target = _closing ? 0 : 1;
    CFTimeInterval began = CACurrentMediaTime();
    fade = [NSTimer timerWithTimeInterval:1.0/90 repeats:YES block:^(NSTimer *timer) {
        CGFloat t = MIN(1, (CACurrentMediaTime() - began)/duration);
        window.alphaValue = target + (start - target) * pow(1-t,4);
        if (t >= 1) {
            [timer invalidate];
            if (completion) completion();
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:fade forMode:NSRunLoopCommonModes];
}
@end
