// Write real files in a temporary folder, without captions or a window.
#import "Saving.m"

static NSUInteger refreshes;
void refreshSaving(void) { refreshes++; }

static NSString *root;
static uint64_t now(void) { return uptime()*1000; }

static uint64_t side;
static void row(uint64_t index, uint64_t seen, NSString *text, NSString *translation, BOOL waiting) {
    NSData *a = [text dataUsingEncoding:NSUTF8StringEncoding], *b = [translation dataUsingEncoding:NSUTF8StringEncoding];
    gc_save_row(index,side,seen,waiting,a.bytes,a.length,b.bytes,b.length);
}
static NSArray<NSString *> *names(void) {
    return [[NSFileManager.defaultManager contentsOfDirectoryAtPath:savingFolder().path error:nil] sortedArrayUsingSelector:@selector(compare:)];
}
static NSString *contents(NSURL *url) { return [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil]; }
static NSUInteger count(NSString *text, NSString *part) { return [text componentsSeparatedByString:part].count-1; }
static void folder(NSString *name) {
    NSCAssert(setSavingFolder([NSURL fileURLWithPath:[root stringByAppendingPathComponent:name] isDirectory:YES]),@"%@",problem);
}

static void testFormat(void) {
    folder(@"Format");
    gc_save_begin(BothSources);
    NSCAssert(!names().count,@"A session without speech leaves no file behind");
    uint64_t at = now();
    row(0,at,@"Could we move the meeting?",@"",YES);
    row(1,at+10,@"כן, אפשר.",@"",NO);
    NSCAssert(!names().count && savingPending(),@"Later lines wait so the order never changes");
    row(0,at,@"Could we move the meeting?",@"נוכל להזיז את הפגישה?",NO);
    NSString *text = contents(savedFile());
    NSCAssert(names().count == 1 && !savingPending(),@"One file");
    NSCAssert([text containsString:@"System + mic · English → Hebrew\n\n**"],@"%@",text);
    NSCAssert([text containsString:@"** Could we move the meeting?  \nנוכל להזיז את הפגישה?\n\n"],@"%@",text);
    NSCAssert([text hasSuffix:@"כן, אפשר.\n\n"],@"%@",text);
    NSCAssert([names()[0] isEqual:[stamp(lastDate,@"yyyy-MM-dd HH.mm") stringByAppendingString:@".md"]],@"%@",names());
    struct stat info;
    NSCAssert(!stat(savedFile().fileSystemRepresentation,&info) && (info.st_mode & 0777) == 0600,@"Private to this user");
    row(0,at,@"Could we move the meeting?",@"Replay",NO);
    NSCAssert([contents(savedFile()) isEqual:text],@"Lines are saved once");
    row(2,at+61000,@"A minute later.",@"",NO);
    NSCAssert(count(contents(savedFile()),@"**") == 4,@"Show the time again when the minute changes");
}

static void testSplits(void) {
    folder(@"Splits");
    gc_save_begin(SystemSound);
    uint64_t at = now();
    row(0,at,@"First meeting.",@"",NO);
    row(1,at+9*60000,@"Still the first.",@"",NO);
    NSURL *first = savedFile();
    row(2,at+20*60000,@"Second meeting.",@"",NO);
    NSCAssert(names().count == 2 && count(contents(first),@"meeting.") == 1,@"A long silence starts a new file");
    gc_save_begin(SystemSound);
    row(0,at,@"Same minute, new session.",@"",NO);
    NSCAssert(names().count == 3 && [savedFile().lastPathComponent hasSuffix:@" (2).md"],@"%@",names());
    NSCAssert(![contents(first) containsString:@"new session"],@"An earlier transcript is never reused");
}

static void testEdits(void) {
    folder(@"Edits");
    gc_save_begin(Microphone);
    row(0,now(),@"One.",@"",NO);
    NSString *edited = [contents(savedFile()) stringByAppendingString:@"My note\n\n"];
    // Editors usually replace the file instead of writing in place.
    [edited writeToURL:savedFile() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    row(1,now(),@"Two.",@"",NO);
    NSCAssert([contents(savedFile()) isEqual:[edited stringByAppendingString:@"Two.\n\n"]] ||
              [contents(savedFile()) hasPrefix:edited],@"Notes survive");
    [NSFileManager.defaultManager removeItemAtURL:savedFile() error:nil];
    row(2,now(),@"Three.",@"",NO);
    NSString *text = contents(savedFile());
    NSCAssert([text hasPrefix:@"# "] && [text hasSuffix:@"Three.\n\n"] && ![text containsString:@"One."],@"Carry on after a deletion");
}

static void testSwitch(void) {
    setSaving(NO);
    folder(@"Switch");
    gc_save_begin(SystemSound);
    NSArray *lines = @[@"Zero.",@"One.",@"Two.",@"Three."];
    row(0,now(),lines[0],@"",NO);
    NSCAssert(!names().count,@"Nothing is written while off");
    NSCAssert(setSaving(YES),@"%@",problem);
    row(1,now(),lines[1],@"",NO);
    NSCAssert(!names().count,@"Wait for the replay to keep the first line first");
    for (NSUInteger i = 0; i < 2; i++) row(i,now(),lines[i],@"",NO);
    setSaving(NO);
    row(2,now(),lines[2],@"",NO);
    setSaving(YES);
    for (NSUInteger i = 0; i < 4; i++) row(i,now(),lines[i],@"",NO);
    NSString *text = contents(savedFile());
    NSCAssert(names().count == 1 && ![text containsString:@"Two."],@"What was said while off stays out");
    for (NSString *line in @[@"Zero.",@"One.",@"Three."]) NSCAssert(count(text,line) == 1,@"%@ in %@",line,text);
}

static void testLateTranslation(void) {
    folder(@"Late");
    patience = .2;
    gc_save_begin(SystemSound);
    row(0,now(),@"No reply.",@"",YES);
    refreshes = 0;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.5]];
    NSCAssert([contents(savedFile()) hasSuffix:@"No reply.\n\n"] && !savingPending() && refreshes,@"Save it without the translation");
    patience = 20;
    row(1,now(),@"Quitting.",@"",YES);
    finishSaving();
    NSCAssert([contents(savedFile()) hasSuffix:@"Quitting.\n\n"],@"Quitting keeps every completed line");
}

static void testSpeakers(void) {
    folder(@"Speakers");
    gc_save_begin(BothSources);
    uint64_t at = now();
    side = 1;
    row(0,at,@"Can you finish by Thursday?",@"אפשר לסיים עד יום חמישי?",NO);
    row(1,at+61000,@"We need it for the launch.",@"",NO);
    side = 2;
    row(2,at+61500,@"כן.",@"",NO);
    row(3,at+61600,@"אשלח בערב.",@"",NO);
    side = 1;
    row(4,at+62000,@"Great.",@"",YES);
    row(4,at+62000,@"Great.",@"מעולה.",NO);
    NSString *text = contents(savedFile()), *later = stamp(lastDate,@"HH:mm");
    NSCAssert([text containsString:@"**\n\nCan you finish by Thursday?  \nאפשר"] && count(text,@"**Them · ") == 2,@"%@",text);
    NSString *minute = [NSString stringWithFormat:@"**%@** We need it",later], *mine = [NSString stringWithFormat:@"**Me · %@**\n\nכן.\n\nאשלח בערב.\n\n**Them",later];
    NSCAssert([text containsString:minute] && [text containsString:mine],@"Name each turn once %@",text);
    // A long silence starts another file, which names its first speaker.
    row(5,at+20*60000,@"Hello again.",@"",NO);
    NSCAssert(names().count == 2 && count(contents(savedFile()),@"**Them · ") == 1,@"%@",contents(savedFile()));
    gc_save_begin(SystemSound);
    side = 0;
    row(0,now(),@"A video.",@"",NO);
    NSCAssert(!count(contents(savedFile()),@"Them"),@"One input has no labels");
}

static void testFailure(void) {
    folder(@"Failure");
    gc_save_begin(SystemSound);
    row(0,now(),@"Before.",@"",NO);
    NSURL *blocked = savedFile();
    NSCAssert(!chflags(blocked.fileSystemRepresentation,UF_IMMUTABLE),@"Lock the file");
    row(1,now(),@"During.",@"",NO);
    NSCAssert(savingProblem().length && savingPending(),@"Keep the line and report the problem");
    NSURL *bad = [NSURL fileURLWithPath:@"/dev/null/Glance"];
    NSString *reason = savingProblem();
    NSCAssert(!setSavingFolder(bad) && [savingFolder().lastPathComponent isEqual:@"Failure"] && [savingProblem() isEqual:reason],
              @"Keep the current folder when the new one is unusable");
    NSCAssert(!chflags(blocked.fileSystemRepresentation,0),@"Unlock");
    row(2,now(),@"After.",@"",NO);
    NSString *text = contents(blocked);
    NSCAssert(!savingProblem() && count(text,@"During.") == 1 && [text hasSuffix:@"After.\n\n"],@"Recover in order");
    setSaving(NO);
    [NSUserDefaults.standardUserDefaults setObject:bad.path forKey:FolderKey];
    NSCAssert(!setSaving(YES) && !savingEnabled() && !savingProblem(),@"Stay off when the folder cannot be used");
    [NSUserDefaults.standardUserDefaults removeObjectForKey:FolderKey];
}

int main(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        for (NSString *key in @[EnabledKey,FolderKey]) [defaults removeObjectForKey:key];
        NSCAssert(!savingEnabled() && [savingFolder().path hasSuffix:@"/Documents/Glance"],@"Off by default");
        root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        LanguageChoice *choice = LanguageChoice.current;
        [choice chooseSource:@"en"];
        choice.target = @"he";
        choice.enabled = YES;
        folder(@"Start");
        NSCAssert(setSaving(YES),@"%@",problem);
        testFormat();
        testSplits();
        testEdits();
        testSwitch();
        testLateTranslation();
        testSpeakers();
        testFailure();
        for (NSString *key in @[EnabledKey,FolderKey]) [defaults removeObjectForKey:key];
        [NSFileManager.defaultManager removeItemAtPath:root error:nil];
        puts("Transcript files passed: format, splits, edits, switching, late translations, speakers, failures and recovery.");
    }
}
