#import "Copilot.h"

static NSString *const favoritesTab = @"Favorites";
static const CGFloat setupHeight = 385;

static NSImage *providerIcon(NSString *provider) {
    if ([provider isEqual:favoritesTab])
        return [[NSImage imageWithSystemSymbolName:@"star.fill" accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[NSColor.systemYellowColor]]];
    static NSMutableDictionary *icons;
    if (!icons) icons = NSMutableDictionary.dictionary;
    if (!icons[provider]) {
        NSString *name = [provider isEqual:@"Claude Code"] ? @"claude" : provider.lowercaseString;
#ifdef GLANCE_TEST
        NSString *path = [NSString stringWithFormat:@"assets/Providers/%@.png",name];
#else
        NSString *path = [NSBundle.mainBundle pathForResource:name ofType:@"png" inDirectory:@"Providers"];
#endif
        NSImage *image = path ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
        icons[provider] = image ?: [NSImage imageWithSystemSymbolName:@"cpu" accessibilityDescription:nil];
    }
    return icons[provider];
}

static NSTextField *pickerLabel(NSView *parent, NSString *text, NSRect frame, CGFloat size, BOOL strong) {
    NSTextField *field = [NSTextField wrappingLabelWithString:text];
    field.frame = frame;
    field.textColor = strong ? NSColor.labelColor : NSColor.secondaryLabelColor;
    field.font = [NSFont systemFontOfSize:size weight:strong ? NSFontWeightSemibold : NSFontWeightRegular];
    [parent addSubview:field];
    return field;
}

@interface ModelList : NSView
@end
@implementation ModelList
- (BOOL)isFlipped { return YES; }
@end

// Keep each row a real button, with a separate accessible star target.
@interface ModelButton : NSButton
@property BOOL chosen;
@property NSString *value;
@property NSImage *icon;
@property BOOL tab;
@end
@implementation ModelButton {
    NSTrackingArea *_tracking;
    BOOL _over;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveInKeyWindow|NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event { _over = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _over = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    if (_chosen || self.highlighted || _over) {
        NSColor *fill = _chosen && _tab ? [NSColor.controlAccentColor colorWithAlphaComponent:.31] :
            [NSColor colorWithWhite:1 alpha:self.highlighted ? .19 : _chosen ? .11 : .06];
        [fill setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:6 yRadius:6] fill];
    }
    CGFloat h = NSHeight(self.bounds), w = NSWidth(self.bounds), x = 10;
    if (_icon) {
        CGFloat size = _tab ? 17 : 15;
        [_icon drawInRect:NSMakeRect(x,round((h-size)/2),size,size) fromRect:NSZeroRect
                operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        x += size+8;
    }
    NSMutableParagraphStyle *style = NSMutableParagraphStyle.new;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attributes = @{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:_chosen ? NSFontWeightSemibold : NSFontWeightRegular],
        NSForegroundColorAttributeName:NSColor.labelColor,NSParagraphStyleAttributeName:style};
    [self.title drawInRect:NSMakeRect(x,round((h-17)/2),w-x-(_chosen && !_tab ? 27 : 6),18) withAttributes:attributes];
    if (_chosen && !_tab) {
        NSImage *mark = [[NSImage imageWithSystemSymbolName:@"checkmark" accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[NSColor.controlAccentColor]]];
        [mark drawInRect:NSMakeRect(w-21,round(h/2)-6,13,12) fromRect:NSZeroRect
               operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    }
}
@end

@interface CopilotPanel : NSPanel
@property(copy) BOOL (^favoriteShortcut)(NSUInteger);
@end
@implementation CopilotPanel
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ((event.modifierFlags & (NSEventModifierFlagCommand|NSEventModifierFlagShift|
            NSEventModifierFlagOption|NSEventModifierFlagControl)) == NSEventModifierFlagCommand &&
        event.charactersIgnoringModifiers.length == 1) {
        NSInteger slot = event.charactersIgnoringModifiers.integerValue;
        if (slot > 0 && _favoriteShortcut && _favoriteShortcut(slot-1)) return YES;
    }
    return [super performKeyEquivalent:event];
}
@end

@interface CopilotSettings : NSWindowController <NSSearchFieldDelegate>
@property NSSearchField *search;
@property NSSwitch *toggle;
@property NSTextField *status, *summary, *instructions, *note, *privacy;
@property NSButton *save, *cancel;
@property NSView *setup, *rail, *options;
@property NSScrollView *scroll;
@property ModelList *list;
@property NSMutableDictionary<NSString *,NSArray<ReplyChoice *> *> *catalog;
@property NSMutableDictionary<NSString *,NSString *> *errors, *efforts;
@property NSMutableSet<NSString *> *fast;
@property NSMutableArray<NSString *> *favorites;
@property NSString *tab;
@property ReplyChoice *selection;
@property NSArray<ReplyChoice *> *visible;
@property NSUInteger generation;
@end

@implementation CopilotSettings
- (ModelButton *)button:(NSString *)title value:(NSString *)value in:(NSView *)view frame:(NSRect)frame action:(SEL)action {
    ModelButton *button = [[ModelButton alloc] initWithFrame:frame];
    button.bordered = NO;
    button.title = title;
    button.value = value;
    button.target = self;
    button.action = action;
    button.accessibilityLabel = title;
    [view addSubview:button];
    return button;
}

- (instancetype)init {
    CopilotPanel *panel = [[CopilotPanel alloc] initWithContentRect:NSMakeRect(0,0,636,510)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    if (!(self = [super initWithWindow:panel])) return nil;
    panel.title = @"Glance Copilot";
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    panel.hidesOnDeactivate = NO;
    panel.becomesKeyOnlyIfNeeded = NO;
    panel.releasedWhenClosed = NO;
    [panel center];
    NSView *root = panel.contentView;
    root.wantsLayer = YES;
    root.layer.backgroundColor = [NSColor colorWithWhite:.115 alpha:1].CGColor;
    NSTextField *title = pickerLabel(root,@"Suggest replies",NSMakeRect(20,467,320,24),17,YES);
    _summary = pickerLabel(root,@"",NSMakeRect(20,447,490,20),13,NO);
    _status = pickerLabel(root,@"",NSMakeRect(520,462,46,20),15,YES);
    _status.alignment = NSTextAlignmentRight;
    _status.accessibilityElement = NO; // The switch already announces its state.
    _toggle = NSSwitch.new;
    _toggle.frame = NSMakeRect(574,459,44,26);
    _toggle.target = self;
    _toggle.action = @selector(switchReplies:);
    _toggle.accessibilityLabel = @"Suggest replies";
    [root addSubview:_toggle];
    // The switch comes first. Everything below it belongs to the on state, so
    // the window folds up to the switch alone while replies are off.
    _setup = [[NSView alloc] initWithFrame:NSMakeRect(0,0,636,440)];
    [root addSubview:_setup];
    for (NSView *view in @[title,_summary,_status,_toggle,_setup]) view.autoresizingMask = NSViewMinYMargin;

    NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(20,158,596,276)];
    box.wantsLayer = YES;
    box.layer.cornerRadius = 11;
    box.layer.borderWidth = 1;
    box.layer.borderColor = [NSColor colorWithWhite:1 alpha:.12].CGColor;
    box.layer.backgroundColor = [NSColor colorWithWhite:.145 alpha:1].CGColor;
    [_setup addSubview:box];
    for (NSValue *rect in @[[NSValue valueWithRect:NSMakeRect(143,0,1,276)],
                            [NSValue valueWithRect:NSMakeRect(445,0,1,276)],
                            [NSValue valueWithRect:NSMakeRect(144,235,301,1)]]) {
        NSView *rule = [[NSView alloc] initWithFrame:rect.rectValue];
        rule.wantsLayer = YES;
        rule.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:.10].CGColor;
        [box addSubview:rule];
    }
    _rail = [[NSView alloc] initWithFrame:NSMakeRect(0,0,143,276)];
    [box addSubview:_rail];
    NSInteger i = 0;
    for (NSString *name in [@[favoritesTab] arrayByAddingObjectsFromArray:replyProviders()]) {
        ModelButton *tab = [self button:name value:name in:_rail frame:NSMakeRect(7,235-i*36-(i ? 6 : 0),129,33)
                                action:@selector(switchTab:)];
        tab.icon = providerIcon(name);
        tab.tab = YES;
        i++;
    }
    NSButton *refresh = [NSButton buttonWithTitle:@"Refresh models" image:[NSImage imageWithSystemSymbolName:@"arrow.clockwise"
        accessibilityDescription:nil] target:self action:@selector(refresh)];
    refresh.frame = NSMakeRect(7,9,129,26);
    refresh.font = [NSFont systemFontOfSize:12];
    refresh.bordered = NO;
    refresh.contentTintColor = NSColor.secondaryLabelColor;
    [_rail addSubview:refresh];

    _search = [[NSSearchField alloc] initWithFrame:NSMakeRect(153,243,283,25)];
    _search.delegate = self;
    _search.accessibilityLabel = @"Search models";
    _search.focusRingType = NSFocusRingTypeNone;
    [box addSubview:_search];
    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(144,4,301,227)];
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.drawsBackground = NO;
    _list = [[ModelList alloc] initWithFrame:_scroll.bounds];
    _scroll.documentView = _list;
    [box addSubview:_scroll];
    _options = [[NSView alloc] initWithFrame:NSMakeRect(446,0,150,276)];
    [box addSubview:_options];

    _note = pickerLabel(_setup,@"",NSMakeRect(20,128,596,22),12,NO);
    pickerLabel(_setup,@"Instructions",NSMakeRect(20,96,102,20),13,YES);
    _instructions = [NSTextField textFieldWithString:@""];
    _instructions.placeholderString = @"Optional, e.g. “Keep it casual”";
    _instructions.frame = NSMakeRect(118,94,498,25);
    _instructions.accessibilityLabel = @"Optional instructions until quit";
    [_setup addSubview:_instructions];
    _privacy = pickerLabel(_setup,@"",NSMakeRect(20,45,596,40),12,NO);
    _cancel = [NSButton buttonWithTitle:@"Cancel" target:self action:@selector(close)];
    _cancel.keyEquivalent = @"\e";
    [root addSubview:_cancel];
    _save = [NSButton buttonWithTitle:@"Save" target:self action:@selector(apply)];
    _save.keyEquivalent = @"\r";
    _save.frame = NSMakeRect(529,11,90,30);
    [root addSubview:_save];
    __weak CopilotSettings *weak = self;
    panel.favoriteShortcut = ^BOOL(NSUInteger slot) { return [weak pickFavorite:slot]; };
    return self;
}

- (void)showWindow:(id)sender {
    ReplyModel *model = ReplyModel.current;
    _toggle.state = model.enabled;
    _instructions.stringValue = model.instructions ?: @"";
    _favorites = [model.favorites mutableCopy] ?: NSMutableArray.array;
    _efforts = NSMutableDictionary.dictionary;
    _fast = NSMutableSet.set;
    _selection = [ReplyChoice provider:model.provider model:model.model.length ? model.model : @"default" name:nil];
    if (model.effort.length) _efforts[_selection.key] = model.effort;
    if (model.fast) [_fast addObject:_selection.key];
    _tab = [_favorites containsObject:_selection.key] ? favoritesTab : model.provider;
    _search.stringValue = @"";
    _catalog = nil;
    _generation++;
    [self showSetup];
    [NSApp activate];
    [super showWindow:sender];
    [self.window makeFirstResponder:_toggle.state ? _search : _toggle];
}
- (void)switchReplies:(id)sender {
    [self showSetup];
    if (_toggle.state) [self.window makeFirstResponder:_search];
}

// Providers are not contacted for their models until replies are switched on.
- (void)showSetup {
    BOOL on = _toggle.state;
    _status.stringValue = on ? @"On" : @"Off";
    _status.textColor = on ? NSColor.systemGreenColor : NSColor.labelColor;
    _summary.stringValue = on ? @"Click the reply arrow to start. Press ⌥⌘A to start or stop in any layout." :
        @"Turn on to choose a model and show the reply arrow.";
    _setup.hidden = !on;
    // With nothing to save, a Save button could pass for turning replies on.
    _save.hidden = !on && !ReplyModel.current.enabled;
    _cancel.title = _save.hidden ? @"Close" : @"Cancel";
    _cancel.frame = NSMakeRect(_save.hidden ? 534 : 441,11,85,30);
    NSRect frame = self.window.frame;
    CGFloat height = NSHeight([self.window frameRectForContentRect:NSMakeRect(0,0,636,on ? 510 : 510-setupHeight)]);
    frame.origin.y += NSHeight(frame)-height;
    frame.size.height = height;
    [self.window setFrame:frame display:YES];
    if (on && !_catalog) [self refresh];
    else [self validate];
}
- (void)close {
    _generation++;
    [super close];
}

- (void)refresh {
    _catalog = NSMutableDictionary.dictionary;
    _errors = NSMutableDictionary.dictionary;
    _generation++;
    [self loadTab];
}

// Load the active provider and those used by favorites. Scanning one CLI
// never blocks the search field or replaces a later choice.
- (void)loadTab {
    for (ModelButton *button in _rail.subviews) if ([button isKindOfClass:ModelButton.class]) {
        button.chosen = [button.value isEqual:_tab];
        button.needsDisplay = YES;
        button.accessibilityValue = @(button.chosen);
    }
    _search.placeholderString = ([_tab isEqual:favoritesTab] || [_tab isEqual:@"Ollama"]) ?
        @"Search models" : @"Search or enter a model ID";
    NSUInteger generation = _generation;
    NSMutableOrderedSet *needed = NSMutableOrderedSet.orderedSet;
    if ([_tab isEqual:favoritesTab]) {
        for (NSString *key in _favorites) [needed addObject:[key componentsSeparatedByString:@"|"].firstObject];
    } else [needed addObject:_tab];
    if (_selection) [needed addObject:_selection.provider];
    for (NSString *provider in needed) {
        if (_catalog[provider] || ![replyProviders() containsObject:provider]) continue;
        _catalog[provider] = @[];
        _errors[provider] = @"Looking for models…";
        loadReplyModels(provider, ^(NSArray<ReplyChoice *> *choices, NSString *error) {
            if (generation != self.generation) return;
            NSMutableArray *items = choices.mutableCopy;
            if (![provider isEqual:@"Ollama"]) {
                NSMutableArray *keys = self.favorites.mutableCopy;
                if (self.selection) [keys addObject:self.selection.key];
                for (NSString *key in keys) {
                    NSArray *parts = [key componentsSeparatedByString:@"|"];
                    if (parts.count != 2 || ![provider isEqual:parts.firstObject] || !validReplyID(provider,parts.lastObject)) continue;
                    if (![[items valueForKey:@"model"] containsObject:parts.lastObject])
                        [items addObject:[ReplyChoice provider:provider model:parts.lastObject name:nil]];
                }
            }
            self.catalog[provider] = items;
            self.errors[provider] = error;
            ReplyChoice *match = [self choice:self.selection.key];
            if (match) self.selection = match;
            if ([self.tab isEqual:provider] || [self.tab isEqual:favoritesTab]) [self reloadList:YES];
            else [self validate];
        });
    }
    [self reloadList:YES];
}

- (ReplyChoice *)choice:(NSString *)key {
    NSString *provider = [key componentsSeparatedByString:@"|"].firstObject;
    if (!provider) return nil;
    for (ReplyChoice *item in _catalog[provider]) if ([item.key isEqual:key]) return item;
    return nil;
}

- (void)switchTab:(ModelButton *)button {
    _tab = button.value;
    _search.stringValue = @"";
    [self loadTab];
    [self.window makeFirstResponder:_search];
}

- (void)reloadList:(BOOL)resetScroll {
    BOOL favorites = [_tab isEqual:favoritesTab];
    NSString *query = [_search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *matches = NSMutableArray.array;
    NSArray *keys = favorites ? _favorites : [_catalog[_tab] valueForKey:@"key"];
    for (NSString *key in keys) {
        ReplyChoice *item = [self choice:key];
        if (!item) continue;
        if (!query.length || [item.name localizedCaseInsensitiveContainsString:query] ||
            [item.model localizedCaseInsensitiveContainsString:query] ||
            (favorites && [item.provider localizedCaseInsensitiveContainsString:query])) [matches addObject:item];
    }
    if (!favorites && ![_tab isEqual:@"Ollama"] && !_errors[_tab] && validReplyID(_tab,query) &&
        ![[matches valueForKey:@"model"] containsObject:query]) {
        [matches addObject:[ReplyChoice provider:_tab model:query name:[@"Use “" stringByAppendingFormat:@"%@”",query]]];
    }
    _visible = matches;
    _list.subviews = @[];
    CGFloat w = NSWidth(_scroll.contentView.bounds);
    _list.frame = NSMakeRect(0,0,w,MAX(NSHeight(_scroll.contentView.bounds),_visible.count*32));
    // A longer list can bring in a scroll bar. Measure again so it never covers the stars.
    [_scroll tile];
    w = NSWidth(_scroll.contentView.bounds);
    [_list setFrameSize:NSMakeSize(w,NSHeight(_list.frame))];
    if (resetScroll) [_list scrollPoint:NSZeroPoint];
    if (!_visible.count) {
        NSString *message = _errors[_tab] ?: (favorites && !_favorites.count ?
            @"Star a model to pin it here.\nUse ⌘1–9 to pick favorites." : @"No matching models");
        NSTextField *empty = pickerLabel(_list,message,NSMakeRect(20,78,w-40,75),13,NO);
        empty.alignment = NSTextAlignmentCenter;
    }
    NSUInteger index = 0;
    for (ReplyChoice *item in _visible) {
        CGFloat y = 32*index++;
        NSUInteger slot = [_favorites indexOfObject:item.key];
        BOOL starred = slot != NSNotFound;
        BOOL shortcut = slot < 9;
        BOOL chosen = [item.key isEqual:_selection.key];
        ModelButton *row = [self button:item.name value:item.key in:_list
            frame:NSMakeRect(6,y,w-(shortcut ? 78 : 45),31) action:@selector(selectRow:)];
        row.chosen = chosen;
        row.icon = providerIcon(item.provider);
        row.toolTip = [NSString stringWithFormat:@"%@ · %@",item.provider,item.model];
        row.accessibilityLabel = [NSString stringWithFormat:@"%@, %@",item.provider,item.name];
        row.accessibilityValue = @(chosen);
        if (chosen && resetScroll) [_list scrollRectToVisible:row.frame];
        if (shortcut) {
            NSString *key = [NSString stringWithFormat:@"⌘%lu",slot+1];
            pickerLabel(_list,key,NSMakeRect(w-64,y+8,35,17),12,NO);
        }
        NSString *title = [(starred ? @"Unstar " : @"Star ") stringByAppendingString:item.name];
        NSButton *star = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:starred ? @"star.fill" : @"star"
            accessibilityDescription:title] target:self action:@selector(toggleStar:)];
        star.frame = NSMakeRect(w-35,y+2,28,27);
        star.tag = index-1;
        star.bordered = NO;
        star.toolTip = title;
        star.contentTintColor = starred ? NSColor.systemYellowColor : [NSColor colorWithWhite:.64 alpha:1];
        [_list addSubview:star];
    }
    [self showOptions];
    [self validate];
}

- (void)toggleStar:(NSButton *)button {
    ReplyChoice *item = _visible[button.tag];
    if (![_favorites containsObject:item.key]) {
        [_favorites addObject:item.key];
        [self rememberCustom:item];
    } else [_favorites removeObject:item.key];
    [self reloadList:NO];
}
- (void)rememberCustom:(ReplyChoice *)item {
    if ([self choice:item.key]) return;
    item.name = item.model;
    _catalog[item.provider] = [_catalog[item.provider] arrayByAddingObject:item];
}
- (void)pick:(ReplyChoice *)item {
    [self rememberCustom:item];
    _selection = item;
    [self reloadList:NO];
}
- (void)selectRow:(ModelButton *)button {
    for (ReplyChoice *item in _visible) if ([item.key isEqual:button.value]) { [self pick:item]; break; }
}
- (BOOL)pickFavorite:(NSUInteger)slot {
    if (!_toggle.state || slot >= _favorites.count) return NO;
    NSString *key = _favorites[slot];
    NSArray *parts = [key componentsSeparatedByString:@"|"];
    if (parts.count != 2 || !validReplyID(parts.firstObject,parts.lastObject)) return NO;
    _selection = [self choice:key] ?: [ReplyChoice provider:parts.firstObject model:parts.lastObject name:nil];
    _tab = favoritesTab;
    _search.stringValue = @"";
    [self loadTab];
    return YES;
}

- (NSString *)effort {
    NSString *saved = _efforts[_selection.key];
    if ([_selection.efforts containsObject:saved]) return saved;
    if ([_selection.efforts containsObject:@"low"]) return @"low";
    return _selection.efforts.firstObject ?: ([_selection.provider isEqual:@"Codex"] ? @"low" : @"");
}
- (void)selectEffort:(ModelButton *)button {
    _efforts[_selection.key] = button.value;
    [self showOptions];
}
- (void)toggleFast:(NSButton *)sender {
    if (sender.state) [_fast addObject:_selection.key];
    else [_fast removeObject:_selection.key];
}
- (void)showOptions {
    _options.subviews = @[];
    BOOL sameProvider = [_selection.provider isEqual:_tab] || [_tab isEqual:favoritesTab];
    if (_errors[_tab] && _catalog[_tab].count) {
        pickerLabel(_options,@"Setup",NSMakeRect(13,241,132,22),13,YES);
        pickerLabel(_options,_errors[_tab],NSMakeRect(13,119,124,120),12,NO);
        return;
    }
    if (!sameProvider || ![self choice:_selection.key] || !_selection.efforts.count) {
        pickerLabel(_options,@"Model options",NSMakeRect(13,241,132,22),13,YES);
        NSString *text = !sameProvider ? @"Choose a model to see its options." :
            [_selection.provider isEqual:@"Ollama"] ? @"Runs on this Mac with thinking off for faster replies." :
            @"Uses the provider’s default settings.";
        pickerLabel(_options,text,NSMakeRect(13,119,124,120),12,NO);
        return;
    }
    pickerLabel(_options,@"Reasoning",NSMakeRect(13,241,128,22),13,YES);
    CGFloat y = 214;
    for (NSString *value in _selection.efforts) {
        NSString *title = [value isEqual:@"xhigh"] ? @"Extra high" : value.capitalizedString;
        ModelButton *button = [self button:title value:value in:_options frame:NSMakeRect(6,y,138,26)
                                    action:@selector(selectEffort:)];
        button.chosen = [[self effort] isEqual:value];
        button.accessibilityValue = @(button.chosen);
        y -= 26;
    }
    if (_selection.supportsFast) {
        NSButton *fast = [NSButton checkboxWithTitle:@"Fast mode" target:self action:@selector(toggleFast:)];
        fast.frame = NSMakeRect(14,32,132,21);
        fast.state = [_fast containsObject:_selection.key];
        fast.toolTip = @"Use priority service for this model. May cost more.";
        [_options addSubview:fast];
        pickerLabel(_options,@"May cost more",NSMakeRect(15,11,128,18),11,NO);
    }
}

- (void)validate {
    NSString *provider = _selection.provider;
    NSString *error = _errors[provider];
    BOOL valid = [self choice:_selection.key] != nil && !error;
    if (!valid && !error && [provider isEqual:@"Ollama"]) error = @"Choose an installed Ollama chat model.";
    _save.enabled = !_toggle.state || valid;
    _note.textColor = error ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
    _note.stringValue = error ?: [NSString stringWithFormat:@"Selected   %@   ·   %@",provider,_selection.model];
    _note.maximumNumberOfLines = 1;
    _note.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _privacy.stringValue = [provider isEqual:@"Ollama"] ?
        @"From start to stop, Glance sends the conversation’s captions and your instructions to Ollama on this Mac. Instructions clear on quit. No audio is sent." :
        [NSString stringWithFormat:@"From start to stop, %@ receives the conversation’s captions and your instructions using your CLI sign-in. Text may be retained. Instructions clear on quit. No audio is sent.",provider];
}
- (void)controlTextDidChange:(NSNotification *)notification { [self reloadList:YES]; }
- (BOOL)control:(NSControl *)control textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    if (command == @selector(cancelOperation:) && _search.stringValue.length) {
        _search.stringValue = @"";
        [self reloadList:YES];
        return YES;
    }
    if (!_visible.count) return NO;
    if (command == @selector(insertNewline:) && _search.stringValue.length) {
        if (![[_visible valueForKey:@"key"] containsObject:_selection.key])
            [self pick:_visible.firstObject];
        _search.stringValue = @"";
        [self reloadList:YES];
        return YES;
    }
    if (command != @selector(moveDown:) && command != @selector(moveUp:)) return NO;
    NSUInteger index = [[_visible valueForKey:@"key"] indexOfObject:_selection.key];
    if (index == NSNotFound) index = command == @selector(moveUp:) ? _visible.count-1 : 0;
    else if (command == @selector(moveDown:)) index = MIN(index+1,_visible.count-1);
    else if (index) index--;
    [self pick:_visible[index]];
    [_list scrollRectToVisible:NSMakeRect(0,32*index,1,32)];
    return YES;
}
- (void)apply {
    [self validate];
    if (!_save.enabled) return;
    ReplyModel *model = ReplyModel.current;
    model.enabled = _toggle.state;
    model.favorites = _favorites;
    if ([self choice:_selection.key] && !_errors[_selection.provider]) {
        model.provider = _selection.provider;
        model.model = _selection.model;
        model.effort = self.effort;
        model.fast = _selection.supportsFast && [_fast containsObject:_selection.key];
    }
    model.instructions = _instructions.stringValue;
    [model save];
    copilotSettingsChanged();
    [self close];
}
@end

void showCopilotSettings(void) {
    static CopilotSettings *settings;
    if (!settings) settings = CopilotSettings.new;
    [settings showWindow:nil];
}
