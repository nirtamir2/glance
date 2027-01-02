#import "MenuPage.h"

@interface ListView : NSView
@end
@implementation ListView
- (BOOL)isFlipped { return YES; }
@end

@interface LanguageRow : MenuAction
@property NSString *code, *native, *detail;
@property BOOL several;
@end

@implementation LanguageRow
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    if (self.enabled && (self.hovered || self.highlighted)) {
        [[NSColor colorWithWhite:1 alpha:self.highlighted ? .13 : .065] setFill];
        [roundBox(NSInsetRect(self.bounds,6,1),7) fill];
    }
    CGFloat mid = NSMidY(self.bounds), right = NSMaxX(self.bounds)-18;
    NSRect mark = NSMakeRect(16,mid-9,18,18);
    if (on) {
        [rgb(self.enabled ? 0xb9b3ff : 0x6b6890) setFill];
        [roundBox(mark,_several ? 5.5 : 9) fill];
        drawSymbol(@"checkmark",rgb(0x19172a),NSInsetRect(mark,4,4));
    } else {
        [rgb(0x5b5b66) setStroke];
        [roundBox(NSInsetRect(mark,.5,.5),_several ? 5 : 8.5) stroke];
    }
    if (_detail.length) {
        NSDictionary *small = typeStyle(11.5,NSFontWeightRegular,rgb(0x9a9aa6));
        CGFloat width = ceil([_detail sizeWithAttributes:small].width);
        [_detail drawAtPoint:NSMakePoint(right-width,mid-7) withAttributes:small];
        right -= width+12;
    }
    NSDictionary *strong = typeStyle(13,on ? NSFontWeightSemibold : NSFontWeightRegular,rgb(self.enabled ? 0xf3f3f6 : 0x8c8d9a));
    CGFloat x = 44, width = MIN(right-x,ceil([self.title sizeWithAttributes:strong].width));
    [self.title drawWithRect:NSMakeRect(x,mid-8.5,width+1,17)
        options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingTruncatesLastVisibleLine attributes:strong];
    x += width+8;
    if (_native.length && right-x > 24)
        [_native drawWithRect:NSMakeRect(x,mid-7.5,right-x,16)
            options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingTruncatesLastVisibleLine
            attributes:typeStyle(12,NSFontWeightRegular,rgb(0x8e8e9b))];
}
- (void)setState:(NSControlStateValue)state { [super setState:state]; self.needsDisplay = YES; }
@end

@interface LanguageList ()
@property NSScrollView *scroll;
@property NSMutableArray<LanguageRow *> *rows;
@end

@implementation LanguageList
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _enabled = YES;
    _rows = NSMutableArray.array;
    CGFloat w = NSWidth(frame), h = NSHeight(frame);
    _search = [[NSSearchField alloc] initWithFrame:NSMakeRect(16,h-30,w-32,28)];
    _search.placeholderString = @"Search languages";
    _search.controlSize = NSControlSizeLarge;
    _search.font = [NSFont systemFontOfSize:13];
    _search.delegate = self;
    _search.target = self;
    _search.action = @selector(pickFirst:);
    _search.sendsWholeSearchString = YES;
    [_search setAccessibilityLabel:_search.placeholderString];
    [self addSubview:_search];
    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,w,h-38)];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    [self addSubview:_scroll];
    return self;
}

- (CGFloat)addHeading:(NSString *)title to:(NSView *)list y:(CGFloat)y {
    NSTextField *label = [NSTextField labelWithString:title];
    label.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightSemibold];
    label.textColor = rgb(0x9a9aa6);
    label.frame = NSMakeRect(16,y+8,260,16);
    [list addSubview:label];
    return y+28;
}

- (void)reload {
    NSString *query = [_search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSMutableArray *rest = _codes.mutableCopy, *top = NSMutableArray.array;
    for (NSString *code in _suggested) if ([_codes containsObject:code]) [top addObject:code];
    if (query.length) {
        // Names that start with the text come first: “rus” is Russian, then Belarusian.
        NSMutableArray *starts = NSMutableArray.array, *contains = NSMutableArray.array;
        for (NSString *code in _codes) {
            NSUInteger found = NSNotFound;
            for (NSString *name in @[_name(code),nativeName(code)])
                found = MIN(found,[name localizedStandardRangeOfString:query].location);
            if (found != NSNotFound) [found ? contains : starts addObject:code];
        }
        rest = [starts arrayByAddingObjectsFromArray:contains].mutableCopy;
        [top removeAllObjects];
    } else [rest removeObjectsInArray:top];

    ListView *list = [[ListView alloc] initWithFrame:NSZeroRect];
    CGFloat width = NSWidth(_scroll.bounds), y = 0;
    [_rows removeAllObjects];
    for (NSArray *section in @[top,rest]) {
        if (!section.count) continue;
        if (top.count) y = [self addHeading:section == top ? @"Suggested" : @"All languages" to:list y:y];
        for (NSString *code in section) {
            LanguageRow *row = [[LanguageRow alloc] initWithFrame:NSMakeRect(0,y,width,34)];
            row.code = code;
            row.title = _name(code);
            row.native = [nativeName(code) localizedCaseInsensitiveCompare:row.title] == NSOrderedSame ? @"" : nativeName(code);
            row.several = _several;
            row.bordered = NO;
            row.target = self;
            row.action = @selector(picked:);
            [row setButtonType:NSButtonTypePushOnPushOff];
            [row setAccessibilityRole:_several ? NSAccessibilityCheckBoxRole : NSAccessibilityRadioButtonRole];
            [list addSubview:row];
            [_rows addObject:row];
            y += 34;
        }
    }
    if (!_rows.count) {
        NSTextField *none = [NSTextField labelWithString:[NSString stringWithFormat:@"No language matches “%@”",query]];
        none.font = [NSFont systemFontOfSize:13];
        none.textColor = rgb(0xadadba);
        none.alignment = NSTextAlignmentCenter;
        none.lineBreakMode = NSLineBreakByTruncatingMiddle;
        none.frame = NSMakeRect(16,40,width-32,18);
        [list addSubview:none];
    }
    list.frame = NSMakeRect(0,0,width,MAX(y+6,NSHeight(_scroll.bounds)));
    _scroll.documentView = list;
    [self refresh];
}

- (void)refresh {
    for (LanguageRow *row in _rows) {
        row.state = _chosen(row.code) ? NSControlStateValueOn : NSControlStateValueOff;
        row.detail = _detail ? _detail(row.code) : nil;
        row.enabled = _enabled;
        row.needsDisplay = YES;
        NSString *name = row.native.length ? [NSString stringWithFormat:@"%@, %@",row.title,row.native] : row.title;
        [row setAccessibilityLabel:row.detail.length ? [NSString stringWithFormat:@"%@, %@",name,row.detail] : name];
    }
}
- (void)setEnabled:(BOOL)enabled {
    _enabled = _search.enabled = enabled;
    [self refresh];
}
- (void)picked:(LanguageRow *)row {
    _pick(row.code);
    [self refresh];
}
- (void)controlTextDidChange:(NSNotification *)note { [self reload]; }
// Return picks the first match, so a language is a few letters away.
- (void)pickFirst:(id)sender {
    if (!_search.stringValue.length || !_rows.count) return;
    [self picked:_rows.firstObject];
    [_search selectText:nil];
}
@end

static NSArray *byName(NSArray *codes, NSString *(^name)(NSString *)) {
    return [codes sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [name(a) localizedStandardCompare:name(b)];
    }];
}

LanguageList *spokenList(NSRect frame) {
    LanguageList *list = [[LanguageList alloc] initWithFrame:frame];
    LanguageChoice *choice = LanguageChoice.current;
    NSMutableArray *codes = speechCodes().mutableCopy;
    [codes removeObject:@"auto"];
    list.several = YES;
    list.name = ^(NSString *code) { return speechName(code); };
    list.codes = byName(codes,list.name);
    NSMutableOrderedSet *top = [NSMutableOrderedSet orderedSetWithArray:choice.sources];
    // Preserve the chosen order, then show every language usable offline,
    // including other languages in a shared pack. Freeze order until reopening.
    NSSet *installed = [NSSet setWithArray:installedPacks()];
    for (NSString *code in list.codes)
        if ([installed containsObject:speechPack(code)]) [top addObject:code];
    [top addObjectsFromArray:systemLanguages()];
    [top addObjectsFromArray:@[@"en",@"es"]];
    list.suggested = top.array;
    list.chosen = ^BOOL(NSString *code) { return [choice.sources containsObject:code]; };
    // Languages that share a pack cost nothing extra.
    list.detail = ^NSString *(NSString *code) {
        NSString *pack = speechPack(code);
        if (packInstalled(pack)) return @"Ready";
        if (![choice.sources containsObject:code] && [choice.speechPacks containsObject:pack]) return @"Included";
        return packSize(downloadBytes(@[pack]));
    };
    return list;
}

@interface LanguagesPage ()
@property LanguageList *list;
@property NSTextField *hint;
@property MenuAction *done;
@end

@implementation LanguagesPage
- (void)loadView {
    [self makeView:500 title:@"Languages" back:self action:@selector(back:)];
    _hint = [self text:@"" frame:NSMakeRect(17,424,320,17) size:12 color:0xadadba];
    _list = spokenList(NSMakeRect(0,100,354,314));
    __weak LanguagesPage *weakSelf = self;
    _list.pick = ^(NSString *code) {
        LanguageChoice *choice = LanguageChoice.current;
        [choice changeSources:togglingLanguage(choice.sources,code)];
        weakSelf.changed();
        [weakSelf refresh];
    };
    [_list reload];
    [self.view addSubview:_list];
    [self divider:99];
    _done = [self button:@"" symbol:@"" frame:NSMakeRect(18,48,318,40) action:Toggle];
    _done.action = @selector(finish:);
    _done.centered = YES;
    _vocabulary = [self button:@"Vocabulary" symbol:@"text.book.closed" frame:NSMakeRect(13,10,118,30) action:Language];
    _vocabulary.toolTip = @"Names and terms to spell correctly";
    _downloads = [self button:@"Manage downloads" symbol:@"internaldrive" frame:NSMakeRect(180,10,162,30) action:Language];
    [self refresh];
}
- (void)viewDidAppear {
    [super viewDidAppear];
    // A menu bar app has to be active before its popover can take typing.
    [NSApp activate];
    [self.view.window makeKeyWindow];
    [self.view.window makeFirstResponder:_list.search];
}
- (void)refresh {
    LanguageChoice *choice = LanguageChoice.current;
    NSUInteger count = choice.sources.count;
    _hint.stringValue = count == 1 ? @"Add every language you hear." :
        count > 4 ? @"Detection works best with only the ones you need." : @"Glance switches between them as people speak.";
    uint64_t bytes = downloadBytes(choice.packs);
    _done.title = bytes ? [@"Download · " stringByAppendingString:packSize(bytes)] : @"Done";
    _done.symbol = bytes ? @"arrow.down.circle" : @"checkmark";
    _done.needsDisplay = YES;
}
- (void)back:(id)sender { self.finish(NO); }
- (void)finish:(id)sender { self.finish(YES); }
@end

@interface Downloads ()
@property NSScrollView *scroll;
@property NSTextField *summary, *note;
@property NSArray<NSString *> *packs;
@property MenuAction *pending;
@end

@implementation Downloads
- (void)loadView {
    [self makeView:390 title:@"Downloads" back:self action:@selector(back:)];
    _summary = [self text:@"" frame:NSMakeRect(17,316,320,17) size:12 color:0xadadba];
    [self divider:305];
    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,54,354,245)];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    [self.view addSubview:_scroll];
    [self divider:47];
    _note = [self text:@"" frame:NSMakeRect(17,16,320,18) size:12 color:0xadadba];
    [self reload];
}

- (void)reload {
    _packs = installedPacks();
    _pending = nil;
    _note.toolTip = nil;
    _note.stringValue = @"You can download removed packs again.";
    ListView *list = [[ListView alloc] initWithFrame:NSMakeRect(0,0,334,MAX(245,54*_packs.count))];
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
- (void)back:(id)sender { self.finish(); }
@end
