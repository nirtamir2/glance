#import "Surface.m"
#import "Host.m"
#import "Controls.m"
void gc_stop(void) {}
int smokeTest(NSString *path,NSUInteger n){return 1;}
static void snap(NSView *view,NSString *file){
    [view displayIfNeeded];
    [CATransaction flush];
    NSBitmapImageRep *rep=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES];
}
int main() {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSApp.applicationIconImage=[[NSImage alloc] initWithContentsOfFile:@"build/Glance.icns"];
        prepareControls();
        NSWindow *p=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,354,463) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        p.contentView=controls.view;
        updateControls(NO,NO,NO,YES,NO,0,2,YES,0);
        snap(controls.view,@"build/controls.png");
        events = NSMutableArray.array;
        NSCAssert(!controls.clear.enabled && !controls.history.enabled, @"Unavailable actions");
        updateControls(NO,NO,NO,YES,NO,2,1,YES,8);
        NSCAssert(!controls.translate.enabled && controls.translate.state == NSControlStateValueOff, @"Hebrew mode");
        [controls act:controls.clear];
        NSCAssert(controls.clear.danger && !events.count, @"Confirm before deleting");
        [controls cancelClear];
        confirmCopy();
        NSCAssert([controls.clipButton.title isEqual:@"Copied"], @"Copy feedback");
        snap(controls.view,@"build/stopped.png");
        [controls.feedbackTimer fire];
        NSCAssert([controls.clipButton.title isEqual:@"Copy"], @"Restored copy label");
        [controls act:controls.clear];
        [controls act:controls.clear];
        NSCAssert(events.count == 1 && [events[0][0] integerValue] == Clear, @"Confirmed clear");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,3);
        controls.history.held = YES;
        NSCAssert([events.lastObject[0] integerValue] == LookBack, @"Peek");
        controls.history.held = NO;
        NSCAssert([events.lastObject[0] integerValue] == ReturnToLive, @"Resume");
        snap(controls.view,@"build/live.png");
        preparePanel();
        live = YES;
        for (NSUInteger layout = 0; layout < 4; layout++) {
            NSString *question = @"Could we move the meeting to Thursday?";
            render(question,@"",YES,layout,YES,nil);
            CGFloat baseline = NSMinY(panel.frame)+NSMaxY(original.frame);
            render(question,@"נוכל להעביר את הפגישה ליום חמישי?",NO,layout,YES,nil);
            NSCAssert(NSMinY(panel.frame)+NSMaxY(original.frame) == baseline, @"English moved");
            NSCAssert(translation.alignment == NSTextAlignmentRight, @"Hebrew alignment");
            NSCAssert(original.alignment == NSTextAlignmentLeft, @"English alignment");
            if (!layout) {
                NSCAssert(surface.docked && panel.ignoresMouseEvents, @"Click-through camera mode");
                NSBezierPath *path = notchPath(surface.bounds);
                CGFloat top = NSHeight(surface.bounds);
                NSCAssert([path containsPoint:NSMakePoint(shoulder+2,top-2)], @"No shoulder gap");
                NSCAssert(![path containsPoint:NSMakePoint(shoulder+2,2)], @"Rounded base");
                if (surface.menuHeight > 0) {
                    revealMenuAt(NSMakePoint(NSMidX(panel.frame),NSMaxY(panel.frame)-1));
                    NSCAssert(surface.revealMenu, @"Menu exposed");
                    snap(panel.contentView,@"build/menu-reveal.png");
                    revealMenuAt(NSMakePoint(NSMidX(panel.frame),NSMinY(panel.frame)));
                    NSCAssert(!surface.revealMenu, @"Wide notch restored");
                }
                snap(panel.contentView,@"build/caption.png");
            } else {
                NSCAssert(!surface.docked && !menuWatch, @"No camera strip away from notch");
                if (layout == 3) snap(panel.contentView,@"build/float.png");
            }
        }
        NSArray *sample = @[@"Could we move the meeting to Thursday?",@"נוכל להעביר את הפגישה ליום חמישי?",
                            @"I have another call.",@"יש לי שיחה נוספת.",@"On Wednesday morning.",@"ביום רביעי בבוקר."];
        render(@"",@"",NO,1,NO,sample);
        NSCAssert(historyView.subviews.count == 9 && !timeout, @"Hold history until release");
        snap(panel.contentView,@"build/history.png");
        render(@"",@"",NO,0,NO,sample);
        snap(panel.contentView,@"build/history-docked.png");
        render(@"חזרנו לשיחה",@"",NO,1,NO,nil);
        NSCAssert(historyView.hidden && !original.hidden && timeout, @"Return to live");
        NSCAssert(original.alignment == NSTextAlignmentRight, @"Hebrew preview");
        gc_hide();
        NSCAssert(!menuWatch && !timeout, @"No timer after hiding");
    }
}
