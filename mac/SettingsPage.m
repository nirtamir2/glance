#import "MenuPage.h"
#import "QuickActions.h"

// Read the status each time the page appears. Nothing is polled.
@interface SettingsPage ()
@property NSTextField *speech, *speechState, *translation, *translationState, *microphoneState, *accessibilityState, *note;
@property MenuAction *microphone, *accessibility, *reset;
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
    [self makeView:490 title:@"Shortcuts" back:self action:@selector(back:)];
    _recording = -1;
    NSMutableArray *keys = NSMutableArray.array;
    for (NSUInteger i = 0; i < QuickActionCount; i++) {
        CGFloat y = 412-34*(CGFloat)i;
        [self label:quickActionName((QuickAction)i) y:y];
        MenuAction *key = [self button:@"" symbol:@"keyboard" frame:NSMakeRect(216,y-6,120,30) action:Language];
        key.filled = key.centered = YES;
        key.action = @selector(record:);
        [keys addObject:key];
    }
    _keys = keys;
    [self text:@"Hold to dictate, or tap to start and tap again to paste." frame:NSMakeRect(17,315,324,18) size:12 color:0xadadba];
    [self row:@"Start or stop captions" y:286 state:@"⌥⌘G"];
    [self row:@"Pause reading" y:262 state:@"⌥⌘B"];
    [self row:@"Suggest replies" y:238 state:@"⌥⌘A"];
    _note = [self text:shortcutHelp frame:NSMakeRect(17,207,320,18) size:12 color:0xadadba];
    _note.lineBreakMode = NSLineBreakByTruncatingTail;
    _reset = [self button:@"Restore defaults" symbol:@"arrow.counterclockwise" frame:NSMakeRect(194,201,148,30) action:Language];
    _reset.action = @selector(restore:);
    [self divider:194];

    [self heading:@"Permissions" y:166];
    _microphoneState = [self row:@"Microphone" y:142 state:@""];
    _accessibilityState = [self row:@"Accessibility" y:116 state:@""];
    _microphone = [self button:@"Allow…" symbol:@"mic" frame:NSMakeRect(238,136,104,28) action:Language];
    _microphone.action = @selector(allowMicrophone:);
    _accessibility = [self button:@"Allow…" symbol:@"lock.open" frame:NSMakeRect(238,110,104,28) action:Language];
    _accessibility.action = @selector(allowAccessibility:);
    _accessibility.toolTip = @"Needed to copy the selection and paste the result";
    [self divider:101];

    [self heading:@"Models" y:73];
    _speech = [self label:@"" y:49];
    _speechState = [self value:@"" y:49];
    _translation = [self label:@"" y:23];
    _translationState = [self value:@"" y:23];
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
    _speech.stringValue = [@"Speech · " stringByAppendingString:choice.summary];
    _translation.stringValue = [@"Translation · " stringByAppendingString:targetNames()[choice.target] ?: @""];
    [self show:choice.speechReady ? @"Ready" : @"Not downloaded" good:choice.speechReady in:_speechState];
    // Quick actions can use downloaded packs with caption translation off.
    BOOL ready = dictationTranslationReady();
    [self show:ready ? @"Ready" : @"Not downloaded" good:ready in:_translationState];
    _translation.toolTip = @"Choose the output language for dictation and selected text in Translation.";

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
    // The help needs the whole line while you type.
    _reset.hidden = _recording >= 0 || !quickKeysChanged();
    _note.stringValue = _reset.hidden ? _note.stringValue : @"Click to change keys.";
    _note.frame = NSMakeRect(17,207,_reset.hidden ? 320 : 172,18);
    for (MenuAction *key in _keys) {
        QuickAction action = [_keys indexOfObject:key];
        NSString *keys = quickKeys(action);
        key.active = (NSInteger)action == _recording;
        key.title = key.active ? @"Type keys…" : keys ?: @"Not set";
        [key setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@",quickActionName(action),key.title]];
        key.needsDisplay = YES;
    }
    if (_changed) _changed();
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
    NSInteger action = (NSInteger)[_keys indexOfObject:sender];
    BOOL again = action == _recording;
    [self stopRecording];
    _note.stringValue = shortcutHelp;
    if (again) { [self refreshKeys]; return; }
    _recording = action;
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
