#import "Glance.h"
#import <QuartzCore/QuartzCore.h>

static NSColor *rgb(unsigned c) {
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:1];
}

static NSBezierPath *roundBox(NSRect r, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius];
}

static NSDictionary *typeStyle(CGFloat size, NSFontWeight weight, NSColor *ink) {
    return @{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight], NSForegroundColorAttributeName:ink};
}

// Let AppKit own focus, activation and accessibility. Match the two shortcut
// rows without embedding spacing or keyboard glyphs in their spoken labels.
@interface MenuAction : NSButton
@property(copy) NSString *shortcut, *symbol;
@property BOOL active, hovered, danger;
@property NSTrackingArea *hoverArea;
@end

@implementation MenuAction
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_hoverArea) [self removeTrackingArea:_hoverArea];
    _hoverArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:_hoverArea];
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; _hovered = NO; }
- (void)drawRect:(NSRect)dirty {
    BOOL primary = self.tag == Toggle;
    BOOL history = self.tag == LookBack;
    BOOL row = primary || history;
    BOOL hot = self.enabled && (_hovered || self.highlighted);
    NSColor *ink = rgb(!self.enabled ? 0x8c8d9a : primary ? 0x151426 :
        _danger ? 0xffaaa8 : history || self.tag == Preview ? 0xc4bfff : 0xe0e0e8);
    NSColor *fill = primary ? rgb(_active ? 0xffb3aa : 0xb9b3ff) :
        history ? rgb(0x25252e) : _danger ? rgb(0x3c272b) : NSColor.clearColor;
    NSBezierPath *base = roundBox(self.bounds,primary ? 10 : 7);
    [fill setFill];
    [base fill];
    if (hot) {
        [[NSColor colorWithWhite:self.highlighted && primary ? 0 : 1 alpha:self.highlighted ? 0.14 : 0.075] setFill];
        [base fill];
    }
    CGFloat mid = NSMidY(self.bounds), size = primary ? 17 : 14;
    NSDictionary *style = typeStyle(primary ? 14 : 12, primary ? NSFontWeightSemibold : NSFontWeightMedium,ink);
    NSSize text = [self.title sizeWithAttributes:style];
    CGFloat x = row ? 13 : round((NSWidth(self.bounds)-size-(self.title.length ? text.width+6 : 0))/2);
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPaletteColors:@[ink]];
    NSImage *image = [[NSImage imageWithSystemSymbolName:_symbol accessibilityDescription:nil]
                     imageWithSymbolConfiguration:config];
    CGFloat scale = size / MAX(1,MAX(image.size.width,image.size.height));
    NSSize fit = NSMakeSize(image.size.width*scale,image.size.height*scale);
    [image drawInRect:NSMakeRect(x+(size-fit.width)/2,mid-fit.height/2,fit.width,fit.height)];
    [self.title drawAtPoint:NSMakePoint(x+size+(row ? 10 : 6),round(mid-text.height/2)) withAttributes:style];
    if (_shortcut.length) {
        CGFloat right = NSWidth(self.bounds)-10;
        for (NSInteger i=_shortcut.length-1; i>=0; i--) {
            NSString *key = [_shortcut substringWithRange:NSMakeRange(i,1)];
            NSRect box = NSMakeRect(right-19,mid-10,19,20);
            [[ink colorWithAlphaComponent:primary ? 0.11 : 0.09] setFill];
            [roundBox(box,4) fill];
            NSDictionary *small = typeStyle(11,NSFontWeightMedium,ink);
            NSSize bounds = [key sizeWithAttributes:small];
            [key drawAtPoint:NSMakePoint(round(NSMidX(box)-bounds.width/2),round(mid-bounds.height/2)) withAttributes:small];
            right -= 22;
        }
    }
}
@end

@interface LayoutChoice : MenuAction
@property NSInteger location;
@end

@implementation LayoutChoice
- (BOOL)isFlipped { return NO; }
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSBezierPath *base = roundBox(NSInsetRect(self.bounds,.5,.5),10);
    [rgb(on ? 0x2c293f : self.hovered ? 0x26262d : 0x1d1e24) setFill];
    [base fill];
    [rgb(on ? 0xa79efc : self.hovered ? 0x505057 : 0x303139) setStroke];
    [base stroke];
    CGFloat mid = NSMidX(self.bounds);
    NSRect monitor = NSMakeRect(mid-22,29,44,27);
    [NSGraphicsContext saveGraphicsState];
    [roundBox(monitor,5) addClip];
    NSGradient *sky = [[NSGradient alloc] initWithStartingColor:rgb(on ? 0xb9b2ff : 0x858599)
                                                   endingColor:rgb(on ? 0x514984 : 0x434455)];
    [sky drawInRect:monitor angle:90];
    for (NSInteger i=0; i<2; i++) {
        NSBezierPath *ridge = NSBezierPath.bezierPath;
        [ridge moveToPoint:NSMakePoint(mid-22,29)];
        [ridge lineToPoint:NSMakePoint(mid-22,45-6*i)];
        [ridge lineToPoint:NSMakePoint(mid+6-13*i,35-4*i)];
        [ridge lineToPoint:NSMakePoint(mid+22,48-8*i)];
        [ridge lineToPoint:NSMakePoint(mid+22,29)];
        [rgb(i ? 0x28283b : (on ? 0x655c97 : 0x555568)) setFill];
        [ridge fill];
    }
    CGFloat y[] = {47,31,43,37};
    CGFloat x = mid - (self.location == 3 ? 6 : 12);
    [NSColor.blackColor setFill];
    [roundBox(NSMakeRect(x,y[_location],24,_location ? 7 : 13),3) fill];
    [rgb(0xe2dfff) setFill];
    [roundBox(NSMakeRect(x+4,y[_location]+3,16,1.5),.75) fill];
    [NSGraphicsContext restoreGraphicsState];
    NSDictionary *attrs = typeStyle(11,NSFontWeightMedium,rgb(on ? 0xe3deff : 0xbfc0cc));
    [self.title drawAtPoint:NSMakePoint(round(mid-[self.title sizeWithAttributes:attrs].width/2),8) withAttributes:attrs];
    if (self.highlighted) { [[NSColor colorWithWhite:1 alpha:0.1] setFill]; [base fill]; }
}
@end

// Do not enter NSButton's tracking loop during a hold. Keep processing speech.
@interface HistoryButton : MenuAction
@property(nonatomic) BOOL held;
@end

@implementation HistoryButton
- (void)setHeld:(BOOL)held {
    if (held == _held || (held && !self.enabled)) return;
    _held = held;
    [self highlight:held];
    self.title = held ? @"Release to return" : @"Hold to Look Back";
    post(held ? LookBack : ReturnToLive,0,nil);
}
- (void)mouseDown:(NSEvent *)event { self.held = YES; }
- (void)mouseUp:(NSEvent *)event { self.held = NO; }
- (void)keyDown:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers isEqual:@" "]) self.held = YES;
    else [super keyDown:event];
}
- (void)keyUp:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers isEqual:@" "]) self.held = NO;
    else [super keyUp:event];
}
- (BOOL)resignFirstResponder { self.held = NO; return [super resignFirstResponder]; }
- (BOOL)accessibilityPerformPress { self.held = !self.held; return self.enabled; }
@end

static NSPopover *popover;
@interface Controls : NSViewController
@property MenuAction *start, *sample, *clipButton, *save, *clear;
@property HistoryButton *history;
@property NSTextField *note, *summary, *translationLabel;
@property NSSwitch *translate;
@property NSPopUpButton *languages;
@property NSMutableArray<LayoutChoice *> *placements;
@property NSTimer *clearTimer, *feedbackTimer;
@end

@implementation Controls
- (NSTextField *)text:(NSString *)label frame:(NSRect)frame size:(CGFloat)size color:(unsigned)c {
    NSTextField *t = [NSTextField labelWithString:label];
    t.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    t.textColor = rgb(c);
    t.frame = frame;
    [self.view addSubview:t];
    return t;
}
- (MenuAction *)button:(NSString *)text symbol:(NSString *)symbol frame:(NSRect)frame action:(Action)action {
    MenuAction *b = action == LookBack ? [HistoryButton new] : [MenuAction new];
    b.target = self;
    b.action = @selector(act:);
    b.title = text;
    b.symbol = symbol;
    b.tag = action;
    b.frame = frame;
    b.bordered = NO;
    [self.view addSubview:b];
    return b;
}
- (void)divider:(CGFloat)y {
    NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(18,y,318,1)];
    box.boxType = NSBoxCustom;
    box.borderWidth = 0;
    box.fillColor = rgb(0x2b2b32);
    [self.view addSubview:box];
}
- (void)loadView {
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,354,463)];
    self.view.wantsLayer = YES;
    self.view.layer.backgroundColor = rgb(0x15151a).CGColor;
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(15,406,42,42);
    [self.view addSubview:icon];
    [self text:@"Glance" frame:NSMakeRect(63,427,125,19) size:15 color:0xf3f3f6];
    _note = [self text:@"" frame:NSMakeRect(63,409,235,16) size:11 color:0xadadba];
    MenuAction *quit = [self button:@"" symbol:@"power" frame:NSMakeRect(306,411,32,32) action:Quit];
    quit.toolTip = @"Quit Glance";
    [quit setAccessibilityLabel:quit.toolTip];
    _start = [self button:@"Start captions" symbol:@"waveform" frame:NSMakeRect(18,351,318,42) action:Toggle];
    [self text:@"Placement" frame:NSMakeRect(16,313,140,18) size:13 color:0xe1e2e9];
    _sample = [self button:@"Preview" symbol:@"eye" frame:NSMakeRect(258,308,86,28) action:Preview];
    _placements = NSMutableArray.array;
    const NSUInteger order[] = {0,2,1,3};
    for (NSUInteger i=0; i<4; i++) {
        LayoutChoice *b = [LayoutChoice new];
        b.location = order[i];
        b.title = @[@"Notch",@"Bottom",@"Top",@"Floating"][b.location];
        b.tag = Position;
        b.target = self;
        b.action = @selector(act:);
        b.bordered = NO;
        b.frame = NSMakeRect(18+81*i,236,75,67);
        [b setAccessibilityLabel:b.title];
        [b setAccessibilityRole:NSAccessibilityRadioButtonRole];
        [self.view addSubview:b];
        [_placements addObject:b];
    }
    [self divider:219];
    [self text:@"Spoken language" frame:NSMakeRect(16,185,160,18) size:13 color:0xe1e2e9];
    _languages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(182,180,156,28)];
    [_languages addItemsWithTitles:@[@"English",@"Hebrew",@"Auto · EN + HE"]];
    _languages.tag = Language;
    _languages.target = self;
    _languages.action = @selector(act:);
    _languages.font = [NSFont systemFontOfSize:12];
    [_languages setAccessibilityLabel:@"Spoken language"];
    [self.view addSubview:_languages];
    _translationLabel = [self text:@"Translate to Hebrew" frame:NSMakeRect(16,146,260,18) size:13 color:0xe1e2e9];
    _translate = [[NSSwitch alloc] initWithFrame:NSMakeRect(298,143,40,25)];
    _translate.tag = Translate;
    _translate.target = self;
    _translate.action = @selector(act:);
    [_translate setAccessibilityLabel:@"Translate to Hebrew"];
    [self.view addSubview:_translate];
    _history = (HistoryButton *)[self button:@"Hold to Look Back" symbol:@"clock.arrow.circlepath"
                                       frame:NSMakeRect(18,96,318,35) action:LookBack];
    [self divider:79];
    _summary = [self text:@"" frame:NSMakeRect(16,51,315,17) size:11 color:0xadadba];
    _clipButton = [self button:@"Copy" symbol:@"doc.on.doc" frame:NSMakeRect(10,12,84,30) action:CopyText];
    _save = [self button:@"Save…" symbol:@"square.and.arrow.down" frame:NSMakeRect(99,12,82,30) action:SaveText];
    _clear = [self button:@"Clear" symbol:@"trash" frame:NSMakeRect(252,12,92,30) action:Clear];
}
- (void)cancelClear {
    [_clearTimer invalidate];
    _clearTimer = nil;
    _clear.danger = NO;
    _clear.title = @"Clear";
    _clear.toolTip = @"Clear transcript";
}
- (void)viewDidDisappear {
    [super viewDidDisappear];
    _history.held = NO;
    [self cancelClear];
}
- (void)act:(NSControl *)control {
    NSUInteger kind = control.tag;
    if (kind == Quit) { gc_stop(); [NSApp terminate:nil]; return; }
    if (kind == LookBack) { _history.held = !_history.held; return; }
    if (kind == Clear && !_clearTimer) {
        _clear.danger = YES;
        _clear.title = @"Clear?";
        _clear.toolTip = @"Click again to remove this transcript from memory.";
        _clearTimer = [NSTimer scheduledTimerWithTimeInterval:3 repeats:NO block:^(NSTimer *timer){ [self cancelClear]; }];
        return;
    }
    [self cancelClear];
    NSUInteger arg = kind == Position ? ((LayoutChoice *)control).location :
                     kind == Language ? _languages.indexOfSelectedItem : 0;
    if (kind == Toggle || kind == SaveText) [popover performClose:nil];
    post(kind,arg,nil);
}
@end

static Controls *controls;

void confirmCopy(void) {
    [controls.feedbackTimer invalidate];
    controls.clipButton.symbol = @"checkmark";
    controls.clipButton.title = @"Copied";
    controls.feedbackTimer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:NO block:^(NSTimer *timer){
        controls.clipButton.symbol = @"doc.on.doc";
        controls.clipButton.title = @"Copy";
    }];
}

void prepareControls(void) {
    controls = [Controls new];
    popover = NSPopover.new;
    popover.contentViewController = controls;
    popover.behavior = NSPopoverBehaviorTransient;
    popover.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [controls loadViewIfNeeded];
}

void showControls(NSButton *anchor) {
    popover.animates = NSApp.currentEvent.type == NSEventTypeLeftMouseUp &&
                       !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    if (popover.shown) [popover performClose:nil];
    else [popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMinY];
}

void updateControls(BOOL live, BOOL starting, BOOL finishing, BOOL hasShortcut, BOOL hasHistoryKey,
                    NSUInteger pos, NSUInteger lang, BOOL translate, NSUInteger count) {
    NSString *title = finishing ? @"Finishing…" : starting ? @"Cancel start" : live ? @"Stop captions" : @"Start captions";
    controls.start.symbol = live || starting ? @"stop.fill" : @"waveform";
    controls.start.active = live || starting;
    controls.start.title = title;
    controls.start.shortcut = hasShortcut ? @"⌥⌘G" : @"";
    controls.start.enabled = !finishing;
    controls.start.needsDisplay = YES;
    controls.note.stringValue = finishing ? @"Finishing…" : starting ? @"Starting…" : live ?
        @"Listening to system audio" : @"System audio · On device";
    controls.note.textColor = rgb(live ? 0xafa7ff : 0xadadba);
    controls.history.shortcut = live && !hasHistoryKey ? @"" : @"⌥⌘B";
    controls.history.enabled = live && !finishing && count > 0;
    if (!controls.history.enabled) controls.history.held = NO;
    controls.history.toolTip = controls.history.enabled ? @"Hold to read the last three completed captions." :
        @"Look Back becomes available after the first completed caption.";
    controls.sample.enabled = !live && !starting;
    for (LayoutChoice *b in controls.placements) {
        b.state = b.location == pos;
        [b setAccessibilityValue:@(b.state)];
    }
    controls.languages.enabled = !live && !starting;
    controls.languages.toolTip = live ? @"Stop captions to change language" : nil;
    [controls.languages selectItemAtIndex:lang];
    controls.translate.state = translate && lang != 1;
    controls.translate.enabled = lang != 1;
    controls.translationLabel.stringValue = lang == 1 ? @"Already in Hebrew" : @"Translate to Hebrew";
    controls.translationLabel.textColor = rgb(lang == 1 ? 0xadadba : 0xe1e2e9);
    controls.clipButton.enabled = controls.save.enabled = count > 0;
    controls.clear.enabled = count > 0 && !live && !starting;
    if (!controls.clear.enabled && controls.clearTimer) [controls cancelClear];
    controls.summary.stringValue = count ? [NSString stringWithFormat:@"%lu caption%@ · %@",(unsigned long)count,
        count == 1 ? @"" : @"s", live ? @"In memory" : @"Save before your next session"] :
        live ? @"Waiting for the first caption…" : @"No transcript yet";
}
