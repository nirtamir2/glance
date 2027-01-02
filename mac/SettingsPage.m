#import "MenuPage.h"
#import "QuickActions.h"

// Read the status each time the page appears. Nothing is polled.
@interface SettingsPage ()
@property NSTextField *speech, *speechState, *translation, *translationState, *microphoneState, *accessibilityState, *note;
@property MenuAction *microphone, *accessibility;
@property NSArray<MenuAction *> *keys;
@property id monitor;
@property NSInteger recording;
@end

static NSString *const shortcutHelp = @"Click a shortcut to change it.";

@implementation SettingsPage
- (NSTextField *)label:(NSString *)label y:(CGFloat)y {
    NSTextField *name = [self text:label frame:NSMakeRect(17,y,190,18) size:13 color:0xe8e8ef];
    name.lineBreakMode = NSLineBreakByTruncatingTail;
    return name;
}
- (NSTextField *)value:(NSString *)state y:(CGFloat)y {
    NSTextField *value = [self text:state frame:NSMakeRect(207,y,130,18) size:12 color:0xadadba];
    value.alignment = NSTextAlignmentRight;
    return value;
}
- (NSTextField *)row:(NSString *)label y:(CGFloat)y state:(NSString *)state {
    [self label:label y:y];
    return [self value:state y:y];
}
- (NSTextField *)heading:(NSString *)title y:(CGFloat)y {
    return [self text:title frame:NSMakeRect(17,y,300,17) size:12 color:0xc4bfff];
}

- (void)loadView {
    [self makeView:487];
    _recording = -1;
    MenuAction *back = [self button:@"" symbol:@"chevron.left" frame:NSMakeRect(11,441,32,32) action:Language];
    [back setAccessibilityLabel:@"Back to Glance"];
    back.action = @selector(back:);
    [self text:@"Status & shortcuts" frame:NSMakeRect(49,446,285,23) size:18 color:0xf3f3f6];
    [self divider:430];

    [self heading:@"Models" y:404];
    _speech = [self label:@"" y:380];
    _speechState = [self value:@"" y:380];
    _translation = [self label:@"" y:354];
    _translationState = [self value:@"" y:354];
    [self divider:340];

    [self heading:@"Permissions" y:314];
    _microphoneState = [self row:@"Microphone" y:290 state:@""];
    _accessibilityState = [self row:@"Accessibility" y:264 state:@""];
    _microphone = [self button:@"Allow…" symbol:@"mic" frame:NSMakeRect(238,284,104,28) action:Language];
    _microphone.action = @selector(allowMicrophone:);
    _accessibility = [self button:@"Allow…" symbol:@"lock.open" frame:NSMakeRect(238,258,104,28) action:Language];
    _accessibility.action = @selector(allowAccessibility:);
    _accessibility.toolTip = @"Needed to copy the selection and paste the result";
    [self divider:250];

    [self heading:@"Shortcuts" y:224];
    [self row:@"Start or stop captions" y:200 state:@"⌥⌘G"];
    [self row:@"Pause reading" y:176 state:@"⌥⌘B"];
    [self row:@"Suggest replies" y:152 state:@"⌥⌘A"];
    NSMutableArray *keys = NSMutableArray.array;
    for (NSUInteger i = 0; i < 2; i++) {
        CGFloat y = 122-34*(CGFloat)i;
        [self label:quickActionName((QuickAction)i) y:y];
        MenuAction *key = [self button:@"" symbol:@"keyboard" frame:NSMakeRect(222,y-6,120,30) action:Language];
        key.tag = (NSInteger)i;
        key.action = @selector(record:);
        [keys addObject:key];
    }
    _keys = keys;
    [self divider:74];
    _note = [self text:shortcutHelp frame:NSMakeRect(17,47,320,18) size:12 color:0xadadba];
    _note.lineBreakMode = NSLineBreakByTruncatingTail;
    MenuAction *reset = [self button:@"Restore defaults" symbol:@"arrow.counterclockwise" frame:NSMakeRect(103,9,148,30) action:Language];
    reset.action = @selector(restore:);
}

- (void)viewWillAppear {
    [super viewWillAppear];
    [self refresh];
}
- (void)viewDidDisappear {
    [super viewDidDisappear];
    [self stopRecording];
}

- (void)show:(NSString *)state good:(BOOL)good in:(NSTextField *)field {
    field.stringValue = state;
    field.textColor = good ? [NSColor colorWithSRGBRed:.45 green:.88 blue:.68 alpha:1] :
                             [NSColor colorWithSRGBRed:.68 green:.68 blue:.73 alpha:1];
}

- (void)refresh {
    LanguageChoice *choice = LanguageChoice.current;
    _speech.stringValue = [@"Speech · " stringByAppendingString:speechName(choice.source)];
    _translation.stringValue = [@"Translation · " stringByAppendingString:targetNames()[choice.target] ?: @""];
    [self show:choice.speechReady ? @"Ready" : @"Not downloaded" good:choice.speechReady in:_speechState];
    // The selection can still use a downloaded pair while captions don't.
    BOOL ready = YES;
    for (NSString *source in [choice.source isEqual:@"auto"] ? @[@"en",@"he"] : @[choice.source])
        for (NSString *pack in translationRoute(source,choice.target)) if (!packInstalled(pack)) ready = NO;
    [self show:!ready ? @"Not downloaded" : choice.enabled ? @"Ready" : @"Ready · Captions off"
          good:ready in:_translationState];
    if (!ready && !choice.enabled) _translationState.stringValue = @"Off";

    AVAuthorizationStatus microphone = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
    BOOL allowed = microphone == AVAuthorizationStatusAuthorized, trusted = accessibilityAllowed(NO);
    [self show:allowed ? @"Allowed" : @"" good:allowed in:_microphoneState];
    _microphone.hidden = allowed;
    _microphone.title = microphone == AVAuthorizationStatusNotDetermined ? @"Allow…" : @"Denied…";
    _microphone.toolTip = microphone == AVAuthorizationStatusNotDetermined ? @"Glance also asks when you first use it" : @"Open System Settings";
    _microphone.needsDisplay = YES;
    [self show:trusted ? @"Allowed" : @"" good:trusted in:_accessibilityState];
    _accessibility.hidden = trusted;
    [self refreshKeys];
}

- (void)refreshKeys {
    for (MenuAction *key in _keys) {
        NSString *keys = quickKeys((QuickAction)key.tag);
        key.active = key.tag == _recording;
        key.title = key.active ? @"Type keys…" : keys ?: @"Not set";
        [key setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@",quickActionName((QuickAction)key.tag),key.title]];
        key.needsDisplay = YES;
    }
}

- (void)openPrivacy:(NSString *)pane {
    NSString *url = [@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:pane];
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:url]];
}
- (void)allowMicrophone:(id)sender {
    if ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] != AVAuthorizationStatusNotDetermined) {
        [self openPrivacy:@"Privacy_Microphone"];
        return;
    }
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
    }];
}
// Asking adds Glance to the list in System Settings.
- (void)allowAccessibility:(id)sender {
    if (!accessibilityAllowed(YES)) [self openPrivacy:@"Privacy_Accessibility"];
    [self refresh];
}

- (void)stopRecording {
    if (!_monitor) return;
    [NSEvent removeMonitor:_monitor];
    _monitor = nil;
    _recording = -1;
    listenForQuickKeys(YES);
    [self refreshKeys];
}
- (void)record:(MenuAction *)sender {
    BOOL again = sender.tag == _recording;
    [self stopRecording];
    _note.stringValue = shortcutHelp;
    if (again) return;
    _recording = sender.tag;
    _note.stringValue = @"Esc keeps the current keys. Delete removes them.";
    listenForQuickKeys(NO);
    [NSApp activate];
    [self.view.window makeKeyWindow];
    __weak SettingsPage *weakSelf = self;
    _monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        [weakSelf typed:event];
        return nil;
    }];
    [self refreshKeys];
}
- (void)typed:(NSEvent *)event {
    QuickAction action = (QuickAction)_recording;
    NSString *problem = nil;
    BOOL plain = !(event.modifierFlags & (NSEventModifierFlagControl|NSEventModifierFlagOption|
                                         NSEventModifierFlagShift|NSEventModifierFlagCommand));
    if (plain && event.keyCode == 51) clearQuickKeys(action);
    else if (!plain || event.keyCode != 53) problem = setQuickKeys(action,event);
    _note.stringValue = problem ?: shortcutHelp;
    // Keep listening after a combination that can't be used.
    if (!problem) [self stopRecording];
}
- (void)restore:(id)sender {
    [self stopRecording];
    resetQuickKeys();
    listenForQuickKeys(YES);
    _note.stringValue = shortcutHelp;
    [self refreshKeys];
}
- (void)back:(id)sender { self.finish(); }
@end
