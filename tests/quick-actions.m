// Included by overlay.m. Nothing here copies, pastes or opens the microphone.
static BOOL dictating, testModifiersHeld;
static void (^micReady)(void);
static DictationUpdate micUpdate;
static void (^micDone)(NSString *);
static NSString *inserted;
static NSUInteger inserts;
void startDictation(NSUInteger language, void (^ready)(void), DictationUpdate update, void (^done)(NSString *)) {
    dictating = YES;
    micReady = ready;
    micUpdate = update;
    micDone = done;
}
void stopDictation(BOOL keep) { dictating = NO; }
static BOOL modifiersReleased(void) { return !testModifiersHeld; }
static pid_t testFrontApp = 100;
static NSUInteger testField = 1, testCaret;
static BOOL testSecure;
static NSArray *pasteTarget(BOOL *secure) {
    if (testSecure) {
        if (secure) *secure = YES;
        return nil;
    }
    return testField ? @[@(testFrontApp),@(testField),@(testCaret),@0] : nil;
}
static NSPasteboard *quickClipboard(void) {
    static NSPasteboard *board;
    if (!board) board = [NSPasteboard pasteboardWithUniqueName];
    return board;
}
static void pressWithCommand(CGKeyCode code) {
    NSCAssert(code == kVK_ANSI_V,@"Only a paste expected");
    inserted = [quickClipboard() stringForType:NSPasteboardTypeString];
    inserts++;
}

static NSEvent *typedKey(unsigned short code, NSString *character, NSEventModifierFlags flags) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:0
        context:nil characters:character charactersIgnoringModifiers:character isARepeat:NO keyCode:code];
}

static void testQuickKeys(void) {
    const NSEventModifierFlags both = NSEventModifierFlagControl|NSEventModifierFlagOption;
    setReadTranslations(NO);
    setDictationEnabled(YES);
    listenForQuickKeys(NO);
    resetQuickKeys();
    NSCAssert([quickKeys(PasteLastDictation) isEqual:@"⌃⌥V"],@"Repeat shortcut");
    NSCAssert(setQuickKeys(DictateTranslated,typedKey(kVK_ANSI_V,@"v",both)),@"Reserve repeat shortcut");
    NSCAssert([quickKeys(TranslateSelection) isEqual:@"⌃⌥T"] && [quickKeys(DictateAtCaret) isEqual:@"⌃⌥D"],@"Defaults");
    NSCAssert([quickKeys(DictateTranslated) isEqual:@"⌃⌥⇧D"],@"Separate translated dictation");
    NSCAssert(setQuickKeys(DictateAtCaret,typedKey(kVK_ANSI_D,@"d",both|NSEventModifierFlagShift)),@"Reserve translated shortcut");
    NSCAssert(setQuickKeys(DictateTranslated,typedKey(kVK_ANSI_T,@"t",both)),@"Reserve selection shortcut");
    clearQuickKeys(DictateTranslated);
    NSCAssert(!quickKeys(DictateTranslated) && quickKeysChanged(),@"Remove translated shortcut independently");
    resetQuickKeys();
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

static void testDictationKeys(void) {
    uint32_t plain = FirstQuickKey+DictateAtCaret, translated = FirstQuickKey+DictateTranslated;
    [quickClipboard() setString:@"Before" forType:NSPasteboardTypeString];
    quickHeld[DictateAtCaret] = YES;
    beginDictation(DictateAtCaret,1,nil);
    handleQuickKey(plain,NO,1.1);
    micReady();
    NSCAssert(stage == QuickListening && [quickHint.stringValue containsString:@"⌃⌥D"],@"Tap during startup latches");
    testSilence = YES;
    [levelTimer fire];
    NSCAssert([spokenPreview.stringValue hasPrefix:@"No mic signal"],@"Flag muted input");
    snap(quickPanel.contentView,@"build/no-signal.png");
    testSilence = NO;
    for (NSNumber *value in @[@.1,@.6,@1,@.35,@.6]) {
        testSignal = value.floatValue;
        [levelTimer fire];
    }
    NSCAssert([spokenPreview.stringValue isEqual:@"Listening…"],@"Signal restores the prompt");
    micUpdate(NO,0,@"Draft");
    [levelTimer fire];
    snap(quickPanel.contentView,@"build/meter.png");
    testSignal = 0;
    NSCAssert([spokenPreview.stringValue isEqual:@"Draft"] && !history.count && !inserts,@"Draft stays in the notch");
    micUpdate(YES,0,@"One.");
    handleQuickKey(plain,YES,2);
    handleQuickKey(plain,NO,2.1);
    NSCAssert(!levelTimer && !dictating && stage == QuickTranscribing,@"Second tap ends dictation and metering");
    micUpdate(YES,0,@"Two.");
    micDone(nil);
    NSCAssert([inserted isEqual:@"One. Two."] && history.count == 1 && inserts == 1,@"Flush before inserting once");
    settleMotion();
    NSCAssert([@"Before" isEqual:[quickClipboard() stringForType:NSPasteboardTypeString]],@"Original clipboard restored");

    quickHeld[DictateTranslated] = YES;
    beginDictation(DictateTranslated,4,@"en");
    micReady();
    handleQuickKey(translated,YES,4.6);
    handleQuickKey(plain,YES,4.7);
    handleQuickKey(plain,NO,5.2);
    NSCAssert(dictating && [quickHint.stringValue hasPrefix:@"Release"],@"Ignore repeat and unrelated shortcuts");
    micUpdate(NO,1,@"אתמול");
    micUpdate(NO,1,@"בוקר");
    micUpdate(NO,1,@"בוקר טוב");
    finishTranslation(@"Yesterday");
    NSCAssert(!translatedPreview.stringValue.length,@"Never attach a stale translation to a correction");
    finishTranslation(@"Good morning");
    NSCAssert([translatedPreview.stringValue isEqual:@"Good morning"] && inserts == 1,@"Live translation is preview only");
    NSCAssert(spokenPreview.alignment == NSTextAlignmentRight && translatedPreview.alignment == NSTextAlignmentLeft,@"Independent directions");
    NSRect before = quickPanel.frame;
    micUpdate(YES,1,@"בוקר טוב.");
    NSCAssert([translatedPreview.stringValue isEqual:@"Good morning"] && [spokenPreview.stringValue isEqual:@"בוקר טוב"],
              @"Keep the previous pair while the final translation is pending");
    micUpdate(YES,0,@"Welcome.");
    NSCAssert(NSEqualRects(before,quickPanel.frame),@"Language switch leaves the notch still");
    handleQuickKey(translated,NO,6);
    micDone(nil);
    NSCAssert(!dictating && stage == QuickTranscribing && inserts == 1,@"Release waits for the final translation");
    finishTranslation(@"Good morning.");
    NSCAssert(inserts == 2 && [inserted isEqual:@"Good morning. Welcome."],@"Pass through target speech in order");
    NSCAssert([history.lastObject.translation isEqual:inserted] && [history.lastObject.source isEqual:@"בוקר טוב. Welcome."],
              @"Keep both sides of one dictation");
    settleMotion();

    quickHeld[DictateAtCaret] = YES;
    beginDictation(DictateAtCaret,7,nil);
    handleQuickKey(plain,NO,7.5);
    micReady();
    micDone(nil);
    NSCAssert(!dictating && stage == QuickIdle && !cancelKey,@"Hold released during startup cannot reopen the mic");

    quickHeld[DictateTranslated] = YES;
    beginDictation(DictateTranslated,8,@"en");
    micReady();
    micUpdate(YES,1,@"שלום");
    handleQuickKey(translated,NO,9);
    micDone(nil);
    handleQuickKey(CancelKey,YES,9.1);
    finishTranslation(@"Hello");
    NSCAssert(stage == QuickIdle && history.count == 2 && inserts == 2,@"Esc invalidates a pending final translation");
    quickHeld[DictateTranslated] = YES;
    beginDictation(DictateTranslated,10,@"en");
    micReady();
    micUpdate(YES,0,@"Hello.");
    micUpdate(YES,1,@"שלום.");
    handleQuickKey(translated,NO,11);
    micDone(nil);
    finishTranslation(nil);
    NSCAssert(inserts == 2 && [history.lastObject.source isEqual:@"Hello. שלום."] && !history.lastObject.translation.length,
              @"Keep the original and never paste a partial result after failure");
    quickHeld[DictateAtCaret] = YES;
    beginDictation(DictateAtCaret,12,nil);
    micReady();
    micUpdate(YES,0,@"A different app.");
    testFrontApp++;
    handleQuickKey(plain,NO,13);
    micDone(nil);
    NSCAssert(inserts == 2 && [@"A different app." isEqual:[quickClipboard() stringForType:NSPasteboardTypeString]],
              @"Switching apps during speech copies instead of inserting");

    quickHeld[DictateAtCaret] = YES;
    beginDictation(DictateAtCaret,14,nil);
    micReady();
    micUpdate(NO,0,@"Never commit a draft");
    handleQuickKey(plain,NO,15);
    micDone(nil);
    NSCAssert(inserts == 2 && stage == QuickIdle && [quickStatus.stringValue isEqual:@"No speech heard"],@"No final, no paste");
    for (int i=0; i<3; i++) {
        quickHeld[DictateAtCaret] = YES;
        beginDictation(DictateAtCaret,16,nil);
        micReady();
        micUpdate(YES,0,@"Choose the destination.");
        if (i == 0) testField++;
        if (i == 1) testCaret++;
        if (i == 2) testField = 0;
        handleQuickKey(plain,NO,17);
        micDone(nil);
        NSCAssert(inserts == 2 && stage == QuickIdle &&
                  [@"Choose the destination." isEqual:[quickClipboard() stringForType:NSPasteboardTypeString]],
                  @"A changed field, moved caret or missing focus must not receive a paste");
    }
    testField = 1;
    testSecure = YES;
    beginDictation(DictateAtCaret,18,nil);
    NSCAssert(!dictating && stage == QuickIdle && [quickStatus.stringValue containsString:@"password"],
              @"A secure field never opens the microphone");
    uint32_t repeat = FirstQuickKey+PasteLastDictation;
    handleQuickKey(repeat,YES,21);
    handleQuickKey(repeat,NO,21.1);
    NSCAssert(inserts == 2 && [quickStatus.stringValue containsString:@"password"],@"Repeat respects secure fields");
    testSecure = NO;
    rememberDictation(@"שלום",@"Hello");
    addToHistory(@"Caption",@"כתובית",YES);
    addToHistory(@"Selection",@"בחירה",NO);
    NSUInteger count = history.count;
    testModifiersHeld = YES;
    handleQuickKey(repeat,YES,21.3);
    handleQuickKey(repeat,NO,21.4);
    NSCAssert(stage == QuickRepeating && inserts == 2,@"Wait for shortcut modifiers before pasting");
    handleQuickKey(CancelKey,YES,21.5);
    testModifiersHeld = NO;
    handleQuickKey(repeat,YES,22);
    handleQuickKey(repeat,YES,22.2);
    handleQuickKey(repeat,NO,22.3);
    NSCAssert(inserts == 3 && [inserted isEqual:@"Hello"] && history.count == count,@"Repeat just the last successful output once");
    settleMotion();
    [historyReader toggleFollow:nil];
    handleQuickKey(repeat,YES,23);
    handleQuickKey(repeat,NO,23.1);
    NSCAssert(!lastDictation() && inserts == 3,@"Clear also forgets repeated text");
    rememberDictation(@"Old",nil);
    for (NSUInteger i=0; i<HistoryLimit; i++) addToHistory(@"New",@"",NO);
    NSCAssert(!lastDictation(),@"Expired dictations are gone");
    [history removeAllObjects];
    [quickClipboard() releaseGlobally];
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
    NSCAssert(!page.reset.hidden && [controls.shortcutRow.value isEqual:@"⌃⌥T  ⌃⌥⇧D"],@"The menu shows the keys in use");
    page.recording = 0;
    page.note.stringValue = setQuickKeys(TranslateSelection,typedKey(kVK_ANSI_C,@"c",NSEventModifierFlagCommand));
    [page refreshKeys];
    snap(page.view,@"build/page-shortcuts-typing.png");
    page.recording = -1;
    [page restore:nil];
    [page back:nil];
    NSCAssert(popover.contentViewController == controls && [controls.shortcutRow.value isEqual:@"⌃⌥T  ⌃⌥D  ⌃⌥⇧D"],@"Back to the menu");
    NSCAssert([page.keys[PasteLastDictation].title isEqual:@"⌃⌥V"],@"Repeat can be rebound");
    setDictationEnabled(NO);
    handleQuickKey(FirstQuickKey+DictateAtCaret,YES,0);
    NSCAssert(!quickKeys(DictateAtCaret) && !quickKeys(DictateTranslated) && !quickKeys(PasteLastDictation) &&
              quickKeys(TranslateSelection) && !dictating && !quickKeyRefs[PasteLastDictation],@"Leave selection available");
    setDictationEnabled(YES);
    NSCAssert([quickKeys(DictateTranslated) isEqual:@"⌃⌥⇧D"],@"Restores bindings");
    testDictationKeys();
}
