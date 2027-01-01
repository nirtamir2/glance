#import "MenuPage.h"

// Keep edits local until the user confirms the displayed download total.
@interface LanguageSetup ()
@property LanguageChoice *draft;
@property NSPopUpButton *languages, *targets;
@property NSSwitch *translate;
@property NSTextField *speechSize, *translationSize, *hint;
@property MenuAction *download;
@end

@implementation LanguageSetup
- (void)loadView {
    [self makeView:390];
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(14,326,50,50);
    [self.view addSubview:icon];
    [self text:_firstLaunch ? @"Choose a language" : @"Set up captions" frame:NSMakeRect(70,350,258,23) size:18 color:0xf3f3f6];
    [self text:_firstLaunch ? @"1 of 2  ·  Works offline after download" : @"Works offline after the first download." frame:NSMakeRect(70,330,270,17) size:12 color:0xadadba];
    [self divider:311];

    [self text:@"Spoken language" frame:NSMakeRect(17,275,180,19) size:13 color:0xf3f3f6];
    _speechSize = [self text:@"" frame:NSMakeRect(205,276,130,17) size:12 color:0xc4bfff];
    _speechSize.alignment = NSTextAlignmentRight;
    _languages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(16,237,322,30)];
    [_languages setAccessibilityLabel:@"Spoken language"];
    [self fillMenu:_languages codes:speechCodes() spoken:YES];

    [self text:@"Translate captions" frame:NSMakeRect(17,196,150,19) size:13 color:0xf3f3f6];
    _translationSize = [self text:@"" frame:NSMakeRect(160,197,123,17) size:12 color:0xadadba];
    _translationSize.alignment = NSTextAlignmentRight;
    _translate = [[NSSwitch alloc] initWithFrame:NSMakeRect(296,193,40,25)];
    [_translate setAccessibilityLabel:@"Translate captions"];
    _targets = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(16,158,322,30)];
    [_targets setAccessibilityLabel:@"Translate to"];
    for (NSControl *control in @[_languages,_translate,_targets]) {
        control.target = self;
        control.action = @selector(change:);
        [self.view addSubview:control];
    }
    _hint = [self text:@"" frame:NSMakeRect(17,130,321,18) size:12 color:0xadadba];
    [self divider:112];
    _download = [self button:@"" symbol:@"arrow.down.circle" frame:NSMakeRect(18,54,318,42) action:Toggle];
    _download.action = @selector(confirm:);
    _download.keyEquivalent = @"\r";
    MenuAction *skip = [self button:@"Set up later" symbol:@"clock" frame:NSMakeRect(110,11,134,32) action:Language];
    skip.action = @selector(skip:);
    _draft = LanguageChoice.new;
    [_draft chooseSource:LanguageChoice.current.source];
    _draft.target = LanguageChoice.current.target;
    _translate.state = LanguageChoice.current.enabled;
    [_languages selectItemAtIndex:[_languages indexOfItemWithRepresentedObject:_draft.source]];
    [self change:_languages];
}

- (void)change:(NSControl *)sender {
    if (sender == _languages) {
        NSString *target = _draft.target;
        [_draft chooseSource:_languages.selectedItem.representedObject];
        NSArray *targets = _draft.targets;
        if ([targets containsObject:target]) _draft.target = target;
        [self fillMenu:_targets codes:targets spoken:NO];
        [_targets selectItemAtIndex:[_targets indexOfItemWithRepresentedObject:_draft.target]];
    }
    _draft.enabled = _targets.enabled = _translate.state == NSControlStateValueOn;
    _draft.target = _targets.selectedItem.representedObject;
    uint64_t speech = downloadBytes(_draft.speechPacks);
    uint64_t translation = downloadBytes(_draft.translationPacks);
    _speechSize.stringValue = speech ? packSize(speech) : @"Downloaded";
    _translationSize.stringValue = !_draft.enabled ? @"Optional" : !translation ? @"Downloaded" :
        [@"+" stringByAppendingString:packSize(translation)];
    _hint.stringValue = !_draft.enabled ? @"You can add translation later in the menu bar." :
        translation ? @"Start captions while translation downloads." : @"Translation is ready to use offline.";
    _download.title = speech + translation ?
        [@"Download & continue · " stringByAppendingString:packSize(speech+translation)] : @"Continue";
    _download.symbol = speech + translation ? @"arrow.down.circle" : @"checkmark.circle";
    _download.needsDisplay = YES;
}
- (void)confirm:(id)sender { self.finish(_draft); }
- (void)skip:(id)sender { self.finish(nil); }
@end

// Keep the second step visible while speech downloads. Translation can
// continue after the user explicitly starts listening.
@interface AudioSetup ()
@property NSTextField *progress;
@property MenuAction *primary;
@end

@implementation AudioSetup
- (void)loadView {
    [self makeView:390];
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(14,326,50,50);
    [self.view addSubview:icon];
    [self text:@"Caption Mac audio" frame:NSMakeRect(70,350,258,23) size:18 color:0xf3f3f6];
    [self text:@"2 of 2  ·  Audio stays on your Mac" frame:NSMakeRect(70,330,270,17) size:12 color:0xadadba];
    [self divider:311];
    NSArray *steps = @[
        @[@"speaker.wave.2", @"Play something", @"Try a video, podcast or call on your Mac."],
        @[@"lock.shield", @"Allow system audio", @"Start captions, then click Allow if asked."],
        @[@"captions.bubble", @"Find Glance in the menu bar", @"Use the captions icon to stop or start again."]
    ];
    CGFloat y = 274;
    for (NSArray *step in steps) {
        NSImageView *symbol = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:step[0] accessibilityDescription:nil]];
        symbol.frame = NSMakeRect(19,y-9,24,24);
        symbol.contentTintColor = [NSColor colorWithSRGBRed:.77 green:.75 blue:1 alpha:1];
        [self.view addSubview:symbol];
        [self text:step[1] frame:NSMakeRect(56,y,286,19) size:14 color:0xf3f3f6];
        [self text:step[2] frame:NSMakeRect(56,y-20,286,18) size:12 color:0xbcbcc8];
        y -= 58;
    }
    [self divider:117];
    _progress = [self text:@"" frame:NSMakeRect(18,88,318,18) size:12 color:0xc4bfff];
    _progress.lineBreakMode = NSLineBreakByTruncatingTail;
    _primary = [self button:@"" symbol:@"" frame:NSMakeRect(18,39,318,42) action:Toggle];
    _primary.action = @selector(start:);
    MenuAction *later = [self button:@"Go to settings" symbol:@"slider.horizontal.3" frame:NSMakeRect(94,4,166,30) action:Language];
    later.action = @selector(later:);
}
- (void)refresh:(LanguageDownload *)download error:(NSString *)error {
    BOOL ready = speechReady();
    _primary.title = ready ? @"Start captions" : download ? @"Cancel download" : @"Retry download";
    _primary.symbol = ready ? @"play.fill" : download ? @"xmark.circle" : @"arrow.clockwise";
    _primary.needsDisplay = YES;
    _progress.stringValue = ready && download ? @"Captions ready · Downloading translation…" :
        download ? download.status ?: @"Downloading…" :
        error ? (ready ? @"Captions ready · Translation failed" : @"Download failed · Check your connection") :
        ready ? [speechName(LanguageChoice.current.source) stringByAppendingString:@" captions ready"] : @"Download paused";
    _progress.toolTip = _primary.toolTip = error;
    [_primary setAccessibilityHelp:_progress.stringValue];
}
- (void)start:(id)sender { self.finish(YES); }
- (void)later:(id)sender { self.finish(NO); }
@end

@interface PackList : NSView
@end
@implementation PackList
- (BOOL)isFlipped { return YES; }
@end

@interface Downloads ()
@property NSScrollView *scroll;
@property NSTextField *summary, *note;
@property NSArray<NSString *> *packs;
@property MenuAction *pending;
@end

@implementation Downloads
- (void)loadView {
    [self makeView:390];
    MenuAction *back = [self button:@"" symbol:@"chevron.left" frame:NSMakeRect(11,333,32,37) action:Language];
    [back setAccessibilityLabel:@"Back to Glance"];
    back.action = @selector(back:);
    [self text:@"Manage downloads" frame:NSMakeRect(49,350,285,23) size:18 color:0xf3f3f6];
    _summary = [self text:@"" frame:NSMakeRect(49,330,285,17) size:12 color:0xadadba];
    [self divider:311];
    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,92,354,211)];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    [self.view addSubview:_scroll];
    [self divider:84];
    _note = [self text:@"" frame:NSMakeRect(16,54,322,18) size:12 color:0xadadba];
    MenuAction *setup = [self button:@"Set up languages" symbol:@"plus.circle" frame:NSMakeRect(93,11,168,32) action:Language];
    setup.action = @selector(setup:);
    [self reload];
}

- (void)reload {
    _packs = installedPacks();
    _pending = nil;
    _note.toolTip = nil;
    _note.stringValue = @"You can download removed packs again.";
    PackList *list = [[PackList alloc] initWithFrame:NSMakeRect(0,0,334,MAX(211,54*_packs.count))];
    uint64_t total = 0;
    for (NSUInteger i=0;i<_packs.count;i++) {
        NSString *pack = _packs[i], *name = packName(pack);
        uint64_t size = installedBytes(pack);
        total += size;
        CGFloat y = 54*i;
        NSTextField *label = [self text:name frame:NSMakeRect(17,y+7,218,18) size:13 color:0xf3f3f6];
        label.toolTip = name;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        [list addSubview:label];
        NSString *kind = [pack hasPrefix:@"asr."] ? @"Speech" : @"Translation";
        NSString *info = [NSString stringWithFormat:@"%@ · %@",kind,packSize(size)];
        [list addSubview:[self text:info frame:NSMakeRect(17,y+28,218,17) size:12 color:0xadadba]];
        MenuAction *remove = [self button:@"Remove" symbol:@"trash" frame:NSMakeRect(239,y+10,95,32) action:Language];
        remove.action = @selector(remove:);
        remove.tag = 100+i;
        [remove setAccessibilityLabel:[@"Remove " stringByAppendingString:name]];
        [list addSubview:remove];
    }
    if (!_packs.count) {
        NSTextField *label = [self text:@"No language packs downloaded" frame:NSMakeRect(10,94,334,22) size:14 color:0xadadba];
        label.alignment = NSTextAlignmentCenter;
        [list addSubview:label];
    }
    _scroll.documentView = list;
    _summary.stringValue = [packSize(total) stringByAppendingString:@" on this Mac"];
}

- (void)viewDidDisappear {
    [super viewDidDisappear];
    if (_pending) [self reload];
}

- (void)remove:(MenuAction *)button {
    NSString *pack = _packs[button.tag-100];
    if (button != _pending) {
        _pending.title = @"Remove";
        _pending.danger = NO;
        _pending.needsDisplay = YES;
        _pending = button;
        button.title = @"Remove?";
        button.danger = YES;
        button.needsDisplay = YES;
        _note.stringValue = @"Click again to remove this pack from your Mac.";
        return;
    }
    NSError *error = nil;
    if (!removePack(pack,&error)) {
        _note.stringValue = @"Couldn’t remove this pack. Try again.";
        _note.toolTip = error.localizedDescription;
        return;
    }
    LanguageChoice *choice = LanguageChoice.current;
    if ([choice.translationPacks containsObject:pack]) {
        choice.enabled = NO;
        [choice save];
        post(Translate,0,nil);
    }
    [self reload];
}
- (void)back:(id)sender { self.finish(NO); }
- (void)setup:(id)sender { self.finish(YES); }
@end
