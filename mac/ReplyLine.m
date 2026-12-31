#import "Copilot.h"

static NSColor *mint(void) {
    return [NSColor colorWithSRGBRed:.57 green:.91 blue:.82 alpha:1];
}

static void drawReplyArrow(NSPoint center, NSColor *color) {
    NSImage *arrow = [[NSImage imageWithSystemSymbolName:@"arrowshape.turn.up.left.fill" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[color]]];
    [arrow drawInRect:NSMakeRect(center.x-7,center.y-6,14,12)];
}

@implementation ReplyButton {
    NSTrackingArea *_tracking;
    BOOL _hover;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event { _hover = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hover = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    NSPoint center = NSMakePoint(NSMidX(self.bounds),NSMidY(self.bounds));
    NSColor *accent = [NSColor colorWithSRGBRed:.76 green:.74 blue:1 alpha:1];
    [(_active ? mint() : [accent colorWithAlphaComponent:self.highlighted ? .4 : _hover ? .28 : .16]) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x-11,center.y-11,22,22)] fill];
    drawReplyArrow(center,_active ? NSColor.blackColor : accent);
}
@end

@implementation ReplyLine {
    NSTextField *_answer, *_translation;
    BOOL _pending;
}

- (NSTextField *)field:(CGFloat)size color:(NSColor *)color {
    NSTextField *field = [NSTextField wrappingLabelWithString:@""];
    field.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    field.textColor = color;
    field.maximumNumberOfLines = 2;
    field.lineBreakMode = NSLineBreakByWordWrapping;
    field.cell.truncatesLastVisibleLine = YES;
    field.alignment = NSTextAlignmentNatural;
    [self addSubview:field];
    return field;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _answer = [self field:17 color:mint()];
    _translation = [self field:15 color:NSColor.lightGrayColor];
    return self;
}
- (void)clear {
    self.hidden = YES;
    _answer.stringValue = _translation.stringValue = @"";
    self.toolTip = nil;
}
- (CGFloat)show:(NSString *)answer translation:(NSString *)translation pending:(BOOL)pending width:(CGFloat)width {
    _pending = pending;
    _answer.textColor = pending ? NSColor.lightGrayColor : mint();
    _answer.stringValue = answer;
    _translation.stringValue = translation ?: @"";
    self.toolTip = translation.length ? [NSString stringWithFormat:@"%@\n%@",answer,translation] : answer;
    CGFloat y = 12;
    for (NSTextField *field in @[_translation,_answer]) {
        field.hidden = !field.stringValue.length;
        if (field.hidden) continue;
        CGFloat h = ceil([field.cell cellSizeForBounds:NSMakeRect(0,0,width-24,CGFLOAT_MAX)].height);
        field.frame = NSMakeRect(24,y,width-24,h);
        y += h+3;
    }
    self.needsDisplay = YES;
    return y+6;
}
- (void)drawRect:(NSRect)dirty {
    [[NSColor colorWithWhite:1 alpha:.16] setFill];
    [NSBezierPath fillRect:NSMakeRect(0,NSHeight(self.bounds)-1,NSWidth(self.bounds),1)];
    drawReplyArrow(NSMakePoint(9,NSMaxY(_answer.frame)-10), _pending ? NSColor.lightGrayColor : mint());
}
@end
