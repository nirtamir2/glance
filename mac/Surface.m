// Paint the camera housing and the caption background in one pass. Coordinates
// are AppKit points with y increasing from the bottom edge of the caption.
#import "Surface.h"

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

@implementation CaptionSurface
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
    if (_revealMenu) rect.size.height -= _menuHeight;
    [NSColor.blackColor setFill];
    [notchPath(rect) fill];
    // Keep all controls outside the camera housing.
    CGFloat margin = shoulder + 24;
    CGFloat room = (NSWidth(rect)-_cameraWidth)/2 - margin;
    if (_revealMenu || _menuHeight < 22 || room < 108 || !_mode.length) return;
    CGFloat mid = round(NSHeight(rect) - _menuHeight/2);
    NSColor *accent = [NSColor colorWithSRGBRed:.74 green:.71 blue:1 alpha:1];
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
                           NSKernAttributeName:@0.55,NSForegroundColorAttributeName:[NSColor colorWithWhite:.67 alpha:1]};
    NSString *right = _showHint ? @"↑  Scroll back" : _languages;
    [right drawAtPoint:NSMakePoint(NSWidth(rect)-margin-(_replyButton ? 32 : 0)-ceil([right sizeWithAttributes:lang].width),mid-6)
             withAttributes:lang];
}
@end
