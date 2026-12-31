#import "Glance.h"
#import <QuartzCore/QuartzCore.h>

static NSColor *rgb(unsigned c) {
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:1];
}

@interface LayoutChoice : NSButton
@property NSInteger location;
@end

@implementation LayoutChoice
- (void)drawRect:(NSRect)dirtyRect {
    BOOL on = self.state == NSControlStateValueOn;
    [[rgb(on ? 0x303044 : 0x212228) colorWithAlphaComponent:self.highlighted ? 0.68 : 1] setFill];
    NSBezierPath *base = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0.5,0.5) xRadius:8 yRadius:8];
    [base fill];
    [rgb(on ? 0x8d88d1 : 0x35353d) setStroke];
    [base stroke];
    NSColor *tone = rgb(on ? 0xd4cfff : 0xb4b5c1);
    [tone setStroke];
    [tone setFill];
    CGFloat mid = round(NSMidX(self.bounds));
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(mid-13.5,28.5,27,17) xRadius:3 yRadius:3] stroke];
    CGFloat y[] = {29,40,32,35};
    CGFloat x = mid - (self.location == 3 ? 5 : 7);
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x,y[self.location],14,3.5) xRadius:1.6 yRadius:1.6] fill];
    NSDictionary *attrs = @{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightMedium],NSForegroundColorAttributeName:tone};
    [self.title drawAtPoint:NSMakePoint(round(mid-[self.title sizeWithAttributes:attrs].width/2),7) withAttributes:attrs];
}
@end

static NSPopover *popover;
@interface Controls : NSViewController
@property NSButton *start, *sample, *clipButton, *save, *clear;
@property NSTextField *note;
@property NSSwitch *translate;
@property NSPopUpButton *languages;
@property NSMutableArray<LayoutChoice *> *placements;
@end

@implementation Controls
- (NSTextField *)text:(NSString *)label at:(CGFloat)x y:(CGFloat)y size:(CGFloat)size color:(unsigned)c {
    NSTextField *t = [NSTextField labelWithString:label];
    t.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    t.textColor = rgb(c);
    [t sizeToFit];
    [t setFrameOrigin:NSMakePoint(x,y)];
    [self.view addSubview:t];
    return t;
}
- (NSButton *)button:(NSString *)label symbol:(NSString *)symbol frame:(NSRect)frame action:(Action)action {
    NSButton *b = [NSButton buttonWithTitle:label target:self action:@selector(act:)];
    b.tag = action;
    b.frame = frame;
    b.bordered = NO;
    b.wantsLayer = YES;
    b.layer.cornerRadius = 7;
    b.imagePosition = label.length ? NSImageLeft : NSImageOnly;
    b.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    b.imageScaling = NSImageScaleProportionallyDown;
    b.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    b.contentTintColor = rgb(0xd0d0da);
    [self.view addSubview:b];
    return b;
}
- (void)divider:(CGFloat)y {
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(16,y,302,1)];
    v.wantsLayer = YES;
    v.layer.backgroundColor = rgb(0x2f3036).CGColor;
    [self.view addSubview:v];
}
- (void)loadView {
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,334,370)];
    self.view.wantsLayer = YES;
    self.view.layer.backgroundColor = rgb(0x18191e).CGColor;
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(12,319,42,42);
    [self.view addSubview:icon];
    [self text:@"Glance" at:58 y:340 size:15 color:0xf3f3f6];
    _note = [self text:@"System audio · On device" at:58 y:322 size:11 color:0xa3a4b0];
    _note.frame = NSMakeRect(58,322,224,15);
    NSButton *quit = [self button:@"" symbol:@"power" frame:NSMakeRect(287,326,32,28) action:Quit];
    quit.toolTip = @"Quit Glance";
    [quit setAccessibilityLabel:quit.toolTip];
    _start = [self button:@"Start captions" symbol:@"waveform" frame:NSMakeRect(16,269,302,36) action:Toggle];
    _start.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    _start.contentTintColor = NSColor.whiteColor;
    _start.alignment = NSTextAlignmentCenter;
    _start.imagePosition = NSNoImage;
    [self text:@"Placement" at:16 y:234 size:12 color:0xb5b6c1];
    _sample = [self button:@" Preview" symbol:@"eye" frame:NSMakeRect(239,229,84,26) action:Preview];
    _sample.contentTintColor = rgb(0xbab4ff);
    _placements = NSMutableArray.array;
    for (NSUInteger i=0; i<4; i++) {
        LayoutChoice *b = [LayoutChoice new];
        b.location = i;
        b.title = @[@"Notch",@"Bottom",@"Top",@"Floating"][i];
        b.tag = Position;
        b.target = self;
        b.action = @selector(act:);
        b.bordered = NO;
        b.frame = NSMakeRect(16+77*i,167,71,56);
        [b setAccessibilityLabel:b.title];
        [self.view addSubview:b];
        [_placements addObject:b];
    }
    [self divider:150];
    [self text:@"Spoken language" at:16 y:114 size:13 color:0xe1e2e9];
    _languages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(165,107,155,27)];
    [_languages addItemsWithTitles:@[@"English",@"Hebrew",@"Auto · EN + HE"]];
    _languages.tag = Language;
    _languages.target = self;
    _languages.action = @selector(act:);
    _languages.font = [NSFont systemFontOfSize:12];
    [_languages setAccessibilityLabel:@"Spoken language"];
    [self.view addSubview:_languages];
    [self text:@"Translate to Hebrew" at:16 y:74 size:13 color:0xe1e2e9];
    _translate = [[NSSwitch alloc] initWithFrame:NSMakeRect(278,70,40,25)];
    _translate.tag = Translate;
    _translate.target = self;
    _translate.action = @selector(act:);
    [_translate setAccessibilityLabel:@"Translate to Hebrew"];
    [self.view addSubview:_translate];
    [self divider:52];
    _clipButton = [self button:@" Copy" symbol:@"doc.on.doc" frame:NSMakeRect(11,11,76,30) action:CopyText];
    _save = [self button:@" Save…" symbol:@"square.and.arrow.down" frame:NSMakeRect(89,11,85,30) action:SaveText];
    _clear = [self button:@" Clear" symbol:@"trash" frame:NSMakeRect(239,11,80,30) action:Clear];
}
- (void)act:(NSControl *)control {
    NSUInteger kind = control.tag;
    if (kind == Quit) { gc_stop(); [NSApp terminate:nil]; return; }
    NSUInteger arg = kind == Position ? ((LayoutChoice *)control).location :
                     kind == Language ? _languages.indexOfSelectedItem : 0;
    if (kind == Toggle || kind == SaveText || kind == Preview || kind == Position)
        [popover performClose:nil];
    post(kind,arg,nil);
}
@end

static Controls *controls;

void prepareControls(void) {
    controls = [Controls new];
    popover = NSPopover.new;
    popover.contentViewController = controls;
    popover.behavior = NSPopoverBehaviorTransient;
    popover.animates = !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    popover.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [controls loadViewIfNeeded];
}

void showControls(NSButton *anchor) {
    if (popover.shown) [popover performClose:nil];
    else [popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMinY];
}

void updateControls(BOOL live, BOOL finishing, BOOL hasShortcut, NSUInteger pos, NSUInteger lang, BOOL translate, NSUInteger count) {
    controls.start.title = [NSString stringWithFormat:@"  %@%@",finishing ? @"Finishing…" : live ? @"Stop captions" : @"Start captions",hasShortcut ? @"      ⌥⌘G" : @""];
    controls.start.layer.backgroundColor = rgb(live ? 0x764347 : 0x6761c5).CGColor;
    [controls.start setAccessibilityLabel:live ? @"Stop captions" : @"Start captions"];
    controls.note.stringValue = live ? @"Listening · System audio" : (count ? @"Stopped · Transcript in memory" : @"System audio · On device");
    controls.start.enabled = !finishing;
    controls.sample.enabled = !live;
    for (LayoutChoice *b in controls.placements) b.state = b.location == pos;
    controls.languages.enabled = !live;
    controls.languages.toolTip = live ? @"Stop captions to change language" : nil;
    [controls.languages selectItemAtIndex:lang];
    controls.translate.state = translate;
    controls.translate.enabled = lang != 1;
    controls.clipButton.enabled = controls.save.enabled = count > 0;
    controls.clear.enabled = count > 0 && !live;
}
