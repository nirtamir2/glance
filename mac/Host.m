#import "Glance.h"
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

typedef struct { uint64_t kind, arg; } Event;
static NSStatusItem *item;
static NSPanel *panel;
static NSTextField *original, *translation;
static NSView *historyView;
static CGFloat floatingOffset, primaryHeight, secondaryHeight;
static NSView *body, *neck;
static NSTimer *timeout;
static NSMutableArray<NSArray *> *events;
static NSData *payload;
static BOOL live, starting, finishing, bilingual, blockedShortcut;
static NSUInteger position, language, lineCount;
static NSScreen *screen;
static EventHotKeyRef hotKey, historyKey;

#define BYTES(x) const uint8_t *x, size_t x##Len
static NSString *string(const uint8_t *b, size_t n) {
    return [[NSString alloc] initWithBytes:b length:n encoding:NSUTF8StringEncoding] ?: @"";
}

void post(Action action, uint64_t arg, NSString *text) {
    NSCAssert(NSThread.isMainThread, @"Main thread required");
    if (action == Partial && [events.lastObject.firstObject unsignedLongLongValue] == Partial)
        [events removeLastObject];
    [events addObject:@[@(action),@(arg),text ?: @""]];
    if (events.count == 1)
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
            modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

static NSTextField *label(CGFloat size, NSColor *color) {
    NSTextField *t = [NSTextField wrappingLabelWithString:@""];
    t.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    t.textColor = color;
    t.alignment = NSTextAlignmentLeft;
    t.maximumNumberOfLines = 2;
    t.lineBreakMode = NSLineBreakByWordWrapping;
    t.cell.truncatesLastVisibleLine = YES;
    t.selectable = NO;
    return t;
}

static CGFloat sampleHeight(NSTextField *field, NSString *sample) {
    field.stringValue = sample;
    CGFloat height = ceil([field.cell cellSizeForBounds:NSMakeRect(0,0,400,100)].height);
    field.stringValue = @"";
    return height;
}

static void preparePanel(void) {
    panel = [[NSPanel alloc] initWithContentRect:NSZeroRect
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.backgroundColor = NSColor.clearColor;
    panel.opaque = NO;
    panel.hasShadow = YES;
    panel.hidesOnDeactivate = NO;
    panel.level = NSStatusWindowLevel + 1;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    panel.movableByWindowBackground = YES;
    neck = NSView.new;
    neck.wantsLayer = YES;
    neck.layer.backgroundColor = NSColor.blackColor.CGColor;
    body = NSView.new;
    body.wantsLayer = YES;
    body.layer.cornerRadius = 18;
    body.layer.cornerCurve = kCACornerCurveContinuous;
    [panel.contentView addSubview:neck];
    [panel.contentView addSubview:body];
    original = label(21,NSColor.whiteColor);
    translation = label(19,[NSColor colorWithSRGBRed:0.76 green:0.74 blue:1.0 alpha:1]);
    primaryHeight = sampleHeight(original,@"A");
    secondaryHeight = sampleHeight(translation,@"א");
    [body addSubview:original];
    [body addSubview:translation];
    historyView = NSView.new;
    [body addSubview:historyView];
}

void gc_hide(void) {
    [timeout invalidate];
    timeout = nil;
    [panel orderOut:nil];
}

static void setLine(NSTextField *field, NSString *text) {
    BOOL rtl = [text rangeOfCharacterFromSet:
        [NSCharacterSet characterSetWithRange:NSMakeRange(0x590,0x70)]].location != NSNotFound;
    field.baseWritingDirection = rtl ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
    field.alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    field.stringValue = text;
}

static CGFloat lineHeight(NSTextField *field, CGFloat width) {
    return ceil([field.cell cellSizeForBounds:NSMakeRect(0,0,width,1000)].height);
}

// Keep complete words at the live edge, even when their glyphs are unusually wide.
static CGFloat fitLine(NSTextField *field, NSString *text, CGFloat width) {
    if (text.length > 180) {
        NSRange range = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(text.length-180,180)];
        text = [@"… " stringByAppendingString:[text substringWithRange:range]];
    }
    field.maximumNumberOfLines = 0;
    CGFloat height = 0;
    for (;;) {
        setLine(field,text);
        height = lineHeight(field,width);
        if (height <= 56 || text.length <= 3) break;
        NSRange space = [text rangeOfString:@" " options:0 range:NSMakeRange(3,text.length-3)];
        if (space.location == NSNotFound) break;
        text = [@"… " stringByAppendingString:[text substringFromIndex:NSMaxRange(space)]];
    }
    field.maximumNumberOfLines = 2;
    return MIN(56,height);
}

static CGFloat arrangeHistory(NSArray<NSString *> *rows, CGFloat inner) {
    historyView.subviews = @[];
    CGFloat y = 0;
    // Coordinates start at the bottom, so lay out newest first.
    for (NSInteger i = rows.count-1; i >= 0; i--) {
        if (!rows[i].length) continue;
        BOOL he = i % 2;
        NSTextField *row = label(he ? 16 : 18,he ? translation.textColor : NSColor.whiteColor);
        row.maximumNumberOfLines = 3;
        setLine(row,rows[i]);
        CGFloat h = lineHeight(row,inner);
        row.frame = NSMakeRect(0,y,inner,h);
        [historyView addSubview:row];
        y += h + (he ? 3 : 14);
    }
    NSTextField *heading = label(12,[NSColor colorWithWhite:0.68 alpha:1]);
    heading.stringValue = @"Look Back   ·   Release to return to live captions";
    heading.frame = NSMakeRect(0,y,inner,17);
    [historyView addSubview:heading];
    return y + 17;
}

static void render(NSString *text, NSString *he, BOOL draft, NSUInteger layout, BOOL reserve,
                   NSArray<NSString *> *history) {
    if (!screen || ![NSScreen.screens containsObject:screen]) screen = NSScreen.mainScreen;
    NSScreen *target = screen;
    if (layout == 0) {
        for (NSScreen *s in NSScreen.screens) if (s.safeAreaInsets.top > 0) { target = s; break; }
    }
    NSRect area = target.visibleFrame;
    BOOL dock = layout == 0;
    CGFloat inset = dock ? target.safeAreaInsets.top : 0;
    CGFloat width = MIN(NSWidth(area)-32,dock ? 618 : 706);
    CGFloat inner = width - 40;
    original.hidden = translation.hidden = history != nil;
    historyView.hidden = !history;
    original.textColor = draft ? [NSColor colorWithWhite:0.89 alpha:1] : NSColor.whiteColor;
    CGFloat first = history ? 0 : fitLine(original,text,inner);
    CGFloat second = he.length ? fitLine(translation,he,inner) : 0;
    // Reserve a translation baseline before the model replies. A wrapped line
    // grows down from the same top edge at the bottom and in floating mode.
    if (!he.length) {
        if (reserve) second = secondaryHeight;
        translation.stringValue = @"";
    }
    CGFloat h = history ? arrangeHistory(history,inner) + 26 : first + second + (second ? 32 : 26);
    // A single row of each language plus vertical insets and the interline gap.
    CGFloat anchor = primaryHeight + (second ? secondaryHeight + 32 : 26);
    floatingOffset = history ? 0 : MAX(0,h-anchor);
    CGFloat x = round(NSMidX(area) - width/2);
    CGFloat y = dock ? (inset ? NSMaxY(target.frame) - h - inset : NSMaxY(area) - h) :
                layout == 1 ? NSMinY(area)+MAX(12,60-floatingOffset) : NSMaxY(area)-h-26;
    if (layout == 3) {
        NSString *origin = [NSUserDefaults.standardUserDefaults stringForKey:@"FloatingOrigin"];
        NSPoint p = origin ? NSPointFromString(origin) : NSMakePoint(x, NSMinY(area)+118);
        x = MAX(NSMinX(area), MIN(p.x, NSMaxX(area)-width));
        y = MAX(NSMinY(area), MIN(p.y-floatingOffset, NSMaxY(area)-h));
    }
    panel.ignoresMouseEvents = layout != 3 || history;
    [panel setFrame:NSMakeRect(x,y,width,h+inset) display:NO];
    body.frame = NSMakeRect(0,0,width,h);
    body.layer.backgroundColor = dock ? NSColor.blackColor.CGColor : [NSColor colorWithWhite:0.055 alpha:0.94].CGColor;
    body.layer.borderWidth = dock ? 0 : 1;
    body.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.15].CGColor;
    body.layer.maskedCorners = dock ? kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner : 15;
    neck.hidden = !dock || !inset;
    CGFloat neckWidth = NSWidth(target.frame) - NSWidth(target.auxiliaryTopLeftArea) - NSWidth(target.auxiliaryTopRightArea);
    neck.frame = NSMakeRect((width-neckWidth)/2,h-1,neckWidth,inset+1);
    historyView.frame = NSMakeRect(20,13,inner,h-26);
    original.frame = NSMakeRect(20,h-13-first,inner,first);
    translation.frame = NSMakeRect(20,13,inner,second);
    [panel orderFrontRegardless];
    [timeout invalidate];
    if (history || starting) { timeout = nil; return; }
    timeout = [NSTimer scheduledTimerWithTimeInterval:live ? 6 : 4 repeats:NO block:^(NSTimer *t){ post(Hide,0,nil); }];
}

void gc_show(BYTES(text),BYTES(he),bool draft,uint64_t layout,bool reserve) {
    @autoreleasepool { render(string(text,textLen),string(he,heLen),draft,layout,reserve,nil); }
}

void gc_history(BYTES(rows),uint64_t layout) {
    @autoreleasepool {
        render(@"",@"",NO,layout,NO,[string(rows,rowsLen) componentsSeparatedByString:@"\n"]);
    }
}

static OSStatus keyHandler(EventHandlerCallRef next, EventRef event, void *user) {
    EventHotKeyID key;
    if (GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,sizeof(key),NULL,&key)
        || key.signature != 'Glnc') return eventNotHandledErr;
    BOOL down = GetEventKind(event) == kEventHotKeyPressed;
    if (key.id == 2) post(down ? LookBack : ReturnToLive,0,nil);
    else if (down) post(Toggle,0,nil);
    return noErr;
}

@interface GlanceDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@end
static GlanceDelegate *host;

@implementation GlanceDelegate
- (void)openControls:(NSButton *)sender {
    screen = item.button.window.screen ?: NSScreen.mainScreen;
    showControls(sender);
}
- (void)windowDidMove:(NSNotification *)notification {
    if (position == 3 && panel.visible && NSEvent.pressedMouseButtons)
        [NSUserDefaults.standardUserDefaults setObject:NSStringFromPoint(NSMakePoint(NSMinX(panel.frame),NSMinY(panel.frame)+floatingOffset)) forKey:@"FloatingOrigin"];
}

@end

uint64_t gc_open(void) {
    @autoreleasepool {
        NSArray *args = NSProcessInfo.processInfo.arguments;
        if (args.count >= 3 && [args[1] isEqual:@"--smoke"]) {
            exit(smokeTest(args[2],args.count>=4 ? [args[3] integerValue] : 0));
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        events = NSMutableArray.array;
        host = GlanceDelegate.new;
        NSApp.delegate = host;
        [NSApp finishLaunching];
        item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        prepareControls();
        item.button.target = host;
        item.button.action = @selector(openControls:);
        item.button.toolTip = @"Glance · Live captions";
        item.button.image = [NSImage imageWithSystemSymbolName:@"captions.bubble" accessibilityDescription:@"Glance"];
        EventTypeSpec keys[] = {{kEventClassKeyboard,kEventHotKeyPressed},{kEventClassKeyboard,kEventHotKeyReleased}};
        InstallApplicationEventHandler(keyHandler,2,keys,NULL,NULL);
        blockedShortcut = RegisterEventHotKey(kVK_ANSI_G,optionKey|cmdKey,(EventHotKeyID){'Glnc',1},
                                             GetApplicationEventTarget(),0,&hotKey) != noErr;
        preparePanel();
        panel.delegate = host;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSUInteger saved = [defaults integerForKey:@"Options"];
        if (![defaults boolForKey:@"Seen"]) {
            [defaults setBool:YES forKey:@"Seen"];
            render(@"Glance is in your menu bar",blockedShortcut ? @"Choose Start Captions to listen." : @"Press ⌥⌘G to start captions.",NO,saved%10,NO,nil);
        }
        return saved;
    }
}

uint64_t gc_now(void) { return NSProcessInfo.processInfo.systemUptime*1000; }

void gc_status(bool recording, bool preparing, bool stopping, uint64_t layout, uint64_t lang, bool showHe, uint64_t count) {
    @autoreleasepool {
        BOOL changed = starting != preparing || live != recording;
        starting = preparing;
        live = recording;
        if (changed) {
            item.button.image = [NSImage imageWithSystemSymbolName:recording ? @"waveform.circle.fill" : @"captions.bubble" accessibilityDescription:@"Glance"];
            item.button.contentTintColor = recording ? NSColor.systemIndigoColor : nil;
            item.button.toolTip = preparing ? @"Glance · Starting…" : recording ? @"Glance · Listening to system audio" : @"Glance · Live captions";
            if (preparing || recording) render(preparing ? @"Starting…" : @"Listening to system audio…", @"",NO,layout,NO,nil);
            if (recording) {
                if (RegisterEventHotKey(kVK_ANSI_B,optionKey|cmdKey,(EventHotKeyID){'Glnc',2},
                                        GetApplicationEventTarget(),0,&historyKey) != noErr) historyKey = NULL;
            } else if (historyKey) {
                UnregisterEventHotKey(historyKey);
                historyKey = NULL;
            }
        }
        if (finishing != stopping && stopping) gc_hide();
        if (position != layout || language != lang || bilingual != showHe)
            [NSUserDefaults.standardUserDefaults setInteger:layout+10*lang+(showHe ? 0 : 100) forKey:@"Options"];
        finishing = stopping;
        bilingual = showHe;
        position = layout;
        language = lang;
        lineCount = count;
        updateControls(live, starting, finishing, !blockedShortcut, historyKey != NULL, position, language, bilingual, lineCount);
    }
}

Event gc_next(void) {
    for (;;) {
        @autoreleasepool {
            if (events.count) {
                NSArray *event = events.firstObject;
                [events removeObjectAtIndex:0];
                payload = [event[2] dataUsingEncoding:NSUTF8StringEncoding];
                return (Event){[event[0] unsignedLongLongValue],[event[1] unsignedLongLongValue]};
            }
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantFuture
                                                  inMode:NSDefaultRunLoopMode dequeue:YES];
            if (event) [NSApp sendEvent:event];
            [NSApp updateWindows];
        }
    }
}

uint64_t gc_read(uint8_t *bytes, size_t capacity) {
    size_t n = MIN(payload.length,capacity);
    if (n) memcpy(bytes,payload.bytes,n);
    payload = nil;
    return n;
}

static void alert(NSString *text) {
    NSAlert *a = NSAlert.new;
    a.messageText = @"Glance";
    a.informativeText = text;
    [NSApp activate];
    [a runModal];
}

void gc_alert(BYTES(text)) { @autoreleasepool { alert(string(text,textLen)); } }

void gc_export(BYTES(bytes),bool save) {
    @autoreleasepool {
        NSString *text = string(bytes,bytesLen);
        if (!save) {
            [NSPasteboard.generalPasteboard clearContents];
            [NSPasteboard.generalPasteboard setString:text forType:NSPasteboardTypeString];
            return;
        }
        NSSavePanel *dialog = NSSavePanel.savePanel;
        dialog.nameFieldStringValue = @"Glance.txt";
        [NSApp activate];
        if ([dialog runModal] == NSModalResponseOK) {
            NSError *error = nil;
            if (![text writeToURL:dialog.URL atomically:YES encoding:NSUTF8StringEncoding error:&error])
                alert(error.localizedDescription);
        }
    }
}
