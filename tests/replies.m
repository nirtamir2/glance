// Included by overlay.m. Stand in for a signed-in CLI, never use real call
// data, the network, or a model subscription in the normal test suite.
static void pumpReplyEvents(void) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
}

static void (^finishTranslation)(NSString *);
void translateReply(NSString *text, NSString *source, NSString *target, void (^done)(NSString *)) {
    finishTranslation = done;
}

static void testReplies(void) {
    ReplyModel *model = ReplyModel.current;
    model.provider = @"Codex";
    model.model = @"test-model";
    model.enabled = NO;
    LanguageChoice *choice = LanguageChoice.current;
    [choice chooseSource:@"es"];
    choice.target = @"en";
    live = YES;
    position = 0;
    bilingual = YES;
    reviewState = CanPause | CanRewind;
    [events removeAllObjects];
    NSString *q = @"¿Podemos pasar la reunión al jueves?";
    NSString *other = @"Can we move the meeting to Thursday?";
    gc_show(UTF8(q),UTF8(other),0,true,4,gc_now(),false,0);
    toggleReply();
    NSCAssert(replyButton.hidden && !events.count, @"Off by default, no request");
    model.enabled = YES;
    redrawReply();
    NSCAssert(!replyButton.hidden && !panel.ignoresMouseEvents && NSWidth(replyButton.frame)>=30,@"Hit target");
    revealMenuAt(NSMakePoint(NSMinX(panel.frame)+60,NSMidY(panel.frame)),NSEventModifierFlagOption);
    NSCAssert(panel.ignoresMouseEvents,@"Option still passes through");
    revealMenuAt(NSZeroPoint,0);
    snap(surface,@"build/reply-available.png");
    [replyButton performClick:nil];
    NSCAssert([events.lastObject[0] integerValue] == SuggestReply,@"Arrow asks for context");
    [events removeAllObjects];

    NSString *fixture = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *script = @"#!/bin/sh\n"
        "case \"$*\" in *jueves*) exit 7;; esac\n"
        "grep -q 'jueves' || exit 8\n"
        "printf '%s\\n' '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"¿A qué hora te viene bien?\\nWhat time works for you?\"}}'\n";
    NSCAssert([script writeToFile:fixture atomically:YES encoding:NSUTF8StringEncoding error:nil],@"Write fixture");
    [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:fixture error:nil];
    replyTestPath = fixture;
    CopilotSettings *settings = CopilotSettings.new;
    [settings.provider selectItemWithTitle:@"Codex"];
    settings.toggle.state = YES;
    [settings refresh];
    pumpReplyEvents();
    NSCAssert(settings.save.enabled && [settings.models.objectValues containsObject:@"default"],@"Choose a CLI model");
    [settings.window orderFront:nil];
    pumpReplyEvents();
    snap(settings.window.contentView,@"build/copilot-settings.png");
    [settings.window orderOut:nil];
    gc_show(UTF8(q),UTF8(other),0,true,4,gc_now(),true,0);
    CGFloat top = NSMaxY(panel.frame);
    CGFloat y = NSMinY(panel.frame)+NSMaxY(original.superview.frame);
    gc_suggest(UTF8(q),true);
    NSCAssert(reply && replyPending && !replyLine.hidden && !timeout,@"Reply holds the question");
    snap(surface,@"build/reply-pending.png");
    for (int i=0;replyPending && i<12;i++) pumpReplyEvents();
    NSCAssert([suggestion containsString:@"hora"] && [meaning containsString:@"time"],@"Bilingual result %@",suggestion);
    NSCAssert(NSMaxY(panel.frame)==top && NSMinY(panel.frame)+NSMaxY(original.superview.frame)==y,
        @"Growing beneath doesn't move captions");
    NSCAssert(!NSIntersectsRect(liveButton.frame,replyButton.frame) && liveButton.hidden,@"Only the reply arrow is needed");
    NSCAssert(escapeKey,@"Escape is available during reply");
    snap(surface,@"build/reply-complete.png");
    [replyButton performClick:nil];
    NSCAssert(!reply && [events.lastObject[0] integerValue]==ReturnToLive,@"Dismiss returns to live");
    [events removeAllObjects];
    gc_suggest(UTF8(q),false);
    dismissReply();
    pumpReplyEvents();
    NSCAssert(!reply && !suggestion && replyLine.hidden && !events.count,@"Cancelled. Preserve manual pause");
    gc_suggest(UTF8(q),true);
    gc_show(UTF8(q),UTF8(other),0,true,3,gc_now(),true,0);
    NSCAssert(!reply && !escapeKey,@"History navigation discards an in-flight suggestion");
    gc_suggest(UTF8(q),true);
    gc_hide();
    NSCAssert(!reply && !escapeKey,@"Cancel the request before the notch retracts");
    settleNotch();
    NSCAssert(!suggestion && !reply && !escapeKey && !panel.visible,@"No late reply after stop");
    live = NO;
    gc_preview(0,[speechCodes() indexOfObject:@"es"],YES,NO);
    NSCAssert(!replyButton.hidden && !panel.ignoresMouseEvents && !reply,@"Preview waits for a click");
    [replyButton performClick:nil];
    NSCAssert(reply && !timeout,@"Preview uses the sample without audio");
    for (int i=0;replyPending && i<12;i++) pumpReplyEvents();
    NSCAssert([suggestion containsString:@"hora"] && [meaning containsString:@"time"],@"Sample answer");
    dismissReply();
    model.provider = @"Claude Code";
    NSString *oneLine = @"#!/bin/sh\ncat >/dev/null\nprintf '¿A qué hora?\\n'\n";
    NSCAssert([oneLine writeToFile:fixture atomically:NO encoding:NSUTF8StringEncoding error:nil],@"Short response");
    [replyButton performClick:nil];
    for (int i=0;replyPending && i<12;i++) pumpReplyEvents();
    NSCAssert(finishTranslation && !meaning && [suggestion containsString:@"hora"], @"Translate a missing second line locally");
    finishTranslation(@"At what time?");
    NSCAssert([meaning isEqual:@"At what time?"],@"Local translation appears");
    gc_hide();
    finishTranslation(@"Late translation");
    finishTranslation = nil;
    NSCAssert(!meaning,@"Stale fallback is ignored");
    NSCAssert(!sampleReady && !suggestKey && !escapeKey,@"Shortcuts released after preview");
    [NSFileManager.defaultManager removeItemAtPath:fixture error:nil];
    replyTestPath = nil;
    model.enabled = NO;
    live = bilingual = NO;
    reviewState = 0;
}
