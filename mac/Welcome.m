#import "MenuPage.h"
#import "CaptionStream.h"
#import "Surface.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat panelWidth = 400, stageWidth = 540, windowHeight = 540;
static const unsigned mineInk = 0x73e0ad; // Your side, as in the transcript.

static BOOL stillMotion(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }
static CAMediaTimingFunction *settle(void) { return [CAMediaTimingFunction functionWithControlPoints:.23 :1 :.32 :1]; }

// One layer of hills. Nearer hills move further between steps, for depth.
@interface Hills : NSView
@property NSInteger depth;
@end
@implementation Hills
- (BOOL)isOpaque { return _depth == 0; }
- (void)drawRect:(NSRect)dirty {
    const unsigned ink[][2] = {{0x17122f,0x8c7bf0},{0x3b318f,0x8f80f2},{0x2a2270,0x6d5fd6},{0x141032,0x3c3290}};
    NSGradient *shade = [[NSGradient alloc] initWithStartingColor:rgb(ink[_depth][0]) endingColor:rgb(ink[_depth][1])];
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    if (!_depth) {
        [shade drawInRect:self.bounds angle:-90];
        NSGradient *glow = [[NSGradient alloc] initWithColors:@[[rgb(0xffe3f1) colorWithAlphaComponent:.55],[rgb(0xffe3f1) colorWithAlphaComponent:0]]];
        [glow drawFromCenter:NSMakePoint(w*.64,h*.37) radius:0 toCenter:NSMakePoint(w*.64,h*.37) radius:210 options:0];
        return;
    }
    const CGFloat top[] = {0,.40,.29,.16}, lift[] = {0,46,-52,40};
    CGFloat y = h*top[_depth], rise = lift[_depth];
    NSBezierPath *hill = NSBezierPath.bezierPath;
    [hill moveToPoint:NSZeroPoint];
    [hill lineToPoint:NSMakePoint(0,y)];
    [hill curveToPoint:NSMakePoint(w*.5,y+rise*.3) controlPoint1:NSMakePoint(w*.18,y+rise*1.5) controlPoint2:NSMakePoint(w*.34,y-rise*.9)];
    [hill curveToPoint:NSMakePoint(w,y+rise*.2) controlPoint1:NSMakePoint(w*.66,y+rise*1.5) controlPoint2:NSMakePoint(w*.84,y-rise*.7)];
    [hill lineToPoint:NSMakePoint(w,0)];
    [hill closePath];
    [shade drawInBezierPath:hill angle:90];
}
@end

// The notch on the stage. It opens on a spring, as the real one does.
@interface StageNotch : NSView
@property(nonatomic) NSSize size;
@property(nonatomic) BOOL listening;
@property(copy) NSString *language;
@property(readonly) NSTextField *first, *second;
- (void)growTo:(NSSize)size;
- (void)finish;
- (void)stop;
@end
@implementation StageNotch {
    CADisplayLink *_link;
    NSSize _goal, _speed;
    CFTimeInterval _last;
    NSView *_clip;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _size = _goal = NSMakeSize(186,26);
    _clip = [[NSView alloc] initWithFrame:self.bounds];
    _clip.clipsToBounds = YES;
    [self addSubview:_clip];
    NSTextField *(^line)(CGFloat, NSColor *) = ^(CGFloat size, NSColor *ink) {
        NSTextField *field = [NSTextField labelWithString:@""];
        field.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
        field.textColor = ink;
        field.lineBreakMode = NSLineBreakByTruncatingTail;
        [self->_clip addSubview:field];
        return field;
    };
    _first = line(18,NSColor.whiteColor);
    _second = line(18,rgb(mineInk));
    return self;
}
- (NSRect)shape { return NSMakeRect(NSMidX(self.bounds)-_size.width/2,NSMaxY(self.bounds)-_size.height,_size.width,_size.height); }
- (void)place {
    NSRect r = self.shape;
    _clip.frame = NSInsetRect(r,shoulder,0);
    CGFloat w = 360, x = NSMidX(_clip.bounds)-w/2, top = NSHeight(_clip.bounds);
    _first.frame = NSMakeRect(x,top-64,w,24);
    _second.frame = NSMakeRect(x,top-94,w,24);
    // Words wait for room, then arrive with the notch.
    _clip.alphaValue = MAX(0,MIN(1,(_size.height-44)/30));
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    NSRect r = self.shape;
    [NSColor.blackColor setFill];
    [notchPath(r) fill];
    CGFloat mid = NSMaxY(r)-13, left = NSMinX(r)+28;
    const CGFloat heights[] = {5,11,16,9,5};
    double now = stillMotion() ? 0 : CACurrentMediaTime();
    for (int i=0; i<5; i++) {
        CGFloat wave = _listening && now ? .55+.45*sin(now*(4.1+.9*i)+i*1.7) : .6;
        CGFloat h = _listening ? MAX(3,heights[i]*wave) : 3;
        [rgb(0xb9b3ff) setFill];
        [roundBox(NSMakeRect(left+4*i,mid-h/2,2.5,h),1.25) fill];
    }
    if (!_language.length) return;
    NSDictionary *style = typeStyle(11,NSFontWeightSemibold,rgb(0xb9b3ff));
    [_language drawAtPoint:NSMakePoint(NSMaxX(r)-28-[_language sizeWithAttributes:style].width,mid-7) withAttributes:style];
}
- (void)run {
    if (_link || !self.window) return;
    _last = 0;
    _link = [self displayLinkWithTarget:self selector:@selector(step:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)stop { [_link invalidate]; _link = nil; }
- (void)growTo:(NSSize)size {
    _goal = size;
    if (stillMotion() || !self.window) [self finish];
    else [self run];
}
- (void)finish {
    _size = _goal;
    _speed = NSZeroSize;
    [self place];
}
// Retarget from the current size and speed, so a new size never jumps.
- (void)step:(CADisplayLink *)link {
    CFTimeInterval now = link.timestamp, t = _last ? MIN(.05,now-_last) : 1/60.;
    _last = now;
    const CGFloat stiffness = 220, damping = 25;
    for (int i=0; i<8; i++) {
        CGFloat dt = t/8;
        _speed.width += ((_goal.width-_size.width)*stiffness - _speed.width*damping)*dt;
        _speed.height += ((_goal.height-_size.height)*stiffness - _speed.height*damping)*dt;
        _size.width += _speed.width*dt;
        _size.height += _speed.height*dt;
    }
    BOOL rest = fabs(_goal.width-_size.width)+fabs(_goal.height-_size.height) < .3 && fabs(_speed.width)+fabs(_speed.height) < 2;
    if (rest) { _size = _goal; _speed = NSZeroSize; }
    [self place];
    if (rest && !_listening) [self stop];
}
- (void)setListening:(BOOL)listening {
    _listening = listening;
    if (listening && !stillMotion()) [self run];
    self.needsDisplay = YES;
}
@end

// An input on the stage, lit while Glance would hear it.
@interface SourceBadge : NSView
@property(copy) NSString *symbol, *title;
@property unsigned ink;
@property(nonatomic) BOOL on;
@end
@implementation SourceBadge
- (void)setOn:(BOOL)on {
    _on = on;
    self.needsDisplay = YES;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = stillMotion() ? 0 : .25;
        self.animator.alphaValue = on ? 1 : .45;
    }];
}
- (void)drawRect:(NSRect)dirty {
    NSRect box = NSInsetRect(self.bounds,1,1);
    [[rgb(0x0c0a1c) colorWithAlphaComponent:_on ? .82 : .5] setFill];
    [roundBox(box,16) fill];
    [[rgb(_ink) colorWithAlphaComponent:_on ? .9 : .25] setStroke];
    NSBezierPath *ring = roundBox(box,16);
    ring.lineWidth = 1.5;
    [ring stroke];
    drawSymbol(_on ? _symbol : [_symbol stringByAppendingString:@".slash"],rgb(_ink),NSMakeRect(NSMidX(box)-14,NSMidY(box)-4,28,28));
    NSDictionary *style = typeStyle(12.5,NSFontWeightSemibold,NSColor.whiteColor);
    [_title drawAtPoint:NSMakePoint(NSMidX(box)-[_title sizeWithAttributes:style].width/2,12) withAttributes:style];
}
@end

@interface KeyCaps : NSView
@end
@implementation KeyCaps
- (void)drawRect:(NSRect)dirty {
    NSArray *keys = @[@"⌥",@"⌘",@"G"];
    for (NSUInteger i=0; i<3; i++) {
        NSRect key = NSMakeRect(1+78*i,3,66,66);
        [[rgb(0x0a0818) colorWithAlphaComponent:.55] setFill];
        [roundBox(NSOffsetRect(key,0,-3),15) fill];
        [rgb(0xf4f2ff) setFill];
        [roundBox(key,15) fill];
        NSDictionary *style = typeStyle(27,NSFontWeightMedium,rgb(0x241f45));
        NSSize size = [keys[i] sizeWithAttributes:style];
        [keys[i] drawAtPoint:NSMakePoint(NSMidX(key)-size.width/2,NSMidY(key)-size.height/2) withAttributes:style];
    }
}
@end

@interface Stage : NSView
@property NSArray<Hills *> *hills;
@property StageNotch *notch;
@property SourceBadge *mac, *you;
@property KeyCaps *keys;
@property NSImageView *icon;
@property NSTextField *caption;
@property CaptionStream *firstInk, *secondInk;
@property NSTimer *beat;
@end

@implementation Stage
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.wantsLayer = YES;
    self.clipsToBounds = YES;
    NSMutableArray *hills = NSMutableArray.array;
    for (NSInteger i=0; i<4; i++) {
        Hills *hill = [[Hills alloc] initWithFrame:NSMakeRect(i ? -20 : 0,0,NSWidth(frame)+(i ? 200 : 0),NSHeight(frame))];
        hill.depth = i;
        [self addSubview:hill];
        [hills addObject:hill];
    }
    _hills = hills;
    _notch = [[StageNotch alloc] initWithFrame:NSMakeRect(0,NSHeight(frame)-140,NSWidth(frame),140)];
    [self addSubview:_notch];
    [_notch finish];
    _firstInk = [[CaptionStream alloc] initWithField:_notch.first translation:NO];
    _secondInk = [[CaptionStream alloc] initWithField:_notch.second translation:NO];
    // The icon sits where the real one will be, on the right of the menu bar.
    _icon = [[NSImageView alloc] initWithFrame:NSMakeRect(NSWidth(frame)-42,NSHeight(frame)-23,22,18)];
    _icon.contentTintColor = NSColor.whiteColor;
    _icon.image = statusIcon(NO);
    [self addSubview:_icon];
    _mac = [[SourceBadge alloc] initWithFrame:NSMakeRect(NSMidX(self.bounds)-132,120,122,104)];
    _mac.symbol = @"speaker.wave.2.fill";
    _mac.title = @"Your Mac";
    _mac.ink = 0xffffff;
    _you = [[SourceBadge alloc] initWithFrame:NSMakeRect(NSMidX(self.bounds)+10,120,122,104)];
    _you.symbol = @"mic.fill";
    _you.title = @"You";
    _you.ink = mineInk;
    _keys = [[KeyCaps alloc] initWithFrame:NSMakeRect(NSMidX(self.bounds)-112,170,224,72)];
    _caption = [NSTextField labelWithString:@"Start or stop from any app"];
    _caption.font = [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    _caption.textColor = NSColor.whiteColor;
    _caption.alignment = NSTextAlignmentCenter;
    _caption.frame = NSMakeRect(20,136,NSWidth(frame)-40,20);
    for (NSView *view in @[_mac,_you,_keys,_caption]) {
        view.hidden = YES;
        [self addSubview:view];
    }
    return self;
}
- (void)quiet {
    [_beat invalidate];
    _beat = nil;
}
- (void)moveTo:(NSInteger)step {
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = stillMotion() ? 0 : .7;
        context.timingFunction = settle();
        for (Hills *hill in self.hills) if (hill.depth)
            [hill.animator setFrameOrigin:NSMakePoint(-20-(CGFloat)(step*hill.depth)*12,0)];
    }];
    _mac.hidden = _you.hidden = step != 2;
    _keys.hidden = _caption.hidden = step != 3;
}
- (void)write:(NSString *)text in:(NSTextField *)field with:(CaptionStream *)ink {
    BOOL grows = [text hasPrefix:field.stringValue];
    if (!grows) [ink reset];
    field.alignment = rightToLeft(text) ? NSTextAlignmentRight : NSTextAlignmentLeft;
    field.stringValue = text;
    [ink updateAnimated:YES];
}
// Say one or two lines a few words at a time, then hold them long enough to read.
- (void)say:(NSArray<NSString *> *)first then:(NSArray<NSString *> *)second tag:(NSString *)tag hold:(NSUInteger)hold next:(void (^)(void))next {
    [self quiet];
    _notch.language = tag;
    _notch.listening = YES;
    [_notch growTo:NSMakeSize(412,first.count && second.count ? 108 : 78)];
    [self write:@"" in:_notch.first with:_firstInk];
    [self write:@"" in:_notch.second with:_secondInk];
    // Some languages need more room for the same sentence.
    for (NSArray *line in @[first,second]) {
        NSTextField *field = line == first ? _notch.first : _notch.second;
        CGFloat needs = [[line componentsJoinedByString:@" "] sizeWithAttributes:typeStyle(18,NSFontWeightMedium,NSColor.whiteColor)].width;
        field.font = [NSFont systemFontOfSize:MIN(18,floor(18*(NSWidth(field.frame)-6)/MAX(1,needs))) weight:NSFontWeightMedium];
    }
    NSArray *all = [first arrayByAddingObjectsFromArray:second];
    void (^show)(NSUInteger) = ^(NSUInteger count) {
        NSUInteger one = MIN(count,first.count), two = MIN(count-one,second.count);
        [self write:[[first subarrayWithRange:NSMakeRange(0,one)] componentsJoinedByString:@" "] in:self.notch.first with:self.firstInk];
        [self write:[[second subarrayWithRange:NSMakeRange(0,two)] componentsJoinedByString:@" "]
                 in:first.count ? self.notch.second : self.notch.first with:first.count ? self.secondInk : self.firstInk];
    };
    __block NSUInteger tick = stillMotion() ? all.count : 0;
    if (tick) show(tick);
    _beat = [NSTimer timerWithTimeInterval:.4 repeats:YES block:^(NSTimer *timer) {
        if (++tick <= all.count) show(tick);
        else if (tick > all.count+hold) next();
    }];
    [NSRunLoop.mainRunLoop addTimer:_beat forMode:NSRunLoopCommonModes];
}
- (void)rest {
    [self quiet];
    _notch.language = @"";
    _notch.listening = YES;
    [_notch growTo:NSMakeSize(186,26)];
}
@end

// A large choice with a picture, a title and one line about it.
@interface ChoiceCard : MenuAction
@property NSString *detail;
@end
@implementation ChoiceCard
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSRect box = NSInsetRect(self.bounds,1,1);
    [rgb(on ? 0x2b2845 : self.highlighted ? 0x2c2c33 : self.hovered ? 0x27272d : 0x212126) setFill];
    NSBezierPath *card = roundBox(box,13);
    [card fill];
    [rgb(on ? 0xb9b3ff : 0x36363d) setStroke];
    card.lineWidth = on ? 1.5 : 1;
    [card stroke];
    CGFloat mid = NSMidY(self.bounds);
    drawSymbol(self.symbol,rgb(on ? 0xc9c4ff : 0x9a9aa6),NSMakeRect(18,mid-13,26,26));
    [self.title drawAtPoint:NSMakePoint(60,mid-18) withAttributes:typeStyle(14,NSFontWeightSemibold,rgb(0xf7f7fa))];
    [_detail drawAtPoint:NSMakePoint(60,mid+2) withAttributes:typeStyle(12,NSFontWeightRegular,rgb(0xb4b4bf))];
    if (!on) return;
    NSRect mark = NSMakeRect(NSMaxX(box)-36,mid-10,20,20);
    [rgb(0xb9b3ff) setFill];
    [roundBox(mark,10) fill];
    drawSymbol(@"checkmark",rgb(0x17141f),NSInsetRect(mark,5.5,5.5));
}
- (void)setState:(NSControlStateValue)state { [super setState:state]; self.needsDisplay = YES; }
@end

@interface StepDots : NSView
@property(nonatomic) NSInteger step;
@end
@implementation StepDots
- (void)setStep:(NSInteger)step {
    _step = step;
    self.needsDisplay = YES;
    [self setAccessibilityLabel:[NSString stringWithFormat:@"Step %ld of 4",(long)step+1]];
}
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityStaticTextRole; }
- (void)drawRect:(NSRect)dirty {
    CGFloat x = 0;
    for (NSInteger i=0; i<4; i++) {
        CGFloat w = i == _step ? 20 : 7;
        [rgb(i == _step ? 0xb9b3ff : 0x45454d) setFill];
        [roundBox(NSMakeRect(x,0,w,7),3.5) fill];
        x += w+6;
    }
}
@end

@interface Welcome ()
@property NSWindow *window;
@property Stage *stage;
@property NSView *panel, *page;
@property StepDots *dots;
@property MenuAction *primary, *back, *later;
@property NSTextField *heading, *body;
@property LanguageList *languages;
@property NSArray<ChoiceCard *> *cards;
@property NSProgressIndicator *progress;
@property NSInteger step;
@property AudioSource source;
@property LanguageDownload *current;
@property NSString *problem;
@property BOOL live, starting, heard, played, silent;
@property NSUInteger turn;
@property AVSpeechSynthesizer *voice;
@property NSTimer *patience;
@end

@implementation Welcome
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,panelWidth+stageWidth,windowHeight)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    _window.title = @"Welcome to Glance";
    _window.titleVisibility = NSWindowTitleHidden;
    _window.titlebarAppearsTransparent = YES;
    _window.movableByWindowBackground = YES;
    _window.releasedWhenClosed = NO;
    _window.delegate = self;
    _window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    _window.backgroundColor = rgb(0x151518);
    [_window standardWindowButton:NSWindowMiniaturizeButton].hidden = YES;
    [_window standardWindowButton:NSWindowZoomButton].hidden = YES;
    NSView *content = _window.contentView;
    content.wantsLayer = YES;
    _stage = [[Stage alloc] initWithFrame:NSMakeRect(panelWidth,0,stageWidth,windowHeight)];
    [content addSubview:_stage];
    _panel = [[NSView alloc] initWithFrame:NSMakeRect(0,0,panelWidth,windowHeight)];
    _panel.wantsLayer = YES;
    _panel.clipsToBounds = YES;
    _panel.layer.backgroundColor = _window.backgroundColor.CGColor;
    [content addSubview:_panel];
    _dots = [[StepDots alloc] initWithFrame:NSMakeRect(74,42,80,7)];
    [_panel addSubview:_dots];
    _back = [self button:@"" symbol:@"chevron.left" frame:NSMakeRect(28,30,32,32) action:@selector(goBack:)];
    _back.toolTip = @"Back";
    [_back setAccessibilityLabel:@"Back"];
    _primary = [self button:@"" symbol:@"" frame:NSMakeRect(178,25,194,42) action:@selector(next:)];
    _primary.tag = Toggle; // Draws as the main action.
    _primary.centered = YES;
    _primary.keyEquivalent = @"\r";
    for (NSView *view in @[_dots,_back,_primary]) [_panel addSubview:view];
    return self;
}
- (MenuAction *)button:(NSString *)title symbol:(NSString *)symbol frame:(NSRect)frame action:(SEL)action {
    MenuAction *button = [[MenuAction alloc] initWithFrame:frame];
    button.title = title;
    button.symbol = symbol;
    button.bordered = NO;
    button.target = self;
    button.action = action;
    return button;
}
- (NSTextField *)text:(NSString *)text size:(CGFloat)size weight:(NSFontWeight)weight ink:(unsigned)ink top:(CGFloat)top height:(CGFloat)height {
    NSTextField *label = [NSTextField wrappingLabelWithString:text];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.textColor = rgb(ink);
    label.selectable = NO;
    label.frame = NSMakeRect(32,windowHeight-top-height,panelWidth-60,height);
    [_page addSubview:label];
    return label;
}
- (void)title:(NSString *)title body:(NSString *)body top:(CGFloat)top {
    _heading = [self text:title size:27 weight:NSFontWeightBold ink:0xf7f7fa top:top height:36];
    _body = [self text:body size:14 weight:NSFontWeightRegular ink:0xb8b8c4 top:top+42 height:60];
}

- (void)showWithSource:(AudioSource)source {
    if (_window.visible) { [NSApp activate]; [_window makeKeyAndOrderFront:nil]; return; }
    _source = source;
    LanguageChoice *choice = LanguageChoice.current;
    // Start from what macOS says you read, unless you already chose.
    if (![NSUserDefaults.standardUserDefaults objectForKey:@"SpokenCode"]) {
        NSArray *system = systemLanguages();
        if (system.count) [choice changeSources:[system subarrayWithRange:NSMakeRange(0,MIN(2,system.count))]];
    }
    [self show:0 forward:YES];
    [_window center];
    [NSApp activate];
    [_window makeKeyAndOrderFront:nil];
}

- (void)show:(NSInteger)step forward:(BOOL)forward {
    NSView *old = _page;
    _step = step;
    _page = [[NSView alloc] initWithFrame:_panel.bounds];
    _page.wantsLayer = YES;
    _heading = _body = nil;
    _languages = nil;
    _cards = nil;
    _progress = nil;
    _later = nil;
    if (step == 0) [self welcomePage];
    else if (step == 1) [self languagePage];
    else if (step == 2) [self sourcePage];
    else [self tryPage];
    [_panel addSubview:_page positioned:NSWindowBelow relativeTo:_dots];
    _dots.step = step;
    _back.hidden = step == 0;
    [_stage moveTo:step];
    [self refresh];
    [_window makeFirstResponder:_languages.search];
    if (!old) return;
    [old removeFromSuperview];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.duration = .25;
    [_page.layer addAnimation:fade forKey:@"fade"];
    if (stillMotion()) return;
    // The heading leads and the rest follows, from the side you are going to.
    NSUInteger order = 0;
    for (NSView *view in _page.subviews) {
        view.wantsLayer = YES;
        CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        slide.fromValue = @((forward ? 1 : -1)*(22+8*(CGFloat)MIN(order,4)));
        slide.duration = .38;
        slide.timingFunction = settle();
        [view.layer addAnimation:slide forKey:@"slide"];
        order++;
    }
}

- (void)welcomePage {
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.imageScaling = NSImageScaleProportionallyUpOrDown;
    icon.frame = NSMakeRect(26,windowHeight-214,84,84);
    [_page addSubview:icon];
    [self title:@"See what you hear" body:@"Live captions for calls, videos and the people around you." top:232];
    [self text:@"No account. Your audio never leaves this Mac." size:13 weight:NSFontWeightMedium ink:0xc4bfff top:332 height:20];
    [self greet:0];
}
// The same question again and again, in another language each time.
- (void)greet:(NSUInteger)index {
    NSArray *codes = @[@"en",@"es",@"he",@"fr",@"ar",@"de",@"it",@"pt"];
    NSString *code = codes[index%codes.count];
    __weak Welcome *weakSelf = self;
    [_stage say:samplePhrases(code) then:@[] tag:code.uppercaseString hold:3 next:^{ [weakSelf greet:index+1]; }];
}

- (void)languagePage {
    [self title:@"What do you hear?" body:@"Pick as many as you like." top:58];
    _languages = spokenList(NSMakeRect(16,88,panelWidth-32,328));
    __weak Welcome *weakSelf = self;
    _languages.pick = ^(NSString *code) {
        LanguageChoice *choice = LanguageChoice.current;
        NSArray *before = choice.sources;
        [choice changeSources:togglingLanguage(before,code)];
        [weakSelf refresh];
        NSUInteger index = [choice.sources indexOfObject:code];
        [weakSelf demonstrate:index == NSNotFound ? 0 : index];
    };
    [_languages reload];
    [_page addSubview:_languages];
    [self demonstrate:0];
}
- (void)demonstrate:(NSUInteger)index {
    NSArray *chosen = LanguageChoice.current.sources;
    NSString *code = speechBase(chosen[index%chosen.count]);
    __weak Welcome *weakSelf = self;
    [_stage say:samplePhrases(code) then:@[] tag:code.uppercaseString hold:4 next:^{ [weakSelf demonstrate:index+1]; }];
}

- (void)sourcePage {
    [self title:@"Who should Glance hear?" body:@"You can change this any time." top:58];
    NSArray *choices = @[
        @[@(BothSources),@"person.2.wave.2.fill",@"Both sides",@"Mac audio and your microphone"],
        @[@(SystemSound),@"speaker.wave.2.fill",@"Only the Mac",@"Calls, videos and podcasts"],
        @[@(Microphone),@"mic.fill",@"Only the microphone",@"You and the people in the room"]];
    NSMutableArray *cards = NSMutableArray.array;
    for (NSUInteger i=0; i<3; i++) {
        ChoiceCard *card = [[ChoiceCard alloc] initWithFrame:NSMakeRect(28,windowHeight-218-84*(CGFloat)i,panelWidth-56,74)];
        card.tag = [choices[i][0] integerValue];
        card.symbol = choices[i][1];
        card.title = choices[i][2];
        card.detail = choices[i][3];
        card.bordered = NO;
        card.target = self;
        card.action = @selector(choose:);
        [card setButtonType:NSButtonTypePushOnPushOff];
        [card setAccessibilityRole:NSAccessibilityRadioButtonRole];
        [card setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@",card.title,card.detail]];
        [_page addSubview:card];
        [cards addObject:card];
    }
    _cards = cards;
    [self text:@"Glance saves text only if you turn that on, and never audio." size:12 weight:NSFontWeightRegular ink:0x9a9aa6 top:404 height:34];
    [self talk];
}
- (void)choose:(ChoiceCard *)card {
    _source = (AudioSource)card.tag;
    self.chooseSource(_source);
    [self refresh];
    [self talk];
}
- (void)talk {
    BOOL them = _source != Microphone, me = _source != SystemSound;
    _stage.mac.on = them;
    _stage.you.on = me;
    _stage.notch.first.textColor = NSColor.whiteColor;
    __weak Welcome *weakSelf = self;
    [_stage say:them ? samplePhrases(@"en") : @[] then:me ? @[@"Thursday works.",@"What time?"] : @[] tag:@"EN" hold:5 next:^{ [weakSelf talk]; }];
}

- (void)tryPage {
    [self title:@"Try it now" body:@"" top:150];
    _body.frame = NSInsetRect(NSOffsetRect(_body.frame,0,-14),0,-14);
    _progress = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(32,windowHeight-310,panelWidth-64,6)];
    _progress.style = NSProgressIndicatorStyleBar;
    _progress.indeterminate = NO;
    _progress.maxValue = 1;
    [_page addSubview:_progress];
    _later = [self button:@"" symbol:@"" frame:NSMakeRect(178,73,194,32) action:@selector(secondary:)];
    [_page addSubview:_later];
    [_stage rest];
}

// Titles follow the state instead of a fixed script, so a download, a prompt
// or a failure can happen in any order.
- (void)refresh {
    LanguageChoice *choice = LanguageChoice.current;
    NSString *title = @"Continue", *symbol = @"arrow.right";
    BOOL enabled = YES;
    if (_step == 0) title = @"Get started";
    else if (_step == 1) {
        uint64_t bytes = downloadBytes(choice.packs);
        if (bytes) {
            title = [@"Download · " stringByAppendingString:packSize(bytes)];
            symbol = @"arrow.down.circle";
        }
    } else if (_step == 2) {
        for (ChoiceCard *card in _cards) card.state = card.tag == (NSInteger)_source;
    } else {
        BOOL ready = choice.speechReady, listens = _source == Microphone;
        NSString *body, *more = @"Not now";
        _heading.stringValue = @"Try it now";
        if (_heard) {
            _heading.stringValue = @"You’re all set";
            body = @"Glance lives in your menu bar. Look for the speech bubble. It fills in while Glance listens.";
            title = @"Done";
            symbol = @"checkmark";
            more = _live ? @"Keep listening" : @"";
        } else if (!ready) {
            body = _problem ? [@"The download stopped. " stringByAppendingString:_problem] :
                _current ? @"Getting your languages. This happens once, then Glance works offline." : @"Your languages still need to download.";
            title = _current ? @"Downloading…" : _problem ? @"Try again" : @"Download";
            symbol = _current ? @"arrow.down.circle" : @"arrow.clockwise";
            enabled = !_current;
            if (_current) more = @"Cancel download";
        } else if (_silent) {
            body = @"No captions yet? Allow Glance under Screen & System Audio Recording, then stop and start captions.";
            title = _live ? @"Play it again" : @"Start captions";
            symbol = _live ? @"speaker.wave.2.fill" : @"play.fill";
            more = @"Open System Settings";
        } else if (_live) {
            body = listens ? @"Say something, then look up. Your words appear at the top of your screen." :
                @"Play a short sentence, then look up. The words appear at the top of your screen.";
            title = listens ? @"Listening…" : _played ? @"Play it again" : @"Play a sentence";
            symbol = listens ? @"mic.fill" : @"speaker.wave.2.fill";
            enabled = !listens;
        } else {
            body = @"Start captions and click Allow if macOS asks. Glance needs to hear your audio to caption it.";
            title = _starting ? @"Starting…" : @"Start captions";
            symbol = @"play.fill";
            enabled = !_starting;
        }
        _body.stringValue = body;
        _progress.hidden = ready || !_current;
        _progress.doubleValue = _current.progress;
        _later.title = more;
        _later.hidden = !more.length;
        _later.needsDisplay = YES;
        _stage.icon.image = statusIcon(_live);
        [_stage.notch growTo:_live ? NSMakeSize(250,30) : NSMakeSize(186,26)];
    }
    _primary.title = title;
    _primary.symbol = symbol;
    _primary.enabled = enabled;
    _primary.needsDisplay = YES;
}

- (void)next:(id)sender {
    if (_step < 3) {
        if (_step == 1) self.fetch();
        if (_step == 2) self.chooseSource(_source);
        [self show:_step+1 forward:YES];
    } else if (_heard) [_window performClose:nil];
    else if (!LanguageChoice.current.speechReady) self.fetch();
    else if (!_live) {
        _silent = NO;
        self.toggle();
    } else [self playSample];
}
- (void)goBack:(id)sender { [self show:_step-1 forward:NO]; }
- (void)secondary:(id)sender {
    if (!_heard && _current) { self.cancel(); return; }
    if (!_heard && _silent) {
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
            @"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"]];
        return;
    }
    if (_heard) _live = NO; // Leave this session running after the window closes.
    [_window performClose:nil];
}

// Speak with the voices that come with macOS. Glance hears it like any app.
- (void)playSample {
    AVSpeechSynthesisVoice *voice = nil;
    NSString *words = nil;
    for (NSString *code in LanguageChoice.current.sources) {
        NSString *base = speechBase(code);
        for (AVSpeechSynthesisVoice *each in AVSpeechSynthesisVoice.speechVoices) {
            if (![each.language hasPrefix:[base stringByAppendingString:@"-"]]) continue;
            voice = [AVSpeechSynthesisVoice voiceWithLanguage:each.language] ?: each;
            words = [samplePhrases(base) componentsJoinedByString:@" "];
            break;
        }
        if (voice) break;
    }
    if (!voice) {
        _body.stringValue = @"Play a video or a podcast, then look up. The words appear at the top of your screen.";
        return;
    }
    if (!_voice) _voice = AVSpeechSynthesizer.new;
    [_voice stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    AVSpeechUtterance *line = [AVSpeechUtterance speechUtteranceWithString:words];
    line.voice = voice;
    [_voice speakUtterance:line];
    _played = YES;
    _silent = NO;
    [_patience invalidate];
    __weak Welcome *weakSelf = self;
    _patience = [NSTimer scheduledTimerWithTimeInterval:10 repeats:NO block:^(NSTimer *timer) {
        weakSelf.silent = weakSelf.live && !weakSelf.heard;
        [weakSelf refresh];
    }];
    [self refresh];
}

- (void)download:(LanguageDownload *)download error:(NSString *)error {
    _current = download;
    _problem = error;
    if (_step == 3) [self refresh];
}
- (void)live:(BOOL)live starting:(BOOL)starting captions:(NSUInteger)count {
    if (live == _live && starting == _starting && (_heard || !live || !count)) return;
    _live = live;
    _starting = starting;
    if (live && count && _step == 3) _heard = YES;
    if (_heard) [_patience invalidate];
    if (_step == 3) [self refresh];
}

- (void)windowWillClose:(NSNotification *)note {
    [_stage quiet];
    [_stage.notch stop];
    [_patience invalidate];
    [_voice stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    // A try-out should not keep listening once you are done with it.
    if (_step == 3 && _live) self.toggle();
    self.closed();
}
@end
