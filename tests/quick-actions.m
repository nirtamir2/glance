// Included by overlay.m. Nothing here copies, pastes or opens the microphone.
static BOOL dictating;
void startDictation(NSUInteger language, void (^ready)(void), void (^done)(NSString *text, NSString *error)) { dictating = YES; }
void stopDictation(BOOL keep) { dictating = NO; }

static NSEvent *typedKey(unsigned short code, NSString *character, NSEventModifierFlags flags) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:0
        context:nil characters:character charactersIgnoringModifiers:character isARepeat:NO keyCode:code];
}

static void testQuickKeys(void) {
    const NSEventModifierFlags both = NSEventModifierFlagControl|NSEventModifierFlagOption;
    resetQuickKeys();
    NSCAssert([quickKeys(TranslateSelection) isEqual:@"⌃⌥T"] && [quickKeys(DictateAtCaret) isEqual:@"⌃⌥D"],@"Defaults");
    NSCAssert(setQuickKeys(TranslateSelection,typedKey(kVK_ANSI_C,@"c",NSEventModifierFlagCommand)),@"Leave ⌘C alone");
    NSCAssert(setQuickKeys(TranslateSelection,typedKey(kVK_ANSI_G,@"g",NSEventModifierFlagOption|NSEventModifierFlagCommand)),@"Captions keep ⌥⌘G");
    NSCAssert(setQuickKeys(TranslateSelection,typedKey(kVK_ANSI_D,@"d",both)),@"One action for each shortcut");
    NSCAssert([quickKeys(TranslateSelection) isEqual:@"⌃⌥T"],@"A rejected shortcut changes nothing");
    NSCAssert(!setQuickKeys(TranslateSelection,typedKey(kVK_ANSI_Y,@"y",both|NSEventModifierFlagShift)),@"Free shortcut");
    NSCAssert([quickKeys(TranslateSelection) hasPrefix:@"⌃⌥⇧"],@"Saved shortcut");
    clearQuickKeys(TranslateSelection);
    NSCAssert(!quickKeys(TranslateSelection),@"Cleared shortcut");
    resetQuickKeys();
}

// A few words have to match one of the languages you picked, whichever they are.
static void testSelectionLanguage(void) {
    LanguageChoice *choice = LanguageChoice.current;
    NSArray *before = choice.sources;
    [choice chooseSources:@[@"en",@"he",@"es",@"ru"]];
    for (NSArray *pair in @[@[@"Good morning",@"en"],@[@"בוקר טוב",@"he"],@[@"¿Qué tal estás?",@"es"],@[@"Привет, как дела?",@"ru"]])
        NSCAssert([speechBase(selectionLanguage(pair[0],@"fr")) isEqual:pair[1]],@"%@ became %@",pair[0],selectionLanguage(pair[0],@"fr"));
    [choice chooseSources:@[@"es"]];
    NSCAssert([selectionLanguage(@"OK",@"fr") isEqual:@"es"],@"Your only language");
    [choice chooseSources:before];
}

static void testHistory(void) {
    addToHistory(@"Good morning",@"בוקר טוב",NO);
    addToHistory(@"Sure.",@"בטח.",YES);
    addToHistory(@"Sure.",@"בטח.",YES);
    NSCAssert(history.count == 2 && !historyReader,@"No window until it is opened");
    showHistory();
    settleMotion();
    NSCAssert([historyReader.text.string containsString:@"Good morning\nבוקר טוב"],@"Source above its translation");
    snap(historyReader.window.contentView,@"build/history.png");
    forgetCaptions();
    NSCAssert(history.count == 1 && ![historyReader.text.string containsString:@"Sure."],@"Clearing captions clears them here");
    for (int i = 0; i < 300; i++) addToHistory([NSString stringWithFormat:@"Line %d",i],@"",NO);
    NSCAssert(history.count == HistoryLimit,@"Bounded");
    [historyReader toggleFollow:nil];
    NSCAssert(!history.count && !historyReader.text.string.length && historyReader.follow.hidden,@"Clear");
    [historyReader.window close];
}

static void testQuickActions(void) {
    testQuickKeys();
    testSelectionLanguage();
    testHistory();
    SettingsPage *page = SettingsPage.new;
    [page loadViewIfNeeded];
    [page refresh];
    NSCAssert([page.keys[0].title isEqual:@"⌃⌥T"] && page.speechState.stringValue.length && page.translationState.stringValue.length,@"Status");
    NSCAssert(page.reset.hidden,@"Nothing to restore");
    snap(page.view,@"build/page-shortcuts.png");
    clearQuickKeys(DictateAtCaret);
    [controls openShortcuts:nil];
    page = (SettingsPage *)popover.contentViewController;
    [page refresh];
    NSCAssert(!page.reset.hidden && [controls.shortcutRow.value isEqual:@"⌃⌥T"],@"The menu shows the keys in use");
    page.recording = 0;
    page.note.stringValue = setQuickKeys(TranslateSelection,typedKey(kVK_ANSI_C,@"c",NSEventModifierFlagCommand));
    [page refreshKeys];
    snap(page.view,@"build/page-shortcuts-typing.png");
    page.recording = -1;
    [page restore:nil];
    [page back:nil];
    NSCAssert(popover.contentViewController == controls && [controls.shortcutRow.value isEqual:@"⌃⌥T  ⌃⌥D"],@"Back to the menu");
    live = YES;
    startDictating();
    NSCAssert(!dictating && stage == QuickIdle && !cancelKey,@"Captions keep the microphone");
    live = NO;
}
