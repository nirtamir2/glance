#import "Vocabulary.h"
#import "Glance.h"
#import "Copilot.h"
#import "MenuPage.h"
#import "PanelMotion.h"
#import "Saving.h"
#import "QuickActions.h"
#import <QuartzCore/QuartzCore.h>

void drawSymbol(NSString *name, NSColor *ink, NSRect box) {
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPaletteColors:@[ink]];
    NSImage *image = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil]
                     imageWithSymbolConfiguration:config];
    CGFloat scale = NSWidth(box) / MAX(1,MAX(image.size.width,image.size.height));
    NSSize fit = NSMakeSize(image.size.width*scale,image.size.height*scale);
    [image drawInRect:NSMakeRect(NSMidX(box)-fit.width/2,NSMidY(box)-fit.height/2,fit.width,fit.height)];
}

// The whole capsule is one focusable action, including its status and shortcut.
@interface CaptureButton : MenuAction
@property(copy) NSString *statusText;
@end

@implementation CaptureButton
- (BOOL)isFlipped { return YES; }
- (NSString *)accessibilityHelp { return self.toolTip ?: _statusText; }
- (void)drawRect:(NSRect)dirty {
    CGFloat mid = NSMidY(self.bounds), right = NSMaxX(self.bounds)-31;
    NSBezierPath *pill = roundBox(NSInsetRect(self.bounds,.5,.5),mid);
    BOOL hot = self.enabled && self.hovered;
    [rgb(self.highlighted ? 0x1e1e26 : hot ? 0x0d0d11 : 0x030305) setFill];
    [pill fill];
    [rgb(hot ? 0x555560 : 0x34343a) setStroke];
    [pill stroke];

    // Use a fixed waveform so it never implies that the microphone is active.
    const CGFloat bars[] = {5,13,23,11,18,9,4};
    for (NSUInteger i=0; i<7; i++) {
        [rgb(i<3 ? 0xd2ceff : 0xa59cff) setFill];
        [roundBox(NSMakeRect(19+5*i,mid-bars[i]/2,3,bars[i]),1.5) fill];
    }
    NSColor *accent = rgb(!self.enabled ? 0x71717e : self.active ? 0xffa59f : 0xbdb6ff);
    [(self.highlighted ? [accent shadowWithLevel:.2] : accent) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(right-20,mid-20,40,40)] fill];
    BOOL play = [self.symbol isEqual:@"play.fill"];
    drawSymbol(self.symbol,rgb(0x19172a),NSMakeRect(right-(play ? 7 : 8),mid-8,16,16));

    NSDictionary *title = typeStyle(14,NSFontWeightSemibold,rgb(self.enabled ? 0xf7f7fa : 0xaaaab5));
    NSDictionary *detail = typeStyle(11.5,NSFontWeightRegular,rgb(self.active ? 0xbdb6ff : 0xb2b2be));
    [self.title drawAtPoint:NSMakePoint(65,mid-18) withAttributes:title];
    NSRect line = NSMakeRect(65,mid+2,right-65-30,17);
    [_statusText drawWithRect:line options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingTruncatesLastVisibleLine
                   attributes:detail];
    if (self.shortcut.length) {
        NSDictionary *keys = typeStyle(12,NSFontWeightMedium,rgb(0xaaaab5));
        CGFloat x = NSMaxX(line)-ceil([self.shortcut sizeWithAttributes:keys].width);
        CGFloat y = 65+[_statusText sizeWithAttributes:detail].width+6 > x ? mid-17 : mid-7;
        [self.shortcut drawAtPoint:NSMakePoint(x,y) withAttributes:keys];
    }
}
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
    BOOL nav = self.tag == PreviousCaption || self.tag == NextCaption;
    BOOL row = (primary && !_centered) || history;
    BOOL hot = self.enabled && (_hovered || self.highlighted);
    NSColor *ink = rgb(!self.enabled ? 0x8c8d9a : primary ? 0x151426 :
        _danger ? 0xffaaa8 : history || self.tag == Preview || (_filled && _active) ? 0xc4bfff : 0xe0e0e8);
    NSColor *fill = primary ? rgb(_active ? 0xffb3aa : 0xb9b3ff) :
        (history || nav || _filled) ? rgb(0x29292f) : _danger ? rgb(0x3c272b) : NSColor.clearColor;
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
    drawSymbol(_symbol,ink,NSMakeRect(x,mid-size/2,size,size));
    [self.title drawAtPoint:NSMakePoint(x+size+(row ? 10 : 6),round(mid-text.height/2)) withAttributes:style];
    if (_shortcut.length) {
        NSDictionary *keys = typeStyle(12,NSFontWeightMedium,ink);
        CGFloat right = NSWidth(self.bounds)-13;
        [_shortcut drawAtPoint:NSMakePoint(right-ceil([_shortcut sizeWithAttributes:keys].width),mid-7)
                withAttributes:keys];
    }
}
@end

// One line of a settings list. It names a page and shows what is chosen there.
@interface MenuRow : MenuAction
@property(nonatomic, copy) NSString *value;
@property unsigned valueInk;
@property BOOL first, last;
@end

@implementation MenuRow
- (void)setValue:(NSString *)value {
    _value = [value copy];
    [self setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@",self.title,value]];
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    // Extend past the edges that touch another row, so only the ends are round.
    NSRect card = self.bounds;
    if (!_first) { card.origin.y -= 12; card.size.height += 12; }
    if (!_last) card.size.height += 12;
    NSBezierPath *shape = roundBox(card,11);
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(self.bounds);
    [rgb(0x25252b) setFill];
    [shape fill];
    if (self.enabled && (self.hovered || self.highlighted)) {
        [[NSColor colorWithWhite:1 alpha:self.highlighted ? .12 : .055] setFill];
        [shape fill];
    }
    CGFloat mid = NSMidY(self.bounds), right = NSMaxX(self.bounds);
    if (!_last) {
        [rgb(0x37373e) setFill];
        NSRectFill(NSMakeRect(45,NSMaxY(self.bounds)-1,right-45,1));
    }
    [NSGraphicsContext restoreGraphicsState];
    drawSymbol(self.symbol,rgb(self.enabled ? 0xbdb6ff : 0x77758f),NSMakeRect(14,mid-9,18,18));
    drawSymbol(@"chevron.right",rgb(self.enabled ? 0x85858f : 0x4c4c55),NSMakeRect(right-21,mid-5,10,10));
    NSDictionary *strong = typeStyle(13,NSFontWeightMedium,rgb(self.enabled ? 0xf3f3f6 : 0x8c8d9a));
    [self.title drawAtPoint:NSMakePoint(45,mid-8.5) withAttributes:strong];
    CGFloat left = 45+ceil([self.title sizeWithAttributes:strong].width)+14;
    NSMutableDictionary *soft = typeStyle(13,NSFontWeightRegular,rgb(self.enabled ? _valueInk ?: 0xadadba : 0x77777f)).mutableCopy;
    CGFloat width = MIN(right-29-left,ceil([_value sizeWithAttributes:soft].width)+1);
    [_value drawWithRect:NSMakeRect(right-29-width,mid-8.5,width,17)
        options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingTruncatesLastVisibleLine attributes:soft];
}
@end

@interface LayoutChoice : MenuAction
@property NSInteger location;
@end

@implementation LayoutChoice
- (BOOL)isFlipped { return NO; }
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSRect screen = NSMakeRect(3,25,NSWidth(self.bounds)-6,NSHeight(self.bounds)-29);
    NSBezierPath *bezel = roundBox(screen,10);
    if (on || self.hovered) {
        [rgb(on ? 0xbfb7ff : 0x73737e) setStroke];
        NSBezierPath *ring = roundBox(NSInsetRect(screen,-2,-2),12);
        ring.lineWidth = on ? 2 : 1;
        [ring stroke];
    }
    [NSGraphicsContext saveGraphicsState];
    [bezel addClip];
    // The picture is drawn for a 68 by 45 screen.
    NSAffineTransform *fit = NSAffineTransform.transform;
    [fit translateXBy:3 yBy:25];
    [fit scaleXBy:NSWidth(screen)/68 yBy:NSHeight(screen)/45];
    [fit translateXBy:-3 yBy:-25];
    [fit concat];
    // Draw the same wallpaper behind every position so only the caption moves.
    NSGradient *sky = [[NSGradient alloc] initWithStartingColor:rgb(on ? 0x6a5dd1 : 0x565875)
                                                   endingColor:rgb(on ? 0xe2dfff : 0xb8b9ce)];
    [sky drawInRect:NSMakeRect(3,25,68,45) angle:65];
    for (int i=0; i<2; i++) {
        NSBezierPath *ridge = NSBezierPath.bezierPath;
        [ridge moveToPoint:NSMakePoint(3,25)];
        [ridge lineToPoint:NSMakePoint(3,56-13*i)];
        [ridge curveToPoint:NSMakePoint(71,63-15*i)
              controlPoint1:NSMakePoint(31,50-14*i) controlPoint2:NSMakePoint(40,22+13*i)];
        [ridge lineToPoint:NSMakePoint(71,25)];
        NSGradient *shade = [[NSGradient alloc] initWithStartingColor:rgb(on ? 0x363088 : 0x343448)
                                                         endingColor:rgb(on ? 0xa997ff : 0x898ba9)];
        [shade drawInBezierPath:ridge angle:i ? 200 : 15];
    }
    const CGFloat y[] = {56,29,54,41};
    CGFloat x = _location == 3 ? 35 : 19;
    CGFloat width = _location == 3 ? 30 : 36;
    [NSColor.blackColor setFill];
    [roundBox(NSMakeRect(x,y[_location],width,_location ? 11 : 20),5) fill];
    [rgb(0xf1efff) setFill];
    [roundBox(NSMakeRect(x+7,y[_location]+5,width-14,1.5),.75) fill];
    if (self.highlighted) { [[NSColor colorWithWhite:0 alpha:.23] setFill]; NSRectFillUsingOperation(NSMakeRect(3,25,68,45),NSCompositingOperationSourceOver); }
    [NSGraphicsContext restoreGraphicsState];
    NSDictionary *attrs = typeStyle(11.5,on ? NSFontWeightSemibold : NSFontWeightMedium,rgb(on ? 0xccc5ff : 0xbfbfc9));
    [self.title drawAtPoint:NSMakePoint(round(NSMidX(self.bounds)-[self.title sizeWithAttributes:attrs].width/2),2)
             withAttributes:attrs];
}
@end

static NSPopover *popover;
static NSString *placementName(NSUInteger place) { return @[@"Notch",@"Bottom",@"Top",@"Floating"][MIN(3,place)]; }
@interface Controls : MenuPage <NSPopoverDelegate>
@property PanelMotion *motion;
@property NSSegmentedControl *sources;
@property CaptureButton *start;
@property MenuAction *sample, *clipButton, *save, *clear, *readerButton;
@property MenuAction *history, *previous, *next;
@property MenuRow *languageRow, *translationRow, *placementRow, *transcriptRow, *shortcutRow;
@property MenuPage *translationPage, *placementPage, *transcriptPage;
@property NSTextField *summary, *translationNote, *placementNote, *saveNote;
@property NSBox *transcriptDivider;
@property NSSwitch *translate, *autosave;
@property NSPopUpButton *folder, *input;
@property LanguageList *targets;
@property NSUInteger captionCount;
@property BOOL capturing, noMicrophone;
// The languages and the input are locked while a session runs.
@property BOOL editable;
@property LanguageDownload *download;
@property BOOL downloadingDictation;
@property(weak) DictationPage *dictationPage;
@property NSString *dictationError;
@property NSTimer *progressTimer;
@property NSString *downloadError, *idleNote, *idleShortcut;
@property NSArray *downloading, *listedSources;
@property MenuAction *transfer;
@property Welcome *welcome;
@property MenuPage *returning; // Shown again on the way back.
@property NSMutableArray<LayoutChoice *> *placements;
@property NSTimer *clearTimer, *feedbackTimer;
@end

@implementation MenuPage
- (NSTextField *)text:(NSString *)label frame:(NSRect)frame size:(CGFloat)size color:(unsigned)c {
    NSTextField *t = [NSTextField labelWithString:label];
    t.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    t.textColor = rgb(c);
    t.frame = frame;
    [self.view addSubview:t];
    return t;
}
- (MenuAction *)button:(NSString *)text symbol:(NSString *)symbol frame:(NSRect)frame action:(Action)action {
    MenuAction *b = [MenuAction new];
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
- (NSBox *)divider:(CGFloat)y {
    NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(18,y,318,1)];
    box.boxType = NSBoxCustom;
    box.borderWidth = 0;
    box.fillColor = rgb(0x303034);
    [self.view addSubview:box];
    return box;
}
- (void)makeView:(CGFloat)height {
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,354,height)];
    _menuSize = self.view.frame.size;
    self.view.wantsLayer = YES;
    self.view.layer.backgroundColor = rgb(0x1a1a1e).CGColor;
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
}
- (void)makeView:(CGFloat)height title:(NSString *)title back:(id)target action:(SEL)action {
    [self makeView:height];
    MenuAction *back = [self button:@"" symbol:@"chevron.left" frame:NSMakeRect(9,height-45,32,32) action:Language];
    back.target = target;
    back.action = action;
    back.toolTip = @"Back";
    [back setAccessibilityLabel:@"Back"];
    [self text:title frame:NSMakeRect(45,height-39,290,20) size:15 color:0xf7f7fa];
}
- (NSSwitch *)toggle:(NSString *)label in:(MenuPage *)page y:(CGFloat)y action:(SEL)action {
    NSTextField *title = [page text:label frame:NSMakeRect(17,y+3,250,18) size:13 color:0xf3f3f6];
    [title setAccessibilityElement:NO];
    NSSwitch *control = [[NSSwitch alloc] initWithFrame:NSMakeRect(297,y,40,25)];
    control.controlSize = NSControlSizeSmall;
    control.target = self;
    control.action = action;
    [control setAccessibilityLabel:label];
    [page.view addSubview:control];
    return control;
}

@end

@implementation Controls
- (MenuRow *)row:(NSString *)title symbol:(NSString *)symbol y:(CGFloat)y action:(SEL)action {
    MenuRow *row = [[MenuRow alloc] initWithFrame:NSMakeRect(16,y,322,42)];
    row.title = title;
    row.symbol = symbol;
    row.target = self;
    row.action = action;
    row.bordered = NO;
    [self.view addSubview:row];
    return row;
}

- (NSTextField *)note:(NSRect)frame in:(MenuPage *)page {
    NSTextField *note = [page text:@"" frame:frame size:12 color:0xadadba];
    note.font = [NSFont systemFontOfSize:12];
    note.cell.wraps = YES;
    note.maximumNumberOfLines = 3;
    return note;
}

- (void)makeTranslationPage {
    MenuPage *page = _translationPage = MenuPage.new;
    page.staysOpen = YES;
    [page makeView:500 title:@"Translation" back:self action:@selector(goBack:)];
    _translate = [self toggle:@"Translate captions" in:page y:419 action:@selector(act:)];
    _translate.tag = Translate;
    _targets = [[LanguageList alloc] initWithFrame:NSMakeRect(0,64,354,344)];
    __weak Controls *weakSelf = self;
    _targets.name = ^(NSString *code) { return targetNames()[code]; };
    _targets.chosen = ^BOOL(NSString *code) {
        return LanguageChoice.current.enabled && [LanguageChoice.current.target isEqual:code];
    };
    _targets.pick = ^(NSString *code) {
        LanguageChoice *choice = LanguageChoice.current;
        choice.target = code;
        choice.enabled = YES;
        [weakSelf applySelection];
        [weakSelf fetchSelection];
    };
    [page.view addSubview:_targets];
    [page divider:63];
    _translationNote = [self note:NSMakeRect(17,22,320,18) in:page];
    _transfer = [page button:@"" symbol:@"arrow.down.circle" frame:NSMakeRect(18,12,318,40) action:Toggle];
    _transfer.target = self;
    _transfer.action = @selector(transfer:);
    _transfer.centered = YES;
}

- (void)makePlacementPage {
    MenuPage *page = _placementPage = MenuPage.new;
    page.staysOpen = YES;
    [page makeView:410 title:@"Placement" back:self action:@selector(goBack:)];
    _placements = NSMutableArray.array;
    const NSUInteger order[] = {0,2,1,3};
    for (NSUInteger i=0; i<4; i++) {
        LayoutChoice *b = [LayoutChoice new];
        b.location = order[i];
        b.title = placementName(order[i]);
        b.tag = Position;
        b.target = self;
        b.action = @selector(act:);
        b.bordered = NO;
        b.frame = NSMakeRect(17+164*(i%2),228-132*(CGFloat)(i/2),156,125);
        [b setAccessibilityLabel:b.title];
        [b setAccessibilityRole:NSAccessibilityRadioButtonRole];
        [page.view addSubview:b];
        [_placements addObject:b];
    }
    _placementNote = [self note:NSMakeRect(17,62,320,18) in:page];
    _sample = [page button:@"Preview" symbol:@"eye" frame:NSMakeRect(18,12,318,40) action:Preview];
    _sample.target = self;
    _sample.filled = _sample.centered = YES;
}

- (void)makeTranscriptPage {
    MenuPage *page = _transcriptPage = MenuPage.new;
    page.staysOpen = YES;
    [page makeView:268 title:@"Transcripts" back:self action:@selector(goBack:)];
    _autosave = [self toggle:@"Save to files" in:page y:186 action:@selector(toggleSaving:)];
    [page text:@"Folder" frame:NSMakeRect(17,151,90,18) size:13 color:0xf3f3f6];
    _folder = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(104,146,237,28) pullsDown:YES];
    _folder.font = [NSFont systemFontOfSize:13];
    _folder.bordered = NO;
    _folder.alignment = NSTextAlignmentRight;
    _folder.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _folder.autoenablesItems = NO;
    [_folder addItemsWithTitles:@[@"",@"Show in Finder",@"Choose Folder…"]];
    [_folder itemAtIndex:1].action = @selector(showSaved:);
    [_folder itemAtIndex:2].action = @selector(chooseFolder:);
    [_folder itemAtIndex:1].target = [_folder itemAtIndex:2].target = self;
    [_folder setAccessibilityLabel:@"Transcript folder"];
    [page.view addSubview:_folder];
    [page divider:134];
    _saveNote = [self note:NSMakeRect(17,71,320,50) in:page];
    MenuAction *past = [page button:@"History" symbol:@"clock.arrow.circlepath" frame:NSMakeRect(18,12,318,40) action:Language];
    past.target = self;
    past.action = @selector(openHistory:);
    past.filled = past.centered = YES;
    past.toolTip = @"Translations and dictation from this session";
}

// Keep the device UID separate from its display name. Two headsets can have
// identical names, and a missing device may come back with a new numeric ID.
- (void)refreshInputs {
    NSDictionary<NSString *,NSString *> *names = microphoneNames();
    NSString *selected = [NSUserDefaults.standardUserDefaults stringForKey:MicrophonePreference];
    [_input removeAllItems];
    [_input addItemWithTitle:@"System default"];
    NSArray *uids = [names.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSComparisonResult order = [names[a] localizedStandardCompare:names[b]];
        return order == NSOrderedSame ? [a compare:b] : order;
    }];
    for (NSString *uid in uids) {
        NSString *title = names[uid];
        for (int n = 2; [_input itemWithTitle:title]; n++)
            title = [NSString stringWithFormat:@"%@ (%d)",names[uid],n];
        [_input addItemWithTitle:title];
        _input.lastItem.representedObject = uid;
    }
    if (selected.length && !names[selected]) {
        [_input addItemWithTitle:@"Unavailable"];
        _input.lastItem.representedObject = selected;
        _input.lastItem.enabled = NO;
    }
    [_input selectItemAtIndex:selected.length ? [_input indexOfItemWithRepresentedObject:selected] : 0];
    _input.toolTip = selected.length && !names[selected] ? @"Reconnect your microphone or choose another input." :
        @"Used for captions and dictation. Changes apply next time you start.";
}
- (void)inputsWillOpen:(NSNotification *)note { [self refreshInputs]; }
- (void)chooseInput:(NSPopUpButton *)sender {
    if (!_editable) return;
    [NSUserDefaults.standardUserDefaults setObject:sender.selectedItem.representedObject forKey:MicrophonePreference];
    [self refreshInputs];
}
- (void)viewWillAppear {
    [super viewWillAppear];
    [self refreshInputs];
}
- (void)loadView {
    [self makeView:431];
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(15,387,32,32);
    [self.view addSubview:icon];
    [self text:@"Glance" frame:NSMakeRect(52,394,118,20) size:15 color:0xf7f7fa];
    MenuAction *copilot = [self button:@"Copilot" symbol:@"arrowshape.turn.up.left" frame:NSMakeRect(217,388,85,30) action:SuggestReply];
    prepareUpdates(self, NSMinY(copilot.frame), ^BOOL{
        return !self.editable || self.download != nil;
    }, ^BOOL{ return !self.clear.hidden && self.clear.enabled; });
    copilot.toolTip = @"Set up suggested replies and choose a model";
    copilot.action = @selector(openCopilot:);
    MenuAction *quit = [self button:@"" symbol:@"power" frame:NSMakeRect(310,387,32,32) action:Quit];
    quit.toolTip = @"Quit Glance";
    [quit setAccessibilityLabel:quit.toolTip];
    _start = [[CaptureButton alloc] initWithFrame:NSMakeRect(16,313,322,64)];
    _start.title = @"Start captions";
    _start.symbol = @"play.fill";
    _start.target = self;
    _start.action = @selector(act:);
    _start.tag = Toggle;
    _start.bordered = NO;
    [self.view addSubview:_start];
    _sources = [NSSegmentedControl segmentedControlWithLabels:@[sourceName(SystemSound),sourceName(Microphone),sourceName(BothSources)]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(act:)];
    _sources.tag = InputSource;
    _sources.frame = NSMakeRect(18,272,318,32);
    _sources.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    _sources.segmentDistribution = NSSegmentDistributionFillEqually;
    _sources.selectedSegmentBezelColor = rgb(0x5d5596);
    [_sources setAccessibilityLabel:@"Audio source"];
    [self.view addSubview:_sources];
    [self text:@"Microphone" frame:NSMakeRect(21,241,97,18) size:12 color:0xadadba];
    _input = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(117,237,222,28) pullsDown:NO];
    _input.bordered = NO;
    _input.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    _input.alignment = NSTextAlignmentRight;
    _input.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _input.autoenablesItems = NO;
    _input.target = self;
    _input.action = @selector(chooseInput:);
    [_input setAccessibilityLabel:@"Microphone for captions and dictation"];
    [_input addItemWithTitle:@"System default"];
    [self.view addSubview:_input];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(inputsWillOpen:)
        name:NSPopUpButtonWillPopUpNotification object:_input];

    // What you set once lives a step deeper, with its current value in view.
    _languageRow = [self row:@"Languages" symbol:@"waveform.and.mic" y:184 action:@selector(openLanguages:)];
    _translationRow = [self row:@"Translation" symbol:@"translate" y:142 action:@selector(openTranslation:)];
    _placementRow = [self row:@"Placement" symbol:@"macwindow" y:100 action:@selector(openPlacement:)];
    _transcriptRow = [self row:@"Transcripts" symbol:@"doc.text" y:58 action:@selector(openTranscripts:)];
    _shortcutRow = [self row:@"Shortcuts" symbol:@"command" y:16 action:@selector(openShortcuts:)];
    _languageRow.first = _shortcutRow.last = YES;
    [self refreshShortcuts];
    _editable = YES;
    [self makeTranslationPage];
    [self makePlacementPage];
    [self makeTranscriptPage];
    _transcriptDivider = [self divider:0];
    // Keep settings pinned to the top as rows appear below the divider.
    for (NSView *view in self.view.subviews) view.autoresizingMask = NSViewMinYMargin;

    _previous = [self button:@"" symbol:@"chevron.left" frame:NSMakeRect(18,88,36,35) action:PreviousCaption];
    _previous.toolTip = @"Previous phrase";
    [_previous setAccessibilityLabel:_previous.toolTip];
    _history = [self button:@"Pause reading" symbol:@"pause.fill" frame:NSMakeRect(59,88,236,35) action:LookBack];
    _next = [self button:@"" symbol:@"chevron.right" frame:NSMakeRect(300,88,36,35) action:NextCaption];
    _next.toolTip = @"Next phrase";
    [_next setAccessibilityLabel:_next.toolTip];
    _readerButton = [self button:@"Transcript" symbol:@"text.alignleft" frame:NSMakeRect(228,44,115,30) action:ReadTranscript];
    _readerButton.toolTip = @"Read the full transcript, pause scrolling or return to live captions.";
    _summary = [self text:@"" frame:NSMakeRect(16,50,210,17) size:11.5 color:0xadadba];
    _clipButton = [self button:@"Copy" symbol:@"doc.on.doc" frame:NSMakeRect(8,10,84,30) action:CopyText];
    _save = [self button:@"Save…" symbol:@"square.and.arrow.down" frame:NSMakeRect(101,10,82,30) action:SaveText];
    _clear = [self button:@"Clear" symbol:@"trash" frame:NSMakeRect(258,10,86,30) action:Clear];
    [self updateFooterForLive:NO count:0];
    [self refreshSaving];
}

- (NSSize)menuSize {
    NSSize size = super.menuSize;
    if (!_summary.hidden) size.height += 83;
    if (!_history.hidden) size.height += 52;
    return size;
}

// Reserve export space as soon as listening starts. The first caption and
// subsequent partial results must never move a control under the pointer.
- (void)updateFooterForLive:(BOOL)live count:(NSUInteger)count {
    BOOL empty = !live && !count;
    if (_history.hidden == !live && _summary.hidden == empty) return;
    _history.hidden = _previous.hidden = _next.hidden = !live;
    _summary.hidden = _transcriptDivider.hidden = empty;
    _clipButton.hidden = _save.hidden = _clear.hidden = empty;
    _readerButton.hidden = empty;
    NSSize size = self.menuSize;
    [self.view setFrameSize:size];
    if (popover.contentViewController == self) popover.contentSize = size;
}

- (void)showChoice {
    LanguageChoice *choice = LanguageChoice.current;
    if (![_listedSources isEqual:choice.sources]) {
        _listedSources = choice.sources;
        NSMutableOrderedSet *top = [NSMutableOrderedSet orderedSetWithObject:choice.target ?: @""];
        for (NSString *code in systemLanguages()) [top addObject:speechBase(code)];
        [top addObjectsFromArray:@[@"en",@"es",@"he"]];
        _targets.codes = choice.targets;
        _targets.suggested = top.array;
        [_targets reload];
    }
    _translate.state = choice.enabled;
    _targets.enabled = _editable;
    _languageRow.value = choice.summary;
    _languageRow.enabled = _editable;
    _languageRow.toolTip = _editable ? choice.title : @"Stop captions to change languages";
}

- (void)refreshDownload {
    LanguageChoice *choice = LanguageChoice.current;
    BOOL ready = choice.speechReady;
    BOOL missing = choice.enabled && !choice.translationReady;
    NSString *target = targetNames()[choice.target];
    // Once speech is available, the primary action always controls listening.
    BOOL pending = ready && missing;
    _transfer.hidden = !pending;
    _translationNote.hidden = pending;
    if (pending) {
        _transfer.title = _download ? @"Cancel download" : _downloadError ? @"Retry translation" :
            [@"Download · " stringByAppendingString:packSize(downloadBytes(choice.translationPacks))];
        _transfer.symbol = _download ? @"xmark.circle" : @"arrow.down.circle";
        _transfer.toolTip = _downloadError;
        _transfer.needsDisplay = YES;
    }
    _translationRow.valueInk = missing && !_download ? 0xffc078 : 0;
    _translationRow.value = !choice.enabled ? @"Off" : !missing ? target : _download ? @"Downloading…" :
        _downloadError ? @"Download failed" : @"Needs download";
    BOOL pivot = NO;
    for (NSString *code in choice.sources) pivot |= translationRoute(code,choice.target).count == 2;
    _translationNote.stringValue = !_editable ? @"Stop captions to change the language." :
        !choice.enabled ? @"Pick a language to turn on translation." :
        pivot ? @"Translated via English, so it can be less exact." : @"Translation runs on this Mac.";
    if (_editable) {
        _start.active = NO;
        _start.title = ready ? @"Start captions" : _download ? @"Cancel download" :
            _downloadError ? @"Retry download" : [@"Download · " stringByAppendingString:packSize(downloadBytes(choice.packs))];
        _start.symbol = ready ? @"play.fill" : _download ? @"xmark.circle" : @"arrow.down.circle";
        _start.shortcut = ready ? _idleShortcut : @"";
    }
    _start.toolTip = _downloadError;
    _start.statusText = _download ? _download.status : _downloadError ?
        (ready ? @"Translation failed · Captions ready" : @"Download failed · Hover for details") :
        !ready ? @"Download once to use offline" : missing ? @"Translation needs a download" : _idleNote;
    _start.needsDisplay = YES;
    [_dictationPage download:_download forDictation:_downloadingDictation error:_dictationError];
    [_welcome download:_download error:_downloadError];
}

- (void)cancelDownload {
    [_download cancel];
    _download = nil;
    _downloading = nil;
    _downloadingDictation = NO;
    _downloadError = nil;
    [_progressTimer invalidate];
    _progressTimer = nil;
}

- (LanguageDownload *)newDownload { return LanguageDownload.new; }

- (void)downloadPacks:(NSArray *)packs forDictation:(BOOL)dictation speechFirst:(BOOL)speech {
    _downloading = packs;
    _downloadingDictation = dictation;
    _download = [self newDownload];
    [_download start:packs completion:^(NSString *error) {
        [self cancelDownload];
        if (dictation) self.dictationError = error;
        else self.downloadError = error;
        if (speech && !error) [self fetchSelection];
        else {
            [self refreshDownload];
            if (!error && (!dictation || LanguageChoice.current.translationReady)) post(Translate,0,nil);
        }
    }];
    _progressTimer = [NSTimer scheduledTimerWithTimeInterval:.2 repeats:YES block:^(NSTimer *timer){
        [self refreshDownload];
    }];
}

- (void)fetchSelection {
    LanguageChoice *choice = LanguageChoice.current;
    BOOL speech = !choice.speechReady;
    NSArray *packs = speech ? choice.speechPacks : choice.translationPacks;
    // Changing a target during the speech download must not restart speech.
    if (_download && [_downloading isEqual:packs]) return;
    [self cancelDownload];
    if (speech || (choice.enabled && !choice.translationReady))
        [self downloadPacks:packs forDictation:NO speechFirst:speech];
    [self refreshDownload];
}

- (void)transfer:(id)sender {
    if (_download) {
        [self cancelDownload];
        [self refreshDownload];
    } else [self fetchSelection];
}

// Save the choice. Anything missing downloads only when you ask for it.
- (void)applySelection {
    LanguageChoice *choice = LanguageChoice.current;
    [choice save];
    if (_download && ![choice.packs containsObject:_downloading.firstObject]) [self cancelDownload];
    [self showChoice];
    [self refreshDownload];
    if (_editable) post(Language,[speechCodes() indexOfObject:choice.source],nil);
    else post(Translate,0,nil);
}

- (void)chooseSource:(AudioSource)source {
    [NSUserDefaults.standardUserDefaults setInteger:(NSInteger)source forKey:@"AudioSource"];
    post(InputSource,source,nil);
}

- (void)showPage:(MenuPage *)page {
    [page loadViewIfNeeded];
    BOOL forward = page != self && page != _returning;
    BOOL moves = popover.shown && page != popover.contentViewController;
    _returning = nil;
    popover.contentViewController = page;
    popover.contentSize = page.menuSize;
    // Pages come in from the right and leave the same way.
    if (!moves || !page.view.layer || ![_motion shouldAnimate]) return;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    NSMutableArray *parts = [NSMutableArray arrayWithObject:fade];
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        slide.fromValue = forward ? @18 : @-18;
        [parts addObject:slide];
    }
    CAAnimationGroup *enter = CAAnimationGroup.animation;
    enter.animations = parts;
    enter.duration = .2;
    enter.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.23 :1 :.32 :1];
    [page.view.layer addAnimation:enter forKey:@"page"];
}
- (void)goBack:(id)sender { [self showPage:self]; }
- (void)openTranslation:(id)sender { [self showPage:_translationPage]; }
- (void)openPlacement:(id)sender { [self showPage:_placementPage]; }
- (void)openTranscripts:(id)sender { [self showPage:_transcriptPage]; }
- (void)openHistory:(id)sender {
    [popover performClose:nil];
    showHistory();
}

- (void)refreshShortcuts {
    NSMutableArray *keys = NSMutableArray.array;
    for (QuickAction action=TranslateSelection; action<PasteLastDictation; action++) if (quickKeys(action)) [keys addObject:quickKeys(action)];
    _shortcutRow.value = [keys componentsJoinedByString:@"  "];
}
- (void)openShortcuts:(id)sender {
    SettingsPage *page = SettingsPage.new;
    page.staysOpen = YES;
    page.changed = ^{ [self refreshShortcuts]; };
    page.configure = ^{ [self openDictation]; };
    page.finish = ^{ [self showPage:self]; };
    [self showPage:page];
}

- (void)openDictation {
    DictationPage *page = DictationPage.new;
    _dictationPage = page;
    page.staysOpen = YES;
    page.finish = ^{ [self openShortcuts:nil]; };
    page.changed = ^{ self.dictationError = nil; [self refreshShortcuts]; [self refreshDownload]; };
    page.fetch = ^(NSArray *packs) {
        if (self.downloadingDictation) [self cancelDownload];
        else if (!self.download) {
            self.dictationError = nil;
            [self downloadPacks:packs forDictation:YES speechFirst:NO];
        }
        [self refreshDownload];
    };
    [self showPage:page];
    [self refreshDownload];
}

- (void)openLanguages:(id)sender {
    LanguagesPage *page = LanguagesPage.new;
    page.changed = ^{ [self applySelection]; };
    page.finish = ^(BOOL download) {
        if (download) [self fetchSelection];
        [self showPage:self];
    };
    [page loadViewIfNeeded];
    page.vocabulary.target = page.downloads.target = self;
    page.vocabulary.action = @selector(openVocabulary:);
    page.downloads.action = @selector(manageDownloads:);
    page.downloads.enabled = !_download;
    page.downloads.toolTip = _download ? @"Wait for the download or cancel it first." : @"View or remove language packs";
    if (!sender) _returning = page;
    [self showPage:page];
}

- (void)manageDownloads:(id)sender {
    Downloads *page = Downloads.new;
    page.finish = ^{
        [self showChoice];
        [self refreshDownload];
        [self openLanguages:nil];
    };
    [self showPage:page];
}

- (void)openWelcome {
    if (!_welcome) _welcome = Welcome.new;
    Welcome *welcome = _welcome;
    welcome.chooseSource = ^(AudioSource source) { [self chooseSource:source]; };
    welcome.fetch = ^{
        [self applySelection];
        [self fetchSelection];
    };
    welcome.cancel = ^{
        [self cancelDownload];
        [self refreshDownload];
    };
    welcome.toggle = ^{ post(Toggle,0,nil); };
    welcome.closed = ^{
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"Seen"];
        self.welcome = nil;
    };
    [welcome showWithSource:(AudioSource)_sources.selectedSegment];
    [self refreshDownload];
}

- (void)cancelClear {
    [_clearTimer invalidate];
    _clearTimer = nil;
    _clear.danger = NO;
    _clear.title = @"Clear";
    _clear.toolTip = @"Clear transcript";
}
- (BOOL)popoverShouldClose:(NSPopover *)sender {
    if (![_motion shouldAnimate]) return YES;
    [_motion dismiss:sender.contentViewController.view completion:^{ [sender close]; }];
    return NO;
}
- (void)popoverDidClose:(NSNotification *)notification {
    [_motion reset:popover.contentViewController.view];
}
- (void)viewDidDisappear {
    [super viewDidDisappear];
    [self cancelClear];
}
- (void)refreshSaving {
    BOOL on = savingEnabled();
    NSString *problem = savingProblem();
    NSURL *folder = savingFolder();
    _autosave.state = on;
    _transcriptRow.valueInk = problem ? 0xffaaa8 : 0;
    _transcriptRow.value = problem ? @"Couldn’t save" : on ? [@"Saved to " stringByAppendingString:folder.lastPathComponent] : @"Not saved";
    _transcriptRow.toolTip = problem;
    _saveNote.textColor = rgb(problem ? 0xffaaa8 : 0xadadba);
    _saveNote.stringValue = problem ? [@"Couldn’t save. " stringByAppendingString:problem] :
        @"One Markdown file for each conversation. Glance saves only the text, never the audio.";
    _saveNote.toolTip = problem;
    [_folder itemAtIndex:0].title = folder.lastPathComponent;
    [_folder itemAtIndex:1].enabled = [folder checkResourceIsReachableAndReturnError:nil];
    _folder.toolTip = folder.path.stringByAbbreviatingWithTildeInPath;
    NSString *place = !on ? @"In memory" : problem ? @"Not saved" :
        _capturing || savingPending() ? @"Saving to file" : savedFile() ? @"Saved to file" : @"In memory";
    _summary.stringValue = _captionCount ? [NSString stringWithFormat:@"%lu caption%@ · %@",
        (unsigned long)_captionCount,_captionCount == 1 ? @"" : @"s",place] :
        _capturing ? @"Waiting for the first caption…" : @"";
}
- (void)savingFailed:(NSURL *)folder {
    NSAlert *alert = NSAlert.new;
    alert.messageText = [NSString stringWithFormat:@"Glance can’t save to “%@”",folder.lastPathComponent];
    alert.informativeText = @"Choose another folder, or allow Glance under System Settings → Privacy & Security → Files & Folders.";
    [NSApp activate];
    [alert runModal];
}
- (void)toggleSaving:(id)sender {
    BOOL on = _autosave.state == NSControlStateValueOn;
    if (!setSaving(on)) {
        [popover close];
        [self savingFailed:savingFolder()];
    } else if (on) post(AutoSave,0,nil);
    [self refreshSaving];
}
- (void)showSaved:(id)sender {
    NSURL *file = savedFile();
    if ([file checkResourceIsReachableAndReturnError:nil]) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[file]];
    else [NSWorkspace.sharedWorkspace openURL:savingFolder()];
}
- (void)chooseFolder:(id)sender {
    [popover close];
    [NSApp activate];
    NSOpenPanel *panel = NSOpenPanel.openPanel;
    panel.canChooseFiles = NO;
    panel.canChooseDirectories = panel.canCreateDirectories = YES;
    panel.directoryURL = savingFolder();
    panel.message = @"Choose where Glance saves transcripts.";
    panel.prompt = @"Choose";
    if ([panel runModal] == NSModalResponseOK && !setSavingFolder(panel.URL)) [self savingFailed:panel.URL];
    [self refreshSaving];
}
- (void)openVocabulary:(id)sender {
    [popover close];
    [NSApp activate];
    editSpeechVocabulary();
}
- (void)openCopilot:(id)sender {
    [popover close];
    showCopilotSettings();
}
- (void)act:(NSControl *)control {
    NSUInteger kind = control.tag;
    if (kind == Toggle && _editable && !speechReady()) {
        [self transfer:control];
        return;
    }
    if (kind == Translate) {
        LanguageChoice.current.enabled = _translate.state == NSControlStateValueOn;
        [self applySelection];
        [self fetchSelection];
        return;
    }
    if (kind == InputSource) {
        [self chooseSource:(AudioSource)_sources.selectedSegment];
        return;
    }
    if (kind == Quit) { gc_stop(); [NSApp terminate:nil]; return; }
    if (kind == LookBack && _history.active) kind = ReturnToLive;
    if (kind == Clear && !_clearTimer) {
        _clear.danger = YES;
        _clear.title = @"Clear?";
        _clear.toolTip = savedFile() ? @"Click again to remove this transcript from memory. The saved file stays." :
            @"Click again to remove this transcript from memory.";
        _clearTimer = [NSTimer scheduledTimerWithTimeInterval:3 repeats:NO block:^(NSTimer *timer){ [self cancelClear]; }];
        return;
    }
    [self cancelClear];
    NSUInteger arg = kind == Position ? ((LayoutChoice *)control).location : 0;
    if (kind == Clear) forgetCaptions();
    if (kind == Position) placeCaptions(arg);
    if (kind == Toggle || kind == SaveText || kind == ReadTranscript) [popover performClose:nil];
    post(kind,arg,nil);
}
@end

static Controls *controls;

BOOL speechReady(void) {
    return LanguageChoice.current.speechReady;
}

void showWelcome(void) {
    if (controls.editable) [controls openWelcome];
}

void microphoneMissing(BOOL missing) { controls.noMicrophone = missing; }

void downloadLanguages(NSButton *anchor) {
    if (!popover.shown) showControls(anchor);
    if (popover.contentViewController == controls && !controls.download) [controls fetchSelection];
}

void refreshSaving(void) { [controls refreshSaving]; }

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
    controls.motion = PanelMotion.new;
    popover = NSPopover.new;
    popover.animates = NO;
    popover.delegate = controls;
    popover.contentViewController = controls;
    popover.behavior = NSPopoverBehaviorTransient;
    popover.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [controls loadViewIfNeeded];
}

void showControls(NSButton *anchor) {
    if (popover.shown && !controls.motion.closing) {
        [popover performClose:nil];
        return;
    }
    if (!popover.shown) [popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMinY];
    NSView *view = popover.contentViewController.view;
    NSPoint tip = [anchor.window convertPointToScreen:[anchor convertPoint:NSMakePoint(NSMidX(anchor.bounds),0) toView:nil]];
    CGFloat x = [view convertPoint:[view.window convertPointFromScreen:tip] fromView:nil].x;
    [controls.motion show:view from:NSMakePoint(MAX(0, MIN(NSWidth(view.bounds),x)),NSHeight(view.bounds))];
}

void updateControls(BOOL live, BOOL starting, BOOL finishing, BOOL hasShortcut, BOOL hasHistoryKey,
                    NSUInteger pos, NSUInteger lang, BOOL translate, NSUInteger count, AudioSource source, ReviewState review) {
    NSString *title = finishing ? @"Finishing…" : starting ? @"Cancel start" : live ? @"Stop captions" : @"Start captions";
    controls.start.symbol = live || starting ? @"stop.fill" : @"play.fill";
    controls.start.active = live || starting;
    controls.start.title = title;
    controls.start.shortcut = hasShortcut ? @"⌥⌘G" : @"";
    controls.start.enabled = !finishing;
    BOOL fallback = controls.noMicrophone && source == BothSources;
    controls.idleNote = fallback && live ? @"Mac audio only · No microphone" : [NSString stringWithFormat:@"%@ · %@",sourceName(source),
        finishing ? @"Finishing…" : starting ? @"Starting…" : live ? @"Listening" : @"On device"];
    controls.editable = controls.input.enabled = controls.sources.enabled = !live && !starting && !finishing;
    controls.sources.selectedSegment = source;
    NSString *locked = controls.sources.enabled ? nil : @"Stop captions to change the audio source.";
    [controls.sources setToolTip:locked ?: @"Capture Mac audio only. Microphone off." forSegment:SystemSound];
    [controls.sources setToolTip:locked ?: @"Use the microphone selected below. Glance asks for access when you start." forSegment:Microphone];
    [controls.sources setToolTip:locked ?: @"Caption the other side and add your own words to the transcript as Me. Headphones work best." forSegment:BothSources];
    controls.readerButton.enabled = count > 0 || live;
    controls.history.shortcut = hasHistoryKey ? @"⌥⌘B" : @"";
    controls.history.enabled = (review & CanPause) != 0;
    controls.history.active = (review & Paused) != 0;
    controls.previous.enabled = (review & CanRewind) != 0;
    controls.next.enabled = (review & CanAdvance) != 0;
    controls.history.title = controls.history.active ? @"Back to live" : @"Pause reading";
    controls.history.symbol = controls.history.active ? @"forward.end.fill" : @"pause.fill";
    controls.history.toolTip = controls.history.active ? @"Jump to the newest words." :
        @"Pause the words while Glance keeps listening. Tap the shortcut to toggle or hold for a quick pause.";
    controls.history.needsDisplay = YES;
    controls.sample.enabled = !live && !starting;
    for (LayoutChoice *b in controls.placements) {
        b.state = b.location == (NSInteger)pos;
        [b setAccessibilityValue:@(b.state)];
    }
    controls.placementRow.value = placementName(pos);
    controls.placementNote.stringValue = pos == 0 ? @"Drag the captions down to take them anywhere." :
        pos == 3 ? @"Drag to move. Double-click to send them back." : @"Clicks go through to the app underneath.";
    [controls showChoice];
    controls.translate.enabled = !starting && !finishing;
    MenuPage *page = (MenuPage *)popover.contentViewController;
    if (!controls.editable && page != controls && !page.staysOpen) [controls showPage:controls];
    controls.idleShortcut = controls.start.shortcut;
    [controls refreshDownload];
    controls.clipButton.enabled = controls.save.enabled = count > 0;
    controls.clear.enabled = count > 0 && !live && !starting;
    if (!controls.clear.enabled && controls.clearTimer) [controls cancelClear];
    [controls updateFooterForLive:live count:count];
    controls.captionCount = count;
    controls.capturing = live;
    [controls refreshSaving];
    [controls.welcome live:live starting:starting captions:count];
}
