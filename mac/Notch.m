#import "Notch.h"
#import "Surface.h"
#import <QuartzCore/QuartzCore.h>

@implementation CaptionScroll {
    CGFloat _movement;
    NSTimeInterval _last;
    BOOL _tracking, _stepped;
}
- (void)reset {
    _movement = _last = 0;
    _tracking = _stepped = NO;
}
- (NSInteger)stepX:(CGFloat)x y:(CGFloat)y precise:(BOOL)precise phase:(NSEventPhase)phase
          momentum:(NSEventPhase)momentum at:(NSTimeInterval)time {
    if (momentum != NSEventPhaseNone) return 0;
    if (phase & (NSEventPhaseCancelled|NSEventPhaseEnded)) {
        [self reset];
        return 0;
    }
    if (!precise && phase == NSEventPhaseNone)
        return fabs(y) > fabs(x) ? (y > 0 ? -1 : 1) : 0;
    if (phase & (NSEventPhaseMayBegin|NSEventPhaseBegan) ||
        (phase == NSEventPhaseNone && time - _last > .17)) {
        [self reset];
        _tracking = YES;
    }
    _last = time;
    if (!_tracking || _stepped || fabs(x) >= fabs(y)) return 0;
    _movement += y;
    if (fabs(_movement) < (precise ? 9 : 1)) return 0;
    _stepped = YES;
    return _movement > 0 ? -1 : 1;
}
@end

static const CGFloat tearDistance = 38;

@implementation CaptionDrag {
    NSPoint _rest, _start, _cursor, _lag, _target, _from;
    CGVector _speed;
    NSMutableArray<NSArray<NSNumber *> *> *_trail;
    CFTimeInterval _began, _last;
    CADisplayLink *_link;
    void (^_completion)(void);
}
- (BOOL)held { return _phase == DragPull || _phase == DragCarry; }
- (NSPoint)offset {
    return _phase == DragPull || _phase == DragRecoil ? NSMakePoint(_spot.x-_rest.x,_spot.y-_rest.y) : NSZeroPoint;
}
- (void)stop {
    [_link invalidate];
    _link = nil;
    _completion = nil;
}
- (void)cancel {
    [self stop];
    _phase = DragIdle;
}
- (void)run {
    _last = CACurrentMediaTime();
    if (_link) return;
    _link = [NSScreen.mainScreen displayLinkWithTarget:self selector:@selector(tick:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)tick:(CADisplayLink *)link { [self stepTo:CACurrentMediaTime()]; }

- (void)grab:(NSPoint)cursor spot:(NSPoint)spot rest:(NSPoint)rest docked:(BOOL)docked at:(NSTimeInterval)time {
    [self stop];
    _phase = docked ? DragPull : DragCarry;
    _spot = spot;
    _rest = docked ? rest : spot;
    _lag = NSZeroPoint;
    _speed = CGVectorMake(0,0);
    _cursor = cursor;
    // Catching captions as they spring back must not make them jump.
    _start = NSMakePoint(cursor.x-(_spot.x-_rest.x)/.3,cursor.y-(_spot.y-_rest.y)/.42);
    _trail = [NSMutableArray arrayWithObject:@[@(cursor.x),@(cursor.y),@(time)]];
}

- (void)moveTo:(NSPoint)cursor at:(NSTimeInterval)time {
    if (!self.held) return;
    _cursor = cursor;
    [_trail addObject:@[@(cursor.x),@(cursor.y),@(time)]];
    while (_trail.count > 2 && time-_trail[0][2].doubleValue > .08) [_trail removeObjectAtIndex:0];
    if (_phase == DragPull) {
        CGFloat x = cursor.x-_start.x, y = cursor.y-_start.y;
        if (hypot(x,y) < tearDistance) {
            // Resist at first, so a stray click can't knock the captions loose.
            _spot = NSMakePoint(_rest.x+x*.3,_rest.y+MIN(0,y*.42));
            if (_moved) _moved();
            return;
        }
        _phase = DragCarry;
        if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            // Catch up with the pointer over a few frames.
            _lag = NSMakePoint(_rest.x+x-_spot.x,_rest.y+y-_spot.y);
            [self run];
        }
        if (_tore) _tore();
    }
    [self follow];
}

- (void)follow {
    _spot = NSMakePoint(_rest.x+_cursor.x-_start.x-_lag.x,_rest.y+_cursor.y-_start.y-_lag.y);
    if (_moved) _moved();
}

- (NSPoint)throwAt:(NSTimeInterval)time {
    NSArray<NSNumber *> *a = _trail.firstObject, *b = _trail.lastObject;
    double span = b[2].doubleValue-a[2].doubleValue;
    BOOL still = span < .01 || time-b[2].doubleValue > .06;
    _speed = still ? CGVectorMake(0,0) : CGVectorMake((b[0].doubleValue-a[0].doubleValue)/span,(b[1].doubleValue-a[1].doubleValue)/span);
    return NSMakePoint(_spot.x+_speed.dx*.12,_spot.y+_speed.dy*.12);
}

- (void)glideTo:(NSPoint)target completion:(void (^)(void))completion {
    _phase = _phase == DragPull ? DragRecoil : DragGlide;
    _target = target;
    _from = _spot;
    _completion = [completion copy];
    _began = CACurrentMediaTime();
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion || NSEqualPoints(_spot,target)) [self arrive];
    else [self run];
}

- (void)arrive {
    _spot = _target;
    if (_moved) _moved();
    void (^done)(void) = _completion;
    [self cancel];
    if (done) done();
}

// Critically damped, so a throw carries its speed and never wobbles.
static CGFloat spring(CGFloat from, CGFloat to, CGFloat speed, double t) {
    const double w = 21;
    return to + (from-to + (speed + w*(from-to))*t)*exp(-w*t);
}

- (void)stepTo:(CFTimeInterval)now {
    if (_phase == DragCarry) {
        CGFloat keep = pow(.72,MAX(0,now-_last)*60);
        _last = now;
        _lag = NSMakePoint(_lag.x*keep,_lag.y*keep);
        if (hypot(_lag.x,_lag.y) < .3) {
            _lag = NSZeroPoint;
            [self stop];
        }
        [self follow];
    } else if (_phase != DragIdle && _phase != DragPull) {
        double t = now-_began;
        NSPoint p = NSMakePoint(spring(_from.x,_target.x,_speed.dx,t),spring(_from.y,_target.y,_speed.dy,t));
        if (t > .5 || (t > .1 && hypot(p.x-_target.x,p.y-_target.y) < .6)) { [self arrive]; return; }
        _spot = p;
        if (_moved) _moved();
    }
}
@end

NSUInteger nearestArea(NSPoint spot, NSSize size, const CaptionArea *areas, NSUInteger count) {
    NSPoint center = NSMakePoint(spot.x+size.width/2,spot.y-size.height/2);
    NSUInteger best = 0;
    CGFloat nearest = CGFLOAT_MAX;
    for (NSUInteger i=0; i<count; i++) {
        NSRect r = areas[i].visible;
        CGFloat x = MAX(MAX(NSMinX(r)-center.x,center.x-NSMaxX(r)),0), y = MAX(MAX(NSMinY(r)-center.y,center.y-NSMaxY(r)),0);
        if (hypot(x,y) < nearest) { nearest = hypot(x,y); best = i; }
    }
    return best;
}

// Stay clear of the menu bar above and leave room for the controls below.
NSPoint keepInside(NSPoint spot, NSSize size, NSRect visible) {
    return NSMakePoint(round(MAX(NSMinX(visible)+12,MIN(spot.x,NSMaxX(visible)-size.width-12))),
                       round(MIN(NSMaxY(visible)-10,MAX(spot.y,NSMinY(visible)+size.height+48))));
}

// Dock near a display's top center. Anywhere else, stay put.
BOOL landCaptions(NSPoint *spot, NSSize size, const CaptionArea *areas, NSUInteger count, NSUInteger *area) {
    *area = nearestArea(*spot,size,areas,count);
    NSPoint dock = areas[*area].dock;
    BOOL docks = fabs(spot->x-dock.x) < 120 && dock.y-spot->y < 62;
    *spot = docks ? dock : keepInside(*spot,size,areas[*area].visible);
    return docks;
}

@implementation DockOutline
- (void)setNear:(BOOL)near {
    if (_near == near) return;
    _near = near;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *edge = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,1.5,1.5) xRadius:18 yRadius:18];
    edge.lineWidth = 3;
    NSColor *lilac = [NSColor colorWithSRGBRed:.75 green:.73 blue:1 alpha:1];
    [(_near ? [lilac colorWithAlphaComponent:.34] : [NSColor colorWithSRGBRed:.08 green:.07 blue:.16 alpha:.36]) setFill];
    [edge fill];
    if (!_near) [edge setLineDash:(CGFloat[]){9,6} count:2 phase:0];
    [(_near ? lilac : [NSColor colorWithWhite:1 alpha:.75]) setStroke];
    [edge stroke];
}
@end

@implementation CaptionPanel {
    CaptionScroll *_gesture;
}
- (void)setScrollEnabled:(BOOL)enabled {
    if (!_gesture && enabled) _gesture = CaptionScroll.new;
    if (!enabled) [_gesture reset];
    _scrollEnabled = enabled;
}
- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeScrollWheel && _scrollEnabled && !self.ignoresMouseEvents &&
        !(event.modifierFlags & (NSEventModifierFlagControl|NSEventModifierFlagOption|NSEventModifierFlagCommand))) {
        NSInteger step = [_gesture stepX:event.scrollingDeltaX y:event.scrollingDeltaY
                                  precise:event.hasPreciseScrollingDeltas phase:event.phase
                                 momentum:event.momentumPhase at:event.timestamp];
        if (step && self.navigate) self.navigate(step);
        return;
    }
    if (_pointer && (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeLeftMouseDragged ||
                     event.type == NSEventTypeLeftMouseUp)) {
        // The panel moves under the pointer, so its own coordinates go stale.
        CGPoint p = CGEventGetLocation(event.CGEvent);
        if (_pointer(event,NSMakePoint(p.x,NSMaxY(NSScreen.screens.firstObject.frame)-p.y))) return;
    }
    [super sendEvent:event];
}
@end

@implementation CaptionBar
- (void)drawRect:(NSRect)dirty {
    if (!_floating) return;
    NSRect r = self.bounds;
    NSBezierPath *tile = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r,.5,.5) xRadius:NSHeight(r)/2 yRadius:NSHeight(r)/2];
    [[NSColor colorWithSRGBRed:.05 green:.05 blue:.065 alpha:1] setFill];
    [tile fill];
    [[NSColor colorWithWhite:1 alpha:.17] setStroke];
    [tile stroke];
    NSDictionary *style = languageStyle(1);
    [_languages drawAtPoint:NSMakePoint(NSMaxX(r)-13-ceil([_languages sizeWithAttributes:style].width),NSMidY(r)-6) withAttributes:style];
}
@end

@implementation LiveButton {
@protected
    NSTrackingArea *_tracking;
    BOOL _hover;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event { _hover = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hover = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect r = NSInsetRect(self.bounds,3,4);
    NSColor *accent = [NSColor colorWithSRGBRed:.77 green:.75 blue:1 alpha:1];
    [[accent colorWithAlphaComponent:self.highlighted ? .34 : _hover ? .25 : .16] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:11 yRadius:11] fill];
    [accent setFill];
    CGFloat x = self.title.length ? NSMinX(r)+10 : NSMidX(r)-3.5, y = NSMidY(r);
    if (_pauses) {
        for (NSInteger i=0; i<2; i++)
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x+4.2*i,y-4,2.6,8) xRadius:.9 yRadius:.9] fill];
    } else {
        NSBezierPath *arrow = NSBezierPath.bezierPath;
        [arrow moveToPoint:NSMakePoint(x,y-3.5)];
        [arrow lineToPoint:NSMakePoint(x+5,y)];
        [arrow lineToPoint:NSMakePoint(x,y+3.5)];
        [arrow closePath];
        [arrow fill];
        [NSBezierPath fillRect:NSMakeRect(x+6,y-3.5,1.5,7)];
    }
    [self.title drawAtPoint:NSMakePoint(x+12,y-7)
        withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold],
                         NSForegroundColorAttributeName:accent}];
}
@end

@implementation ReturnButton
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(self.bounds,.5,.5)];
    [(_hover ? [NSColor colorWithSRGBRed:.42 green:.36 blue:.82 alpha:1] : [NSColor colorWithSRGBRed:.15 green:.145 blue:.185 alpha:1]) setFill];
    [circle fill];
    [[NSColor colorWithWhite:1 alpha:self.highlighted ? .4 : .2] setStroke];
    [circle stroke];
    NSImageSymbolConfiguration *style = [[NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightSemibold]
        configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[NSColor.whiteColor]]];
    NSImage *icon = [[NSImage imageWithSystemSymbolName:@"arrow.up.to.line" accessibilityDescription:nil] imageWithSymbolConfiguration:style];
    NSSize size = icon.size;
    [icon drawInRect:NSMakeRect(NSMidX(self.bounds)-size.width/2,NSMidY(self.bounds)-size.height/2,size.width,size.height)
            fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}
@end
