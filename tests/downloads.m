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
    NSArray *pivot = requiredPacks(@"fa",@"pt");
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
    [controls setupLanguages:YES];
    LanguageSetup *setup = (LanguageSetup *)popover.contentViewController;
    NSCAssert(!setup.translate.state && !setup.targets.enabled && [setup.download.title containsString:@"33 MB"],@"Speech only");
    setup.translate.state = YES;
    [setup change:setup.translate];
    NSCAssert([setup.download.title containsString:@"117 MB"] && !choice.enabled && !controls.download,@"Draft does not fetch or save");
    snap(setup.view,@"build/setup-language.png");
    [setup skip:nil];
    NSCAssert(!choice.enabled && !controls.download,@"Skipping is free");
    [controls setupLanguages:YES];
    setup = (LanguageSetup *)popover.contentViewController;
    [setup confirm:nil];
    NSCAssert([controls.downloading isEqual:choice.speechPacks] && !choice.enabled,@"Captions only");
    AudioSetup *audio = (AudioSetup *)popover.contentViewController;
    NSCAssert([audio isKindOfClass:AudioSetup.class] && [audio.primary.title isEqual:@"Cancel download"],@"Guided download");
    ((TestDownload *)controls.download).done(@"Offline");
    NSCAssert([audio.primary.title isEqual:@"Retry download"] && [audio.progress.toolTip isEqual:@"Offline"],@"Recover offline");
    [audio.primary performClick:nil];
    NSCAssert(controls.download,@"Retry speech");
    [audio.primary performClick:nil];
    NSCAssert(!controls.download,@"Cancel speech");
    [audio later:nil];
    NSCAssert(popover.contentViewController == controls,@"Can leave without starting capture");
    [controls setupLanguages:YES];
    setup = (LanguageSetup *)popover.contentViewController;
    setup.translate.state = YES;
    [setup change:setup.translate];
    [setup confirm:nil];
    NSCAssert([controls.downloading isEqual:choice.speechPacks] && !speechReady(),@"Speech first");
    fixturePack(speechPack(@"en"));
    ((TestDownload *)controls.download).done(nil);
    NSCAssert([controls.downloading isEqual:@[@"en-he"]] && speechReady() && !gc_translating(),@"Translation is independent");
    NSCAssert([controls.start.title isEqual:@"Start captions"] && !controls.transfer.hidden,@"Listen during the download");
    audio = (AudioSetup *)popover.contentViewController;
    NSCAssert([audio.primary.title isEqual:@"Start captions"] && [events.lastObject[0] integerValue]!=Toggle,@"Wait for permission gesture");
    snap(audio.view,@"build/setup-audio.png");
    [audio.primary performClick:nil];
    NSCAssert(popover.contentViewController == controls,@"Return to main controls");
    NSCAssert([events.lastObject[0] integerValue] == Toggle && controls.download,@"Start leaves translation running");
    controls.languages.enabled = NO;
    controls.start.title = @"Stop captions";
    ((TestDownload *)controls.download).done(@"Offline");
    NSCAssert(speechReady() && !gc_translating() && [controls.transfer.title isEqual:@"Retry translation"],@"Translation can fail alone");
    [controls transfer:nil];
    [controls transfer:nil];
    NSCAssert(!controls.download && [controls.start.title isEqual:@"Stop captions"],@"Cancelling keeps the session alive");
    [controls transfer:nil];
    fixturePack(@"en-he");
    ((TestDownload *)controls.download).done(nil);
    NSCAssert(gc_translating() && [events.lastObject[0] integerValue] == Translate,@"Turn on live translation when ready");
    NSCAssert(!downloadBytes(choice.packs),@"Installed files do not count toward download size");
    controls.languages.enabled = YES;
    [controls manageDownloads:nil];
    Downloads *page = (Downloads *)popover.contentViewController;
    NSCAssert(page.packs.count == 2 && [page.packs containsObject:@"en-he"],@"List installed packs once");
    MenuAction *remove = [page.scroll.documentView viewWithTag:100+[page.packs indexOfObject:@"en-he"]];
    [page remove:remove];
    NSCAssert(gc_translating(),@"Removal requires confirmation");
    [page remove:remove];
    [page back:nil];
    NSCAssert(!choice.enabled && speechReady() && !packInstalled(@"en-he"),@"Removing translation preserves speech");
    NSCAssert(NSEqualSizes(popover.contentSize,controls.menuSize),@"Back restores the full menu");
    NSCAssert(!removePack(@"../unknown",nil),@"Only known installed packs can be removed");
    [NSFileManager.defaultManager removeItemAtPath:root error:nil];
}
