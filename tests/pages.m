// Included by overlay.m. Settings pages, sets of languages and the welcome window.
static void testLanguageSets(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    LanguageChoice *choice = LanguageChoice.current;
    // Any combination works, and one language always stays.
    NSArray *set = togglingLanguage(@[@"en"],@"he");
    NSCAssert([set isEqual:(@[@"en",@"he"])] && [togglingLanguage(set,@"en") isEqual:@[@"he"]],@"Add and remove");
    NSCAssert([togglingLanguage(@[@"he"],@"he") isEqual:@[@"he"]],@"Keep the last language");
    // Two dialects sound the same to the detector, so the second replaces the first.
    NSCAssert([togglingLanguage(@[@"en",@"ar",@"he"],@"ar-EG") isEqual:(@[@"en",@"ar-EG",@"he"])],@"One dialect at a time");
    NSCAssert([togglingLanguage(@[@"ku-Sorani"],@"ku-Kurmanji") count] == 2,@"The detector tells these two apart");

    [choice chooseSources:@[@"en",@"he",@"es"]];
    NSCAssert(!choice.enabled,@"Translation is off until someone asks for it");
    NSCAssert([choice.source isEqual:@"auto"] && [choice.summary isEqual:@"English + 2 more"] &&
              [choice.title isEqual:@"English, Hebrew, Spanish"],@"Name the whole set");
    NSCAssert(choice.speechPacks.count == 3 && [requiredPacks(@[@"es",@"it",@"pt"],nil) count] == 1,@"Related languages share a pack");
    NSCAssert([choice.targets containsObject:@"he"] && [choice.targets containsObject:@"fr"],@"Translate into one of them or another");
    choice.target = @"he";
    choice.enabled = YES;
    NSCAssert(choice.translationPacks.count,@"The others need translation");
    for (NSString *pack in choice.translationPacks) NSCAssert(![pack hasPrefix:@"he-"],@"Nothing for Hebrew speech");
    NSCAssert(gc_target() == [speechCodes() indexOfObject:@"he"],@"Leave Hebrew lines alone");
    [choice save];
    [choice chooseSource:@"en"];
    [choice chooseSources:@[@"es",@"en",@"he"]];
    NSCAssert(choice.enabled && [choice.target isEqual:@"he"],@"The order you pick them in does not matter");
    // Keep translating when a language joins. Stop when that is impossible.
    [choice changeSources:@[@"es",@"en",@"he",@"fr"]];
    NSCAssert(choice.enabled && [choice.target isEqual:@"he"],@"Adding a language keeps the translation");
    [choice changeSources:@[@"he"]];
    NSCAssert(!choice.enabled && ![choice.target isEqual:@"he"],@"Hebrew is not translated into itself");
    [choice chooseSources:@[@"ar-EG",@"en"]];
    choice.target = @"ar";
    NSCAssert(gc_target() == [speechCodes() indexOfObject:@"ar-EG"],@"A dialect already is the target language");
    // English with Hebrew keeps the settings of the old Auto choice.
    [defaults setObject:@{@"target":@"fr",@"enabled":@YES} forKey:@"Pair.auto"];
    [choice chooseSources:@[@"he",@"en"]];
    NSCAssert(choice.enabled && [choice.target isEqual:@"fr"],@"Keep earlier settings");
    for (NSString *key in @[@"Pair.auto",@"Pair.en+es+he",@"SpokenCode",@"SpokenCodes"]) [defaults removeObjectForKey:key];
    for (NSString *code in speechCodes()) NSCAssert([code isEqual:@"auto"] || speechVoice(code).length,@"Every language has a voice");

    // The notch names the language of the words on screen, not a guess from the script.
    [choice chooseSources:@[@"en",@"ru",@"es"]];
    choice.target = @"he";
    live = YES;
    uint64_t russian = [speechCodes() indexOfObject:@"ru"], spanish = [speechCodes() indexOfObject:@"es"];
    gc_show(UTF8(@"Привет"),UTF8(@""),0,true,0,gc_now(),false,0,russian);
    NSCAssert([surface.languages isEqual:@"RU → HE"],@"Russian on screen");
    gc_show(UTF8(@"Hola"),UTF8(@""),0,false,1,gc_now(),false,0,spanish);
    NSCAssert([surface.languages isEqual:@"ES"],@"Spanish on screen");
    gc_quiet(0,true);
    NSCAssert([surface.languages hasPrefix:@"AUTO"],@"Waiting for anyone");
    testSignal = .8;
    [menuWatch fire];
    NSCAssert((surface.meter != nil) == !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion,
              @"The listening strip meters live sound unless motion is reduced");
    testSignal = 0;
    live = NO;
    gc_hide();
    NSCAssert(!surface.meter,@"Hiding discards the last session’s levels");

    // Both sides unless you chose otherwise, and the choice survives a restart.
    [defaults removeObjectForKey:@"AudioSource"];
    NSCAssert(gc_source() == BothSources,@"Listen to both sides by default");
    [events removeAllObjects];
    [controls chooseSource:SystemSound];
    NSCAssert(gc_source() == SystemSound && [events.lastObject[0] integerValue] == InputSource,@"Remember the source");
    [defaults setInteger:99 forKey:@"AudioSource"];
    NSCAssert(gc_source() == BothSources,@"Ignore a damaged setting");
    [defaults removeObjectForKey:@"AudioSource"];
    [events removeAllObjects];

    // Same bubble, same size, filled in while listening.
    NSImage *idle = statusIcon(NO), *busy = statusIcon(YES);
    NSCAssert(NSEqualSizes(idle.size,busy.size) && idle.template && busy.template,@"The icon keeps its size");
    NSImageView *icons[] = {[NSImageView imageViewWithImage:idle],[NSImageView imageViewWithImage:busy]};
    NSView *bar = [[NSView alloc] initWithFrame:NSMakeRect(0,0,76,24)];
    bar.wantsLayer = YES;
    bar.layer.backgroundColor = NSColor.darkGrayColor.CGColor;
    for (int i=0; i<2; i++) {
        icons[i].frame = NSMakeRect(12+32*i,3,22,18);
        icons[i].contentTintColor = NSColor.whiteColor;
        [bar addSubview:icons[i]];
    }
    snap(bar,@"build/status-icon.png");
}

static void testPages(void) {
    LanguageChoice *choice = LanguageChoice.current;
    [choice chooseSources:@[@"en",@"he"]];
    choice.target = @"en";
    choice.enabled = NO;
    [popover close];
    popover.contentViewController = controls;
    updateControls(NO,NO,NO,YES,NO,0,2,NO,0,BothSources,0);
    NSCAssert([controls.translationRow.value isEqual:@"Off"] && [controls.placementRow.value isEqual:@"Notch"] &&
              [controls.languageRow.value isEqual:@"English, Hebrew"],@"Rows show what is set");
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:@"mic2" forKey:MicrophonePreference];
    [controls refreshInputs];
    NSCAssert(controls.input.numberOfItems == 4 && [controls.input.selectedItem.representedObject isEqual:@"mic2"],
              @"Both identically named inputs remain selectable");
    [controls.input selectItemWithTitle:@"MacBook Pro Microphone"];
    [controls chooseInput:controls.input];
    NSCAssert([[defaults stringForKey:MicrophonePreference] isEqual:@"internal"],@"Remember the UID, not the name");
    snap(controls.view,@"build/menu-input.png");
    [defaults setObject:@"disconnected" forKey:MicrophonePreference];
    [controls refreshInputs];
    NSCAssert(!controls.input.selectedItem.enabled && [controls.input.titleOfSelectedItem isEqual:@"Unavailable"],
              @"A disconnected microphone stays selected");
    [controls.input selectItemAtIndex:0];
    [controls chooseInput:controls.input];
    NSCAssert(![defaults objectForKey:MicrophonePreference],@"System default clears the selection");
    snap(controls.view,@"build/menu.png");

    [controls openLanguages:nil];
    LanguagesPage *page = (LanguagesPage *)popover.contentViewController;
    NSCAssert([page isKindOfClass:LanguagesPage.class] && page.list.rows.count == 94,@"Every language once");
    NSCAssert(page.list.rows[0].state && page.list.rows[1].state,@"Your languages come first");
    snap(page.view,@"build/page-languages.png");
    NSArray *before = [page.list.rows valueForKey:@"code"];
    page.list.pick(@"es");
    [page.list refresh];
    NSCAssert([before isEqual:[page.list.rows valueForKey:@"code"]],@"Rows stay put when you pick one");
    // English, native and partial names all find a language. Return picks it.
    for (NSArray *query in @[@[@"rus",@"ru"],@[@"русский",@"ru"],@[@"עברית",@"he"],@[@"Français",@"fr"]]) {
        page.list.search.stringValue = query[0];
        [page.list reload];
        NSCAssert([page.list.rows.firstObject.code isEqual:query[1]],@"Find %@",query[0]);
    }
    snap(page.view,@"build/page-languages-search.png");
    [page.list pickFirst:nil];
    NSCAssert([choice.sources isEqual:(@[@"en",@"he",@"es",@"fr"])],@"Return adds the match");
    page.list.search.stringValue = @"Klingon";
    [page.list reload];
    NSCAssert(!page.list.rows.count,@"No match");
    [page.list pickFirst:nil];
    snap(page.view,@"build/page-languages-none.png");
    [page back:nil];
    NSCAssert([controls.languageRow.value isEqual:@"English + 3 more"],@"A long list stays short in the menu");

    [choice chooseSources:@[@"en",@"he"]];
    [controls showChoice];
    [controls openTranslation:nil];
    NSCAssert([controls.translationNote.stringValue hasPrefix:@"Pick a language"],@"Off by default");
    snap(controls.translationPage.view,@"build/page-translation.png");
    choice.enabled = YES;
    choice.target = @"fr";
    [controls showChoice];
    [controls refreshDownload];
    snap(controls.translationPage.view,@"build/page-translation-on.png");
    // Translation and placement stay open during a session. Languages can't change.
    updateControls(YES,NO,NO,YES,YES,0,2,YES,1,BothSources,CanPause);
    NSCAssert(popover.contentViewController == controls.translationPage && !controls.targets.enabled && controls.translate.enabled,
              @"Turn translation on or off while listening");
    NSCAssert(!controls.languageRow.enabled && controls.placementRow.enabled,@"Only the languages are locked");
    microphoneMissing(YES);
    updateControls(YES,NO,NO,YES,YES,0,2,YES,1,BothSources,CanPause);
    NSCAssert([controls.start.statusText isEqual:@"Translation needs a download"] || [controls.idleNote hasPrefix:@"Mac audio only"],@"Say when the microphone is missing");
    snap(controls.view,@"build/menu-live.png");
    microphoneMissing(NO);
    updateControls(NO,NO,NO,YES,NO,0,2,YES,0,BothSources,0);
    [controls openPlacement:nil];
    snap(controls.placementPage.view,@"build/page-placement.png");
    [controls openTranscripts:nil];
    snap(controls.transcriptPage.view,@"build/page-transcripts.png");
    [controls openLanguages:nil];
    updateControls(YES,NO,NO,YES,YES,0,2,YES,1,BothSources,CanPause);
    NSCAssert(popover.contentViewController == controls,@"Starting closes the language list");
    updateControls(NO,NO,NO,YES,NO,0,2,NO,0,BothSources,0);
    choice.enabled = NO;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"SpokenCodes"];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"SpokenCode"];
}

// The stage is animated. Let it run briefly, as someone would see it.
static void letWelcomeRun(NSTimeInterval seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void testWelcome(void) {
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    setenv("GLANCE_MODEL_DIR",root.fileSystemRepresentation,1);
    LanguageChoice *choice = LanguageChoice.current;
    [NSUserDefaults.standardUserDefaults setObject:@"en" forKey:@"SpokenCode"];
    [choice chooseSources:@[@"en",@"he"]];
    Welcome *welcome = Welcome.new;
    __block NSUInteger fetched = 0, toggled = 0, closed = 0;
    __block NSInteger chosen = -1;
    welcome.chooseSource = ^(AudioSource source) { chosen = (NSInteger)source; };
    welcome.fetch = ^{ fetched++; };
    welcome.cancel = ^{};
    welcome.toggle = ^{ toggled++; };
    welcome.closed = ^{ closed++; };
    [welcome showWithSource:BothSources];
    NSView *content = welcome.window.contentView;
    letWelcomeRun(1.6);
    NSCAssert([welcome.stage.notch.first.stringValue isEqual:@"Could we move the meeting to Thursday?"],@"The stage speaks at once");
    snap(content,@"build/welcome-1.png");
    // Every language that the stage can speak has to fit on its one line.
    NSTextField *line = welcome.stage.notch.first;
    for (NSString *code in speechCodes()) {
        if ([code isEqual:@"auto"]) continue;
        NSArray *phrases = samplePhrases(speechBase(code));
        NSString *sample = [phrases componentsJoinedByString:@" "];
        [welcome.stage say:phrases then:@[] tag:@"" hold:1 next:^{}];
        CGFloat needs = [sample sizeWithAttributes:@{NSFontAttributeName:line.font}].width;
        NSCAssert(sample.length && needs <= NSWidth(line.frame)-4 && line.font.pointSize >= 13,@"%@ needs %.0f: %@",code,needs,sample);
    }
    [welcome next:nil];
    NSCAssert(welcome.languages && !welcome.back.hidden && !fetched,@"Languages next, nothing downloads yet");
    welcome.languages.pick(@"es");
    letWelcomeRun(1.6);
    NSCAssert([welcome.stage.notch.first.stringValue hasPrefix:@"¿Podemos"],@"A picked language speaks right away");
    NSCAssert([welcome.primary.title hasPrefix:@"Download · "],@"Show the size before downloading");
    snap(content,@"build/welcome-2.png");
    [welcome demonstrate:1];
    letWelcomeRun(2.4);
    NSCAssert([welcome.stage.notch.language isEqual:@"HE"] && line.alignment == NSTextAlignmentRight,@"Hebrew reads from the right");
    snap(content,@"build/welcome-2-hebrew.png");
    [welcome next:nil];
    NSCAssert(fetched == 1 && welcome.cards[0].state && !welcome.cards[1].state,@"Both sides to begin with");
    letWelcomeRun(2.4);
    NSCAssert(welcome.stage.notch.first.stringValue.length && welcome.stage.notch.second.stringValue.length,@"Both sides speak");
    snap(content,@"build/welcome-3.png");
    [welcome choose:welcome.cards[1]];
    NSCAssert(chosen == SystemSound && !welcome.stage.you.on && welcome.stage.mac.on,@"Microphone off");
    [welcome choose:welcome.cards[0]];
    [welcome goBack:nil];
    NSCAssert(welcome.step == 1,@"Change your mind");
    [welcome next:nil];
    [welcome next:nil];
    NSCAssert(welcome.step == 3 && chosen == BothSources && !toggled,@"Nothing listens until you start it");
    TestDownload *download = TestDownload.new;
    [welcome download:download error:nil];
    NSCAssert(!welcome.primary.enabled && !welcome.progress.hidden && [welcome.later.title isEqual:@"Cancel download"],@"Wait for speech");
    letWelcomeRun(.5);
    snap(content,@"build/welcome-4.png");
    [welcome download:nil error:@"Offline"];
    NSCAssert([welcome.primary.title isEqual:@"Try again"] && [welcome.body.stringValue containsString:@"Offline"],@"Explain a failed download");
    for (NSString *pack in choice.speechPacks) fixturePack(pack);
    [welcome download:nil error:nil];
    NSCAssert([welcome.primary.title isEqual:@"Start captions"],@"Ready");
    [welcome next:nil];
    NSCAssert(toggled == 1,@"Start the real thing");
    [welcome live:NO starting:YES captions:0];
    NSCAssert(!welcome.primary.enabled,@"Wait for the permission prompts");
    [welcome live:YES starting:NO captions:0];
    NSCAssert([welcome.primary.title isEqual:@"Play a sentence"] && !welcome.heard,@"Offer something to hear");
    snap(content,@"build/welcome-4-listening.png");
    welcome.silent = YES;
    [welcome refresh];
    NSCAssert([welcome.later.title isEqual:@"Open System Settings"],@"Help when nothing arrives");
    [welcome live:YES starting:NO captions:1];
    NSCAssert(welcome.heard && [welcome.heading.stringValue isEqual:@"You’re all set"] && [welcome.primary.title isEqual:@"Done"],@"Success");
    letWelcomeRun(.4);
    snap(content,@"build/welcome-5.png");
    [welcome.window close];
    NSCAssert(closed == 1 && toggled == 2 && !welcome.stage.beat,@"Closing stops the try-out and every timer");
    [NSFileManager.defaultManager removeItemAtPath:root error:nil];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"SpokenCode"];
}
