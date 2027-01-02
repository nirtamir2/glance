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
    testHistory();
    SettingsPage *page = SettingsPage.new;
    [page loadViewIfNeeded];
    [page refresh];
    NSCAssert([page.keys[0].title isEqual:@"⌃⌥T"] && page.speechState.stringValue.length && page.translationState.stringValue.length,@"Status");
    snap(page.view,@"build/status.png");
    live = YES;
    startDictating();
    NSCAssert(!dictating && stage == QuickIdle && !cancelKey,@"Captions keep the microphone");
    live = NO;
}
