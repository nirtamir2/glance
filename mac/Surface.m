// Paint the camera housing and the caption background in one pass. Coordinates
// are AppKit points with y increasing from the bottom edge of the caption.
#import "Surface.h"
#import <QuartzCore/QuartzCore.h>

NSBezierPath *notchPath(NSRect bounds) {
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

// One side of the outline while captions stretch away from the header or land
// under it. Distances run down from the top edge and out from the center.
static void neckSide(NSPoint *p, CGFloat side, NSRect r, CGFloat head, CGFloat top, NSPoint pull) {
    CGFloat c = 0.55228475, a = head/2, b = NSWidth(r)/2 - shoulder;
    CGFloat depth = NSHeight(r) - top, under = top + pull.y, end = under + depth;
    CGFloat corner = MAX(.01,MIN(17,depth/2)), fillet = MIN(11,MIN(depth/2,MAX(top,pull.y)));
    CGFloat neck = MIN(a,b-(corner+fillet)*MIN(1,pull.y/7)) - pull.y*.9;
    CGFloat k = MIN(1,MAX(0,(b-neck)/(corner+fillet))), base = MIN(24-5*k,depth*.45+top*.45*(1-k));
    CGFloat low = MAX(shoulder,under-fillet*k);
    CGFloat bend = MAX(shoulder,MIN(top-MIN(top*.6,pull.y*1.3),low)), mid = (bend+low)/2;
    NSPoint (^header)(CGFloat,CGFloat) = ^(CGFloat x, CGFloat y) { return NSMakePoint(NSMidX(r)+side*x,NSMaxY(r)-y); };
    NSPoint (^caption)(CGFloat,CGFloat) = ^(CGFloat x, CGFloat y) { return NSMakePoint(NSMidX(r)+pull.x+side*x,NSMaxY(r)-y); };
    __block NSInteger i = 0;
    p[i++] = header(a+shoulder,0);
    void (^curve)(NSPoint,NSPoint,NSPoint) = ^(NSPoint one, NSPoint two, NSPoint to) { p[i++] = one; p[i++] = two; p[i++] = to; };
    void (^line)(NSPoint) = ^(NSPoint to) { curve(p[i-1],to,to); };
    void (^turn)(NSPoint,NSPoint) = ^(NSPoint at, NSPoint to) {
        NSPoint from = p[i-1];
        curve(NSMakePoint(from.x+c*(at.x-from.x),from.y+c*(at.y-from.y)),
              NSMakePoint(to.x+c*(at.x-to.x),to.y+c*(at.y-to.y)),to);
    };
    turn(header(a,0),header(a,shoulder));
    line(header(a,bend));
    curve(header(a,mid),caption(neck,mid),caption(neck,low));
    turn(caption(neck,under),caption(neck+fillet*k,under));
    line(caption(b-corner*k,under));
    turn(caption(b,under),caption(b,MAX(shoulder,under+corner*k)));
    line(caption(b,MAX(shoulder,end-base)));
    turn(caption(b,end),caption(b-base,end));
}

static NSBezierPath *neckPath(NSRect r, CGFloat head, CGFloat top, NSPoint pull) {
    NSPoint left[25], right[25];
    neckSide(left,-1,r,head,top,pull);
    neckSide(right,1,r,head,top,pull);
    NSBezierPath *p = NSBezierPath.bezierPath;
    [p moveToPoint:left[0]];
    for (NSInteger i=0; i<24; i+=3) [p curveToPoint:left[i+3] controlPoint1:left[i+1] controlPoint2:left[i+2]];
    [p lineToPoint:right[24]];
    for (NSInteger i=24; i>0; i-=3) [p curveToPoint:right[i-3] controlPoint1:right[i-1] controlPoint2:right[i-2]];
    [p closePath];
    return p;
}

static NSDictionary *modeStyle(CGFloat alpha) {
    return @{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold],
             NSForegroundColorAttributeName:[NSColor colorWithSRGBRed:.74 green:.71 blue:1 alpha:alpha]};
}
NSDictionary *languageStyle(CGFloat alpha) {
    return @{NSFontAttributeName:[NSFont systemFontOfSize:10 weight:NSFontWeightSemibold],
             NSKernAttributeName:@0.55,NSForegroundColorAttributeName:[NSColor colorWithWhite:.67 alpha:alpha]};
}

@implementation InputBars {
    int heights[5];
}
- (BOOL)sample:(float)level {
    int next = 2 + (int)roundf(14 * fminf(1,fmaxf(0,level)));
    BOOL changed = NO;
    for (int i = 0; i < 5; i++) {
        int h = i == 4 ? next : heights[i+1];
        changed |= heights[i] != h;
        heights[i] = h;
    }
    return changed;
}
- (void)drawAt:(NSPoint)origin {
    for (int i = 0; i < 5; i++) {
        CGFloat height = MAX(2,heights[i]);
        NSRect b = NSMakeRect(origin.x+4*i,origin.y-height*.5,2,height);
        [[NSBezierPath bezierPathWithRoundedRect:b xRadius:1 yRadius:1] fill];
    }
}
@end

// Keep the camera, listening strip and full panel on one continuous path.
// Each transition samples the last painted frame, including during a reversal.
// The neck goes from the camera's width to the full width of the captions.
typedef struct { CGFloat width, depth, header, ink, neck; } NotchFrame;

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
    NSRect bounds = _canvas;
    CGFloat width = MIN(_current.width, NSWidth(bounds));
    CGFloat height = _menuHeight + _current.depth * (NSHeight(bounds)-_menuHeight-notchBleed);
    return NSMakeRect(NSMidX(bounds)-width/2, NSMaxY(bounds)-height,
                      width, MAX(0,height-(_revealMenu ? _menuHeight : 0)));
}

- (NSBezierPath *)outline {
    NSRect r = self.housing;
    if (_revealMenu || (NSEqualPoints(_pull,NSZeroPoint) && _current.neck == 1)) return notchPath(r);
    CGFloat full = NSWidth(r) - 2*shoulder, camera = MAX(_cameraWidth,90);
    return neckPath(r,camera+(full-camera)*_current.neck,_menuHeight,_pull);
}

- (void)setPull:(NSPoint)pull {
    if (NSEqualPoints(_pull,pull)) return;
    _pull = pull;
    [self paintNotch];
}

- (void)paintNotch {
    _captionBody.alphaValue = _docked ? _current.ink : 1;
    _captionBody.hidden = _docked && !_current.ink;
    // Clip both captions and controls to the moving shoulders. Remove the
    // mask at rest so live words have no per-frame compositing cost.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_docked && (_link || !NSEqualPoints(_pull,NSZeroPoint))) {
        CAShapeLayer *mask = (CAShapeLayer *)self.layer.mask ?: CAShapeLayer.layer;
        mask.frame = mask.bounds = self.bounds;
        mask.path = self.outline.CGPath;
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
    _current.neck = ease(_from.neck,_to.neck,shape);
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
    // Both wings match the wider side, so the strip stays centered on the camera.
    CGFloat signal = _showModeWhenQuiet ? 26 + ceil([_mode sizeWithAttributes:modeStyle(1)].width) : 18;
    CGFloat pair = _trailing ?: ceil([_languages sizeWithAttributes:languageStyle(1)].width);
    CGFloat wing = MAX(_cameraWidth ? 66 : 86,20 + MAX(signal,pair));
    CGFloat width = state == NotchExpanded ? NSWidth(_canvas) :
        MIN(NSWidth(_canvas),2*shoulder + _cameraWidth + (state == NotchListening ? 2*wing : 0));
    if (_docked && state == _notchState && _to.width == width) {
        if (_link && !animated) [self finishNotch];
        return;
    }
    _notchState = state;
    _from = _current;
    _to = (NotchFrame){width, state == NotchExpanded, state != NotchClosed, state == NotchExpanded, 1};
    if (!_from.depth) _from.neck = 1;
    _completion = [completion copy];
    if (!_docked || !animated) { [self finishNotch]; return; }
    if (!_link && !_from.header && !_from.depth) _from.width = 2*shoulder + _cameraWidth;
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        _from.width = _to.width;
        _from.depth = _to.depth;
        if (!_to.depth) _from.ink = 0;
    }
    [self animateNotch];
}

// Captions that land at the top are already open, so only the header grows.
- (void)attach {
    if (!_docked || _notchState != NotchExpanded || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    _from = _current = (NotchFrame){_to.width,1,0,1,0};
    [self animateNotch];
}

- (void)animateNotch {
    _began = CACurrentMediaTime();
    if (!_link) {
        NSScreen *screen = self.window.screen ?: NSScreen.mainScreen;
        _link = [screen displayLinkWithTarget:self selector:@selector(advanceNotch:)];
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    [self advanceNotch:_link];
}

- (void)drawRect:(NSRect)dirty {
    if (!_docked) {
        NSRect rect = _captionBody.frame;
        NSBezierPath *tile = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect,0.5,0.5)
                                                         xRadius:19 yRadius:19];
        CGFloat opacity = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency ? 1 : 0.96;
        [[NSColor colorWithSRGBRed:0.05 green:0.05 blue:0.065 alpha:opacity] setFill];
        [tile fill];
        [[NSColor colorWithWhite:1 alpha:0.17] setStroke];
        [tile stroke];
        if (_floating) {
            [[NSColor colorWithWhite:1 alpha:0.32] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMidX(rect)-14,NSMaxY(rect)-8,28,3)
                                             xRadius:1.5 yRadius:1.5] fill];
        }
        return;
    }
    NSRect rect = self.housing;
    if (NSHeight(rect) <= 0 || NSWidth(rect) <= 2*shoulder) return;
    [NSColor.blackColor setFill];
    [self.outline fill];
    // Keep everything outside the camera housing. Leave out what doesn't fit.
    CGFloat margin = shoulder + 14, left = NSMinX(rect) + margin, right = NSMaxX(rect) - margin - _trailing;
    CGFloat camera = _cameraWidth/2 + 3, leftEnd = NSMidX(rect) - camera, rightStart = NSMidX(rect) + camera;
    if (_revealMenu || _menuHeight < 22 || left+18 > leftEnd || !_mode.length) return;
    CGFloat mid = round(NSMaxY(rect) - _menuHeight/2);
    NSColor *accent = [NSColor colorWithSRGBRed:.74 green:.71 blue:1 alpha:_current.header];
    [accent setFill];
    if (_reviewing) {
        for (NSInteger i=0; i<2; i++)
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(left+6*i,mid-5,3,10)
                                             xRadius:1 yRadius:1] fill];
        unsigned long long sec = _secondsBehind;
        NSString *offset = sec < 60 ? [NSString stringWithFormat:@"−%llus",sec] :
                                      [NSString stringWithFormat:@"−%llu:%02llu",sec/60,sec%60];
        [offset drawAtPoint:NSMakePoint(left+17,mid-7) withAttributes:@{
            NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightSemibold],
            NSForegroundColorAttributeName:accent}];
        return;
    }
    if (_meter) [_meter drawAt:NSMakePoint(left,mid)];
    else {
        int bars[] = {4,9,15,10,5};
        for (NSInteger i=0; i<5; i++) {
            NSRect b = NSMakeRect(left+4*i,mid-bars[i]*.5,2,bars[i]);
            [[NSBezierPath bezierPathWithRoundedRect:b xRadius:1 yRadius:1] fill];
        }
    }
    // Keep the activity label while starting or suggesting, even in the quiet strip.
    NSDictionary *info = modeStyle(_showModeWhenQuiet ? _current.header : MIN(_current.header,_current.ink));
    if (left+26+[_mode sizeWithAttributes:info].width <= leftEnd)
        [_mode drawAtPoint:NSMakePoint(left+26,mid-7) withAttributes:info];
    NSDictionary *style = languageStyle(_current.header);
    NSString *pair = _showHint ? @"↑ Earlier" : _languages;
    CGFloat x = right - ceil([pair sizeWithAttributes:style].width);
    if (x < rightStart) {
        pair = [pair componentsSeparatedByString:@" "].lastObject;
        x = right - ceil([pair sizeWithAttributes:style].width);
    }
    if (x >= rightStart) [pair drawAtPoint:NSMakePoint(x,mid-6) withAttributes:style];
}
@end
