#import "Glance.h"
#import "PanelMotion.h"
#import <QuartzCore/QuartzCore.h>

// The reader mirrors committed lines only while open. Pause freezes even late
// translations. Returning to live requests a fresh snapshot from the session.
@interface TranscriptReader : NSObject <NSWindowDelegate>
@property NSPanel *window;
@property NSScrollView *scroll;
@property NSTextView *text;
@property NSTextField *status;
@property NSButton *follow;
@property NSMutableArray<NSNumber *> *offsets, *speakers;
@property PanelMotion *motion;
@property BOOL paused, listening, pendingScroll;
@property CGFloat lastOrigin;
@property NSUInteger count;
@end

@implementation TranscriptReader
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _window = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,490,408)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable|
                  NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    _window.title = @"Glance · Transcript";
    _window.delegate = self;
    _window.hidesOnDeactivate = NO;
    _window.releasedWhenClosed = NO;
    _window.level = NSFloatingWindowLevel;
    _window.contentMinSize = NSMakeSize(360,220);
    _window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    _window.backgroundColor = [NSColor colorWithWhite:.085 alpha:1];
    _window.animationBehavior = NSWindowAnimationBehaviorNone;
    [_window center];
    [_window setFrameAutosaveName:@"GlanceTranscript"];
    _motion = PanelMotion.new;
    NSView *content = _window.contentView;
    content.wantsLayer = YES;
    content.layer.backgroundColor = _window.backgroundColor.CGColor;
    CGFloat width = NSWidth(content.bounds);
    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,54,width,NSHeight(content.bounds)-54)];
    _scroll.hasVerticalScroller = YES;
    _scroll.drawsBackground = NO;
    _scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _text = [[NSTextView alloc] initWithFrame:_scroll.contentView.bounds];
    _text.editable = NO;
    _text.selectable = YES;
    _text.drawsBackground = NO;
    _text.verticallyResizable = YES;
    _text.horizontallyResizable = NO;
    _text.autoresizingMask = NSViewWidthSizable;
    _text.textContainer.widthTracksTextView = YES;
    _text.textContainerInset = NSMakeSize(15,14);
    _text.allowsUndo = NO;
    [_text setAccessibilityLabel:@"Completed captions"];
    _scroll.documentView = _text;
    [content addSubview:_scroll];
    NSBox *divider = [[NSBox alloc] initWithFrame:NSMakeRect(18,53,width-36,1)];
    divider.boxType = NSBoxSeparator;
    divider.autoresizingMask = NSViewWidthSizable;
    [content addSubview:divider];
    _status = [NSTextField labelWithString:@""];
    _status.frame = NSMakeRect(18,18,200,18);
    _status.textColor = NSColor.secondaryLabelColor;
    _status.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    [content addSubview:_status];
    _follow = [NSButton buttonWithTitle:@"Pause scrolling" target:self action:@selector(toggleFollow:)];
    _follow.frame = NSMakeRect(width-160,10,146,34);
    _follow.bordered = NO;
    _follow.wantsLayer = YES;
    _follow.layer.cornerRadius = 9;
    _follow.layer.cornerCurve = kCACornerCurveContinuous;
    _follow.autoresizingMask = NSViewMinXMargin;
    [content addSubview:_follow];
    _offsets = NSMutableArray.array;
    _speakers = NSMutableArray.array;
    // Wheel, trackpad, scrollbar and keyboard navigation all move the clip view.
    _scroll.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrolled:)
        name:NSViewBoundsDidChangeNotification object:_scroll.contentView];
    return self;
}

- (void)refresh {
    NSUInteger unread = _count > _offsets.count ? _count - _offsets.count : 0;
    if (_paused) {
        _status.stringValue = unread ? [NSString stringWithFormat:@"Paused · %lu new",(unsigned long)unread] : @"Scrolling paused";
    } else if (!_count) {
        _status.stringValue = _listening ? @"Waiting for speech…" : @"No transcript yet";
    } else {
        _status.stringValue = [NSString stringWithFormat:@"%@ · %lu caption%@",_listening ? @"Live" : @"Stopped",
                               (unsigned long)_count,_count == 1 ? @"" : @"s"];
    }
    NSString *label = _paused ? (_listening ? @"Back to live" : @"Show latest") : @"Pause scrolling";
    NSColor *accent = [NSColor colorWithSRGBRed:.76 green:.74 blue:1 alpha:1];
    _follow.layer.backgroundColor = (_paused ? accent : [NSColor colorWithWhite:.17 alpha:1]).CGColor;
    _follow.attributedTitle = [[NSAttributedString alloc] initWithString:label attributes:@{
        NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName:_paused ? [NSColor colorWithWhite:.1 alpha:1] : accent}];
    [_follow setAccessibilityLabel:label];
    _follow.hidden = !_paused && !_listening;
}
- (void)clear {
    _lastOrigin = 0;
    _text.string = @"";
    [_offsets removeAllObjects];
    [_speakers removeAllObjects];
    _paused = NO;
    [self refresh];
}
- (void)toggleFollow:(id)sender {
    if (_paused) post(ReadTranscript,0,nil);
    else { _paused = YES; [self refresh]; }
}
- (void)scrolled:(NSNotification *)note {
    NSRect visible = _scroll.documentVisibleRect;
    BOOL movedUp = NSMinY(visible) < _lastOrigin;
    _lastOrigin = NSMinY(visible);
    if (_listening && !_paused && movedUp && !_window.inLiveResize &&
        NSMaxY(visible) < NSHeight(_text.bounds)-4)
        [self toggleFollow:nil];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    [_motion dismiss:sender.contentView completion:^{ [sender close]; }];
    return NO;
}
- (void)windowWillClose:(NSNotification *)note {
    [_motion reset:_window.contentView];
    [self clear];
}

- (void)setRow:(NSUInteger)index speaker:(NSUInteger)speaker original:(NSString *)original translated:(NSString *)hebrew {
    if (_paused || index > _offsets.count) return;
    NSTextStorage *store = _text.textStorage;
    NSMutableAttributedString *pair = NSMutableAttributedString.new;
    // Name a turn once, above its first line and on the side it starts from.
    BOOL turn = speaker && (!index || _speakers[index-1].unsignedIntegerValue != speaker);
    if (turn) {
        NSMutableParagraphStyle *style = NSMutableParagraphStyle.new;
        style.alignment = rightToLeft(original) ? NSTextAlignmentRight : NSTextAlignmentLeft;
        style.paragraphSpacing = 3;
        [pair appendAttributedString:[[NSAttributedString alloc] initWithString:speaker == 2 ? @"Me\n" : @"Them\n"
            attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightSemibold],
                         NSForegroundColorAttributeName:NSColor.secondaryLabelColor,NSParagraphStyleAttributeName:style}]];
    }
    NSUInteger named = pair.length;
    for (NSString *line in @[original,hebrew]) {
        if (!line.length) continue;
        BOOL secondary = pair.length > named;
        NSMutableParagraphStyle *style = NSMutableParagraphStyle.new;
        style.alignment = NSTextAlignmentNatural;
        style.paragraphSpacing = secondary || !hebrew.length ? 15 : 4;
        style.lineSpacing = 2;
        NSColor *ink = secondary ? [NSColor colorWithSRGBRed:.76 green:.74 blue:1 alpha:1] : NSColor.labelColor;
        [pair appendAttributedString:[[NSAttributedString alloc] initWithString:[line stringByAppendingString:@"\n"]
            attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:secondary ? 16 : 18 weight:NSFontWeightMedium],
                         NSForegroundColorAttributeName:ink,NSParagraphStyleAttributeName:style}]];
    }
    if (index == _offsets.count) {
        [_offsets addObject:@(store.length)];
        [_speakers addObject:@(speaker)];
    }
    NSUInteger start = _offsets[index].unsignedIntegerValue;
    NSUInteger end = index+1 < _offsets.count ? _offsets[index+1].unsignedIntegerValue : store.length;
    [store replaceCharactersInRange:NSMakeRange(start,end-start) withAttributedString:pair];
    for (NSUInteger i=index+1; i<_offsets.count; i++)
        _offsets[i] = @(_offsets[i].unsignedIntegerValue - (end-start) + pair.length);
    if (_pendingScroll) return;
    _pendingScroll = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.pendingScroll = NO;
        if (self.paused) return;
        // Measure the new line first. Otherwise a transcript that has only
        // just outgrown the window stays at the top.
        [self.text layoutSubtreeIfNeeded];
        [self.text scrollPoint:NSMakePoint(0,NSHeight(self.text.bounds))];
    });
}
@end

static TranscriptReader *reader;
static NSUInteger available;
static BOOL listening;

void updateReader(BOOL live, NSUInteger count) {
    listening = live;
    available = count;
    reader.listening = live;
    reader.count = count;
    [reader refresh];
}

bool gc_reader_open(void) {
    @autoreleasepool {
        if (!reader) reader = TranscriptReader.new;
        NSPanel *window = reader.window;
        BOOL show = !window.visible || reader.motion.closing;
        BOOL load = show || reader.paused;
        if (load) [reader clear];
        updateReader(listening,available);
        [window makeKeyAndOrderFront:nil];
        if (show) [reader.motion show:window.contentView from:NSMakePoint(NSMidX(window.contentView.bounds),NSHeight(window.contentView.bounds))];
        return load;
    }
}

void gc_reader_reset(void) { @autoreleasepool { [reader clear]; } }
void gc_reader_row(uint64_t index,uint64_t speaker,const uint8_t *bytes,size_t len,const uint8_t *second,size_t n) {
    @autoreleasepool {
        if (!reader.window.visible || reader.paused || reader.motion.closing) return;
        [reader setRow:index speaker:speaker original:[[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding]
            translated:[[NSString alloc] initWithBytes:second length:n encoding:NSUTF8StringEncoding]];
    }
}
