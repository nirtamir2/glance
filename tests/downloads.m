// Included by overlay.m. Use a private cache and advance each request by hand
// so the transition between speech and translation is deterministic offline.
@interface TestDownload : LanguageDownload
@property(copy) void (^done)(NSString *);
@end
@implementation TestDownload
- (void)start:(NSArray *)packs completion:(void (^)(NSString *))completion { self.done = completion; }
- (void)cancel { self.done = nil; }
@end

@interface TestControls : Controls
@end
@implementation TestControls
- (LanguageDownload *)newDownload { return TestDownload.new; }
@end

static void fixturePack(NSString *pack) {
    NSString *directory = packFolder(pack);
    NSArray *files = [pack hasPrefix:@"asr."] ? @[@"speech.tzf"] :
        @[@"model.bin",@"config.json",@"shared_vocabulary.json",@"source.spm",@"target.spm"];
    [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *receipt = NSMutableDictionary.dictionary;
    for (NSString *file in files) {
        [@"x" writeToFile:[directory stringByAppendingPathComponent:file] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        receipt[file] = @{@"size":@1};
    }
    [receipt writeToFile:[directory stringByAppendingPathComponent:@"installed.plist"] atomically:YES];
    NSCAssert(packInstalled(pack),@"Fixture should pass the lightweight UI check");
}

static void testDownloads(void) {
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    setenv("GLANCE_MODEL_DIR",root.fileSystemRepresentation,1);
    NSCAssert([packFolder(@"en-he").stringByDeletingLastPathComponent isEqual:root],@"Only test in a temporary cache");
    NSDictionary *catalog = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"assets/languages.json"] options:0 error:nil];
    for (NSString *pair in catalog[@"models"])
        NSCAssert([catalog[@"translationBytes"][pair] unsignedLongLongValue] > 0,@"Missing download size for %@",pair);
    NSArray *pivot = requiredPacks(@[@"fa"],@"pt");
    NSCAssert(pivot.count == 3 && downloadBytes(pivot) == downloadBytes(@[speechPack(@"fa")]) +
        downloadBytes(@[@"mul-en"]) + downloadBytes(@[@"en-mul"]),@"Count both translation steps");
    LanguageChoice *choice = LanguageChoice.current;
    [choice chooseSource:@"en"];
    choice.target = @"he";
    choice.enabled = NO;
    controls = TestControls.new;
    popover = NSPopover.new;
    [controls showPage:controls];
    controls.idleNote = @"On device";
    controls.idleShortcut = @"⌥⌘G";
    [controls updateFooterForLive:NO count:0];
    [controls openLanguages:nil];
    LanguagesPage *languages = (LanguagesPage *)popover.contentViewController;
    NSCAssert([languages.done.title isEqual:@"Download · 33 MB"] && [languages.hint.stringValue hasPrefix:@"Add every"],@"One language");
    languages.list.pick(@"he");
    NSCAssert([choice.sources isEqual:(@[@"en",@"he"])] && [choice.source isEqual:@"auto"] && !controls.download,
              @"Choosing languages never downloads by itself");
    NSCAssert([languages.done.title isEqual:[@"Download · " stringByAppendingString:packSize(downloadBytes(@[speechPack(@"en"),speechPack(@"he")]))]],
              @"Show the total for every language");
    [languages back:nil];
    NSCAssert(popover.contentViewController == controls && !controls.download,@"Going back is free");
    NSCAssert([controls.languageRow.value isEqual:@"English, Hebrew"] && [controls.start.title hasPrefix:@"Download"],@"The menu knows what is missing");
    [choice changeSources:@[@"en"]];
    [controls applySelection];
    [controls openLanguages:nil];
    languages = (LanguagesPage *)popover.contentViewController;
    [languages finish:nil];
    NSCAssert([controls.downloading isEqual:choice.speechPacks] && !choice.enabled,@"Captions only");
    NSCAssert([controls.start.title isEqual:@"Cancel download"],@"Progress shows in the main action");
    ((TestDownload *)controls.download).done(@"Offline");
    NSCAssert([controls.start.title isEqual:@"Retry download"] && [controls.start.toolTip isEqual:@"Offline"],@"Recover offline");
    [controls transfer:nil];
    NSCAssert(controls.download,@"Retry speech");
    [controls transfer:nil];
    NSCAssert(!controls.download,@"Cancel speech");
    controls.targets.pick(@"he");
    NSCAssert([controls.downloading isEqual:choice.speechPacks] && !speechReady() && choice.enabled,@"Speech first");
    fixturePack(speechPack(@"en"));
    LanguageList *offline = spokenList(NSMakeRect(0,0,354,320));
    [offline reload];
    NSCAssert([offline.rows.firstObject.code isEqual:@"en"] &&
              [offline.rows[1].code isEqual:@"ru"] && [offline.rows[2].code isEqual:@"uk"] &&
              [offline.rows[1].detail isEqual:@"Ready"] && offline.rows.count == 94,
              @"Selected first, then all languages ready from the shared pack");
    ((TestDownload *)controls.download).done(nil);
    NSCAssert([controls.downloading isEqual:@[@"en-he"]] && speechReady() && !gc_translating(),@"Translation is independent");
    NSCAssert([controls.start.title isEqual:@"Start captions"] && !controls.transfer.hidden,@"Listen during the download");
    NSCAssert([controls.translationRow.value isEqual:@"Downloading…"],@"The row shows the download");
    [events removeAllObjects];
    [controls act:controls.start];
    NSCAssert([events.lastObject[0] integerValue] == Toggle && controls.download,@"Start leaves translation running");
    controls.editable = NO;
    controls.start.title = @"Stop captions";
    ((TestDownload *)controls.download).done(@"Offline");
    NSCAssert(speechReady() && !gc_translating() && [controls.transfer.title isEqual:@"Retry translation"],@"Translation can fail alone");
    NSCAssert([controls.translationRow.value isEqual:@"Download failed"],@"The row explains a failure");
    [controls transfer:nil];
    [controls transfer:nil];
    NSCAssert(!controls.download && [controls.start.title isEqual:@"Stop captions"],@"Cancelling keeps the session alive");
    [controls transfer:nil];
    fixturePack(@"en-he");
    ((TestDownload *)controls.download).done(nil);
    NSCAssert(gc_translating() && [events.lastObject[0] integerValue] == Translate,@"Turn on live translation when ready");
    NSCAssert(!downloadBytes(choice.packs),@"Installed files do not count toward download size");
    controls.editable = YES;
    [controls manageDownloads:nil];
    Downloads *page = (Downloads *)popover.contentViewController;
    NSCAssert(page.packs.count == 2 && [page.packs containsObject:@"en-he"],@"List installed packs once");
    MenuAction *remove = [page.scroll.documentView viewWithTag:100+[page.packs indexOfObject:@"en-he"]];
    [page remove:remove];
    NSCAssert(gc_translating(),@"Removal requires confirmation");
    [page remove:remove];
    snap(page.view,@"build/page-downloads.png");
    [page back:nil];
    NSCAssert([popover.contentViewController isKindOfClass:LanguagesPage.class],@"Downloads belong to languages");
    [(LanguagesPage *)popover.contentViewController back:nil];
    NSCAssert(!choice.enabled && speechReady() && !packInstalled(@"en-he"),@"Removing translation preserves speech");
    NSCAssert(NSEqualSizes(popover.contentSize,controls.menuSize),@"Back restores the full menu");
    NSCAssert(!removePack(@"../unknown",nil),@"Only known installed packs can be removed");
    // A Hebrew caption and an English reply can run at the same time.
    [choice chooseSources:@[@"en",@"he"]];
    choice.target = @"he";
    choice.enabled = YES;
    fixturePack(speechPack(@"he"));
    fixturePack(@"en-he");
    setDictationTarget(nil,@"en");
    [controls openShortcuts:nil];
    [(SettingsPage *)popover.contentViewController configureDictation:nil];
    DictationPage *outgoing = (DictationPage *)popover.contentViewController;
    NSCAssert([outgoing.target isEqual:@"en"] && !outgoing.transfer.hidden,@"Independent output needs a pack");
    [outgoing transfer:nil];
    NSCAssert(controls.downloadingDictation && [controls.downloading containsObject:@"mul-en"],@"Download reverse direction");
    ((TestDownload *)controls.download).done(@"Offline");
    NSCAssert([outgoing.transfer.title hasPrefix:@"Retry"] && choice.translationReady,@"Outgoing failure leaves captions ready");
    [outgoing transfer:nil];
    fixturePack(@"mul-en");
    ((TestDownload *)controls.download).done(nil);
    NSCAssert(outgoing.transfer.hidden && !outgoing.status.hidden && choice.translationReady,@"Both directions ready");
    outgoing.shortcuts.state = NSControlStateValueOff;
    [outgoing toggleKeys:outgoing.shortcuts];
    NSCAssert([controls.shortcutRow.value isEqual:@"⌃⌥T"],@"One switch releases all dictation keys");
    outgoing.shortcuts.state = NSControlStateValueOn;
    [outgoing toggleKeys:outgoing.shortcuts];

    NSString *app = @"test.chat";
    outgoing.appNames = @{app: @"Messages"};
    [outgoing.apps addItemWithTitle:@"Messages"];
    outgoing.apps.lastItem.representedObject = app;
    [outgoing.apps selectItem:outgoing.apps.lastItem];
    [outgoing changeApp:outgoing.apps];
    outgoing.languages.pick(@"he");
    NSCAssert([dictationTarget(app) isEqual:@"he"] && [dictationTarget(@"test.other") isEqual:@"en"],@"App override");
    snap(outgoing.view,@"build/page-dictation.png");
    [outgoing clearRule:nil];
    NSCAssert([dictationTarget(app) isEqual:@"en"] && outgoing.resetRule.hidden,@"Removing a rule restores the default");
    [outgoing back:nil];
    [(SettingsPage *)popover.contentViewController back:nil];
    setReadTranslations(YES);
    live = YES;
    readTranslation(@"Sample",@"en");
    NSCAssert(!readerVoice,@"Never speak over live captions");
    setReadTranslations(NO);
    for (NSUInteger layout=0; layout<4; layout++) {
        render(@"Good morning.",@"בוקר טוב.",NO,layout,YES);
        handleQuickKey(FirstQuickKey+DictateTranslated,YES,30);
        NSCAssert(dictating && [utterance.target isEqual:@"en"] && [choice.target isEqual:@"he"],@"Independent live targets");
        micReady();
        micUpdate(NO,1,@"שלום");
        finishTranslation(@"Hello");
        NSCAssert([translatedPreview.stringValue isEqual:@"Hello"] && [translation.stringValue isEqual:@"בוקר טוב."],
                  @"Preview never replaces the caption");
        NSCAssert(!NSIntersectsRect(quickPanel.frame,onScreen(surface.canvas)),@"Separate placement %lu",layout);
        handleQuickKey(CancelKey,YES,31);
        handleQuickKey(FirstQuickKey+DictateTranslated,NO,32);
        NSCAssert(!dictating && live && !history.count,@"Cancelling dictation preserves live captions");
    }
    live = NO;
    gc_hide();
    [NSFileManager.defaultManager removeItemAtPath:root error:nil];
}
