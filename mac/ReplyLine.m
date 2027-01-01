#import "Copilot.h"

static NSColor *mint(void) {
    return [NSColor colorWithSRGBRed:.57 green:.91 blue:.82 alpha:1];
}

static void drawReplyIcon(NSString *name, NSPoint center, NSColor *color) {
    NSImage *icon = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[color]]];
    [icon drawInRect:NSMakeRect(center.x-7,center.y-6,14,12) fromRect:NSZeroRect
           operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}

@implementation ReplyButton {
@protected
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
    drawReplyIcon(@"arrowshape.turn.up.left.fill",center,_active ? NSColor.blackColor : accent);
}
@end

#ifdef GLANCE_TEST
static NSPasteboard *replyTestBoard;
#endif

@interface ReplyRow : ReplyButton
@property NSTextField *label;
@property NSTimer *feedback;
@end

@implementation ReplyRow {
    BOOL _spoken;
}
- (instancetype)initSpoken:(BOOL)spoken {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _spoken = spoken;
    self.bordered = NO;
    self.title = @"";
    self.target = self;
    self.action = @selector(copyLine:);
    _label = [NSTextField wrappingLabelWithString:@""];
    _label.font = [NSFont systemFontOfSize:spoken ? 17 : 15 weight:NSFontWeightMedium];
    _label.maximumNumberOfLines = 2;
    _label.lineBreakMode = NSLineBreakByWordWrapping;
    _label.cell.truncatesLastVisibleLine = YES;
    _label.alignment = NSTextAlignmentNatural;
    [self addSubview:_label];
    return self;
}
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point] ? self : nil; }
- (void)resetCursorRects {
    if (self.enabled) [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor];
}
- (void)clearFeedback {
    [_feedback invalidate];
    _feedback = nil;
    self.needsDisplay = YES;
}
- (void)copyLine:(id)sender {
    if (!self.enabled || self.hidden || !_label.stringValue.length) return;
#ifdef GLANCE_TEST
    NSPasteboard *board = replyTestBoard;
#else
    NSPasteboard *board = NSPasteboard.generalPasteboard;
#endif
    [board clearContents];
    if (![board setString:_label.stringValue forType:NSPasteboardTypeString]) return;
    for (ReplyRow *row in self.superview.subviews) if ([row isKindOfClass:ReplyRow.class]) [row clearFeedback];
    __weak ReplyRow *weak = self;
    _feedback = [NSTimer scheduledTimerWithTimeInterval:1.1 repeats:NO block:^(NSTimer *timer) {
        [weak clearFeedback];
    }];
    self.needsDisplay = YES;
}
- (void)show:(NSString *)text action:(NSString *)action {
    if (![_label.stringValue isEqual:text]) {
        [self clearFeedback];
        _label.stringValue = text ?: @"";
    }
    self.hidden = !text.length;
    if (self.hidden) _hover = NO;
    self.enabled = text.length && action;
    self.toolTip = self.enabled ? [NSString stringWithFormat:@"%@\n%@",action,text] : nil;
    self.accessibilityLabel = self.toolTip ?: _label.stringValue;
    [self.window invalidateCursorRectsForView:self];
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    if (self.enabled && (_hover || _feedback)) {
        [[mint() colorWithAlphaComponent:self.highlighted ? .18 : .085] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7 yRadius:7] fill];
        if (!_feedback) drawReplyIcon(@"doc.on.doc",NSMakePoint(NSWidth(self.bounds)-15,NSMidY(self.bounds)),mint());
    }
    NSPoint leading = NSMakePoint(10,self.flipped ? 13 : NSHeight(self.bounds)-13);
    if (_feedback) drawReplyIcon(@"checkmark",leading,mint());
    else if (_spoken) drawReplyIcon(@"arrowshape.turn.up.left.fill",leading,_label.textColor);
}
@end

@implementation ReplyLine {
    ReplyRow *_answer, *_translation;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _answer = [[ReplyRow alloc] initSpoken:YES];
    _translation = [[ReplyRow alloc] initSpoken:NO];
    _translation.label.textColor = NSColor.lightGrayColor;
    [self addSubview:_answer];
    [self addSubview:_translation];
    return self;
}
- (void)clear {
    self.hidden = YES;
    [_answer show:nil action:nil];
    [_translation show:nil action:nil];
}
- (CGFloat)show:(NSString *)answer translation:(NSString *)translation state:(ReplyState)state
          width:(CGFloat)width minimum:(CGFloat)minimum {
    _answer.label.textColor = state == ReplyWaiting || state == ReplyFailed ? NSColor.lightGrayColor : mint();
    [_answer show:answer action:state == ReplyReady ? @"Copy reply" : nil];
    [_translation show:translation action:state == ReplyReady ? @"Copy translation" : nil];
    CGFloat y = 8;
    for (ReplyRow *row in @[_translation,_answer]) {
        if (row.hidden) continue;
        CGFloat h = ceil([row.label.cell cellSizeForBounds:NSMakeRect(0,0,width-52,CGFLOAT_MAX)].height);
        row.frame = NSMakeRect(0,y,width,h+6);
        row.label.frame = NSMakeRect(24,3,width-52,h);
        y += h+6;
    }
    // Keep a shorter reply at the top of the space an earlier one needed.
    CGFloat height = MAX(minimum,y+8);
    for (ReplyRow *row in @[_translation,_answer])
        if (!row.hidden) [row setFrameOrigin:NSMakePoint(0,NSMinY(row.frame)+height-y-8)];
    self.needsDisplay = YES;
    return height;
}
- (void)drawRect:(NSRect)dirty {
    [[NSColor colorWithWhite:1 alpha:.16] setFill];
    [NSBezierPath fillRect:NSMakeRect(0,NSHeight(self.bounds)-1,NSWidth(self.bounds),1)];
}
@end
