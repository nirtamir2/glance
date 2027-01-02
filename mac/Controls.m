#import "Vocabulary.h"
#import "Glance.h"
#import "Copilot.h"
#import "MenuPage.h"
#import "PanelMotion.h"
#import "Saving.h"
#import "QuickActions.h"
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

static void drawSymbol(NSString *name, NSColor *ink, NSRect box) {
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
    BOOL row = primary || history;
    BOOL hot = self.enabled && (_hovered || self.highlighted);
    NSColor *ink = rgb(!self.enabled ? 0x8c8d9a : primary ? 0x151426 :
        _danger ? 0xffaaa8 : history || self.tag == Preview ? 0xc4bfff : 0xe0e0e8);
    NSColor *fill = primary ? rgb(_active ? 0xffb3aa : 0xb9b3ff) :
        (history || nav) ? rgb(0x29292f) : _danger ? rgb(0x3c272b) : NSColor.clearColor;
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

@interface LayoutChoice : MenuAction
@property NSInteger location;
@end

@implementation LayoutChoice
- (BOOL)isFlipped { return NO; }
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSRect screen = NSMakeRect(3,25,68,45);
    NSBezierPath *bezel = roundBox(screen,8);
    if (on || self.hovered) {
        [rgb(on ? 0xbfb7ff : 0x73737e) setStroke];
        NSBezierPath *ring = roundBox(NSInsetRect(screen,-2,-2),10);
        ring.lineWidth = on ? 2 : 1;
        [ring stroke];
    }
    [NSGraphicsContext saveGraphicsState];
    [bezel addClip];
    // Draw the same wallpaper behind every position so only the caption moves.
    NSGradient *sky = [[NSGradient alloc] initWithStartingColor:rgb(on ? 0x6a5dd1 : 0x565875)
                                                   endingColor:rgb(on ? 0xe2dfff : 0xb8b9ce)];
    [sky drawInRect:screen angle:65];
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
    if (self.highlighted) { [[NSColor colorWithWhite:0 alpha:.23] setFill]; [bezel fill]; }
    [NSGraphicsContext restoreGraphicsState];
    NSDictionary *attrs = typeStyle(11.5,on ? NSFontWeightSemibold : NSFontWeightMedium,rgb(on ? 0xccc5ff : 0xbfbfc9));
    [self.title drawAtPoint:NSMakePoint(round(NSMidX(self.bounds)-[self.title sizeWithAttributes:attrs].width/2),2)
             withAttributes:attrs];
}
@end

static NSPopover *popover;
@interface Controls : MenuPage <NSPopoverDelegate>
@property PanelMotion *motion;
@property NSSegmentedControl *sources;
@property CaptureButton *start;
@property MenuAction *sample, *clipButton, *save, *clear, *readerButton;
@property MenuAction *history, *previous, *next;
@property NSTextField *summary, *translationLabel, *saveLabel;
@property NSBox *transcriptDivider;
@property NSSwitch *translate, *autosave;
@property NSPopUpButton *folder;
@property NSUInteger captionCount;
@property BOOL capturing;
@property NSPopUpButton *languages, *targets;
@property LanguageDownload *download;
@property NSTimer *progressTimer;
@property NSString *downloadError, *menuSource, *idleNote, *idleShortcut;
@property NSArray *downloading;
@property MenuAction *manage, *transfer, *vocabulary;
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
- (void)fillMenu:(NSPopUpButton *)menu codes:(NSArray *)codes spoken:(BOOL)spoken {
    [menu removeAllItems];
    NSArray *quick = spoken ? @[@"auto",@"en",@"es",@"he"] : @[@"en",@"es",@"he"];
    NSMutableArray *rest = codes.mutableCopy;
    [rest removeObjectsInArray:quick];
    for (NSArray *section in @[quick,rest]) {
        if (section == rest) [menu.menu addItem:NSMenuItem.separatorItem];
        for (NSString *code in section) {
            if (section == quick && ![codes containsObject:code]) continue;
            [menu addItemWithTitle:spoken ? speechName(code) : targetNames()[code]];
            menu.lastItem.representedObject = code;
        }
    }
}

- (void)makeView:(CGFloat)height {
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,354,height)];
    _menuSize = self.view.frame.size;
    self.view.wantsLayer = YES;
    self.view.layer.backgroundColor = rgb(0x1a1a1e).CGColor;
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
}
@end

@implementation Controls
- (NSTextField *)setting:(NSString *)label symbol:(NSString *)name y:(CGFloat)y {
    NSImageView *image = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil]];
    image.contentTintColor = rgb(0xb2b2bf);
    image.frame = NSMakeRect(17,y,19,19);
    [self.view addSubview:image];
    NSTextField *field = [self text:label frame:NSMakeRect(42,y,116,18) size:13 color:0xe8e8ef];
    field.font = [NSFont systemFontOfSize:13];
    return field;
}

- (void)loadView {
    [self makeView:487];
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(15,443,32,32);
    [self.view addSubview:icon];
    [self text:@"Glance" frame:NSMakeRect(52,450,118,20) size:15 color:0xf7f7fa];
    MenuAction *copilot = [self button:@"Copilot" symbol:@"arrowshape.turn.up.left" frame:NSMakeRect(217,444,85,30) action:SuggestReply];
    prepareUpdates(self, NSMinY(copilot.frame), ^BOOL{
        return !self.languages.enabled || self.download != nil;
    }, ^BOOL{ return !self.clear.hidden && self.clear.enabled; });
    copilot.toolTip = @"Set up suggested replies and choose a model";
    copilot.action = @selector(openCopilot:);
    MenuAction *quit = [self button:@"" symbol:@"power" frame:NSMakeRect(310,443,32,32) action:Quit];
    quit.toolTip = @"Quit Glance";
    [quit setAccessibilityLabel:quit.toolTip];
    _start = [[CaptureButton alloc] initWithFrame:NSMakeRect(16,369,322,64)];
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
    _sources.frame = NSMakeRect(18,328,318,32);
    _sources.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    _sources.segmentDistribution = NSSegmentDistributionFillEqually;
    [_sources setAccessibilityLabel:@"Audio source"];
    [self.view addSubview:_sources];

    [self setting:@"Spoken language" symbol:@"captions.bubble" y:290];
    _translationLabel = [self setting:@"Translate to" symbol:@"translate" y:252];
    _languages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(161,285,179,28)];
    _targets = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(136,247,154,28)];
    for (NSPopUpButton *menu in @[_languages,_targets]) {
        menu.tag = Language;
        menu.target = self;
        menu.action = @selector(act:);
        menu.font = [NSFont systemFontOfSize:13];
        menu.bordered = NO;
        menu.alignment = NSTextAlignmentRight;
        menu.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [self.view addSubview:menu];
    }
    [_languages setAccessibilityLabel:@"Spoken language"];
    [_targets setAccessibilityLabel:@"Translation language"];
    [self fillMenu:_languages codes:speechCodes() spoken:YES];
    _translate = [[NSSwitch alloc] initWithFrame:NSMakeRect(297,248,40,25)];
    _translate.controlSize = NSControlSizeSmall;
    _translate.tag = Translate;
    _translate.target = self;
    _translate.action = @selector(act:);
    [_translate setAccessibilityLabel:@"Show translation"];
    [self.view addSubview:_translate];

    _saveLabel = [self setting:@"Save to files" symbol:@"folder" y:214];
    _folder = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(136,209,154,28) pullsDown:YES];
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
    [self.view addSubview:_folder];
    _autosave = [[NSSwitch alloc] initWithFrame:NSMakeRect(297,210,40,25)];
    _autosave.controlSize = NSControlSizeSmall;
    _autosave.target = self;
    _autosave.action = @selector(toggleSaving:);
    [_autosave setAccessibilityLabel:@"Save transcripts to files"];
    [self.view addSubview:_autosave];

    _manage = [self button:@"Manage downloads" symbol:@"internaldrive" frame:NSMakeRect(15,169,150,30) action:Language];
    _manage.action = @selector(manageDownloads:);
    _transfer = [self button:@"" symbol:@"arrow.down.circle" frame:NSMakeRect(183,169,159,30) action:Language];
    _transfer.action = @selector(transfer:);
    _vocabulary = [self button:@"Vocabulary" symbol:@"text.book.closed" frame:NSMakeRect(219,169,123,30) action:Language];
    _vocabulary.action = @selector(openVocabulary:);
    _vocabulary.toolTip = @"Edit terms for the next caption session";

    MenuAction *past = [self button:@"History" symbol:@"clock.arrow.circlepath" frame:NSMakeRect(15,137,90,30) action:Language];
    past.action = @selector(openHistory:);
    past.toolTip = @"Translations and dictation from this session";
    MenuAction *settings = [self button:@"Status & shortcuts" symbol:@"keyboard" frame:NSMakeRect(189,137,153,30) action:Language];
    settings.action = @selector(openSettings:);
    settings.toolTip = @"Check models and permissions, and change shortcuts";

    [self divider:132];
    [self text:@"Placement" frame:NSMakeRect(16,96,140,18) size:13 color:0xe8e8ef];
    _sample = [self button:@"Preview" symbol:@"eye" frame:NSMakeRect(258,91,86,28) action:Preview];
    _placements = NSMutableArray.array;
    const NSUInteger order[] = {0,2,1,3};
    for (NSUInteger i=0; i<4; i++) {
        LayoutChoice *b = [LayoutChoice new];
        b.location = order[i];
        b.title = @[@"Notch",@"Bottom",@"Top",@"Floating"][b.location];
        if (b.location == 0) b.toolTip = @"Drag the captions down to take them anywhere. Scroll up to read back. Hold Option to reach the menu bar.";
        b.tag = Position;
        b.target = self;
        b.action = @selector(act:);
        b.bordered = NO;
        b.frame = NSMakeRect(17+82*i,13,74,74);
        [b setAccessibilityLabel:b.title];
        [b setAccessibilityRole:NSAccessibilityRadioButtonRole];
        [self.view addSubview:b];
        [_placements addObject:b];
    }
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
    if (![_menuSource isEqual:choice.source]) {
        _menuSource = choice.source;
        [self fillMenu:_targets codes:choice.targets spoken:NO];
        [_languages selectItemAtIndex:[_languages indexOfItemWithRepresentedObject:choice.source]];
    }
    [_targets selectItemAtIndex:[_targets indexOfItemWithRepresentedObject:choice.target]];
    _translate.state = choice.enabled;
    _translationLabel.textColor = rgb(choice.enabled ? 0xe8e8ef : 0xadadba);
    _languages.toolTip = [NSString stringWithFormat:@"%@ · %@",speechName(choice.source),
        _languages.enabled ? @"Type a language name in the menu" : @"Stop captions to change languages"];
    _targets.toolTip = _targets.enabled ? targetNames()[choice.target] :
        [targetNames()[choice.target] stringByAppendingString:@" · Stop captions to change languages"];
}

- (void)refreshDownload {
    LanguageChoice *choice = LanguageChoice.current;
    BOOL ready = choice.speechReady;
    BOOL missingTranslation = choice.enabled && !choice.translationReady;
    _manage.enabled = _languages.enabled && !_download;
    _manage.toolTip = _manage.enabled ? @"View or remove language packs" :
        _download ? @"Wait for the download or cancel it first." : @"Stop captions to manage downloads.";
    // Once speech is available, the primary action always controls listening.
    _transfer.hidden = !ready || (!_download && !missingTranslation);
    _vocabulary.hidden = !_transfer.hidden;
    if (!_transfer.hidden) {
        _transfer.title = _download ? @"Cancel download" : _downloadError ? @"Retry translation" :
            [@"Download · " stringByAppendingString:packSize(downloadBytes(choice.translationPacks))];
        _transfer.symbol = _download ? @"xmark.circle" : @"arrow.down.circle";
        _transfer.needsDisplay = YES;
    }
    if (_languages.enabled) {
        _start.active = NO;
        _start.title = ready ? @"Start captions" : _download ? @"Cancel download" :
            _downloadError ? @"Retry download" : [@"Download · " stringByAppendingString:packSize(downloadBytes(choice.packs))];
        _start.symbol = ready ? @"play.fill" : _download ? @"xmark.circle" : @"arrow.down.circle";
        _start.shortcut = ready ? _idleShortcut : @"";
    }
    if ([popover.contentViewController isKindOfClass:AudioSetup.class])
        [(AudioSetup *)popover.contentViewController refresh:_download error:_downloadError];
    _start.toolTip = _downloadError;
    BOOL pivot = choice.enabled && (translationRoute(choice.source,choice.target).count == 2 ||
        ([choice.source isEqual:@"auto"] && translationRoute(@"he",choice.target).count == 2));
    _start.statusText = _download ? _download.status : _downloadError ?
        (ready ? @"Translation failed · Captions ready" : @"Download failed · Hover for details") :
        !ready ? @"Download once to use offline" : missingTranslation ? @"Translation needs a download" :
        pivot && _languages.enabled ? @"On device · Via English" : _idleNote;
    _start.needsDisplay = YES;
}

- (void)cancelDownload {
    [_download cancel];
    _download = nil;
    _downloading = nil;
    _downloadError = nil;
    [_progressTimer invalidate];
    _progressTimer = nil;
}

- (LanguageDownload *)newDownload { return LanguageDownload.new; }

- (void)fetchSelection {
    LanguageChoice *choice = LanguageChoice.current;
    BOOL speech = !choice.speechReady;
    NSArray *packs = speech ? choice.speechPacks : choice.translationPacks;
    // Changing a target during the speech download must not restart speech.
    if (_download && [_downloading isEqual:packs]) return;
    [self cancelDownload];
    if (speech || (choice.enabled && !choice.translationReady)) {
        _downloading = packs;
        _download = [self newDownload];
        [_download start:packs completion:^(NSString *error) {
            [self cancelDownload];
            self.downloadError = error;
            if (speech && !error) [self fetchSelection];
            else {
                [self refreshDownload];
                if (!error) post(Translate,0,nil);
            }
        }];
        _progressTimer = [NSTimer scheduledTimerWithTimeInterval:.2 repeats:YES block:^(NSTimer *timer){
            [self refreshDownload];
        }];
    }
    [self refreshDownload];
}

- (void)transfer:(id)sender {
    if (_download) {
        [self cancelDownload];
        [self refreshDownload];
    } else [self fetchSelection];
}

- (void)applySelection {
    LanguageChoice *choice = LanguageChoice.current;
    [choice save];
    [self showChoice];
    [self fetchSelection];
    if (_languages.enabled) post(Language,[speechCodes() indexOfObject:choice.source],nil);
    else post(Translate,0,nil);
}

- (void)showPage:(MenuPage *)page {
    [page loadViewIfNeeded];
    popover.contentViewController = page;
    popover.contentSize = page.menuSize;
}

- (void)setupAudio {
    AudioSetup *page = AudioSetup.new;
    page.finish = ^(BOOL start) {
        if (start && !speechReady()) {
            [self transfer:nil];
            return;
        }
        [self showPage:self];
        if (start) [self act:self.start];
    };
    [self showPage:page];
    [self refreshDownload];
}

- (void)setupLanguages:(BOOL)firstLaunch {
    LanguageSetup *page = LanguageSetup.new;
    page.firstLaunch = firstLaunch;
    page.finish = ^(LanguageChoice *draft) {
        [self showPage:self];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"Seen"];
        if (draft) {
            LanguageChoice *choice = LanguageChoice.current;
            [choice chooseSource:draft.source];
            choice.target = draft.target;
            choice.enabled = draft.enabled;
            [self applySelection];
            if (firstLaunch) [self setupAudio];
        }
    };
    [self showPage:page];
}

- (void)manageDownloads:(id)sender {
    Downloads *page = Downloads.new;
    page.finish = ^(BOOL setup) {
        [self showChoice];
        [self refreshDownload];
        if (setup) [self setupLanguages:NO];
        else [self showPage:self];
    };
    [self showPage:page];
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
    _autosave.toolTip = @"Add completed captions to a text file for each conversation";
    _saveLabel.stringValue = problem ? @"Couldn’t save" : @"Save to files";
    _saveLabel.textColor = rgb(problem ? 0xffaaa8 : on ? 0xe8e8ef : 0xadadba);
    _saveLabel.toolTip = problem;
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
- (void)openHistory:(id)sender {
    [popover performClose:nil];
    showHistory();
}
- (void)openSettings:(id)sender {
    SettingsPage *page = SettingsPage.new;
    page.finish = ^{ [self showPage:self]; };
    [self showPage:page];
}
- (void)openCopilot:(id)sender {
    [popover close];
    showCopilotSettings();
}
- (void)act:(NSControl *)control {
    NSUInteger kind = control.tag;
    if (kind == Toggle && _languages.enabled && !speechReady()) {
        [self transfer:control];
        return;
    }
    if (kind == Language || kind == Translate) {
        LanguageChoice *choice = LanguageChoice.current;
        if (control == _languages) [choice chooseSource:_languages.selectedItem.representedObject];
        else if (control == _targets) {
            choice.target = _targets.selectedItem.representedObject;
            choice.enabled = YES;
        } else choice.enabled = _translate.state == NSControlStateValueOn;
        [self applySelection];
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
    NSUInteger arg = kind == Position ? ((LayoutChoice *)control).location :
                     kind == InputSource ? _sources.selectedSegment : 0;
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

void showLanguageSetup(NSButton *anchor) {
    if (!controls.languages.enabled || controls.download) return;
    [controls setupLanguages:YES];
    if (!popover.shown) showControls(anchor);
}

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
    controls.idleNote = [NSString stringWithFormat:@"%@ · %@",sourceName(source),
        finishing ? @"Finishing…" : starting ? @"Starting…" : live ? @"Listening" : @"On device"];
    controls.sources.enabled = !live && !starting && !finishing;
    controls.sources.selectedSegment = source;
    NSString *locked = controls.sources.enabled ? nil : @"Stop captions to change the audio source.";
    [controls.sources setToolTip:locked ?: @"Capture Mac audio only. Microphone off." forSegment:SystemSound];
    [controls.sources setToolTip:locked ?: @"Use the default microphone. Glance asks for access when you start." forSegment:Microphone];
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
        b.state = b.location == pos;
        [b setAccessibilityValue:@(b.state)];
    }
    controls.languages.enabled = controls.targets.enabled = !live && !starting && !finishing;
    [controls showChoice];
    controls.translate.enabled = !starting && !finishing;
    // Setup and downloads close when a session starts. Status stays open.
    NSViewController *page = popover.contentViewController;
    if (!controls.languages.enabled && page != controls && ![page isKindOfClass:SettingsPage.class]) [controls showPage:controls];
    controls.idleShortcut = controls.start.shortcut;
    [controls refreshDownload];
    controls.clipButton.enabled = controls.save.enabled = count > 0;
    controls.clear.enabled = count > 0 && !live && !starting;
    if (!controls.clear.enabled && controls.clearTimer) [controls cancelClear];
    [controls updateFooterForLive:live count:count];
    controls.captionCount = count;
    controls.capturing = live;
    [controls refreshSaving];
}
