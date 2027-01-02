#import "Glance.h"
#import "Languages.h"
#import "CaptionStream.h"
#import "CaptionFlow.h"
#import "PanelMotion.h"
#import "Surface.h"
#import "Phrases.h"
#import "Notch.h"
#import "Copilot.h"
#import "Saving.h"
#import "QuickActions.h"
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

typedef struct { uint64_t kind, arg; } Event;
static NSStatusItem *item;
static CaptionPanel *panel;
static CaptionDrag *drag;
static CaptionPanel *stub;
static NSPanel *dockOutline;
static CaptionBar *captionBar;
static LiveButton *liveButton, *pauseButton;
static ReturnButton *returnButton;
static BOOL barShown = YES;
static NSTimer *advance;
static CFTimeInterval correctionDeadline;
static uint64_t displayedIndex, seenAt;
static BOOL hasPhrase, handlingShortcut, keyboardAction;
static CGFloat cameraInset;
static PanelMotion *panelMotion;
static AudioSource audioSource;
static NSTextField *original, *translation;
static CaptionStream *speechStream, *translationStream;
static NSTimer *previewStep;
static CaptionFlow *sourceFlow, *targetFlow;
static CGFloat primaryHeight, secondaryHeight;
static NSUInteger reviewState;
static uint64_t leftNotchAt;
static BOOL reading;
static NSTimeInterval pressed;
static NSView *body;
static CaptionSurface *surface;
static NSTimer *menuWatch;
static NSTimer *timeout;
static NSMutableArray<NSArray *> *events;
static NSData *payload;
static BOOL live, starting, finishing, bilingual, blockedShortcut;
static NSUInteger position, language, lineCount;
// The languages of the phrase on screen and of the latest speech on either side.
static NSUInteger shownLanguage, heardLanguage;
static BOOL noMicrophone;
static NSScreen *screen;
static EventHotKeyRef hotKey, historyKey, suggestKey;
static ReplyButton *replyButton;
static ReplyLine *replyLine;
// Replies stay on across turns. At most one request is in flight.
static BOOL replying, repliesHalted, sampleReady;
static ReplyRequest *reply;
static ReplyState replyState;
static NSString *replyProvider, *suggestion, *meaning, *conversation, *heardWords;
static NSUInteger conversationStart, replyTurn, replyFailures;
static NSMutableArray<NSArray *> *offers;
static NSTimer *turnTimer;
static CGFloat replyHeight;
// The notch is always as wide as its captions. Floating captions match, so
// they keep their size and words on the way between the two.
static const CGFloat captionWidth = 440;
// Room around them to stretch, and for the controls of floating captions.
static const CGFloat sideRoom = 18, lowerRoom = 44;
static void toggleReplies(void);
static BOOL pointerEvent(NSEvent *event, NSPoint cursor);
static void followDrag(void);
static void tearOff(void);
static void stopDrag(void);
static void returnCaptions(void);
static void updateReplyShortcut(void);

#define BYTES(x) const uint8_t *x, size_t x##Len
static NSString *string(const uint8_t *b, size_t n) {
    return [[NSString alloc] initWithBytes:b length:n encoding:NSUTF8StringEncoding] ?: @"";
}

void post(Action action, uint64_t arg, NSString *text) {
    NSCAssert(NSThread.isMainThread, @"Main thread required");
    if (action == Partial && [events.lastObject.firstObject unsignedLongLongValue] == Partial)
        [events removeLastObject];
    // The queue wakes AppKit with a synthetic event. Capture the input
    // before that event replaces the shortcut that triggered the action.
    NSEventType type = NSApp.currentEvent.type;
    BOOL keyboard = handlingShortcut || type == NSEventTypeKeyDown || type == NSEventTypeKeyUp;
    [events addObject:@[@(action),@(arg),text ?: @"",@(keyboard)]];
    if (events.count == 1)
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
            modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

static NSTextField *label(CGFloat size, NSColor *color) {
    NSTextField *t = [NSTextField wrappingLabelWithString:@""];
    t.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    t.textColor = color;
    t.alignment = NSTextAlignmentLeft;
    t.maximumNumberOfLines = 0;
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

static NSView *viewport(NSTextField *field) {
    NSView *clip = NSView.new;
    clip.clipsToBounds = YES;
    [clip addSubview:field];
    return clip;
}

@interface LiveAction : NSObject
@end
@implementation LiveAction
+ (void)ask:(id)sender { toggleReplies(); }
+ (void)jump:(id)sender { post(ReturnToLive,0,nil); }
+ (void)pause:(id)sender { post(LookBack,0,nil); }
+ (void)dock:(id)sender { returnCaptions(); }
@end

static id overlay(Class kind, NSWindowLevel level) {
    NSPanel *window = [[kind alloc] initWithContentRect:NSZeroRect
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    window.backgroundColor = NSColor.clearColor;
    window.opaque = NO;
    window.animationBehavior = NSWindowAnimationBehaviorNone;
    window.hidesOnDeactivate = NO;
    window.ignoresMouseEvents = YES;
    window.level = level;
    window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    return window;
}

static id control(Class kind, NSString *title, NSString *help, SEL action) {
    NSButton *button = [kind buttonWithTitle:title target:LiveAction.class action:action];
    button.bordered = NO;
    button.hidden = YES;
    button.toolTip = help;
    [button setAccessibilityLabel:help];
    return button;
}

static void preparePanel(void) {
    panelMotion = PanelMotion.new;
    panelMotion.pointerOnly = YES;
    panel = overlay(CaptionPanel.class,NSStatusWindowLevel + 1);
    panel.hasShadow = YES;
    panel.pointer = ^(NSEvent *event, NSPoint cursor) { return pointerEvent(event,cursor); };
    panel.navigate = ^(NSInteger step) {
        if (step < 0 && (reviewState & CanRewind)) post(PreviousCaption,1,nil);
        if (step > 0 && reading) post(NextCaption,1,nil);
    };
    surface = CaptionSurface.new;
    surface.wantsLayer = YES;
    panel.contentView = surface;
    body = NSView.new;
    body.wantsLayer = YES;
    [surface addSubview:body];
    surface.captionBody = body;
    captionBar = CaptionBar.new;
    [surface addSubview:captionBar];
    liveButton = control(LiveButton.class,@"Live",@"Return to live captions",@selector(jump:));
    pauseButton = control(LiveButton.class,@"",@"Pause reading",@selector(pause:));
    pauseButton.pauses = YES;
    replyButton = control(ReplyButton.class,@"",@"Suggest replies",@selector(ask:));
    for (NSView *view in @[pauseButton,liveButton,replyButton]) [captionBar addSubview:view];
    returnButton = control(ReturnButton.class,@"",@"Return to the top of this screen",@selector(dock:));
    replyLine = [[ReplyLine alloc] initWithFrame:NSZeroRect];
    replyLine.stop.target = LiveAction.class;
    replyLine.stop.action = @selector(ask:);
    replyLine.hidden = YES;
    replyButton.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
    [surface addSubview:replyLine];
    [surface addSubview:returnButton];
    drag = CaptionDrag.new;
    drag.moved = ^{ followDrag(); };
    drag.tore = ^{ tearOff(); };
    stub = overlay(CaptionPanel.class,NSStatusWindowLevel);
    stub.contentView = CaptionSurface.new;
    stub.contentView.wantsLayer = YES;
    dockOutline = overlay(NSPanel.class,NSStatusWindowLevel);
    dockOutline.contentView = DockOutline.new;
    original = label(19,NSColor.whiteColor);
    translation = label(17,[NSColor colorWithSRGBRed:0.76 green:0.74 blue:1.0 alpha:1]);
    primaryHeight = sampleHeight(original,@"A\nA");
    secondaryHeight = sampleHeight(translation,@"א\nא");
    speechStream = [[CaptionStream alloc] initWithField:original translation:NO];
    translationStream = [[CaptionStream alloc] initWithField:translation translation:YES];
    [body addSubview:viewport(original)];
    [body addSubview:viewport(translation)];
    sourceFlow = [[CaptionFlow alloc] initWithField:original];
    targetFlow = [[CaptionFlow alloc] initWithField:translation];
}

// Reuse the notch hover check. Redrawing the held translation must not
// restart the grace period. Pass the departure time on the recognition clock.
static void checkReviewExit(BOOL inside, uint64_t now) {
    if (inside || !reading || !(reviewState & ScrollReview)) {
        leftNotchAt = 0;
    } else if (!leftNotchAt) {
        leftNotchAt = now;
    } else if (now - leftNotchAt >= 2000) {
        post(ReviewExpired,leftNotchAt,nil);
        leftNotchAt = 0;
    }
}

static NSRect onScreen(NSRect rect) {
    return [panel convertRectToScreen:[surface convertRect:rect toView:nil]];
}

// Quiet notches, click-through layouts and a preview that is still playing
// can't be dragged.
static BOOL grabbable(void) {
    return panel.visible && !panelMotion.closing && !previewStep && (surface.docked ? hasPhrase || sampleReady : surface.floating);
}

static void showBar(BOOL shown) {
    if (barShown == shown) return;
    barShown = shown;
    BOOL still = surface.docked || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = still ? 0 : .15;
        captionBar.animator.alphaValue = shown;
    } completionHandler:^{ [panel invalidateShadow]; }];
}

// The notch handles the scroll locally. Option bypasses it so the underlying
// menu bar and the app below remain reachable without a global event monitor.
static void revealMenuAt(NSPoint cursor, NSEventModifierFlags flags) {
    if (drag.phase != DragIdle) return; // The pointer belongs to the drag.
    BOOL movable = surface.docked || surface.floating;
    BOOL inside = NSPointInRect(cursor,movable ? onScreen(surface.docked ? surface.canvas : body.frame) : panel.frame);
    BOOL beside = !inside && NSPointInRect(cursor,panel.frame);
    BOOL bypass = inside && (flags & NSEventModifierFlagOption) && !(flags & NSEventModifierFlagCommand);
    BOOL reveal = bypass && cameraInset > 0 && cursor.y >= NSMaxY(panel.frame)-cameraInset;
    if (surface.docked) {
        BOOL onStop = replying && !hasPhrase && NSPointInRect(cursor,onScreen(captionBar.frame));
        panel.ignoresMouseEvents = (!grabbable() && !onStop) || bypass || beside;
    } else if (surface.floating) {
        // Reach the controls without crossing the gap in a hurry.
        NSRect bar = NSInsetRect(captionBar.frame,-30,0);
        bar.size.height = NSMinY(body.frame)-NSMinY(bar);
        BOOL below = barShown && NSPointInRect(cursor,onScreen(bar));
        showBar(reading || inside || below);
        panel.ignoresMouseEvents = beside && !below && !NSPointInRect(cursor,onScreen(returnButton.frame));
    } else {
        // Only live controls intercept clicks in the top and bottom layouts.
        NSView *hit = [surface hitTest:[panel convertPointFromScreen:cursor]];
        panel.ignoresMouseEvents = bypass || replyLine.hidden ||
            ![hit isKindOfClass:ReplyButton.class] || ![(NSButton *)hit isEnabled];
    }
    liveButton.hidden = !movable || !reading || reveal;
    pauseButton.hidden = !movable || !live || finishing || !hasPhrase || reading || reveal;
    replyButton.hidden = !surface.replyButton || reveal;
    BOOL hint = inside && !bypass && panel.scrollEnabled && !reading && (reviewState & CanRewind);
    if (surface.showHint != hint || surface.revealMenu != reveal) {
        if (surface.revealMenu != reveal) [panel invalidateShadow];
        surface.revealMenu = reveal;
        surface.showHint = hint;
        surface.needsDisplay = YES;
    }
    if (surface.docked && (reading || leftNotchAt)) {
        uint64_t now = NSProcessInfo.processInfo.systemUptime*1000;
        checkReviewExit(inside,now);
        if (!reading) return;
        uint64_t seconds = now > seenAt ? (now - seenAt)/1000 : 0;
        if (surface.secondsBehind != seconds) {
            surface.secondsBehind = seconds;
            surface.needsDisplay = YES;
        }
    }
}

static void watchMenu(BOOL enabled) {
    if (!enabled) {
        leftNotchAt = 0;
        surface.meter = nil;
        [menuWatch invalidate];
        menuWatch = nil;
        surface.revealMenu = surface.showHint = NO;
        liveButton.hidden = pauseButton.hidden = YES;
    } else {
        revealMenuAt(NSEvent.mouseLocation,NSEvent.modifierFlags);
        if (!menuWatch) menuWatch = [NSTimer scheduledTimerWithTimeInterval:0.055 repeats:YES
            block:^(NSTimer *timer) {
                revealMenuAt(NSEvent.mouseLocation,NSEvent.modifierFlags);
                if (surface.docked && live && !reading && !starting && !finishing &&
                    !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
                    if (!surface.meter) surface.meter = InputBars.new;
                    if ([surface.meter sample:captionLevel()]) surface.needsDisplay = YES;
                } else if (surface.meter) {
                    surface.meter = nil;
                    surface.needsDisplay = YES;
                }
            }];
    }
}

static void resetStreams(void) {
    [previewStep invalidate];
    previewStep = nil;
    [speechStream reset];
    [translationStream reset];
}

// A turn owns its pause, provider callbacks and local translation. Cancel them
// together without losing conversation history or turning off live replies.
static void cancelReplyTurn(void) {
    replyTurn++;
    [turnTimer invalidate];
    turnTimer = nil;
    [reply cancel];
    reply = nil;
}

static void clearReplies(void) {
    cancelReplyTurn();
    suggestion = meaning = nil;
    replyState = ReplyWaiting;
    replying = repliesHalted = NO;
    replyProvider = conversation = heardWords = nil;
    offers = nil;
    replyFailures = 0;
    replyHeight = 0;
    [replyLine clear];
}

static void clearOverlay(void) {
    stopDrag();
    clearReplies();
    if (sampleReady) {
        sampleReady = NO;
        updateReplyShortcut();
    }
    replyButton.hidden = YES;
    surface.replyButton = NO;
    reading = NO;
    correctionDeadline = 0;
    [advance invalidate];
    advance = nil;
    hasPhrase = NO;
    panel.scrollEnabled = NO;
    resetStreams();
    watchMenu(NO);
    [timeout invalidate];
    timeout = nil;
}

static void refreshAfter(NSTimeInterval interval) {
    [advance invalidate];
    advance = nil;
    if (interval > 0)
        advance = [NSTimer scheduledTimerWithTimeInterval:interval repeats:NO
            block:^(NSTimer *timer) { post(AdvancePhrase,0,nil); }];
}

static void clearInk(void) {
    [sourceFlow reset];
    [targetFlow reset];
    original.stringValue = translation.stringValue = @"";
}

static void closeOverlay(void) {
    [panel orderOut:nil];
    clearInk();
    [panelMotion reset:surface];
}

void gc_hide(void) {
    clearOverlay();
    if (surface.docked) {
        panel.ignoresMouseEvents = YES;
        [surface showNotch:NotchClosed animated:!keyboardAction completion:^{ closeOverlay(); }];
    } else {
        [panelMotion dismiss:surface completion:^{ closeOverlay(); }];
    }
}

BOOL rightToLeft(NSString *text) {
    NSCharacterSet *letters = NSCharacterSet.letterCharacterSet;
    for (NSUInteger i=0; i<text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if ([letters characterIsMember:c])
            return (c >= 0x590 && c <= 0x8ff) || (c >= 0xfb1d && c <= 0xfdff) || (c >= 0xfe70 && c <= 0xfeff);
    }
    return NO;
}

static CGFloat headerHeight(NSScreen *display) { return MAX(display.safeAreaInsets.top,30); }

// The top left corner of captions that hang from the notch, or from the menu
// bar on a display without one.
static NSPoint dockSpot(NSScreen *display) {
    NSRect area = display.safeAreaInsets.top > 0 ? display.frame : display.visibleFrame;
    return NSMakePoint(round(NSMidX(area)-captionWidth/2),NSMaxY(area)-headerHeight(display));
}

static void checkScreen(void) {
    if (!screen || ![NSScreen.screens containsObject:screen]) screen = NSScreen.mainScreen;
}

// The display you last docked on, then the one with a camera.
static NSScreen *dockScreen(void) {
    checkScreen();
    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:@"NotchScreen"];
    NSScreen *camera = nil;
    for (NSScreen *s in NSScreen.screens) {
        if ([s.localizedName isEqual:saved]) return s;
        if (!camera && s.safeAreaInsets.top > 0) camera = s;
    }
    return camera ?: screen;
}

BOOL captionsActive(void) { return live || starting || finishing; }

// Quick actions report beside the captions, never through them. The panel is
// created on first use and grows out of the notch or the open captions.
static NSPanel *quickPanel;
static NSTimer *quickExpiry;
static NSTextField *quickStatus, *quickHint, *spokenPreview, *translatedPreview;
@interface DictationMeter : NSImageView
@property InputBars *bars;
@end
@implementation DictationMeter
- (void)drawRect:(NSRect)dirty {
    if (!_bars) { [super drawRect:dirty]; return; }
    [self.contentTintColor setFill];
    [_bars drawAt:NSMakePoint(0,NSMidY(self.bounds))];
}
@end

static DictationMeter *quickMic;
static NSTimer *levelTimer;
static BOOL waitingForWords;
static CaptionStream *spokenStream, *translatedStream;

static void prepareQuickPanel(void) {
    [quickExpiry invalidate];
    quickExpiry = nil;
    if (quickPanel) return;
    quickPanel = overlay(NSPanel.class,NSStatusWindowLevel + 1);
    NSView *tile = NSView.new;
    tile.wantsLayer = YES;
    tile.layer.backgroundColor = NSColor.blackColor.CGColor;
    tile.layer.cornerRadius = 16;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    tile.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    quickPanel.contentView = tile;
    quickMic = [DictationMeter imageViewWithImage:[NSImage imageWithSystemSymbolName:@"waveform" accessibilityDescription:nil]];
    quickMic.contentTintColor = [NSColor colorWithSRGBRed:.77 green:.75 blue:1 alpha:1];
    [tile addSubview:quickMic];
    quickStatus = [NSTextField labelWithString:@""];
    quickStatus.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    quickHint = [NSTextField labelWithString:@""];
    quickHint.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    quickHint.textColor = [NSColor colorWithWhite:.72 alpha:1];
    quickHint.alignment = NSTextAlignmentRight;
    spokenPreview = [NSTextField labelWithString:@""];
    spokenPreview.font = [NSFont systemFontOfSize:17 weight:NSFontWeightMedium];
    spokenPreview.textColor = NSColor.whiteColor;
    translatedPreview = [NSTextField labelWithString:@""];
    translatedPreview.font = spokenPreview.font;
    translatedPreview.textColor = [NSColor colorWithSRGBRed:.47 green:.9 blue:.72 alpha:1];
    for (NSTextField *field in @[quickStatus,quickHint,spokenPreview,translatedPreview]) {
        field.lineBreakMode = field == spokenPreview || field == translatedPreview ?
            NSLineBreakByTruncatingHead : NSLineBreakByTruncatingTail;
        [tile addSubview:field];
    }
    spokenStream = [[CaptionStream alloc] initWithField:spokenPreview translation:NO];
    translatedStream = [[CaptionStream alloc] initWithField:translatedPreview translation:YES];
}

static CGFloat quickWidth, quickHeight;
static CGFloat sizeQuickPanel(CGFloat width, CGFloat height) {
    quickWidth = width;
    quickHeight = height;
    NSScreen *display = dockScreen();
    CGFloat camera = display.safeAreaInsets.top, top = dockSpot(display).y;
    width = MIN(width,NSWidth(display.frame)-32);
    // Leave room for the caption, even when it grows to include replies.
    BOOL separate = captionsActive();
    quickPanel.contentView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner |
        (separate ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : 0);
    if (separate) {
        NSRect area = display.visibleFrame;
        camera = 0;
        top = NSMinY(area)+24+height;
        NSRect below = NSMakeRect(NSMidX(area)-width/2,top-height,width,height+12);
        if (NSIntersectsRect(below,onScreen(surface.canvas))) top = NSMaxY(area)-24;
    } else if (panel.visible && surface.docked && !panelMotion.closing) {
        if (surface.notchState == NotchExpanded) top = NSMinY(onScreen(surface.canvas))+notchBleed;
        camera = 0;
    } else if (!camera) top += headerHeight(display);
    else width = MAX(width,NSWidth(display.frame)-NSWidth(display.auxiliaryTopLeftArea)-NSWidth(display.auxiliaryTopRightArea)+24);
    NSRect frame = NSMakeRect(round(NSMidX(display.frame)-width/2),top-height,width,height+camera);
    if (!NSEqualRects(frame,quickPanel.frame)) [quickPanel setFrame:frame display:NO];
    return width;
}

void showStatus(NSString *text, BOOL busy) {
    prepareQuickPanel();
    [levelTimer invalidate];
    levelTimer = nil;
    quickMic.bars = nil;
    [spokenStream reset];
    [translatedStream reset];
    spokenPreview.stringValue = translatedPreview.stringValue = @"";
    quickHint.hidden = quickMic.hidden = spokenPreview.hidden = translatedPreview.hidden = YES;
    quickStatus.stringValue = text;
    quickStatus.alignment = NSTextAlignmentCenter;
    quickStatus.textColor = busy ? quickMic.contentTintColor : NSColor.whiteColor;
    CGFloat width = sizeQuickPanel(MAX(220,ceil(quickStatus.intrinsicContentSize.width)+40),30);
    quickStatus.frame = NSMakeRect(16,8,width-32,16);
    [quickPanel orderFrontRegardless];
    if (!busy) quickExpiry = [NSTimer scheduledTimerWithTimeInterval:text.length > 30 ? 4 : 2 repeats:NO block:^(NSTimer *timer) {
        quickExpiry = nil;
        [quickPanel orderOut:nil];
    }];
}

static void updatePreview(NSTextField *field, CaptionStream *stream, NSString *text) {
    if ([field.stringValue isEqual:text]) return;
    BOOL rtl = rightToLeft(text);
    field.baseWritingDirection = rtl ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
    field.alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    field.stringValue = text;
    [stream updateAnimated:YES];
}

static void refreshDictationLevel(void) {
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        if (quickMic.bars) {
            quickMic.bars = nil;
            quickMic.needsDisplay = YES;
        }
    } else {
        if (!quickMic.bars) quickMic.bars = InputBars.new;
        if ([quickMic.bars sample:dictationLevel()]) quickMic.needsDisplay = YES;
    }
    if (waitingForWords) updatePreview(spokenPreview,spokenStream,
        dictationSilent() ? @"No mic signal · Check your input" : @"Listening…");
}

// A fixed row per language keeps the newest words in view without resizing on
// every partial. Only the final text is ever sent to the destination app.
void showDictation(NSString *words, NSString *translated, NSString *target, NSString *hint, BOOL recording) {
    prepareQuickPanel();
    CGFloat height = target ? 96 : 70;
    CGFloat width = sizeQuickPanel(captionWidth,height);
    quickHint.hidden = quickMic.hidden = spokenPreview.hidden = NO;
    translatedPreview.hidden = !target;
    quickMic.frame = NSMakeRect(16,height-26,18,18);
    quickStatus.textColor = quickMic.contentTintColor;
    quickStatus.alignment = NSTextAlignmentLeft;
    quickStatus.stringValue = target ? [@"Dictate → " stringByAppendingString:targetNames()[target]] : @"Dictation";
    quickHint.stringValue = [hint stringByAppendingString:@"  ·  Esc to cancel"];
    CGFloat hintWidth = MIN(ceil(quickHint.intrinsicContentSize.width)+4,width*.56);
    quickStatus.frame = NSMakeRect(38,height-25,width-hintWidth-60,16);
    quickHint.frame = NSMakeRect(width-16-hintWidth,height-25,hintWidth,16);
    spokenPreview.frame = NSMakeRect(16,height-56,width-32,23);
    translatedPreview.frame = NSMakeRect(16,14,width-32,23);
    waitingForWords = !words.length;
    if (recording && !levelTimer) {
        levelTimer = [NSTimer scheduledTimerWithTimeInterval:.055 repeats:YES block:^(NSTimer *timer) {
            refreshDictationLevel();
        }];
    } else if (!recording) {
        [levelTimer invalidate];
        levelTimer = nil;
        quickMic.bars = nil;
        quickMic.needsDisplay = YES;
    }
    if (words.length || !recording) updatePreview(spokenPreview,spokenStream,words.length ? words : @"Finishing…");
    else refreshDictationLevel();
    updatePreview(translatedPreview,translatedStream,target && words.length ? translated ?: @"" : @"");
    if (!quickPanel.visible) [quickPanel orderFrontRegardless];
}

// Saved by the bottom left corner without replies, which grow downwards.
static NSPoint floatingSpot(CGFloat captions, CGFloat height, NSScreen **display) {
    checkScreen();
    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:@"FloatingOrigin"];
    NSRect area = screen.visibleFrame;
    NSPoint p = saved ? NSPointFromString(saved) : NSMakePoint(round(NSMidX(area)-captionWidth/2),NSMinY(area)+118);
    p.y += captions;
    NSSize size = NSMakeSize(captionWidth,height);
    NSArray<NSScreen *> *screens = NSScreen.screens;
    CaptionArea areas[MAX(1,screens.count)];
    for (NSUInteger i=0; i<screens.count; i++) areas[i] = (CaptionArea){screens[i].visibleFrame};
    *display = saved && screens.count ? screens[nearestArea(p,size,areas,screens.count)] : screen;
    return keepInside(p,size,(*display).visibleFrame);
}

// In the notch the buttons sit at the right end of the header. Floating
// captions get them in a bar below, next to the languages.
static void placeControls(CGFloat height, CGFloat inset) {
    BOOL floating = surface.floating;
    CGFloat x = floating ? 5 : 0, h = floating ? 34 : 30;
    pauseButton.hidden = !(surface.docked || floating) || !live || finishing || !hasPhrase || reading;
    pauseButton.title = floating ? @"Pause" : @"";
    pauseButton.toolTip = historyKey ? @"Pause reading  ⌥⌘B" : @"Pause reading";
    liveButton.hidden = !(surface.docked || floating) || !reading;
    replyButton.hidden = !surface.replyButton;
    for (NSButton *button in @[pauseButton,liveButton,replyButton]) {
        if (button.hidden) continue;
        CGFloat w = button == replyButton ? replyButton.titleWidth : button == liveButton ? 66 : floating ? 72 : 28;
        button.frame = NSMakeRect(x,(h-30)/2,w,30);
        button.needsDisplay = YES;
        x += w;
    }
    surface.trailing = surface.docked && x ? x+1 : 0;
    captionBar.floating = floating;
    captionBar.languages = surface.languages;
    if (floating) {
        CGFloat w = x+(x > 5 ? 8 : 9)+ceil([surface.languages sizeWithAttributes:languageStyle(1)].width)+13;
        captionBar.frame = NSMakeRect(round(NSMidX(body.frame)-w/2),NSMinY(body.frame)-8-h,w,h);
        returnButton.frame = NSMakeRect(NSMaxX(body.frame)-19,NSMaxY(body.frame)-19,30,30);
    } else {
        // Line up the last circle with the margin on the other side.
        CGFloat left = NSMaxX(surface.canvas)-shoulder-14+5-x;
        if (replyButton.title.length) left = ceil(NSMidX(surface.canvas)+surface.cameraWidth/2)+5;
        captionBar.frame = NSMakeRect(left,height+floor((inset-h)/2),x,h);
    }
    captionBar.needsDisplay = YES;
    returnButton.hidden = !floating || drag.held;
}

static void render(NSString *text, NSString *translated, BOOL stream, NSUInteger layout, BOOL dual) {
    if (!stream) resetStreams();
    checkScreen();
    // Speech goes on while the captions are between places.
    BOOL carried = drag.phase >= DragCarry;
    if (carried) layout = 3;
    BOOL dock = layout == 0, floating = layout == 3, movable = dock || floating;
    BOOL compact = dock && !text;
    BOOL strip = !dock && !text && replying;
    BOOL changingPlacement = surface.docked != dock;
    if (changingPlacement) [panelMotion reset:surface];
    CGFloat width = movable ? captionWidth : MIN(NSWidth(screen.visibleFrame)-32,706);
    if (strip) width = 294;
    CGFloat pad = movable ? shoulder : 0, bleed = movable ? notchBleed : 0;
    CGFloat inner = width - 48;
    BOOL rtl = rightToLeft(text);

    // Reserve independent, top-aligned line boxes for the entire speech turn.
    // The panel never measures its size from a draft, translation or history.
    CGFloat first = primaryHeight, second = dual ? secondaryHeight : 0;
    CGFloat insetY = 10;
    NSString *status = nil;
    CGFloat extra = 0;
    if (replying) {
        status = [NSString stringWithFormat:@"%@ · %@",repliesHalted ? @"Replies paused" : @"Live replies",replyProvider];
        if (!compact) {
            NSString *answer = strip ? nil : reading ? @"Return to Live for suggestions" : suggestion;
            ReplyState state = reading ? ReplyWaiting : replyState;
            extra = [replyLine show:answer translation:dual && !reading && !strip ? meaning : nil state:state
                             status:status width:inner minimum:strip ? 0 : replyHeight];
        }
    }
    replyHeight = extra;
    CGFloat h = strip ? extra : first + second + 2*insetY + (dual ? 4 : 0) + extra;
    // Keep the outgoing captions in place while the notch fades their ink.
    if (compact && replying && surface.docked && !body.hidden) h = NSHeight(body.frame);
    NSScreen *target = screen;
    NSPoint spot;
    if (dock) {
        target = dockScreen();
        spot = dockSpot(target);
    } else if (floating) {
        spot = floatingSpot(h-extra,h,&target);
        if (strip) spot.x += (captionWidth-width)/2;
        if (carried) spot = drag.spot;
    } else {
        NSRect area = target.visibleFrame;
        spot = NSMakePoint(round(NSMidX(area)-width/2),layout == 1 ? NSMinY(area)+60+h : NSMaxY(area)-26);
    }
    cameraInset = dock ? target.safeAreaInsets.top : 0;
    // Tearing off and docking keep the size of the window, so nothing flickers.
    CGFloat inset = carried ? surface.menuHeight : movable ? headerHeight(target) : 0;
    surface.canvas = NSMakeRect(0,0,width+2*pad,h+inset+bleed);
    CGFloat side = movable ? sideRoom : 0, below = movable ? lowerRoom : 0;
    NSRect frame = NSMakeRect(spot.x-pad-side,spot.y-h-bleed-below,
                              NSWidth(surface.canvas)+2*side,NSHeight(surface.canvas)+below);
    if (!NSEqualRects(panel.frame,frame)) [panel setFrame:frame display:NO];
    [surface setBoundsOrigin:NSMakePoint(-side,-below)];
    surface.docked = dock;
    if (quickPanel.visible && captionsActive()) sizeQuickPanel(quickWidth,quickHeight);
    surface.floating = floating && !strip;
    surface.menuHeight = inset;
    surface.cameraWidth = cameraInset ? NSWidth(target.frame)-NSWidth(target.auxiliaryTopLeftArea)-NSWidth(target.auxiliaryTopRightArea) : 0;
    surface.reviewing = reading;
    surface.showModeWhenQuiet = starting || (compact && replying);
    panel.scrollEnabled = dock && hasPhrase && live;
    panel.ignoresMouseEvents = dock ? !(hasPhrase || sampleReady || replying) : !floating;
    surface.replyButton = replying ? compact : movable && (sampleReady || (live && hasPhrase && !finishing)) && ReplyModel.current.enabled;
    // Split the quiet status around the camera, even for long provider names.
    replyButton.title = replying && compact ? replyProvider : @"";
    NSString *title = replying ? @"Stop live replies" : @"Start live replies";
    replyButton.toolTip = suggestKey ? [title stringByAppendingString:@"  ⌥⌘A"] : title;
    replyLine.stop.toolTip = replyButton.toolTip;
    [replyButton setAccessibilityLabel:replyButton.title.length ? [NSString stringWithFormat:@"%@, %@",status,title] : title];
    surface.mode = reading ? @"Paused" : starting ? @"Starting…" : !live ? @"Preview" :
                   audioSource == SystemSound || noMicrophone ? @"Mac audio" : audioSource == Microphone ? @"Mic" : @"Mac + mic";
    LanguageChoice *choice = LanguageChoice.current;
    BOOL several = choice.sources.count > 1;
    NSString *from = several && !text.length ? @"AUTO" : speechBase(several ? speechCodes()[shownLanguage] : choice.source).uppercaseString;
    NSString *to = [choice.target componentsSeparatedByString:@"-"].firstObject.uppercaseString;
    surface.languages = dual && ![from isEqual:to] ? [NSString stringWithFormat:@"%@ → %@",from,to] : from;
    if (compact && replying) {
        surface.languages = @"";
        surface.mode = repliesHalted ? @"Replies paused" : @"Live replies";
    }
    // Stretched captions move inside the window. It stays where it is.
    NSPoint pull = drag.offset;
    surface.pull = NSMakePoint(pull.x,-pull.y);
    if (!compact) {
        body.frame = NSMakeRect(pad+pull.x,bleed+pull.y,width,h);
        replyLine.frame = NSMakeRect(pad+24+pull.x,bleed+pull.y,inner,extra);
    }
    replyLine.hidden = !replying || compact;
    placeControls(bleed+h,inset);
    if (dock) showBar(YES);
    watchMenu(movable || replying);
    surface.needsDisplay = YES;
    if (dock) {
        BOOL animate = !keyboardAction && !reading && (live || starting || stream) &&
                       (!panel.visible || !changingPlacement);
        [surface showNotch:compact ? NotchListening : NotchExpanded animated:animate
                completion:compact ? ^{ clearInk(); } : NULL];
        if (!panel.visible) [panel orderFrontRegardless];
    } else if (changingPlacement) {
        [surface showNotch:NotchClosed animated:NO completion:nil];
    }
    // Retain the outgoing ink only for the collapse. No word layout or
    // timeout is needed until speech actually arrives.
    if (compact) return;
    original.superview.hidden = translation.superview.hidden = strip;
    original.superview.frame = NSMakeRect(24,h-insetY-first,inner,first);
    translation.superview.frame = NSMakeRect(24,insetY+extra,inner,second);
    original.frame = original.superview.bounds;
    translation.frame = translation.superview.bounds;
    BOOL changed = [sourceFlow show:text ?: @"" width:inner rtl:rtl];
    BOOL changedTarget = [targetFlow show:dual && translated ? translated : @"" width:inner rtl:rightToLeft(translated)];
    // After a resume, prime the word clocks at full contrast. Otherwise
    // the next partial would animate all the existing words again.
    if (!stream || changed) [speechStream updateAnimated:stream];
    if (!stream || changedTarget) [translationStream updateAnimated:stream];
    if (!dock && (!panel.visible || panelMotion.closing)) {
        [panel orderFrontRegardless];
        [panelMotion show:surface from:NSMakePoint(NSMidX(surface.bounds),NSMidY(surface.bounds))];
    }
    if (movable || replying) revealMenuAt(NSEvent.mouseLocation,NSEvent.modifierFlags);
    // Reply tokens and translations don't count as new speech.
    if (live && replying && timeout.valid && !reading && !strip && !advance) return;
    [timeout invalidate];
    if (strip || (replying && sampleReady) || reading || starting || advance || drag.phase != DragIdle) { timeout = nil; return; }
    timeout = [NSTimer scheduledTimerWithTimeInterval:live ? 6 : 4 repeats:NO block:^(NSTimer *t){ post(Hide,0,nil); }];
}

// Active replies keep a small Stop control in every layout during silence.
void gc_quiet(uint64_t layout, bool dual) {
    @autoreleasepool {
        if (replying) {
            cancelReplyTurn();
            if (!repliesHalted) {
                suggestion = @"Listening…";
                meaning = nil;
                replyState = ReplyWaiting;
            }
            replyHeight = 0;
            [replyLine clear];
            hasPhrase = reading = NO;
            refreshAfter(0);
            [timeout invalidate];
            timeout = nil;
            render(nil,nil,NO,layout,dual);
            return;
        }
        if (layout != 0) { gc_hide(); return; }
        clearOverlay();
        render(nil,nil,NO,layout,dual);
    }
}

// A late punctuation pass can change "station" to "station." without
// changing the speech. A corrected word or number must invalidate the match.
static NSString *spokenKey(NSString *text) {
    static NSRegularExpression *marks;
    if (!marks) marks = [NSRegularExpression regularExpressionWithPattern:@"[.,!?…:;]+(?=\\s|$)" options:0 error:nil];
    return [marks stringByReplacingMatchesInString:text.lowercaseString options:0
        range:NSMakeRange(0,text.length) withTemplate:@""];
}

void gc_show(BYTES(text),BYTES(translated),uint64_t layout,bool dual,uint64_t index,uint64_t stamp,bool paused,uint64_t delay,uint64_t source) {
    @autoreleasepool {
        BOOL manual = paused || reading;
        BOOL append = !manual && (!hasPhrase || index == displayedIndex);
        NSString *words = string(text,textLen), *target = string(translated,translatedLen);
        // Only carry ink within this exact phrase. Never take a translation
        // from a different page, even if the speaker repeats the same words.
        if (hasPhrase && index == displayedIndex && dual && !target.length && translation.stringValue.length) {
            NSString *before = spokenKey(original.stringValue), *after = spokenKey(words);
            if ([after isEqual:before] || [after hasPrefix:[before stringByAppendingString:@" "]]) {
                target = translation.stringValue;
            } else if (!manual && delay) {
                // Give an in-flight correction a moment to replace both
                // lines together. Never show the new words with stale ink.
                CFTimeInterval now = CACurrentMediaTime();
                if (!correctionDeadline) correctionDeadline = now + .12;
                if (now < correctionDeadline) {
                    refreshAfter(MIN(delay/1000.0,correctionDeadline - now));
                    return;
                }
            }
        }
        correctionDeadline = 0;
        refreshAfter(paused ? 0 : delay/1000.0);
        if (!hasPhrase || index != displayedIndex || ![words isEqual:original.stringValue]) [timeout invalidate];
        displayedIndex = index;
        seenAt = stamp;
        shownLanguage = source;
        hasPhrase = YES;
        reading = paused;
        // Swap both lanes in one frame. Only appends within a phrase brighten.
        render(words,target,append,layout,dual);
    }
}

static void redraw(NSUInteger layout, BOOL words) {
    render(words ? original.stringValue : @"",words ? translation.stringValue : @"",NO,layout,
           sampleReady ? NSHeight(translation.superview.frame)>0 : bilingual);
}

static void redrawReplies(void) {
    if (sampleReady || (live && !finishing && hasPhrase)) redraw(position,YES);
    else if (live && replying && !finishing) render(nil,nil,NO,position,bilingual);
}

// Find where captions at a spot would land, and move the spot there.
static BOOL land(NSPoint *spot, NSScreen **display) {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    CaptionArea areas[MAX(1,screens.count)];
    for (NSUInteger i=0; i<screens.count; i++) areas[i] = (CaptionArea){screens[i].visibleFrame,dockSpot(screens[i])};
    NSUInteger area;
    BOOL docks = landCaptions(spot,body.frame.size,areas,screens.count,&area);
    *display = screens[area];
    return docks;
}

static NSPoint captionSpot(void) {
    NSRect r = onScreen(body.frame);
    return NSMakePoint(NSMinX(r),NSMaxY(r));
}

static void stopDrag(void) {
    [drag cancel];
    [dockOutline orderOut:nil];
    surface.pull = NSZeroPoint;
}

static void followDrag(void) {
    if (drag.phase < DragCarry) {
        NSPoint pull = drag.offset;
        [body setFrameOrigin:NSMakePoint(shoulder+pull.x,notchBleed+pull.y)];
        [replyLine setFrameOrigin:NSMakePoint(shoulder+24+pull.x,notchBleed+pull.y)];
        surface.pull = NSMakePoint(pull.x,-pull.y);
        return;
    }
    [panel setFrameOrigin:NSMakePoint(drag.spot.x-shoulder-sideRoom,
                                      drag.spot.y-NSHeight(body.frame)-notchBleed-lowerRoom)];
    if (!drag.held) return;
    NSPoint spot = drag.spot;
    NSScreen *display;
    ((DockOutline *)dockOutline.contentView).near = land(&spot,&display);
    NSPoint dock = dockSpot(display);
    [dockOutline setFrame:NSMakeRect(dock.x,dock.y-NSHeight(body.frame),captionWidth,NSHeight(body.frame)) display:YES];
    [dockOutline orderFrontRegardless];
}

// The notch folds back by itself while the captions leave with the pointer.
static void tearOff(void) {
    CaptionSurface *rest = (CaptionSurface *)stub.contentView;
    [stub setFrame:panel.frame display:NO];
    [rest setBoundsOrigin:surface.bounds.origin];
    rest.canvas = surface.canvas;
    rest.docked = YES;
    rest.menuHeight = surface.menuHeight;
    rest.cameraWidth = surface.cameraWidth;
    rest.mode = surface.mode;
    rest.languages = surface.languages;
    [rest showNotch:NotchListening animated:NO completion:nil];
    [stub orderFrontRegardless];
    [rest showNotch:NotchClosed animated:YES completion:^{ [stub orderOut:nil]; }];
    redraw(3,YES);
    showBar(NO);
}

// Save the new place first. Captions that change on the way already belong there.
static void settleCaptions(NSPoint spot, NSScreen *display, BOOL docks) {
    [dockOutline orderOut:nil];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (docks) [defaults setObject:display.localizedName forKey:@"NotchScreen"];
    else [defaults setObject:NSStringFromPoint(NSMakePoint(spot.x,spot.y-NSHeight(body.frame)+replyHeight)) forKey:@"FloatingOrigin"];
    NSUInteger layout = docks ? 0 : 3;
    if (position != layout) post(Position,layout,nil);
    [drag glideTo:spot completion:^{
        redraw(layout,YES);
        if (docks) [surface attach];
    }];
}

static void returnCaptions(void) {
    if (!surface.floating || !grabbable()) return;
    NSPoint from = captionSpot(), spot = from;
    NSScreen *display;
    land(&spot,&display);
    [drag grab:from spot:from rest:from docked:NO at:0];
    settleCaptions(dockSpot(display),display,YES);
}

// Returns YES for events that move the captions instead of reaching a button.
static BOOL pointerEvent(NSEvent *event, NSPoint cursor) {
    if (event.type == NSEventTypeLeftMouseDown) {
        if (!grabbable()) return NO;
        NSView *hit = [surface hitTest:event.locationInWindow];
        if ([hit isKindOfClass:NSButton.class] && ((NSButton *)hit).enabled) return NO;
        if (!NSPointInRect(cursor,onScreen(surface.docked ? surface.canvas : body.frame))) return NO;
        if (surface.floating && event.clickCount == 2) { returnCaptions(); return YES; }
        [timeout invalidate];
        timeout = nil;
        leftNotchAt = 0;
        [drag grab:cursor spot:captionSpot() rest:surface.docked ? dockSpot(dockScreen()) : captionSpot()
            docked:surface.docked at:event.timestamp];
        returnButton.hidden = YES;
        if (surface.floating) showBar(NO);
        return YES;
    }
    if (!drag.held) return NO;
    if (event.type == NSEventTypeLeftMouseDragged) [drag moveTo:cursor at:event.timestamp];
    else if (drag.phase == DragPull) [drag glideTo:dockSpot(dockScreen()) completion:^{ redraw(0,YES); }];
    else {
        NSPoint spot = [drag throwAt:event.timestamp];
        NSScreen *display;
        BOOL docks = land(&spot,&display);
        settleCaptions(spot,display,docks);
    }
    return YES;
}

// Choosing a placement brings the captions to the display with that menu.
void placeCaptions(NSUInteger layout) {
    checkScreen();
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (layout == 0) [defaults setObject:screen.localizedName forKey:@"NotchScreen"];
    if (layout == 3) {
        NSScreen *display;
        floatingSpot(0,0,&display);
        if (display != screen) [defaults removeObjectForKey:@"FloatingOrigin"];
    }
}

// Keep prior suggestions in context, distinct from what the speaker actually said.
static NSString *conversationWithOffers(void) {
    NSMutableArray *rows = NSMutableArray.array;
    NSUInteger line = conversationStart, next = 0;
    while (next < offers.count && [offers[next][0] unsignedIntegerValue] <= line) next++;
    for (NSString *row in [conversation componentsSeparatedByString:@"\n"]) {
        for (; next < offers.count && [offers[next][0] unsignedIntegerValue] <= line; next++)
            [rows addObject:[@"Suggested: " stringByAppendingString:offers[next][1]]];
        [rows addObject:row];
        line++;
    }
    for (; next < offers.count; next++) [rows addObject:[@"Suggested: " stringByAppendingString:offers[next][1]]];
    return [rows componentsJoinedByString:@"\n"];
}

static void showReply(NSString *text, NSString *translated, ReplyState state) {
    // Draft after draft can restart the pause without changing the visible state.
    if (replyState == state && [suggestion isEqual:text] && meaning == translated) return;
    suggestion = text;
    meaning = translated;
    replyState = state;
    redrawReplies();
}

static void offerReply(NSString *answer, NSUInteger end, NSString *source) {
    [offers addObject:@[@(end),answer]];
    showReply(answer,nil,ReplyReady);
    NSString *target = LanguageChoice.current.target;
    if (!bilingual || sameLanguage(source,target) || !targetNames()[target]) return;
    NSUInteger turn = replyTurn;
    translateSpeech(answer,source,target,YES,^(NSString *text) {
        if (turn == replyTurn && text.length) showReply(answer,text,ReplyReady);
    });
}

static void finishReply(NSString *answer, NSString *error, NSUInteger end, NSString *source, NSString *last) {
    reply = nil;
    BOOL passed = answer && (replyPassed(answer) || [answer isEqual:last] || [answer isEqual:offers.lastObject[1]]);
    if (sampleReady && passed) error = @"The model had no reply. Try a different model.";
    if (error) {
        // One timeout shouldn't end the session. A bad sign-in or a used-up
        // limit shouldn't keep asking on every turn either.
        repliesHalted = ++replyFailures >= 2 || sampleReady;
        showReply(error,nil,ReplyFailed);
    } else {
        replyFailures = 0;
        if (!passed) offerReply(answer,end,source);
        else showReply(@"Listening…",nil,ReplyWaiting);
    }
    if (repliesHalted || finishing || !(live || sampleReady)) return;
    [ReplyRequest prepare:ReplyModel.current];
}

static void askForReply(void) {
    turnTimer = nil;
    if (!replying || repliesHalted || !conversation.length || !ReplyModel.current.enabled) return;
    NSArray *rows = [conversation componentsSeparatedByString:@"\n"];
    NSString *last = rows.lastObject, *spoken = last;
    for (NSString *label in @[@"Them: ",@"Me: "]) if ([last hasPrefix:label]) spoken = [last substringFromIndex:label.length];
    NSUInteger end = conversationStart + rows.count, turn = ++replyTurn;
    LanguageChoice *choice = LanguageChoice.current;
    NSString *source = choice.sources.count > 1 ? speechCodes()[heardLanguage] : choice.source;
    reply = [ReplyRequest requestForModel:ReplyModel.current];
    showReply(@"Updating…",nil,ReplyWaiting);
    [reply start:conversationWithOffers() language:speechName(source) mayPass:!sampleReady progress:^(NSString *text) {
        if (turn == replyTurn && !replyPassed(text)) showReply(text,nil,ReplyStreaming);
    } completion:^(NSString *answer, NSString *error) {
        if (turn == replyTurn) finishReply(answer,error,end,source,spoken);
    }];
}

static void startReplies(void) {
    clearReplies();
    replying = YES;
    replyProvider = ReplyModel.current.provider.copy;
    offers = NSMutableArray.array;
    suggestion = @"Listening…";
}

static void stopReplies(void) {
    clearReplies();
    updateReplyShortcut();
    if (live) post(SuggestReply,0,nil);
    else redrawReplies();
}

static void toggleReplies(void) {
    if (replying) { stopReplies(); return; }
    if (!ReplyModel.current.enabled) return;
    if (sampleReady) {
        startReplies();
        conversation = [@"Them: " stringByAppendingString:original.stringValue];
        conversationStart = 0;
        askForReply();
    } else if (live && !finishing) {
        startReplies();
        post(SuggestReply,1,nil);
    }
}

static void updateReplyShortcut(void) {
    BOOL enabled = (live || sampleReady) && !finishing && ReplyModel.current.enabled;
    [ReplyRequest prepare:enabled ? ReplyModel.current : nil];
    if (enabled && !suggestKey) {
        if (RegisterEventHotKey(kVK_ANSI_A,optionKey|cmdKey,(EventHotKeyID){'Glnc',3},
                               GetApplicationEventTarget(),0,&suggestKey) != noErr) suggestKey = NULL;
    } else if (!enabled && suggestKey) {
        UnregisterEventHotKey(suggestKey);
        suggestKey = NULL;
    }
}

void copilotSettingsChanged(void) {
    updateReplyShortcut();
    // Switching providers requires a fresh start for live replies.
    if (replying && (!ReplyModel.current.enabled || repliesHalted || sampleReady ||
                     ![replyProvider isEqual:ReplyModel.current.provider])) stopReplies();
    else redrawReplies();
}

// The whole conversation arrives with every change. Ask after a short pause in
// speech, so half a sentence or a late comma never triggers a request.
void gc_converse(BYTES(text),uint64_t first,bool due,bool now) {
    @autoreleasepool {
        if (!replying || repliesHalted || !live || finishing) return;
        conversation = string(text,textLen);
        conversationStart = first;
        NSString *words = spokenKey(conversation);
        if (due && [words isEqual:heardWords]) return;
        heardWords = words;
        cancelReplyTurn();
        if (!due) {
            showReply(@"Listening…",nil,ReplyWaiting);
            return;
        }
        if (now) { askForReply(); return; }
        showReply(@"Updating…",nil,ReplyWaiting);
        turnTimer = [NSTimer scheduledTimerWithTimeInterval:.9 repeats:NO block:^(NSTimer *timer) { askForReply(); }];
    }
}

// The same question in several languages, in the pieces it would be recognized.
static NSDictionary<NSString *, NSArray<NSString *> *> *sampleSpeech(void) {
    return @{
        @"en": @[@"Could we move", @"the meeting", @"to Thursday?"],
        @"es": @[@"¿Podemos pasar", @"la reunión", @"al jueves?"],
        @"he": @[@"נוכל להעביר", @"את הפגישה", @"ליום חמישי?"],
        @"fr": @[@"On peut décaler", @"la réunion", @"à jeudi ?"],
        @"de": @[@"Können wir", @"das Treffen auf", @"Donnerstag verschieben?"],
        @"it": @[@"Possiamo spostare", @"la riunione", @"a giovedì?"],
        @"pt": @[@"Podemos passar", @"a reunião", @"para quinta-feira?"],
        @"ar": @[@"هل يمكننا", @"نقل الاجتماع", @"إلى يوم الخميس؟"]
    };
}
static NSString *sampleDate(NSString *language) {
    // A date is correct in every language, also before a pack downloads.
    NSDateFormatter *formatter = NSDateFormatter.new;
    formatter.dateStyle = NSDateFormatterFullStyle;
    formatter.locale = [NSLocale localeWithLocaleIdentifier:language];
    return [formatter stringFromDate:NSDate.date];
}
NSArray<NSString *> *samplePhrases(NSString *language) {
    return sampleSpeech()[language] ?: @[sampleDate(language)];
}

// Preview runs only on explicit request. Changing a setting shows the complete
// sample immediately, and starting a session cancels every remaining step.
void gc_preview(uint64_t layout,uint64_t lang,bool translate,bool play) {
    @autoreleasepool {
        clearReplies();
        sampleReady = NO;
        updateReplyShortcut();
        resetStreams();
        NSString *target = LanguageChoice.current.target;
        // With several languages, show one that the translation applies to.
        NSArray *spoken = LanguageChoice.current.sources;
        NSString *code = spoken.count > 1 ? spoken.firstObject : speechCodes()[lang];
        if (translate) for (NSString *each in spoken) if (sameLanguage(code,target)) code = each;
        shownLanguage = heardLanguage = [speechCodes() indexOfObject:code];
        NSString *source = speechBase(code);
        BOOL reserve = translate && ![source isEqual:target];
        NSArray *phrases = sampleSpeech()[source], *translated = sampleSpeech()[target];
        if (!phrases || (reserve && !translated)) {
            phrases = @[sampleDate(source)];
            translated = @[sampleDate(target)];
        }
        NSUInteger count = phrases.count + (reserve ? 1 : 0);
        BOOL animate = play && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
        void (^show)(NSUInteger) = ^(NSUInteger step) {
            NSArray *prefix = [phrases subarrayWithRange:NSMakeRange(0, MIN(step,phrases.count))];
            NSString *second = reserve && step == count ? [translated componentsJoinedByString:@" "] : @"";
            sampleReady = step == count;
            if (sampleReady) updateReplyShortcut();
            render([prefix componentsJoinedByString:@" "],second,animate,layout,reserve);
        };
        show(animate ? 1 : count);
        if (!animate) return;
        __block NSUInteger step = 1;
        previewStep = [NSTimer scheduledTimerWithTimeInterval:.48 repeats:YES block:^(NSTimer *timer) {
            step = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? count : step + 1;
            show(step);
            if (step == count) {
                [timer invalidate];
                previewStep = nil;
            }
        }];
    }
}

static void alert(NSString *text);

// Hold this until captions stop. An alert would freeze them mid-sentence.
static void reportSavingProblem(void) {
    NSString *problem = savingProblem();
    if (!problem) return;
    [NSRunLoop.mainRunLoop performBlock:^{
        alert([NSString stringWithFormat:@"Couldn’t save every caption to “%@”. %@\n\nYour transcript is still in memory. Choose Save… to keep a copy.",
               savingFolder().lastPathComponent,problem]);
    }];
}

static OSStatus keyHandler(EventHandlerCallRef next, EventRef event, void *user) {
    EventHotKeyID key;
    if (GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,sizeof(key),NULL,&key)
        || key.signature != 'Glnc') return eventNotHandledErr;
    BOOL down = GetEventKind(event) == kEventHotKeyPressed;
    if (key.id > 3) {
        handleQuickKey(key.id,down,GetEventTime(event));
        return noErr;
    }
    handlingShortcut = YES;
    if (key.id == 3) {
        if (down) toggleReplies();
    } else if (key.id == 2) {
        // Tap to latch a pause. A long press is a temporary peek.
        if (down && pressed == 0) {
            pressed = reading ? -1 : NSProcessInfo.processInfo.systemUptime;
            post(reading ? ReturnToLive : LookBack,0,nil);
        } else if (!down) {
            if (pressed > 0 && NSProcessInfo.processInfo.systemUptime - pressed >= .35)
                post(ReturnToLive,0,nil);
            pressed = 0;
        }
    }
    else if (down) post(Toggle,0,nil);
    handlingShortcut = NO;
    return noErr;
}

@interface GlanceDelegate : NSObject <NSApplicationDelegate>
@end
static GlanceDelegate *host;

@implementation GlanceDelegate
- (void)applicationWillTerminate:(NSNotification *)notification {
    finishSaving();
    clearReplies();
    [ReplyRequest prepare:nil];
}
- (void)openControls:(NSButton *)sender {
    screen = item.button.window.screen ?: NSScreen.mainScreen;
    showControls(sender);
}
// A display can go away with the captions on it.
- (void)applicationDidChangeScreenParameters:(NSNotification *)notification {
    if (!panel.visible || panelMotion.closing || finishing) return;
    stopDrag();
    if (replying && !hasPhrase && !sampleReady) redrawReplies();
    else if (!surface.docked || grabbable()) redraw(position,YES);
    else if (surface.notchState == NotchListening) render(nil,nil,NO,0,bilingual);
}
@end

// The speech bubble from the app icon, always at the same size. Listening fills
// it in, so the menu bar never seems to hold a different app.
NSImage *statusIcon(BOOL listening) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(22,18) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        NSBezierPath *bubble = NSBezierPath.bezierPath;
        const CGFloat l = 1.75, r = 20.25, b = 4.5, t = 16.25, c = 3.75;
        [bubble moveToPoint:NSMakePoint(l+c,t)];
        [bubble appendBezierPathWithArcFromPoint:NSMakePoint(r,t) toPoint:NSMakePoint(r,b) radius:c];
        [bubble appendBezierPathWithArcFromPoint:NSMakePoint(r,b) toPoint:NSMakePoint(l,b) radius:c];
        [bubble lineToPoint:NSMakePoint(10.5,b)];
        [bubble lineToPoint:NSMakePoint(6.75,1.5)];
        [bubble lineToPoint:NSMakePoint(6.75,b)];
        [bubble appendBezierPathWithArcFromPoint:NSMakePoint(l,b) toPoint:NSMakePoint(l,t) radius:c];
        [bubble appendBezierPathWithArcFromPoint:NSMakePoint(l,t) toPoint:NSMakePoint(r,t) radius:c];
        [bubble closePath];
        bubble.lineWidth = 1.5;
        bubble.lineJoinStyle = NSLineJoinStyleRound;
        [NSColor.blackColor set];
        if (listening) [bubble fill];
        [bubble stroke];
        NSBezierPath *wave = NSBezierPath.bezierPath;
        const CGFloat bars[] = {1.5,4,7,4,1.5};
        for (int i=0; i<5; i++) {
            CGFloat x = 5.5+2.75*i, mid = (b+t)/2;
            [wave moveToPoint:NSMakePoint(x,mid-bars[i]/2)];
            [wave lineToPoint:NSMakePoint(x,mid+bars[i]/2)];
        }
        wave.lineWidth = 1.5;
        wave.lineCapStyle = NSLineCapStyleRound;
        if (listening) NSGraphicsContext.currentContext.compositingOperation = NSCompositingOperationDestinationOut;
        [wave stroke];
        return YES;
    }];
    image.template = YES;
    image.accessibilityDescription = listening ? @"Glance, listening" : @"Glance";
    return image;
}

// Launch Services can run builds from different folders at once. Keep the
// earlier session, including its in-memory transcript and global shortcuts.
static BOOL otherCopyRunning(NSRunningApplication *current) {
    if (!current.bundleIdentifier.length) return NO;
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:current.bundleIdentifier]) {
        if (app.terminated || app.processIdentifier == current.processIdentifier) continue;
        NSComparisonResult order = app.launchDate && current.launchDate ?
            [app.launchDate compare:current.launchDate] : NSOrderedSame;
        if (order == NSOrderedAscending ||
            (order == NSOrderedSame && app.processIdentifier < current.processIdentifier)) return YES;
    }
    return NO;
}

uint64_t gc_target(void) {
    // Among several languages, one can already be the target. Its speech stays
    // untranslated, whichever variant of the language you chose.
    LanguageChoice *choice = LanguageChoice.current;
    for (NSString *code in choice.sources) if (sameLanguage(code,choice.target)) return [speechCodes() indexOfObject:code];
    return [speechCodes() indexOfObject:choice.target];
}
bool gc_translating(void) { return LanguageChoice.current.translationReady; }

uint64_t gc_open(void) {
    @autoreleasepool {
        NSArray *args = NSProcessInfo.processInfo.arguments;
        if (args.count >= 3 && ([args[1] isEqual:@"--smoke"] || [args[1] isEqual:@"--download"])) {
            BOOL fetch = [args[1] isEqual:@"--download"];
            NSUInteger index = fetch ? 2 : 3;
            NSString *code = args.count > index ? args[index] : @"en";
            if ([@[@"0",@"1",@"2"] containsObject:code]) code = speechCodes()[code.integerValue];
            NSArray *several = [code componentsSeparatedByString:@","];
            for (NSString *each in several) if (![speechCodes() containsObject:each]) exit(2);
            LanguageChoice *choice = LanguageChoice.current;
            if (several.count > 1) [choice chooseSources:several];
            else [choice chooseSource:code];
            choice.enabled = args.count > index + 1;
            if (choice.enabled) {
                choice.target = args[index+1];
                if (![choice.targets containsObject:choice.target]) exit(2);
            }
            if (!fetch) exit(smokeTest(args[2],[speechCodes() indexOfObject:choice.source]));
            [LanguageDownload.new start:choice.packs completion:^(NSString *error) {
                if (error) fprintf(stderr,"%s\n",error.UTF8String);
                exit(error ? 1 : 0);
            }];
            [NSRunLoop.mainRunLoop run];
            exit(1);
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (otherCopyRunning(NSRunningApplication.currentApplication)) {
            NSAlert *alert = NSAlert.new;
            alert.messageText = @"Glance is already running";
            alert.informativeText = @"Use the captions icon in the menu bar. To switch versions, save any transcript you need and quit the running copy first.";
            [NSApp activate];
            [alert runModal];
            exit(0);
        }
        events = NSMutableArray.array;
        host = GlanceDelegate.new;
        NSApp.delegate = host;
        [NSApp finishLaunching];
        item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        prepareControls();
        item.button.target = host;
        item.button.action = @selector(openControls:);
        item.button.toolTip = @"Glance · Live captions";
        item.button.image = statusIcon(NO);
        EventTypeSpec keys[] = {{kEventClassKeyboard,kEventHotKeyPressed},{kEventClassKeyboard,kEventHotKeyReleased}};
        InstallApplicationEventHandler(keyHandler,2,keys,NULL,NULL);
        blockedShortcut = RegisterEventHotKey(kVK_ANSI_G,optionKey|cmdKey,(EventHotKeyID){'Glnc',1},
                                             GetApplicationEventTarget(),0,&hotKey) != noErr;
        dictationTarget(nil);
        listenForQuickKeys(YES);
        preparePanel();
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSUInteger saved = [defaults integerForKey:@"Options"] % 10 + 10 * [speechCodes() indexOfObject:LanguageChoice.current.source];
        if (args.count == 2 && [args[1] isEqual:@"--listen"]) {
            post(Toggle,0,nil);
        } else if ((args.count == 2 && [args[1] isEqual:@"--welcome"]) || (![defaults boolForKey:@"Seen"] && ![defaults objectForKey:@"SpokenCode"] && ![defaults objectForKey:@"Options"])) {
            dispatch_async(dispatch_get_main_queue(), ^{ showWelcome(); });
        }
        return saved;
    }
}

// Listen to both sides unless you choose otherwise. The menu saves the choice.
uint64_t gc_source(void) {
    NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:@"AudioSource"];
    return [saved isKindOfClass:NSNumber.class] ? MIN((uint64_t)BothSources,saved.unsignedLongLongValue) : BothSources;
}

uint64_t gc_now(void) { return NSProcessInfo.processInfo.systemUptime*1000; }

void gc_status(bool recording, bool preparing, bool stopping, uint64_t layout, uint64_t lang, bool showTranslation, uint64_t count, uint64_t source, uint64_t review) {
    @autoreleasepool {
        BOOL changed = starting != preparing || live != recording;
        static BOOL initialized;
        if (initialized && !changed && finishing == stopping && position == layout &&
            language == lang && bilingual == showTranslation && lineCount == count && audioSource == source && reviewState == review) return;
        initialized = YES;
        reviewState = review;
        audioSource = source;
        BOOL ended = live && !recording;
        starting = preparing;
        live = recording;
        if (changed) {
            if (recording || preparing) stopReadingTranslation();
            sampleReady = NO;
            clearReplies();
            if (preparing) noMicrophone = NO;
            microphoneMissing(noMicrophone);
            item.button.image = statusIcon(recording);
            NSString *sourceText = [NSString stringWithFormat:@"Listening to %@…",sourceName(noMicrophone ? SystemSound : audioSource).lowercaseString];
            item.button.toolTip = preparing ? @"Glance · Starting…" : recording ? sourceText : @"Glance · Live captions";
            if ((preparing || recording) && !stopping) {
                if (layout == 0) gc_quiet(layout,showTranslation);
                else render(preparing ? @"Starting…" : sourceText, @"",NO,layout,showTranslation);
            }
            if (recording) {
                if (RegisterEventHotKey(kVK_ANSI_B,optionKey|cmdKey,(EventHotKeyID){'Glnc',2},
                                        GetApplicationEventTarget(),0,&historyKey) != noErr) historyKey = NULL;
            } else if (historyKey) {
                pressed = 0;
                UnregisterEventHotKey(historyKey);
                historyKey = NULL;
            }
        }
        if (finishing != stopping && stopping) gc_hide();
        if (position != layout) {
            [NSUserDefaults.standardUserDefaults setInteger:layout forKey:@"Options"];
        }
        finishing = stopping;
        if (quickPanel.visible) sizeQuickPanel(quickWidth,quickHeight);
        if (ended) reportSavingProblem();
        if (changed || stopping) updateReplyShortcut();
        bilingual = showTranslation;
        position = layout;
        language = lang;
        lineCount = count;
        updateControls(live, starting, finishing, !blockedShortcut, historyKey != NULL, position, language, bilingual, lineCount, audioSource, reviewState);
        updateReader(live,lineCount);
    }
}

Event gc_next(void) {
    for (;;) {
        @autoreleasepool {
            if (events.count) {
                NSArray *event = events.firstObject;
                [events removeObjectAtIndex:0];
                Action action = [event[0] unsignedLongLongValue];
                keyboardAction = [event[3] boolValue];
                if (action == TranslationFailed) {
                    LanguageChoice.current.enabled = NO;
                    [LanguageChoice.current save];
                }
                if (action == Toggle && !live && !starting && !speechReady()) {
                    downloadLanguages(item.button);
                    continue;
                }
                if (action == MicrophoneMissing) {
                    noMicrophone = YES;
                    microphoneMissing(YES);
                    continue;
                }
                NSString *value = event[2];
                if (action == Partial || action == Final || action == OwnWords) heardLanguage = [event[1] unsignedIntegerValue];
                if (action == Partial || action == Final || action == OwnWords) value = captionPhrases(value);
                // Your own line can land between a commit and the rest of its draft.
                if (action == Final) for (NSArray *next in events) {
                    Action following = [next[0] unsignedLongLongValue];
                    if (following == OwnWords) continue;
                    if (following == Partial) action = FinalWithTail;
                    break;
                }
                payload = [value dataUsingEncoding:NSUTF8StringEncoding];
                return (Event){action,[event[1] unsignedLongLongValue]};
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
            if ([NSPasteboard.generalPasteboard setString:text forType:NSPasteboardTypeString])
                confirmCopy();
            else alert(@"Couldn’t copy the transcript. Try Save instead.");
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
