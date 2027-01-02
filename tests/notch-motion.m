// Included by overlay.m. Wait for the display refresh that presents the
// destination rather than assuming one occurs exactly on a time boundary.
static void settleNotch(void) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:1];
    while (surface.layer.mask && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    NSCAssert(!surface.layer.mask,@"Transient mask removed at rest");
}

static void testNotchMotion(void) {
    settleNotch();
    live = YES;
    LanguageChoice *choice = LanguageChoice.current;
    [choice chooseSource:@"en"];
    choice.target = @"he";
    gc_quiet(0,true);
    settleNotch();
    NSRect strip = surface.housing;
    NSCAssert(panel.visible && panel.ignoresMouseEvents && !panel.scrollEnabled && !timeout,
              @"Listening without taking input or scheduling a second timeout");
    NSCAssert(surface.notchState == NotchListening && body.hidden && !original.stringValue.length &&
              [surface.languages isEqual:@"EN → HE"] && replyButton.hidden,@"Only the listening strip is visible");
    NSCAssert(NSWidth(strip) < NSWidth(surface.bounds) && NSHeight(strip)==surface.menuHeight &&
              NSMaxY(strip)==NSMaxY(surface.bounds) && NSMidX(strip)==NSMidX(surface.bounds),@"Centered at camera");
    if (cameraInset > 0) {
        NSPoint top = NSMakePoint(NSMidX(panel.frame),NSMaxY(panel.frame)-1);
        revealMenuAt(top,NSEventModifierFlagOption);
        NSCAssert(NSIsEmptyRect(surface.housing) && panel.ignoresMouseEvents,@"Option reveals menu while idle");
        revealMenuAt(top,0);
    }
    NSRect frame = panel.frame;
    gc_show(UTF8(@"Could we move"),UTF8(@""),0,true,0,gc_now(),false,0,0);
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion)
        NSCAssert(NSWidth(surface.housing) == NSWidth(surface.canvas) &&
                  NSHeight(surface.housing) == NSHeight(surface.canvas)-notchBleed,@"Reduce Motion skips the morph");
    NSRect first = original.superview.frame;
    CALayer *mask = surface.layer.mask;
    gc_show(UTF8(@"Could we move the meeting?"),UTF8(@"נוכל להזיז את הפגישה?"),0,true,0,gc_now(),false,0,0);
    NSCAssert(mask && surface.layer.mask == mask && NSEqualRects(first,original.superview.frame),
              @"Streaming into the opening preserves the transition and baseline");
    settleNotch();
    NSCAssert(NSEqualRects(frame,panel.frame) && NSWidth(surface.housing)==NSWidth(surface.canvas) &&
              !body.hidden && body.alphaValue == 1 && CATransform3DIsIdentity(surface.layer.transform),
              @"No scaling or window movement");
    NSCAssert(timeout.valid && timeout.fireDate.timeIntervalSinceNow>4,@"Keep the silence delay");
    [timeout fire];
    NSCAssert([events.lastObject[0] integerValue]==Hide,@"Silence notification");
    [events removeAllObjects];
    gc_quiet(0,true);
    NSCAssert(!panel.scrollEnabled && panel.ignoresMouseEvents && !hasPhrase,@"Release controls immediately");
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.08]];
    gc_show(UTF8(@"New speech"),UTF8(@""),0,true,1,gc_now(),false,0,0);
    settleNotch();
    NSCAssert([original.stringValue isEqual:@"New speech"] && !translation.stringValue.length &&
              !body.hidden && panel.visible,@"A cancelled collapse cannot clear the new phrase");
    gc_quiet(0,true);
    settleNotch();
    NSCAssert(NSEqualRects(surface.housing,strip) && body.hidden && !original.stringValue.length,
              @"Silence leaves a clean, compact strip");
    gc_hide();
    gc_quiet(0,true);
    settleNotch();
    NSCAssert(panel.visible && surface.notchState == NotchListening,@"Restart cancels dismissal");
    handlingShortcut = YES;
    post(Toggle,0,nil);
    handlingShortcut = NO;
    NSCAssert(gc_next().kind == Toggle && keyboardAction,@"Queued shortcuts preserve their input source");
    gc_hide();
    NSCAssert(!panel.visible && !menuWatch && !surface.layer.mask,@"Instant shortcut stop");
    gc_quiet(0,false);
    NSCAssert(panel.visible && !surface.layer.mask && [surface.languages isEqual:@"EN"],@"Instant shortcut start");
    post(Partial,0,@"One line");
    NSCAssert(gc_next().kind == Partial && !keyboardAction,@"Future speech can animate after a shortcut");
    gc_show(UTF8(@"One line"),UTF8(@""),0,false,2,gc_now(),false,0,0);
    gc_show(UTF8(@"One line"),UTF8(@""),1,false,2,gc_now(),false,0,0);
    NSCAssert(!surface.docked && !surface.layer.mask && !body.hidden && body.alphaValue==1,
              @"Switching placement mid-expansion restores the whole caption");
    gc_quiet(1,false);
    NSCAssert(!panel.visible,@"No listening strip outside notch mode");
    live = NO;
}
