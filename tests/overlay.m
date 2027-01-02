#import "LanguageDecision.h"
#import "ReplyModel.m"
#import "ReplyCatalog.m"
#import "CopilotSettings.m"
#import "ReplyLine.m"
#import "Surface.m"
#import "CaptionWords.h"
#import "CaptionStream.m"
#import "CaptionFlow.m"
#import "PanelMotion.m"
#import "Transcript.m"
#import "Notch.m"
#import "Phrases.m"
#import "Host.m"
#import "Controls.m"
#import "Vocabulary.m"
#import "LanguagePages.m"
#import "SettingsPage.m"
#import "DictationText.m"
#import "QuickActions.m"
#import "History.m"
#import "Welcome.m"
#import "Saving.h"
void gc_stop(void) {}
static float testSignal;
static BOOL testSilence;
float captionLevel(void) { return testSignal; }
float dictationLevel(void) { return testSignal; }
BOOL dictationSilent(void) { return testSilence; }
NSDictionary *microphoneNames(void) {
    return @{@"mic1":@"Studio Mic",@"mic2":@"Studio Mic",@"internal":@"MacBook Pro Microphone"};
}
int smokeTest(NSString *path,NSUInteger n){return 1;}
static CGFloat opacityAt(NSTextField *field, NSString *word) {
    NSRange range = [field.stringValue rangeOfString:word];
    NSCAssert(range.location != NSNotFound,@"Missing word %@",word);
    NSColor *color = [field.attributedStringValue attribute:NSForegroundColorAttributeName
                                                   atIndex:range.location effectiveRange:nil];
    return (color ?: field.textColor).alphaComponent;
}

static void testStreaming(void) {
    BOOL reduced = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    LanguageChoice *choice = LanguageChoice.current;
    [choice chooseSource:@"en"];
    choice.target = @"he";
    gc_preview(0,0,true,true);
    if (!reduced) {
        NSCAssert([original.stringValue isEqual:@"Could we move"],@"First preview phrase");
        [previewStep fire];
        NSCAssert([original.stringValue isEqual:@"Could we move the meeting"],@"Second preview phrase");
        [previewStep fire];
        [previewStep fire];
        NSCAssert(!previewStep,@"No lingering preview timer");
    }
    NSCAssert([translation.stringValue containsString:@"חמישי"],@"Preview translation");
    [choice chooseSource:@"he"];
    choice.target = @"en";
    gc_preview(0,1,false,true);
    NSCAssert(original.alignment == NSTextAlignmentRight && !translation.stringValue.length,@"RTL preview");
    gc_hide();
    NSCAssert(!previewStep && !timeout,@"No pending preview after hide");

    render(@"Wait",@"",YES,0,YES);
    render(@"Wait",@"רגע",YES,0,YES);
    render(@"Wait for us",@"רגע",YES,0,YES);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.28]];
    NSCAssert(opacityAt(original,@"Wait") == 1 && opacityAt(translation,@"רגע") == 1,
              @"Overlapping updates settle to full contrast");
    gc_hide();
    render(@"We need 5 more chairs",@"",YES,0,YES);
    NSCAssert([original.stringValue isEqual:@"We need 5 more chairs"],@"All words available immediately");
    if (!reduced) {
        NSCAssert(opacityAt(original,@"We") >= .77 && opacityAt(original,@"We") < .88,@"New word visible");
        [speechStream paintAt:CACurrentMediaTime()+.035];
        NSCAssert(opacityAt(original,@"We") > opacityAt(original,@"chairs"),@"Short stagger");
    }
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.28]];
    NSCAssert(opacityAt(original,@"chairs") == 1,@"Words settled");
    NSRect before = original.frame;
    render(@"We need 50 more chairs.",@"צריך עוד 50 כיסאות",YES,0,YES);
    NSCAssert(opacityAt(original,@"need") == 1 && opacityAt(original,@"chairs") == 1,@"Stable prefix and suffix");
    NSCAssert(opacityAt(original,@"50") == 1,@"Corrected number never blinks");
    NSCAssert(opacityAt(translation,@"צריך") == opacityAt(translation,@"כיסאות"),@"Translation arrives together");
    NSCAssert(NSEqualRects(before,original.frame),@"Translation leaves the English baseline fixed");
    render(@"We need 50 more chairs.",@"צריך עוד 50 כסאות",YES,0,YES);
    NSCAssert(opacityAt(original,@"We") == 1,@"Translation does not restart English");
    render(@"We need another plan",@"",YES,0,YES);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.28]];
    NSCAssert(!translation.stringValue.length && [original.stringValue isEqual:@"We need another plan"],
              @"Older frames never restore a stale caption");
    render(@"שלחנו היום הודעה",@"",YES,0,NO);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.28]];
    render(@"שלחנו אתמול הודעה",@"",YES,0,NO);
    NSCAssert(original.alignment == NSTextAlignmentRight && opacityAt(original,@"הודעה") == 1,@"Hebrew suffix");
    NSCAssert(opacityAt(original,@"אתמול") == 1,@"Hebrew corrections never blink");
    gc_hide();
}

static void settleNotch(void);
static void snap(NSView *view,NSString *file){
    if (view == surface) settleNotch();
    [view displayIfNeeded];
    [CATransaction flush];
    NSBitmapImageRep *rep=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES];
}
static void settleMotion(void) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.32]];
}

#define UTF8(s) (const uint8_t *)s.UTF8String, [s lengthOfBytesUsingEncoding:NSUTF8StringEncoding]
#import "notch-motion.m"
#import "replies.m"
#import "placement.m"
#import "quick-actions.m"

static void testWordIntervals(void) {
    NSCAssert([captionPhrases(@"明天去北京。下午三点见！") isEqual:@"明天去北京。\n下午三点见！"],@"Preserve Chinese spacing");
    double end = 0;
    NSDictionary *one = @{@"text":@"Wait", @"start":@0.1, @"end":@0.4};
    NSDictionary *two = @{@"text":@"wait", @"start":@0.5, @"end":@0.8};
    NSDictionary *draft = @{@"open":@[one], @"tail":@[one,two]};
    NSCAssert([captionWords(draft,NO,&end,nil) isEqual:@"Wait wait"] && !end, @"Overlapping draft ranges appear once");
    NSDictionary *commit = @{@"words":@[one]};
    NSCAssert([captionWords(commit,YES,&end,nil) isEqual:@"Wait"],@"First commit");
    NSCAssert(!captionWords(commit,YES,&end,nil).length,@"Replayed commit");
    NSCAssert([captionWords(draft,NO,&end,nil) isEqual:@"wait"],@"The next spoken repetition survives");
    NSCAssert([captionWords(@{@"words":@[two]},YES,&end,nil) isEqual:@"wait"],@"Repeated speech is saved twice");
}

static void testPhrases(void) {
    NSString *launch = @"We originally planned to launch on Monday, but the client asked us to postpone it until Thursday.";
    NSCAssert([captionPhrases(launch) isEqual:@"We originally planned to launch on Monday,\nbut the client asked us to postpone it until Thursday."],@"Break at the clause");
    NSCAssert([captionPhrases(@"Dr. Jones agreed. We waited.") isEqual:@"Dr. Jones agreed.\nWe waited."],@"Abbreviation");
    NSCAssert([captionPhrases(@"תכננו להשיק ביום שני, אבל הלקוח ביקש לדחות.") isEqual:@"תכננו להשיק ביום שני,\nאבל הלקוח ביקש לדחות."],@"Hebrew clause");
    double end = 0;
    NSDictionary *breath = @{@"words":@[@{@"text":@"We can wait",@"start":@0.0,@"end":@1.0},
                                        @{@"text":@"just a minute",@"start":@1.5,@"end":@2.0}]};
    NSCAssert([captionPhrases(captionWords(breath,YES,&end,nil)) isEqual:@"We can wait\njust a minute"],@"Speech gap");
    NSCAssert([captionPhrases(@"The first draft was\u2028rough.") isEqual:@"The first draft was rough."],
              @"A pause before the final word keeps the sentence together");
    NSCAssert([captionPhrases(@"The first draft was\u2028rough") isEqual:@"The first draft was rough"],
              @"The draft keeps its context before the recognizer adds punctuation");
    NSCAssert([captionPhrases(@"Can you hear me?\u2028Yes.") isEqual:@"Can you hear me?\nYes."],
              @"A separate short answer remains a new sentence");
    NSString *run = [@"this is very very important " stringByPaddingToLength:523 withString:@"very very important " startingAtIndex:0];
    NSString *parts = captionPhrases(run);
    NSCAssert([parts containsString:@"\n"] && [[parts stringByReplacingOccurrencesOfString:@"\n" withString:@" "]
        isEqual:[run stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]],@"Every spoken token exactly once");
    for (NSString *part in [parts componentsSeparatedByString:@"\n"]) {
        NSCAssert([part componentsSeparatedByString:@" "].count <= 15,@"Bound uninterrupted speech");
    }
}

// Without headphones your side also hears the call. Leave those words out.
static void testEchoWords(void) {
    NSDictionary *(^word)(NSString *,double,double) = ^(NSString *text, double start, double stop) {
        return @{@"text":text,@"start":@(start),@"end":@(stop)};
    };
    BOOL (^until)(double,double) = ^BOOL(double start, double stop) { return start < 2; };
    double end = 0;
    NSDictionary *mixed = @{@"words":@[word(@"What",.1,.3),word(@"time?",.3,.6),word(@"Let",2.1,2.3),word(@"me",2.3,2.4),word(@"check.",2.4,2.8)]};
    NSCAssert([captionWords(mixed,YES,&end,until) isEqual:@"Let me check."] && end == 2.8,@"Keep only your words");
    end = 0;
    NSDictionary *echo = @{@"words":@[word(@"See",.1,.3),word(@"you",.3,.5),word(@"soon.",.5,.9)]};
    NSCAssert(!captionWords(echo,YES,&end,until).length && end == .9,@"A pure echo leaves no line and isn't read again");
    end = 0;
    BOOL (^missed)(double,double) = ^BOOL(double start, double stop) { return start != .3; };
    NSCAssert(!captionWords(echo,YES,&end,missed).length,@"One missed word inside an echo isn't yours");
    end = 0;
    NSDictionary *answer = @{@"words":@[word(@"Ready?",.1,.5),word(@"Yes.",1,1.3),word(@"Great.",1.8,2.1)]};
    BOOL (^theirs)(double,double) = ^BOOL(double start, double stop) { return start != 1; };
    NSCAssert([captionWords(answer,YES,&end,theirs) isEqual:@"Yes."],@"A short answer after a pause is yours");
    end = 0;
    BOOL (^slip)(double,double) = ^BOOL(double start, double stop) { return start == .3; };
    NSCAssert([captionWords(echo,YES,&end,slip) isEqual:@"See soon."],@"Drop only what matches the call");
}

static void testScroll(void) {
    CaptionScroll *g = CaptionScroll.new;
    NSCAssert(![g stepX:0 y:4 precise:YES phase:NSEventPhaseBegan momentum:0 at:1],@"Ignore jitter");
    NSCAssert([g stepX:0 y:6 precise:YES phase:NSEventPhaseChanged momentum:0 at:1.01] == -1,@"Back");
    NSCAssert(![g stepX:0 y:90 precise:YES phase:NSEventPhaseChanged momentum:0 at:1.3],@"Only one step");
    NSCAssert(![g stepX:0 y:3 precise:YES phase:NSEventPhaseEnded momentum:0 at:1.4],@"End");
    NSCAssert(![g stepX:0 y:34 precise:YES phase:0 momentum:NSEventPhaseBegan at:1.5],@"Ignore momentum");
    NSCAssert([g stepX:0 y:-25 precise:YES phase:NSEventPhaseBegan momentum:0 at:2] == 1,@"Forward");
    NSCAssert(![g stepX:0 y:10 precise:YES phase:NSEventPhaseCancelled momentum:0 at:2.1],@"Cancel");
    NSCAssert(![g stepX:48 y:15 precise:YES phase:NSEventPhaseBegan momentum:0 at:3],@"Horizontal");
    NSCAssert([g stepX:0 y:19 precise:YES phase:0 momentum:0 at:4] == -1,@"Precision mouse");
    NSCAssert(![g stepX:0 y:19 precise:YES phase:0 momentum:0 at:4.1],@"One per burst");
    NSCAssert([g stepX:0 y:-19 precise:YES phase:0 momentum:0 at:4.4] == 1,@"New burst");
    NSCAssert([g stepX:0 y:1 precise:NO phase:0 momentum:0 at:5] == -1,@"Wheel");
    NSCAssert([g stepX:0 y:-1 precise:NO phase:0 momentum:0 at:5.01] == 1,@"Next wheel tick");
}

static void sendTick(int delta) {
    CGEventRef cg = CGEventCreateScrollWheelEvent(NULL,kCGScrollEventUnitLine,1,delta);
    [panel sendEvent:[NSEvent eventWithCGEvent:cg]];
    CFRelease(cg);
}

static void testReviewExit(void) {
    [events removeAllObjects];
    reviewState = CanPause|Paused|ScrollReview;
    checkReviewExit(YES,1000);
    checkReviewExit(NO,1100);
    checkReviewExit(NO,3099);
    NSCAssert(!events.count && leftNotchAt==1100,@"Stay paused for two full seconds");
    checkReviewExit(YES,3100);
    checkReviewExit(YES,8000);
    NSCAssert(!leftNotchAt && !events.count,@"Hovering cancels the pending return");
    checkReviewExit(NO,9000);
    checkReviewExit(NO,10999);
    NSCAssert(!events.count,@"A second departure starts a fresh countdown");
    checkReviewExit(NO,11000);
    NSCAssert(events.count==1 && [events[0][0] integerValue]==ReviewExpired &&
              [events[0][1] integerValue]==9000,@"Return uses the latest departure");
    [events removeAllObjects];
    checkReviewExit(NO,15000);
    reviewState = CanPause|Paused;
    checkReviewExit(NO,17000);
    NSCAssert(!events.count && !leftNotchAt,@"Manual pause stays paused");
    reviewState = CanPause|CanRewind;
}

static void testFastSpeech(void) {
    testPhrases();
    testEchoWords();
    testScroll();
    gc_show(UTF8(@"Budget of 5"),UTF8(@"תקציב של 5"),0,true,0,gc_now(),false,0,0);
    gc_show(UTF8(@"Budget of 5."),UTF8(@""),0,true,0,gc_now(),false,0,0);
    NSCAssert([translation.stringValue containsString:@"5"],@"Punctuation alone must not blink the translation");
    gc_show(UTF8(@"Budget of 50."),UTF8(@""),0,true,0,gc_now(),false,0,0);
    NSCAssert(!translation.stringValue.length,@"A changed number cannot leave stale Hebrew");
    gc_show(UTF8(@"Budget of 50."),UTF8(@"תקציב של 50"),0,true,0,gc_now(),false,0,0);
    gc_show(UTF8(@"Budget of 60."),UTF8(@""),0,true,0,gc_now(),false,500,0);
    NSCAssert(advance.valid && [original.stringValue isEqual:@"Budget of 50."] &&
              [translation.stringValue isEqual:@"תקציב של 50"],@"Keep the pair intact during correction");
    CFTimeInterval due = correctionDeadline;
    gc_show(UTF8(@"Budget of 60."),UTF8(@""),0,true,0,gc_now(),false,480,0);
    NSCAssert(due && due == correctionDeadline,@"Repeated drafts cannot extend a correction");
    gc_show(UTF8(@"Budget of 60."),UTF8(@"תקציב של 60"),0,true,0,gc_now(),false,0,0);
    NSCAssert(!advance && !correctionDeadline && [original.stringValue isEqual:@"Budget of 60."] &&
              [translation.stringValue isEqual:@"תקציב של 60"],@"Swap the corrected pair together");
    gc_show(UTF8(@"Hello."),UTF8(@"שלום."),0,true,1,gc_now(),false,0,0);
    gc_show(UTF8(@"Hello."),UTF8(@""),0,true,2,gc_now(),false,0,0);
    NSCAssert(!translation.stringValue.length,@"New phrases never inherit a translation");
    gc_hide();
    NSString *a = @"We originally planned to launch on Monday,";
    NSString *he = @"במקור תכננו להשיק ביום שני,";
    NSString *b = @"but the client asked us to postpone it until Thursday.";
    uint64_t stamp = gc_now() - 6500;
    [events removeAllObjects];
    reviewState = CanPause|CanRewind;
    for (NSUInteger layout = 0; layout < 4; layout++) {
        gc_show(UTF8(a),UTF8(@""),layout,true,0,stamp,false,300,0);
        NSRect frame = panel.frame, first = original.superview.frame, second = translation.superview.frame;
        NSCAssert(advance.valid && !timeout,@"No silence timeout while another phrase is queued");
        [advance fire];
        NSCAssert([events.lastObject[0] integerValue] == AdvancePhrase,@"One-shot timer advances");
        [events removeAllObjects];
        gc_show(UTF8(a),UTF8(he),layout,true,0,stamp,false,500,0);
        NSCAssert(NSEqualRects(panel.frame,frame) && NSEqualRects(original.superview.frame,first),@"No translation reflow");
        gc_show(UTF8(b),UTF8(@""),layout,true,1,stamp+3500,false,0,0);
        NSCAssert(![body.layer animationForKey:@"phrase"] && opacityAt(original,@"but") == 1,
                  @"A live phrase replaces the old pair at full contrast without overlap");
        NSCAssert(!advance && [original.stringValue isEqual:b] && !translation.stringValue.length,@"A fresh pair");
        NSCAssert(NSEqualRects(panel.frame,frame) && NSEqualRects(translation.superview.frame,second),@"Stable lanes");
        revealMenuAt(NSMakePoint(NSMidX(frame),NSMidY(frame)),0);
        NSCAssert(panel.scrollEnabled == (layout == 0) && panel.ignoresMouseEvents == (layout==1 || layout==2),@"Only the notch takes scroll");
        if (!layout) {
            NSPoint center = NSMakePoint(NSMidX(frame),NSMidY(frame));
            revealMenuAt(center,0);
            NSCAssert(surface.showHint && !surface.revealMenu && liveButton.hidden,@"Hint on hover");
            sendTick(1);
            NSCAssert(events.count==1 && [events[0][0] integerValue]==PreviousCaption && [events[0][1] integerValue]==1,@"Previous phrase");
            [events removeAllObjects];
            revealMenuAt(center,NSEventModifierFlagOption);
            NSCAssert(panel.ignoresMouseEvents && !surface.showHint,@"Option passes through");
            revealMenuAt(center,0);
            NSCAssert(!panel.ignoresMouseEvents,@"Notch restored");
        }
        gc_show(UTF8(a),UTF8(he),layout,true,0,stamp,true,0,0);
        NSCAssert(!advance && !timeout && ![body.layer animationForKey:@"phrase"],@"Manual review holds still");
        NSCAssert(NSEqualRects(panel.frame,frame) && [original.stringValue isEqual:a] && [translation.stringValue isEqual:he],@"Review both lanes in place");
        if (!layout) {
            NSCAssert(!liveButton.hidden && surface.reviewing && surface.secondsBehind>=6,@"Time and catch-up control");
            snap(panel.contentView,@"build/phrase-review.png");
            testReviewExit();
            sendTick(-1);
            NSCAssert([events.lastObject[0] integerValue]==NextCaption,@"Next phrase");
            [liveButton performClick:nil];
            NSCAssert([events.lastObject[0] integerValue]==ReturnToLive,@"Live button");
            [events removeAllObjects];
        }
        gc_show(UTF8(b),UTF8(@"אבל הלקוח ביקש לדחות את ההשקה ליום חמישי."),layout,true,1,stamp+3500,false,0,0);
        NSCAssert(liveButton.hidden && timeout && !reading && opacityAt(original,@"client")==1,@"Return at full contrast");
        gc_show(UTF8(@"שלום לכולם"),UTF8(@""),layout,false,2,stamp,false,0,0);
        NSCAssert(original.alignment == NSTextAlignmentRight && !translation.stringValue.length,@"Hebrew source");
        gc_hide();
    }
}

static void testPopoverMotion(void) {
    // Isolate this close/reopen sequence from clicks in other Mac apps.
    NSPopoverBehavior behavior = popover.behavior;
    popover.behavior = NSPopoverBehaviorApplicationDefined;
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,36,24)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    NSRect area = NSScreen.mainScreen.visibleFrame;
    [window setFrameTopLeftPoint:NSMakePoint(NSMidX(area),NSMaxY(area))];
    NSButton *button = [NSButton buttonWithTitle:@"G" target:nil action:NULL];
    window.contentView = button;
    [window orderFrontRegardless];
    showControls(button);
    NSView *view = controls.view;
    NSCAssert(popover.shown && view.window,@"Menu displayed");
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        CAAnimation *entry = [view.layer animationForKey:@"presentation"];
        NSCAssert(entry.duration == .2,@"Open from menu bar");
    }
    settleMotion();
    showControls(button);
    NSCAssert(controls.motion.closing && view.window.ignoresMouseEvents,@"Exiting menu cannot intercept clicks");
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion)
        NSCAssert([view.layer animationForKey:@"presentation"].duration == .15,@"Shorter exit");
    showControls(button);
    settleMotion();
    NSCAssert(popover.shown && !controls.motion.closing && !view.window.ignoresMouseEvents &&
              view.window.alphaValue > .99,@"Reopen state shown=%d closing=%d ignores=%d alpha=%g",
              popover.shown,controls.motion.closing,view.window.ignoresMouseEvents,view.window.alphaValue);
    [popover performClose:nil];
    settleMotion();
    NSCAssert(!popover.shown && !controls.motion.closing,@"Close completes and resets");
    popover.behavior = behavior;
    [window orderOut:nil];
}

static void testReader(void) {
    updateReader(YES,3);
    NSCAssert(gc_reader_open(), @"Opening requests the session");
    [reader setRow:0 speaker:0 original:@"Could we move the meeting to Thursday?" translated:@""];
    [reader setRow:1 speaker:0 original:@"I have another call." translated:@"יש לי שיחה נוספת."];
    [reader setRow:2 speaker:0 original:@"On Wednesday morning." translated:@"ביום רביעי בבוקר."];
    [reader setRow:0 speaker:0 original:@"Could we move the meeting to Thursday?" translated:@"נוכל להעביר את הפגישה ליום חמישי?"];
    NSCAssert([reader.text.string containsString:@"חמישי?\nI have another call."],@"Late translation fills the correct row");
    NSCAssert(!gc_reader_open(),@"Already following");
    snap(reader.window.contentView,@"build/reader.png");
    [reader toggleFollow:nil];
    NSString *snapshot = reader.text.string.copy;
    [reader setRow:1 speaker:0 original:@"I have another call." translated:@"תיקון"];
    [reader setRow:3 speaker:0 original:@"Next" translated:@""];
    updateReader(YES,4);
    NSCAssert([reader.text.string isEqual:snapshot] && [reader.status.stringValue containsString:@"1 new"], @"Pause keeps a stable snapshot");
    [reader toggleFollow:nil];
    NSCAssert([events.lastObject[0] integerValue] == ReadTranscript, @"Return to live requests current rows");
    NSCAssert(gc_reader_open() && !reader.paused && !reader.text.string.length,@"Ready for fresh snapshot");
    for (NSUInteger i = 0; i < 30; i++)
        [reader setRow:i speaker:0 original:@"Testing with a longer conversation." translated:@"בדיקת שיחה ארוכה יותר."];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.1]];
    NSCAssert(NSMinY(reader.scroll.documentVisibleRect) > 0,@"Reader follows the latest line");
    [reader.scroll.contentView scrollToPoint:NSZeroPoint];
    NSCAssert(reader.paused,@"Scroll back pauses following");
    updateReader(NO,31);
    NSCAssert([reader.follow.title isEqual:@"Show latest"],@"Can still catch up after stopping");
    snap(reader.window.contentView,@"build/paused.png");
    // Color tells the two sides apart, including after a late translation.
    updateReader(YES,0);
    gc_reader_reset();
    [reader setRow:0 speaker:1 original:@"Thanks for joining." translated:@"תודה שהצטרפת."];
    [reader setRow:1 speaker:1 original:@"Can you finish the design by Thursday?" translated:@""];
    [reader setRow:2 speaker:2 original:@"Yes, I will send it on Wednesday evening." translated:@"כן, אשלח את זה ביום רביעי בערב."];
    [reader setRow:3 speaker:1 original:@"Great. Please invite Maya as well." translated:@"מעולה. תזמין גם את מאיה."];
    [reader setRow:4 speaker:2 original:@"בסדר גמור." translated:@""];
    [reader setRow:1 speaker:1 original:@"Can you finish the design by Thursday?" translated:@"אפשר לסיים את העיצוב עד יום חמישי?"];
    updateReader(YES,5);
    NSString *talk = reader.text.string;
    NSColor *(^ink)(NSString *) = ^(NSString *words) {
        return [reader.text.textStorage attribute:NSForegroundColorAttributeName atIndex:[talk rangeOfString:words].location effectiveRange:nil];
    };
    NSCAssert([talk hasPrefix:@"Thanks for joining."] && [talk containsString:@"חמישי?\nYes, I will"],@"%@",talk);
    NSCAssert([ink(@"Thanks") isEqual:ink(@"Great.")] && [ink(@"תודה") isEqual:ink(@"אפשר")] &&
              [ink(@"Yes,") isEqual:ink(@"בסדר")] && ![ink(@"Yes,") isEqual:ink(@"Thanks")] &&
              ![ink(@"כן,") isEqual:ink(@"תודה")],@"Each side keeps its color");
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.1]];
    NSCAssert(NSMaxY(reader.scroll.documentVisibleRect) >= NSHeight(reader.text.bounds)-1,@"The latest line is in view");
    snap(reader.window.contentView,@"build/reader-call.png");
    gc_reader_reset();
    NSCAssert(!reader.text.string.length && !reader.offsets.count && !reader.paused,@"Clearing removes reader contents");
    [reader.window performClose:nil];
    NSCAssert(reader.motion.closing,@"Reader exits with motion");
    settleMotion();
    NSCAssert(!reader.window.visible && !reader.motion.closing,@"Reader exit completes");
}

void gc_save_begin(uint64_t source);
void gc_save_row(uint64_t index, uint64_t speaker, uint64_t seen, bool waiting, const uint8_t *bytes, size_t len, const uint8_t *second, size_t n);
static void testSavingRow(void) {
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSCAssert(!savingEnabled() && !controls.autosave.state,@"Saving is off until someone asks for it");
    NSCAssert(setSavingFolder([NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"Meetings"]]) && !savingEnabled(),
              @"Choosing a folder does not turn saving on");
    [events removeAllObjects];
    updateControls(NO,NO,NO,YES,NO,0,2,YES,3,BothSources,0);
    NSCAssert([controls.summary.stringValue isEqual:@"3 captions · In memory"],@"Nothing on disk yet");
    controls.autosave.state = NSControlStateValueOn;
    [controls toggleSaving:controls.autosave];
    NSCAssert(savingEnabled() && events.count == 1 && [events[0][0] integerValue] == AutoSave,@"Ask for the session so far");
    gc_save_begin(BothSources);
    gc_save_row(0,1,gc_now(),false,UTF8(@"Hello."),UTF8(@""));
    NSCAssert([controls.summary.stringValue isEqual:@"3 captions · Saved to file"] && savedFile(),@"Show where the transcript is");
    updateControls(YES,NO,NO,YES,YES,0,2,YES,3,BothSources,CanPause|CanRewind);
    NSCAssert([controls.summary.stringValue isEqual:@"3 captions · Saving to file"],@"Live status");
    NSCAssert([[controls.folder itemAtIndex:0].title isEqual:@"Meetings"] && [controls.transcriptRow.value isEqual:@"Saved to Meetings"],
              @"Folder name and layout");
    snap(controls.view,@"build/saving.png");
    // A file in place of the folder fails for any user, including root.
    [NSFileManager.defaultManager removeItemAtPath:root error:nil];
    [@"x" writeToFile:root atomically:YES encoding:NSUTF8StringEncoding error:nil];
    gc_save_row(1,2,gc_now(),false,UTF8(@"Lost folder."),UTF8(@""));
    NSCAssert(savingProblem().length && [controls.summary.stringValue hasSuffix:@"Not saved"] &&
              [controls.transcriptRow.value isEqual:@"Couldn’t save"] && [controls.saveNote.stringValue hasPrefix:@"Couldn’t save"],@"A failed write is visible while captions continue");
    snap(controls.view,@"build/saving-failed.png");
    controls.autosave.state = NSControlStateValueOff;
    [controls toggleSaving:controls.autosave];
    NSCAssert(!savingEnabled() && [controls.transcriptRow.value isEqual:@"Not saved"],@"Turned off");
    [NSFileManager.defaultManager removeItemAtPath:root error:nil];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"TranscriptFolder"];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"SaveTranscripts"];
    [events removeAllObjects];
    updateControls(NO,NO,NO,YES,NO,0,2,YES,0,SystemSound,0);
}

#import "downloads.m"
#import "pages.m"

int main() {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSApp.applicationIconImage=[[NSImage alloc] initWithContentsOfFile:@"build/Glance.icns"];
        LanguageChoice *choice = LanguageChoice.current;
        [choice chooseSource:@"es"];
        choice.target = @"en";
        choice.enabled = YES;
        NSCAssert(speechCodes().count == 95 && targetNames().count > 200, @"Speech variants, Auto and translation targets");
        NSCAssert([speechPack(@"es") isEqual:speechPack(@"pt")],@"Shared pack");
        NSCAssert(![speechPack(@"fr") isEqual:@"fr-de"],@"Separate speech and translation caches");
        NSCAssert([translationRoute(@"es",@"en") isEqual:@[@"es-en"]],@"Direct Spanish to English");
        NSCAssert([translationRoute(@"fr",@"de") isEqual:@[@"fr-de"]],@"French to German");
        NSCAssert([translationRoute(@"fa",@"pt") isEqual:(@[@"mul-en",@"en-mul"])],@"Multilingual pivot");
        NSCAssert([targetToken(@"pt") isEqual:@">>por<<"],@"Target tag");
        for (NSString *source in speechCodes()) {
            if ([source isEqual:@"auto"]) continue;
            NSCAssert(speechPack(source).length,@"Every source maps to a pack");
            if (![source isEqual:@"en"]) NSCAssert(translationRoute(source,@"en").count == 1,@"Every source can translate to English");
        }
        NSCAssert(captionLanguage(1,0,.55f,NO,NO) == -1,@"Wait before switching an uncertain Hebrew turn");
        NSCAssert(captionLanguage(1,0,.56f,YES,YES) == 1,@"Keep the previous language on weak evidence");
        NSCAssert(captionLanguage(-1,1,.52f,YES,NO) == 1,@"Do not lose a short first phrase");
        NSCAssert(captionLanguage(0,1,.91f,NO,NO) == 1 && captionLanguage(1,0,.84f,YES,NO) == 0,@"Switch in either direction");
        NSCAssert(captionLanguage(1,0,.63f,YES,YES) == 0 && captionLanguage(1,0,.63f,YES,NO) == 1,@"Two matching votes can confirm a switch");
        testSpeechVocabulary(@"build/vocabulary.png");
        prepareControls();
        NSWindow *p=[[NSWindow alloc] initWithContentRect:controls.view.bounds styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        p.contentView=controls.view;
        updateControls(NO,NO,NO,YES,NO,0,2,YES,0,SystemSound,NO);
        NSCAssert([controls.languageRow.value isEqual:@"Spanish"] && ![controls.translationRow.value isEqual:@"Off"],@"Selected pair");
        NSCAssert(![controls.targets.codes containsObject:@"es"],@"No same-language translation");
        NSSize idleSize = controls.menuSize;
        CGFloat topInset = idleSize.height - NSMaxY(controls.start.frame);
        NSCAssert(controls.history.hidden && controls.clipButton.hidden && controls.summary.hidden,@"Compact idle menu");
        NSCAssert(controls.placements.firstObject.state && controls.start.accessibilityHelp.length,
                  @"Selected placement and capture status available");
        snap(controls.view,@"build/controls.png");
        events = NSMutableArray.array;
        NSCAssert(controls.sources.enabled && !controls.readerButton.enabled && controls.sources.selectedSegment == SystemSound,
                  @"Start with the microphone off");
        for (AudioSource source = SystemSound; source <= BothSources; ++source) {
            NSCAssert([[controls.sources labelForSegment:source] isEqual:sourceName(source)],@"Every audio source is visible");
            controls.sources.selectedSegment = source;
            [controls.sources sendAction:controls.sources.action to:controls.sources.target];
            NSCAssert(events.count == 1 && [events[0][0] integerValue] == InputSource && [events[0][1] unsignedIntegerValue] == source,
                      @"Choosing an input only sets the source");
            [events removeAllObjects];
        }
        updateControls(NO,YES,NO,YES,NO,0,2,YES,0,BothSources,0);
        NSCAssert(!controls.input.enabled && !controls.sources.enabled && controls.sources.selectedSegment == BothSources,@"Lock both inputs during startup");
        updateControls(NO,YES,YES,YES,NO,0,2,YES,0,BothSources,0);
        NSCAssert(!controls.sources.enabled,@"Keep the input locked while cancelling");
        NSCAssert(!controls.clear.enabled && !controls.history.enabled, @"Unavailable actions");
        updateControls(NO,NO,NO,YES,NO,2,1,YES,8,Microphone,YES);
        NSCAssert(controls.sources.enabled && controls.sources.selectedSegment == Microphone,@"Ready to use the microphone");
        [choice chooseSource:@"he"];
        choice.target = @"en";
        [controls showChoice];
        NSCAssert(controls.translate.enabled && [controls.targets.codes containsObject:@"en"],@"Hebrew can be translated");
        [controls act:controls.clear];
        NSCAssert(controls.clear.danger && !events.count, @"Confirm before deleting");
        [controls cancelClear];
        confirmCopy();
        NSCAssert([controls.clipButton.title isEqual:@"Copied"], @"Copy feedback");
        NSCAssert(controls.history.hidden && !controls.clear.hidden && controls.menuSize.height > idleSize.height,
                  @"Stopped sessions retain transcript actions");
        snap(controls.view,@"build/stopped.png");
        [controls.feedbackTimer fire];
        NSCAssert([controls.clipButton.title isEqual:@"Copy"], @"Restored copy label");
        [controls act:controls.clear];
        [controls act:controls.clear];
        NSCAssert(events.count == 1 && [events[0][0] integerValue] == Clear, @"Confirmed clear");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,0,BothSources,YES);
        NSSize liveSize = controls.menuSize;
        NSCAssert(!controls.history.hidden && !controls.clipButton.hidden &&
                  liveSize.height - NSMaxY(controls.start.frame) == topInset,@"Live controls expand below settings");
        NSCAssert(controls.history.enabled && !controls.clipButton.enabled,@"Freeze the first draft without exporting it");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,3,BothSources,YES);
        NSCAssert(!controls.sources.enabled && controls.readerButton.enabled,@"Input locked, transcript available");
        NSCAssert(NSEqualSizes(liveSize,controls.menuSize),@"First caption keeps the controls in place");
        [controls act:controls.history];
        NSCAssert([events.lastObject[0] integerValue] == LookBack, @"Peek");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,3,BothSources,CanPause|Paused|CanRewind|CanAdvance);
        NSCAssert(controls.previous.enabled && controls.next.enabled,@"Step through captured speech");
        [controls act:controls.previous];
        NSCAssert([events.lastObject[0] integerValue] == PreviousCaption,@"Previous");
        [controls act:controls.next];
        NSCAssert([events.lastObject[0] integerValue] == NextCaption,@"Next");
        snap(controls.view,@"build/review.png");
        [controls act:controls.history];
        NSCAssert([events.lastObject[0] integerValue] == ReturnToLive, @"Resume");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,3,BothSources,CanPause|CanRewind);
        snap(controls.view,@"build/live.png");
        testSavingRow();
        updateControls(NO,NO,NO,YES,NO,0,2,YES,0,SystemSound,NO);
        NSCAssert(NSEqualSizes(idleSize,controls.menuSize) && NSEqualSizes(idleSize,popover.contentSize),
                  @"Empty sessions return to the original size");
        p.contentView = nil;
        testPopoverMotion();
        preparePanel();
        [choice chooseSource:@"es"];
        choice.target = @"en";
        gc_preview(0,[speechCodes() indexOfObject:@"es"],true,false);
        NSCAssert([original.stringValue containsString:@"jueves"] && [translation.stringValue containsString:@"Thursday"],@"Spanish sample");
        NSCAssert([surface.languages isEqual:@"ES → EN"] && translation.alignment == NSTextAlignmentLeft,@"English translation layout");
        snap(surface,@"build/spanish-overlay.png");
        [choice chooseSource:@"ar"];
        choice.target = @"en";
        gc_preview(0,[speechCodes() indexOfObject:@"ar"],true,false);
        NSCAssert(original.alignment == NSTextAlignmentRight && translation.alignment == NSTextAlignmentLeft,@"Arabic to English");
        gc_hide();
        testNotchMotion();
        testStreaming();
        testReplies();
        testLanding();
        testDrag();
        testTearOff();
        live = YES;
        testWordIntervals();
        testFastSpeech();
        for (NSUInteger layout = 0; layout < 4; layout++) {
            NSString *question = @"Could we move the meeting to Thursday?";
            render(question,@"",YES,layout,YES);
            CGFloat baseline = NSMinY(panel.frame)+NSMaxY(original.superview.frame);
            render(question,@"נוכל להעביר את הפגישה ליום חמישי?",NO,layout,YES);
            NSCAssert(NSMinY(panel.frame)+NSMaxY(original.superview.frame) == baseline, @"English moved");
            NSCAssert(translation.alignment == NSTextAlignmentRight, @"Hebrew alignment");
            NSCAssert(original.alignment == NSTextAlignmentLeft, @"English alignment");
            if (!layout) {
                NSCAssert(surface.docked && panel.ignoresMouseEvents, @"Click-through camera mode");
                NSBezierPath *path = notchPath(surface.canvas);
                CGFloat top = NSHeight(surface.canvas);
                NSCAssert([path containsPoint:NSMakePoint(shoulder+2,top-2)], @"No shoulder gap");
                NSCAssert(![path containsPoint:NSMakePoint(shoulder+2,2)], @"Rounded base");
                if (cameraInset > 0) {
                    NSPoint topEdge = NSMakePoint(NSMidX(panel.frame),NSMaxY(panel.frame)-1);
                    revealMenuAt(topEdge,0);
                    NSCAssert(!surface.revealMenu, @"Hover preserves the black notch");
                    revealMenuAt(topEdge,NSEventModifierFlagOption);
                    NSCAssert(surface.revealMenu, @"Menu exposed");
                    snap(panel.contentView,@"build/menu-reveal.png");
                    revealMenuAt(topEdge,0);
                    NSCAssert(!surface.revealMenu, @"Wide notch restored");
                }
                snap(panel.contentView,@"build/caption.png");
            } else {
                NSCAssert(!surface.docked && !menuWatch == (layout != 3), @"No camera strip away from notch");
                if (layout == 3) snap(panel.contentView,@"build/float.png");
            }
        }
        gc_hide();
        NSCAssert(!menuWatch && !timeout && !leftNotchAt, @"No timer after hiding");
        testReader();
        testQuickActions();
        testLanguageSets();
        testPages();
        testWelcome();
        testDownloads();
    }
}
