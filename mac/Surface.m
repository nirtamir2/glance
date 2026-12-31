// Paint the camera housing and the caption background in one pass. Coordinates
// are AppKit points with y increasing from the bottom edge of the caption.
#import "Surface.h"
#import <QuartzCore/QuartzCore.h>

static NSBezierPath *notchPath(NSRect bounds) {
    CGFloat left = NSMinX(bounds) + shoulder, right = NSMaxX(bounds) - shoulder;
    CGFloat top = NSMaxY(bounds), bottom = NSMinY(bounds);
    CGFloat r = MIN(24, NSHeight(bounds) * 0.45);
    CGFloat c = 0.55228475; // Control distance of a quarter circle.
    NSBezierPath *p = NSBezierPath.bezierPath;
    [p moveToPoint:NSMakePoint(left-shoulder,top)];
    [p curveToPoint:NSMakePoint(left,top-shoulder)
      controlPoint1:NSMakePoint(left-shoulder+c*shoulder,top)
      controlPoint2:NSMakePoint(left,top-shoulder+c*shoulder)];
    [p lineToPoint:NSMakePoint(left,bottom+r)];
    [p curveToPoint:NSMakePoint(left+r,bottom)
      controlPoint1:NSMakePoint(left,bottom+r-c*r)
      controlPoint2:NSMakePoint(left+r-c*r,bottom)];
    [p lineToPoint:NSMakePoint(right-r,bottom)];
    [p curveToPoint:NSMakePoint(right,bottom+r)
      controlPoint1:NSMakePoint(right-r+c*r,bottom)
      controlPoint2:NSMakePoint(right,bottom+r-c*r)];
    [p lineToPoint:NSMakePoint(right,top-shoulder)];
    [p curveToPoint:NSMakePoint(right+shoulder,top)
      controlPoint1:NSMakePoint(right,top-shoulder+c*shoulder)
      controlPoint2:NSMakePoint(right+shoulder-c*shoulder,top)];
    [p closePath];
    return p;
}

// Keep the camera, listening strip and full panel on one continuous path.
// Each transition samples the last painted frame, including during a reversal.
typedef struct { CGFloat width, depth, header, ink; } NotchFrame;

static CGFloat ease(CGFloat from, CGFloat to, double progress) {
    // Same ease-out as PanelMotion's window fade.
    return to + (from-to)*pow(1-MIN(1,MAX(0,progress)),4);
}

@implementation CaptionSurface {
    CADisplayLink *_link;
    CFTimeInterval _began;
    NotchFrame _current, _from, _to;
    void (^_completion)(void);
}

- (NSRect)housing {
    NSRect bounds = self.bounds;
    CGFloat width = MIN(_current.width, NSWidth(bounds));
    CGFloat height = _menuHeight + _current.depth * (NSHeight(bounds)-_menuHeight-notchBleed);
    return NSMakeRect(NSMidX(bounds)-width/2, NSMaxY(bounds)-height,
                      width, MAX(0,height-(_revealMenu ? _menuHeight : 0)));
}

- (void)paintNotch {
    _captionBody.alphaValue = _docked ? _current.ink : 1;
    _captionBody.hidden = _docked && !_current.ink;
    // Clip both captions and controls to the moving shoulders. Remove the
    // mask at rest so live words have no per-frame compositing cost.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_link) {
        CAShapeLayer *mask = (CAShapeLayer *)self.layer.mask ?: CAShapeLayer.layer;
        mask.frame = self.bounds;
        mask.path = notchPath(self.housing).CGPath;
        self.layer.mask = mask;
    } else self.layer.mask = nil;
    [CATransaction commit];
    self.needsDisplay = YES;
    [self.window invalidateShadow];
}

- (void)finishNotch {
    [_link invalidate];
    _link = nil;
    _current = _to;
    [self paintNotch];
    void (^done)(void) = _completion;
    _completion = nil;
    if (done) done();
}

- (void)advanceNotch:(CADisplayLink *)link {
    double t = CACurrentMediaTime()-_began;
    BOOL expand = _notchState == NotchExpanded;
    BOOL closing = _notchState == NotchClosed || (!expand && _from.depth > 0);
    double duration = closing ? .15 : expand ? .25 : .20;
    if (t >= duration) { [self finishNotch]; return; }
    double shape = closing ? (t-.05)/.10 : t/(expand ? .15 : .20);
    _current.width = ease(_from.width,_to.width,shape);
    // Only the bottom edge goes past its destination. The type stays at 1:1.
    CGFloat peak = expand ? 1+.015*MAX(0,1-_from.depth) : 0;
    _current.depth = expand && t > .15 ? ease(peak,1,(t-.15)/.10) : ease(_from.depth,peak,shape);
    _current.header = ease(_from.header,_to.header,_to.header ? (t-.05)/.12 : t/.10);
    // The first and last glyphs sit close to the edge. Fade out before
    // the moving mask can cut through either a left- or right-aligned line.
    double delay = _from.header ? .05 : .08;
    _current.ink = ease(_from.ink,_to.ink,expand ? (t-delay)/.12 : t/.05);
    [self paintNotch];
}

- (void)showNotch:(NotchState)state animated:(BOOL)animated completion:(void (^)(void))completion {
    // Reserve a 112-point wing on each side of the camera for the source
    // and language pair, independent of changes to either string.
    CGFloat width = state == NotchExpanded ? NSWidth(self.bounds) :
        MIN(NSWidth(self.bounds),2*shoulder + _cameraWidth + (state == NotchListening ? 224 : 0));
    if (_docked && state == _notchState && _to.width == width) {
        if (_link && !animated) [self finishNotch];
        return;
    }
    _notchState = state;
    _from = _current;
    _to = (NotchFrame){width, state == NotchExpanded, state != NotchClosed, state == NotchExpanded};
    _completion = [completion copy];
    if (!_docked || !animated) { [self finishNotch]; return; }
    if (!_link && !_from.header && !_from.depth) _from.width = 2*shoulder + _cameraWidth;
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        _from.width = _to.width;
        _from.depth = _to.depth;
        if (!_to.depth) _from.ink = 0;
    }
    _began = CACurrentMediaTime();
    if (!_link) {
        NSScreen *screen = self.window.screen ?: NSScreen.mainScreen;
        _link = [screen displayLinkWithTarget:self selector:@selector(advanceNotch:)];
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    [self advanceNotch:_link];
}

- (BOOL)mouseDownCanMoveWindow { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect rect = self.bounds;
    if (!_docked) {
        NSBezierPath *tile = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect,0.5,0.5)
                                                         xRadius:19 yRadius:19];
        CGFloat opacity = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency ? 1 : 0.96;
        [[NSColor colorWithSRGBRed:0.05 green:0.05 blue:0.065 alpha:opacity] setFill];
        [tile fill];
        [[NSColor colorWithWhite:1 alpha:0.17] setStroke];
        [tile stroke];
        if (_floating) {
            [[NSColor colorWithWhite:1 alpha:0.32] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMidX(rect)-14,NSHeight(rect)-8,28,3)
                                             xRadius:1.5 yRadius:1.5] fill];
        }
        return;
    }
    rect = self.housing;
    if (NSHeight(rect) <= 0 || NSWidth(rect) <= 2*shoulder) return;
    [NSColor.blackColor setFill];
    [notchPath(rect) fill];
    // Keep all controls outside the camera housing.
    CGFloat margin = shoulder + 14 + 10*MIN(1,_current.depth);
    CGFloat room = (NSWidth(rect)-_cameraWidth)/2 - margin;
    if (_revealMenu || _menuHeight < 22 || room < 86 || !_mode.length) return;
    CGFloat mid = round(NSMaxY(rect) - _menuHeight/2);
    margin += NSMinX(rect);
    NSColor *accent = [NSColor colorWithSRGBRed:.74 green:.71 blue:1 alpha:_current.header];
    [accent setFill];
    if (_reviewing) {
        for (NSInteger i=0; i<2; i++)
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(margin+6*i,mid-5,3,10)
                                             xRadius:1 yRadius:1] fill];
        unsigned long long sec = _secondsBehind;
        NSString *offset = sec < 60 ? [NSString stringWithFormat:@"−%llus",sec] :
                                      [NSString stringWithFormat:@"−%llu:%02llu",sec/60,sec%60];
        [offset drawAtPoint:NSMakePoint(margin+17,mid-7) withAttributes:@{
            NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightSemibold],
            NSForegroundColorAttributeName:accent}];
        return;
    }
    int bars[] = {4,9,15,10,5};
    for (NSInteger i=0; i<5; i++) {
        NSRect b = NSMakeRect(margin+4*i,mid-bars[i]*.5,2,bars[i]);
        [[NSBezierPath bezierPathWithRoundedRect:b xRadius:1 yRadius:1] fill];
    }
    NSDictionary *info = @{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold],
                           NSForegroundColorAttributeName:accent};
    [_mode drawAtPoint:NSMakePoint(margin+26,mid-7) withAttributes:info];
    NSDictionary *lang = @{NSFontAttributeName:[NSFont systemFontOfSize:10 weight:NSFontWeightSemibold],
                           NSKernAttributeName:@0.55,NSForegroundColorAttributeName:[NSColor colorWithWhite:.67 alpha:_current.header]};
    NSString *right = _showHint ? @"↑  Scroll back" : _languages;
    [right drawAtPoint:NSMakePoint(NSWidth(self.bounds)-margin-(_replyButton ? 32 : 0)-ceil([right sizeWithAttributes:lang].width),mid-6)
             withAttributes:lang];
}
@end
