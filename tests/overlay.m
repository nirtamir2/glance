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
        NSWindow *p=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,334,410) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        p.contentView=controls.view;
        updateControls(NO,NO,NO,YES,NO,0,2,YES,0);
        snap(controls.view,@"build/controls.png");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,3);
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
            if (!layout) snap(panel.contentView,@"build/caption.png");
        }
        NSArray *sample = @[@"Could we move the meeting to Thursday?",@"נוכל להעביר את הפגישה ליום חמישי?",
                            @"I have another call.",@"יש לי שיחה נוספת.",@"On Wednesday morning.",@"ביום רביעי בבוקר."];
        render(@"",@"",NO,1,NO,sample);
        NSCAssert(historyView.subviews.count == 7 && !timeout, @"Hold history until release");
        snap(panel.contentView,@"build/history.png");
        render(@"חזרנו לשיחה",@"",NO,1,NO,nil);
        NSCAssert(historyView.hidden && !original.hidden && timeout, @"Return to live");
        NSCAssert(original.alignment == NSTextAlignmentRight, @"Hebrew preview");
        gc_hide();
    }
}
