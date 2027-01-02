// Included by overlay.m. Drag the real panel with synthetic events. They go
// straight to the window, so the pointer on screen never moves.
static void testLanding(void) {
    // A MacBook with two external displays on its left.
    static const CaptionArea areas[] = {
        {{{0,0},{1728,1084}},{644,1085}},
        {{{-3968,360},{1920,1170}},{-3228,1500}},
        {{{-2048,408},{2048,1122}},{-1244,1500}},
    };
    NSSize size = NSMakeSize(440,110);
    NSUInteger area;
    BOOL (^lands)(CGFloat,CGFloat,NSUInteger,BOOL) = ^BOOL(CGFloat x, CGFloat y, NSUInteger display, BOOL docks) {
        NSPoint spot = NSMakePoint(x,y);
        NSUInteger where;
        return landCaptions(&spot,size,areas,3,&where) == docks && where == display &&
            NSEqualPoints(spot,docks ? areas[display].dock : keepInside(spot,size,areas[display].visible));
    };
    NSCAssert(lands(600,1040,0,YES) && lands(-3300,1480,1,YES) && lands(-1200,1560,2,YES),@"Dock near the top center of any display");
    NSCAssert(lands(644,1085-62,0,NO) && lands(644+120,1085,0,NO),@"Only near it");
    NSCAssert(lands(300,600,0,NO) && lands(-2900,900,1,NO) && lands(-500,800,2,NO),@"Stay where they are dropped");
    NSPoint spot = NSMakePoint(-2070,1700);
    landCaptions(&spot,size,areas,3,&area);
    NSCAssert(area == 2 && spot.x == -2036 && spot.y == 1520,@"Never straddle two displays or cover a menu bar");
    spot = NSMakePoint(1700,20);
    landCaptions(&spot,size,areas,3,&area);
    NSCAssert(area == 0 && spot.x == 1728-440-12 && spot.y == 158,@"Leave room for the controls below");
}

static void testDrag(void) {
    CaptionDrag *d = CaptionDrag.new;
    __block NSUInteger torn = 0, done = 0;
    d.tore = ^{ torn++; };
    NSPoint rest = NSMakePoint(600,1000);
    [d grab:NSMakePoint(800,950) spot:rest rest:rest docked:YES at:1];
    [d moveTo:NSMakePoint(810,930) at:1.01];
    NSCAssert(d.phase == DragPull && fabs(d.offset.x-3) < .01 && fabs(d.offset.y+8.4) < .01,@"Resist a small pull");
    [d moveTo:NSMakePoint(800,980) at:1.02];
    NSCAssert(d.offset.y == 0,@"Never push into the top edge");
    [d moveTo:NSMakePoint(800,920) at:1.03];
    [d glideTo:rest completion:^{ done++; }];
    if (d.phase == DragRecoil) {
        [d stepTo:CACurrentMediaTime()+.05];
        NSPoint held = d.spot;
        NSCAssert(held.y < rest.y && held.y > rest.y-12.6,@"Spring back from where it was");
        [d grab:NSMakePoint(700,900) spot:held rest:rest docked:YES at:2];
        [d moveTo:NSMakePoint(700,900) at:2.01];
        NSCAssert(hypot(d.spot.x-held.x,d.spot.y-held.y) < .01 && !done,@"Catch it without a jump");
        [d glideTo:rest completion:^{ done++; }];
        [d stepTo:CACurrentMediaTime()+1];
    }
    NSCAssert(d.phase == DragIdle && done == 1 && !torn && NSEqualPoints(d.spot,rest),@"Back in the notch");

    [d grab:NSMakePoint(800,950) spot:rest rest:rest docked:YES at:3];
    [d moveTo:NSMakePoint(800,930) at:3.01];
    CGFloat before = d.spot.y;
    [d moveTo:NSMakePoint(800,900) at:3.02];
    NSCAssert(torn == 1 && d.phase == DragCarry && NSEqualPoints(d.offset,NSZeroPoint),@"Tear off");
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion)
        NSCAssert(fabs(d.spot.y-before) < .01,@"No jump when it lets go");
    for (int i=1; i<40; i++) [d stepTo:CACurrentMediaTime()+i/60.0];
    NSCAssert(hypot(d.spot.x-600,d.spot.y-950) < .01,@"Then stay under the pointer");
    [d moveTo:NSMakePoint(500,800) at:3.5];
    NSCAssert(NSEqualPoints(d.spot,NSMakePoint(300,850)),@"Follow one to one");
    [d moveTo:NSMakePoint(460,780) at:3.52];
    NSPoint thrown = [d throwAt:3.53];
    NSCAssert(thrown.x < d.spot.x && thrown.y < d.spot.y,@"A throw carries on");
    NSCAssert(NSEqualPoints([d throwAt:3.7],d.spot),@"A pause before letting go cancels the throw");
    [d cancel];
    NSCAssert(d.phase == DragIdle && done == 1,@"Cancelled");
}

static void mouse(NSEventType type, NSPoint at, NSInteger clicks) {
    static NSInteger number;
    [panel sendEvent:[NSEvent mouseEventWithType:type location:[panel convertPointFromScreen:at] modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:panel.windowNumber context:nil
        eventNumber:++number clickCount:clicks pressure:type == NSEventTypeLeftMouseUp ? 0 : 1]];
}
static void pass(NSTimeInterval time) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:time]];
}
static void settleDrag(void) {
    for (int i=0; drag.phase != DragIdle && i<100; i++) pass(.01);
    NSCAssert(drag.phase == DragIdle,@"The drag ends");
    settleNotch();
}
// What src/main.blood does with a new position while captions are live.
static void place(NSString *text, NSString *translated) {
    for (NSArray *event in events) if ([event[0] integerValue] == Position) position = [event[1] integerValue];
    [events removeAllObjects];
    gc_show(UTF8(text),UTF8(translated),position,true,0,gc_now(),false,0,0);
}

static void testTearOff(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in @[@"FloatingOrigin",@"NotchScreen"]) [defaults removeObjectForKey:key];
    [events removeAllObjects];
    live = bilingual = YES;
    position = 0;
    reviewState = CanPause|CanRewind;
    [LanguageChoice.current chooseSource:@"en"];
    LanguageChoice.current.target = @"he";
    NSString *text = @"Could we move the meeting to Thursday?", *he = @"נוכל להעביר את הפגישה ליום חמישי?";
    gc_quiet(0,true);
    settleNotch();
    snap(surface,@"build/listening.png");
    NSRect docked;
    NSPoint start = NSMakePoint(NSMidX(onScreen(surface.canvas)),NSMinY(onScreen(surface.canvas))+50);
    mouse(NSEventTypeLeftMouseDown,start,1);
    NSCAssert(drag.phase == DragIdle,@"A quiet notch stays put");
    place(text,he);
    settleNotch();
    docked = panel.frame;
    NSCAssert(NSWidth(body.frame) == 440 && NSWidth(surface.housing) == 440+2*shoulder,@"The notch is as wide as its captions");
    revealMenuAt(NSMakePoint(NSMinX(docked)+4,NSMidY(docked)),0);
    NSCAssert(panel.ignoresMouseEvents,@"The room beside the captions passes clicks through");
    revealMenuAt(start,0);
    NSCAssert(!panel.ignoresMouseEvents && !pauseButton.hidden && liveButton.hidden,@"Controls beside the camera");
    snap(surface,@"build/docked.png");

    // A short pull stretches the neck and springs back.
    mouse(NSEventTypeLeftMouseDown,start,1);
    mouse(NSEventTypeLeftMouseDragged,NSMakePoint(start.x+8,start.y-34),1);
    NSCAssert(drag.phase == DragPull && surface.docked && !timeout && NSEqualRects(panel.frame,docked) &&
              surface.pull.y > 14 && NSMinY(body.frame) < 0,@"Captions stretch inside the same window");
    gc_show(UTF8(@"Could we move the meeting to Friday?"),UTF8(he),0,true,0,gc_now(),false,0,0);
    NSCAssert(surface.pull.y > 14 && NSMinY(body.frame) < 0 && !timeout,@"New words keep the pull");
    [surface displayIfNeeded];
    NSBitmapImageRep *rep = [surface bitmapImageRepForCachingDisplayInRect:surface.bounds];
    [surface cacheDisplayInRect:surface.bounds toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@"build/pull.png" atomically:YES];
    mouse(NSEventTypeLeftMouseUp,NSMakePoint(start.x+8,start.y-34),1);
    settleDrag();
    NSCAssert(surface.docked && NSEqualPoints(surface.pull,NSZeroPoint) && NSMinY(body.frame) == notchBleed &&
              NSEqualRects(panel.frame,docked) && !events.count && timeout,@"Back in place, and silence can hide it again");

    // A longer one tears off. Speech goes on under the pointer.
    NSScreen *home = dockScreen();
    NSRect area = home.visibleFrame;
    mouse(NSEventTypeLeftMouseDown,start,1);
    mouse(NSEventTypeLeftMouseDragged,NSMakePoint(start.x,start.y-20),1);
    mouse(NSEventTypeLeftMouseDragged,NSMakePoint(start.x-10,start.y-60),1);
    NSCAssert(drag.phase == DragCarry && surface.floating && !surface.docked && stub.visible && dockOutline.visible &&
              ((DockOutline *)dockOutline.contentView).near && NSEqualSizes(panel.frame.size,docked.size),
              @"Tear off without resizing the window");
    NSPoint drop = NSMakePoint(NSMinX(area)+400,NSMidY(area));
    mouse(NSEventTypeLeftMouseDragged,drop,1);
    pass(.3);
    gc_show(UTF8(text),UTF8(he),0,true,0,gc_now(),false,0,0);
    NSCAssert(surface.floating && !timeout && !stub.visible && !((DockOutline *)dockOutline.contentView).near &&
              hypot(NSMidX(onScreen(body.frame))-drop.x,NSMinY(onScreen(body.frame))+50-notchBleed-drop.y) < 1,
              @"Words arrive while it follows the pointer");
    snap(surface,@"build/carried.png");
    mouse(NSEventTypeLeftMouseUp,drop,1);
    NSCAssert([events.lastObject[0] integerValue] == Position && [events.lastObject[1] integerValue] == 3 &&
              !dockOutline.visible,@"Dropped captions float");
    place(text,he);
    settleDrag();
    NSRect floating = panel.frame;
    place(text,he);
    NSCAssert(NSEqualRects(panel.frame,floating) && surface.floating && timeout && !returnButton.hidden,@"Keep the place");
    NSRect tile = onScreen(body.frame);

    // The controls appear on hover. Everything around them passes through.
    revealMenuAt(NSZeroPoint,0);
    NSCAssert(!barShown,@"Out of the way");
    NSPoint below = NSMakePoint(NSMidX(tile),NSMinY(tile)-20);
    revealMenuAt(below,0);
    NSCAssert(!barShown && panel.ignoresMouseEvents,@"Invisible controls never take a click");
    revealMenuAt(NSMakePoint(NSMidX(tile),NSMidY(tile)),0);
    revealMenuAt(below,0);
    NSCAssert(barShown && !panel.ignoresMouseEvents,@"Reach the controls");
    // Without the watch, the real pointer can't hide the controls again.
    [menuWatch invalidate];
    menuWatch = nil;
    pass(.25);
    NSCAssert(captionBar.alphaValue == 1,@"Faded in");
    snap(surface,@"build/floating.png");
    NSPoint pause = [pauseButton.superview convertPoint:NSMakePoint(NSMidX(pauseButton.frame),NSMidY(pauseButton.frame)) toView:nil];
    NSCAssert([surface hitTest:pause] == pauseButton,@"Pause is clickable");
    [pauseButton performClick:nil];
    NSCAssert([events.lastObject[0] integerValue] == LookBack,@"Pause");
    [events removeAllObjects];
    gc_show(UTF8(text),UTF8(he),3,true,0,gc_now(),true,0,0);
    revealMenuAt(NSZeroPoint,0);
    NSCAssert(barShown && !liveButton.hidden && pauseButton.hidden,@"Keep the way back in sight while paused");
    place(text,he);

    // Drag it again, then hide it halfway.
    NSPoint inside = NSMakePoint(NSMidX(tile),NSMidY(tile));
    mouse(NSEventTypeLeftMouseDown,inside,1);
    mouse(NSEventTypeLeftMouseDragged,NSMakePoint(inside.x+90,inside.y+30),1);
    NSCAssert(NSMinX(panel.frame) == NSMinX(floating)+90 && NSMinY(panel.frame) == NSMinY(floating)+30,@"One to one, without resistance");
    gc_hide();
    NSCAssert(drag.phase == DragIdle && !dockOutline.visible,@"Hiding ends the drag");
    mouse(NSEventTypeLeftMouseUp,NSMakePoint(inside.x+90,inside.y+30),1);
    NSCAssert(!events.count,@"Nothing moves afterwards");
    settleMotion();
    place(text,he);
    NSCAssert(NSEqualRects(panel.frame,floating),@"The next words return to the saved place");

    // Dock on every connected display, then return from a floating place on it.
    for (NSScreen *display in NSScreen.screens) {
        NSPoint top = dockSpot(display);
        for (int way=0; way<3; way++) {
            tile = onScreen(body.frame);
            inside = NSMakePoint(NSMidX(tile),NSMidY(tile));
            if (way == 1) [returnButton performClick:nil];
            else if (way == 2) mouse(NSEventTypeLeftMouseDown,inside,2);
            else {
                mouse(NSEventTypeLeftMouseDown,inside,1);
                mouse(NSEventTypeLeftMouseDragged,NSMakePoint(top.x+250,top.y-90),1);
                NSCAssert(((DockOutline *)dockOutline.contentView).near,@"The outline lights up");
                pass(.1);
                mouse(NSEventTypeLeftMouseUp,NSMakePoint(top.x+250,top.y-90),1);
            }
            place(text,he);
            settleDrag();
            NSRect frame = onScreen(surface.canvas);
            NSCAssert(position == 0 && surface.docked && surface.notchState == NotchExpanded && dockScreen() == display &&
                      NSEqualPoints(captionSpot(),top) && timeout,@"Docked on %@",display.localizedName);
            NSCAssert(display.safeAreaInsets.top > 0 ? NSMaxY(frame) == NSMaxY(display.frame) :
                      NSMaxY(frame) == NSMaxY(display.visibleFrame),@"Under the menu bar of %@",display.localizedName);
            if (!way) snap(surface,display.safeAreaInsets.top > 0 ? @"build/dock-camera.png" : @"build/dock-external.png");
            // Put it back on the same display.
            inside = NSMakePoint(NSMidX(onScreen(body.frame)),NSMidY(onScreen(body.frame)));
            mouse(NSEventTypeLeftMouseDown,inside,1);
            mouse(NSEventTypeLeftMouseDragged,NSMakePoint(inside.x,inside.y-50),1);
            mouse(NSEventTypeLeftMouseDragged,NSMakePoint(NSMidX(display.visibleFrame),NSMidY(display.visibleFrame)),1);
            pass(.1);
            mouse(NSEventTypeLeftMouseUp,NSMakePoint(NSMidX(display.visibleFrame),NSMidY(display.visibleFrame)),1);
            place(text,he);
            settleDrag();
            NSCAssert(position == 3 && surface.floating && NSContainsRect(display.visibleFrame,onScreen(body.frame)),@"Floats on %@",display.localizedName);
        }
    }

    // The menu brings captions to its own display.
    for (NSScreen *display in NSScreen.screens) {
        screen = display;
        placeCaptions(0);
        gc_show(UTF8(text),UTF8(he),0,true,0,gc_now(),false,0,0);
        NSCAssert(NSEqualPoints(captionSpot(),dockSpot(display)),@"Notch on %@",display.localizedName);
        placeCaptions(3);
        gc_show(UTF8(text),UTF8(he),3,true,0,gc_now(),false,0,0);
        NSCAssert(NSContainsRect(display.visibleFrame,onScreen(body.frame)),@"Floating on %@",display.localizedName);
    }
    gc_hide();
    settleMotion();
    for (NSString *key in @[@"FloatingOrigin",@"NotchScreen"]) [defaults removeObjectForKey:key];
    [events removeAllObjects];
    screen = nil;
    position = 0;
    live = NO;
}
