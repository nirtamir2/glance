#import "QuickActions.h"
#import "Glance.h"
#import "Languages.h"
#import "DictationText.h"
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <NaturalLanguage/NaturalLanguage.h>

// Hot keys 1 to 3 belong to captions.
enum { FirstQuickKey = 4, CancelKey = 9 };
static EventHotKeyRef quickKeyRefs[QuickActionCount], cancelKey;
static BOOL quickHeld[QuickActionCount];
static void cancelQuickAction(void);

static NSString *quickDefault(QuickAction action) {
    return @[@"TranslateSelectionKeys",@"DictateKeys",@"DictateTranslatedKeys",@"PasteLastDictationKeys"][action];
}

NSString *quickActionName(QuickAction action) {
    return @[@"Translate selection",@"Dictate at the caret",@"Dictate and translate",@"Paste last dictation"][action];
}

// An empty dictionary means cleared. Nothing saved means the default.
static NSDictionary *quickCombo(QuickAction action) {
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:quickDefault(action)];
    if (saved) return [saved[@"label"] isKindOfClass:NSString.class] ? saved : nil;
    const UInt32 codes[] = { kVK_ANSI_T, kVK_ANSI_D, kVK_ANSI_D, kVK_ANSI_V };
    UInt32 modifiers = controlKey | optionKey;
    if (action == DictateTranslated) modifiers |= shiftKey;
    // A shortcut saved before this action existed takes precedence.
    for (QuickAction i = 0; i < action; i++) {
        NSDictionary *other = quickCombo(i);
        if ([other[@"code"] unsignedIntValue] == codes[action] &&
            [other[@"modifiers"] unsignedIntValue] == modifiers) return nil;
    }
    return @{@"code":@(codes[action]), @"modifiers":@(modifiers),
             @"label":@[@"⌃⌥T",@"⌃⌥D",@"⌃⌥⇧D",@"⌃⌥V"][action]};
}

BOOL dictationEnabled(void) {
    return ![NSUserDefaults.standardUserDefaults boolForKey:@"DisableDictation"];
}

void setDictationEnabled(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setBool:!enabled forKey:@"DisableDictation"];
    if (!enabled) cancelQuickAction();
    listenForQuickKeys(YES);
}

static BOOL enabledAction(QuickAction action) {
    return action == TranslateSelection || dictationEnabled();
}

NSString *quickKeys(QuickAction action) {
    return enabledAction(action) ? quickCombo(action)[@"label"] : nil;
}

NSDictionary *dictationRules(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:@"DictationOutputs"] ?: @{};
}

void setDictationTarget(NSString *bundleID, NSString *target) {
    NSMutableDictionary *rules = dictationRules().mutableCopy;
    rules[bundleID ?: @""] = target;
    [NSUserDefaults.standardUserDefaults setObject:rules forKey:@"DictationOutputs"];
}

NSString *dictationTarget(NSString *bundleID) {
    NSDictionary *rules = dictationRules();
    NSString *target = rules[bundleID ?: @""] ?: rules[@""];
    if (target && targetNames()[target]) return target;
    if (bundleID.length) return dictationTarget(nil);
    // Migrate the old shared choice once. Caption changes then stay independent.
    target = LanguageChoice.current.target;
    if (target) setDictationTarget(nil,target);
    return target;
}

static OSStatus registerKey(UInt32 code, UInt32 modifiers, UInt32 identifier, EventHotKeyRef *key) {
    OSStatus result = RegisterEventHotKey(code,modifiers,(EventHotKeyID){'Glnc',identifier},
                                          GetApplicationEventTarget(),0,key);
    if (result != noErr) *key = NULL;
    return result;
}

static void dropKey(EventHotKeyRef *key) {
    if (*key) UnregisterEventHotKey(*key);
    *key = NULL;
}

void listenForQuickKeys(BOOL on) {
    // Unregistering a held key loses its release event.
    if (!on) {
        stopReadingTranslation();
        cancelQuickAction();
    }
    for (UInt32 i = 0; i < QuickActionCount; i++) {
        dropKey(&quickKeyRefs[i]);
        quickHeld[i] = NO;
        NSDictionary *combo = on && enabledAction(i) ? quickCombo((QuickAction)i) : nil;
        if (combo) registerKey([combo[@"code"] unsignedIntValue],[combo[@"modifiers"] unsignedIntValue],
                               FirstQuickKey+i,&quickKeyRefs[i]);
    }
}

// Ask for the character with Command held. Hebrew and other non-Latin layouts
// then report the Latin letter printed on the key.
static NSString *keyLabel(NSEvent *event) {
    NSDictionary *names = @{@(kVK_Space):@"Space", @(kVK_Return):@"↩", @(kVK_Tab):@"⇥", @(kVK_LeftArrow):@"←",
                            @(kVK_RightArrow):@"→", @(kVK_UpArrow):@"↑", @(kVK_DownArrow):@"↓"};
    NSString *name = names[@(event.keyCode)];
    if (name) return name;
    NSString *text = [event charactersByApplyingModifiers:NSEventModifierFlagCommand].uppercaseString;
    if (!text.length) return nil;
    unichar c = [text characterAtIndex:0];
    if (c >= NSF1FunctionKey && c <= NSF20FunctionKey) return [NSString stringWithFormat:@"F%d",c-NSF1FunctionKey+1];
    return c <= ' ' || c == 0x7f || (c >= 0xf700 && c <= 0xf8ff) ? nil : text;
}

NSString *setQuickKeys(QuickAction action, NSEvent *event) {
    NSEventModifierFlags flags = event.modifierFlags;
    const struct { NSEventModifierFlags flag; UInt32 carbon; const char *symbol; } keys[] = {
        {NSEventModifierFlagControl,controlKey,"⌃"}, {NSEventModifierFlagOption,optionKey,"⌥"},
        {NSEventModifierFlagShift,shiftKey,"⇧"}, {NSEventModifierFlagCommand,cmdKey,"⌘"}};
    UInt32 modifiers = 0, held = 0;
    NSMutableString *label = NSMutableString.string;
    for (int i = 0; i < 4; i++) {
        if (!(flags & keys[i].flag)) continue;
        modifiers |= keys[i].carbon;
        held++;
        [label appendString:[NSString stringWithUTF8String:keys[i].symbol]];
    }
    // A global shortcut with one modifier would take ⌘C or ⌥E from every app.
    if (held < 2 || !(modifiers & (controlKey|cmdKey))) return @"Hold two or more of ⌃ ⌥ ⇧ ⌘, with ⌃ or ⌘.";
    NSString *name = keyLabel(event);
    if (!name) return @"That key can’t be used. Try a letter or number.";
    [label appendString:name];
    UInt32 code = event.keyCode;
    BOOL captions = modifiers == (optionKey|cmdKey) && (code == kVK_ANSI_G || code == kVK_ANSI_B || code == kVK_ANSI_A);
    for (QuickAction i = 0; i < QuickActionCount; i++) {
        if (i == action) continue;
        NSDictionary *other = quickCombo(i);
        if (captions || ([other[@"code"] unsignedIntValue] == code && [other[@"modifiers"] unsignedIntValue] == modifiers))
            return [label stringByAppendingString:@" is already used by Glance."];
    }
    EventHotKeyRef trial = NULL;
    if (registerKey(code,modifiers,FirstQuickKey+(UInt32)action,&trial) != noErr)
        return [label stringByAppendingString:@" is taken. Try another shortcut."];
    dropKey(&trial);
    [NSUserDefaults.standardUserDefaults setObject:@{@"code":@(code),@"modifiers":@(modifiers),@"label":label.copy}
                                            forKey:quickDefault(action)];
    return nil;
}

void clearQuickKeys(QuickAction action) {
    [NSUserDefaults.standardUserDefaults setObject:@{} forKey:quickDefault(action)];
}

void resetQuickKeys(void) {
    for (NSUInteger i = 0; i < QuickActionCount; i++) [NSUserDefaults.standardUserDefaults removeObjectForKey:quickDefault((QuickAction)i)];
}

BOOL quickKeysChanged(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (QuickAction i = 0; i < QuickActionCount; i++) if ([defaults objectForKey:quickDefault(i)]) return YES;
    return NO;
}

BOOL accessibilityAllowed(BOOL ask) {
    if (!ask) return AXIsProcessTrusted();
    NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES};
    return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}

// One action at a time. Each start or cancel makes earlier callbacks stale.
typedef NS_ENUM(NSUInteger, QuickStage) { QuickIdle, QuickCopying, QuickTranslating, QuickRepeating, QuickStarting, QuickListening, QuickTranscribing, QuickPasting };
static QuickStage stage;
static NSUInteger attempt;
static DictationText *utterance;
static QuickAction dictationKey;
static NSTimeInterval pressedAt;

static void enter(QuickStage next) {
    stage = next;
    if (next == QuickIdle) utterance = nil;
    // Esc belongs to Glance only while there is something to cancel.
    BOOL cancels = next != QuickIdle && next != QuickPasting;
    if (cancels && !cancelKey) registerKey(kVK_Escape,0,CancelKey,&cancelKey);
    else if (!cancels) dropKey(&cancelKey);
}

static void leave(NSString *status) {
    enter(QuickIdle);
    showStatus(status,NO);
}

static void after(NSTimeInterval delay, void (^then)(void)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),then);
}

static void waitUntil(BOOL (^ready)(void), NSTimeInterval limit, void (^then)(BOOL met)) {
    if (ready()) then(YES);
    else if (limit <= 0) then(NO);
    else after(.02,^{ waitUntil(ready,limit-.02,then); });
}

#ifdef GLANCE_TEST
// The overlay suite uses a private pasteboard and never sends a system key.
static NSPasteboard *quickClipboard(void);
static void pressWithCommand(CGKeyCode code);
static BOOL modifiersReleased(void);
static NSArray *pasteTarget(BOOL *secure);
#else
static NSPasteboard *quickClipboard(void) { return NSPasteboard.generalPasteboard; }

// Never read the field's contents. A PID alone can't distinguish two chats
// in the same app. Compare the focused element and, where available, caret.
static id focusedAttribute(AXUIElementRef element, CFStringRef attribute) {
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue(element,attribute,&value) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(value);
}

static NSArray *pasteTarget(BOOL *secure) {
    pid_t pid = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    if (pid <= 0) return nil;
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(app,.08);
    id field = focusedAttribute(app,kAXFocusedUIElementAttribute);
    CFRelease(app);
    if (!field || CFGetTypeID((__bridge CFTypeRef)field) != AXUIElementGetTypeID()) return nil;
    AXUIElementRef input = (__bridge AXUIElementRef)field;
    AXUIElementSetMessagingTimeout(input,.08);
    if ([focusedAttribute(input,kAXSubroleAttribute) isEqual:(__bridge NSString *)kAXSecureTextFieldSubrole]) {
        if (secure) *secure = YES;
        return nil;
    }
    id value = focusedAttribute(input,kAXSelectedTextRangeAttribute);
    CFRange range;
    if (value && CFGetTypeID((__bridge CFTypeRef)value) == AXValueGetTypeID() &&
        AXValueGetValue((__bridge AXValueRef)value,kAXValueCFRangeType,&range))
        return @[@(pid),field,@(range.location),@(range.length)];
    // Some editors expose a single web area with no selection attributes.
    return @[@(pid),field,@(CGEventSourceCounterForEventType(kCGEventSourceStateCombinedSessionState,kCGEventLeftMouseDown))];
}

static BOOL modifiersReleased(void) {
    return !(NSEvent.modifierFlags & (NSEventModifierFlagControl|NSEventModifierFlagOption|
                                      NSEventModifierFlagShift|NSEventModifierFlagCommand));
}

static void pressWithCommand(CGKeyCode code) {
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    for (int down = 1; down >= 0; down--) {
        CGEventRef event = CGEventCreateKeyboardEvent(source,code,down != 0);
        if (!event) continue;
        CGEventSetFlags(event,kCGEventFlagMaskCommand);
        CGEventPost(kCGSessionEventTap,event);
        CFRelease(event);
    }
    if (source) CFRelease(source);
}

#endif

// Borrow the clipboard only around a copy or a paste, never while translating.
static NSArray<NSPasteboardItem *> *clipboardItems(void) {
    NSMutableArray *saved = NSMutableArray.array;
    for (NSPasteboardItem *item in quickClipboard().pasteboardItems) {
        NSPasteboardItem *copy = NSPasteboardItem.new;
        for (NSPasteboardType type in item.types) {
            NSData *data = [item dataForType:type];
            if (data) [copy setData:data forType:type];
        }
        if (copy.types.count) [saved addObject:copy];
    }
    return saved;
}

static void restoreClipboard(NSArray<NSPasteboardItem *> *items) {
    [quickClipboard() clearContents];
    if (items.count) [quickClipboard() writeObjects:items];
}

// Read only completed, inserted translations, and only by explicit opt-in.
// Never play Glance's own voice into an active caption session.
@interface TranslationReader : NSObject <AVSpeechSynthesizerDelegate>
@property AVSpeechSynthesizer *voice;
@property AVSpeechUtterance *line;
@end
static TranslationReader *readerVoice;

BOOL readTranslations(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:@"ReadTranslations"];
}

void stopReadingTranslation(void) {
    if (!readerVoice.line) return;
    readerVoice.line = nil;
    [readerVoice.voice stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    if (stage == QuickIdle) dropKey(&cancelKey);
}

void setReadTranslations(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"ReadTranslations"];
    if (!enabled) stopReadingTranslation();
}

@implementation TranslationReader
- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didFinishSpeechUtterance:(AVSpeechUtterance *)line {
    if (line == self.line) stopReadingTranslation();
}
- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didCancelSpeechUtterance:(AVSpeechUtterance *)line {
    if (line == self.line) stopReadingTranslation();
}
@end

static void readTranslation(NSString *text, NSString *target) {
    if (!target.length || !readTranslations() || captionsActive()) return;
    NSString *base = [target componentsSeparatedByString:@"-"].firstObject;
    for (AVSpeechSynthesisVoice *voice in AVSpeechSynthesisVoice.speechVoices) {
        if (![[voice.language componentsSeparatedByString:@"-"].firstObject isEqual:base]) continue;
        if (!readerVoice) {
            readerVoice = TranslationReader.new;
            readerVoice.voice = AVSpeechSynthesizer.new;
            readerVoice.voice.delegate = readerVoice;
        }
        AVSpeechUtterance *line = [AVSpeechUtterance speechUtteranceWithString:text];
        line.voice = [AVSpeechSynthesisVoice voiceWithLanguage:voice.language] ?: voice;
        readerVoice.line = line;
        if (!cancelKey) registerKey(kVK_Escape,0,CancelKey,&cancelKey);
        [readerVoice.voice speakUtterance:line];
        return;
    }
    showStatus(@"Pasted · No macOS voice for this language",NO);
}

static void paste(NSString *text, NSArray *destination, NSString *status, NSString *readIn) {
    NSPasteboard *board = quickClipboard();
    NSArray *saved = destination ? clipboardItems() : nil;
    if (!destination || ![destination isEqual:pasteTarget(NULL)]) {
        // Focus moved or couldn't be verified. Let the user choose where to paste.
        [board clearContents];
        [board setString:text forType:NSPasteboardTypeString];
        leave(@"Copied · Press ⌘V to paste");
        return;
    }
    enter(QuickPasting);
    NSPasteboardItem *item = NSPasteboardItem.new;
    [item setString:text forType:NSPasteboardTypeString];
    // Clipboard managers skip items with this marker.
    [item setString:@"" forType:@"org.nspasteboard.TransientType"];
    [board clearContents];
    [board writeObjects:@[item]];
    NSInteger change = board.changeCount;
    pressWithCommand(kVK_ANSI_V);
    after(.25,^{
        if (board.changeCount == change) restoreClipboard(saved);
        leave(status);
        readTranslation(text,readIn);
    });
}

// The likeliest of your spoken languages.
static NSString *spokenGuess(NSString *text) {
    NSArray *spoken = LanguageChoice.current.sources;
    if (spoken.count == 1) return spoken.firstObject;
    NLLanguageRecognizer *recognizer = NLLanguageRecognizer.new;
    [recognizer processString:text];
    NSDictionary<NLLanguage,NSNumber *> *scores = [recognizer languageHypothesesWithMaximum:60];
    NSString *best = nil;
    double score = 0;
    for (NSString *code in spoken) for (NLLanguage language in scores) {
        if (!sameLanguage(code,language) || scores[language].doubleValue <= score) continue;
        best = code;
        score = scores[language].doubleValue;
    }
    if (best) return best;
    for (NSString *code in spoken) if (rightToLeft(nativeName(code)) == rightToLeft(text)) return code;
    return spoken.firstObject;
}

// The selection can be in any language. Detection is unreliable for a few
// words, so those fall back to a spoken language chosen in the menu.
static NSString *selectionLanguage(NSString *text, NSString *target) {
    NSString *chosen = spokenGuess(text);
    NSString *found = CFBridgingRelease(CFStringTokenizerCopyBestStringLanguage((__bridge CFStringRef)text,
        CFRangeMake(0,(CFIndex)MIN(text.length,400))));
    if (!found || !speechBase(found) || [speechBase(found) isEqual:speechBase(chosen)]) return chosen;
    if (text.length >= 40) return found;
    for (NSString *pack in translationRoute(found,target)) if (!packInstalled(pack)) return chosen;
    return found;
}

// Live captions share the translation queue. Going one sentence at a time lets
// them in between, keeps line breaks and makes Esc take effect quickly.
static void translateSentences(NSString *text, NSArray<NSValue *> *ranges, NSUInteger next, NSMutableString *output,
                               NSString *source, NSString *target, NSArray *destination) {
    NSUInteger end = next ? NSMaxRange(ranges[next-1].rangeValue) : 0;
    if (next == ranges.count) {
        [output appendString:[text substringFromIndex:end]];
        addToHistory([text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet],
                 [output stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet],NO);
        paste(output,destination,@"Translated",target);
        return;
    }
    NSRange range = ranges[next].rangeValue;
    [output appendString:[text substringWithRange:NSMakeRange(end,range.location-end)]];
    NSUInteger current = attempt;
    translateSpeech([text substringWithRange:range],source,target,YES,^(NSString *translation) {
        if (current != attempt) return;
        if (!translation.length) { leave(@"Couldn’t translate this text"); return; }
        [output appendString:translation];
        translateSentences(text,ranges,next+1,output,source,target,destination);
    });
}

static void translateSelected(NSString *text, NSArray *destination) {
    NSCharacterSet *blank = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    if (![text stringByTrimmingCharactersInSet:blank].length) { leave(@"No text selected"); return; }
    if (text.length > 5000) { leave(@"Select up to 5,000 characters"); return; }
    LanguageChoice *choice = LanguageChoice.current;
    NSString *target = choice.target, *source = selectionLanguage(text,target);
    NSArray *route = translationRoute(source,target);
    if (!route.count) {
        leave([NSString stringWithFormat:@"Already in %@",targetNames()[target]]);
        return;
    }
    for (NSString *pack in route) if (!packInstalled(pack)) {
        leave([NSString stringWithFormat:@"Translation model not ready · %@",packName(pack)]);
        return;
    }
    NSMutableArray<NSValue *> *ranges = NSMutableArray.array;
    [text enumerateSubstringsInRange:NSMakeRange(0,text.length) options:NSStringEnumerationBySentences
        usingBlock:^(NSString *part, NSRange range, NSRange enclosing, BOOL *stop) {
            while (range.length && [blank characterIsMember:[text characterAtIndex:range.location]]) { range.location++; range.length--; }
            while (range.length && [blank characterIsMember:[text characterAtIndex:NSMaxRange(range)-1]]) range.length--;
            if (range.length) [ranges addObject:[NSValue valueWithRange:range]];
        }];
    enter(QuickTranslating);
    translateSentences(text,ranges,0,NSMutableString.string,source,target,destination);
}

static BOOL needsAccessibility(void) {
#ifdef GLANCE_TEST
    return NO; // The test app substitutes a private pasteboard and a fake field.
#else
    if (accessibilityAllowed(NO)) return NO;
    accessibilityAllowed(YES);
    showStatus(@"Allow Glance in Accessibility, then try again",NO);
    return YES;
#endif
}

static void startTranslating(void) {
    if (needsAccessibility()) return;
    NSArray *destination = pasteTarget(NULL);
    if (!destination) { showStatus(@"Select text in an accessible field",NO); return; }
    NSUInteger current = ++attempt;
    enter(QuickCopying);
    showStatus(@"Translating…",YES);
    // Keys still held from the shortcut would turn ⌘C into another command.
    waitUntil(^{ return modifiersReleased(); },1,^(BOOL released) {
        if (current != attempt) { enter(QuickIdle); return; }
        if (!released) { leave(@"Release the shortcut and try again"); return; }
        NSPasteboard *board = quickClipboard();
        NSArray *saved = clipboardItems();
        NSInteger before = board.changeCount;
        if (![destination isEqual:pasteTarget(NULL)]) { leave(@"Selection changed · Try again"); return; }
        pressWithCommand(kVK_ANSI_C);
        waitUntil(^BOOL{ return board.changeCount != before && [board stringForType:NSPasteboardTypeString] != nil; },.8,^(BOOL copied) {
            NSString *text = copied ? [board stringForType:NSPasteboardTypeString] : nil;
            // Put the clipboard back even after Esc. The copy was already on its way.
            if (board.changeCount != before) restoreClipboard(saved);
            if (current != attempt) enter(QuickIdle);
            else translateSelected(text,destination);
        });
    });
}

static BOOL microphoneDenied(void) {
    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
    return status == AVAuthorizationStatusDenied || status == AVAuthorizationStatusRestricted;
}

BOOL translationAvailable(NSString *target) {
    LanguageChoice *choice = LanguageChoice.current;
    if (!target.length) return NO;
    for (NSString *source in choice.sources) {
        if (sameLanguage(source,target)) continue;
        NSArray *route = translationRoute(source,target);
        if (!route.count) return NO;
        for (NSString *pack in route) if (!packInstalled(pack)) return NO;
    }
    return YES;
}

static void previewDictation(void) {
    if (!utterance || stage == QuickStarting || stage == QuickPasting) return;
    NSString *hint = stage == QuickTranscribing ? @"Finishing…" : quickHeld[dictationKey] ? @"Release to paste" :
        [NSString stringWithFormat:@"%@ to paste",quickKeys(dictationKey) ?: @"Shortcut"];
    showDictation(utterance.words,utterance.translation,utterance.target,hint,stage == QuickListening);
}

static void finishDictation(NSArray *destination, NSString *error) {
    NSUInteger current = attempt;
    enter(QuickTranscribing);
    previewDictation();
    [utterance finish:^(NSString *original, NSString *translated) {
        if (current != attempt) return;
        if (error) {
            if (original.length) addToHistory(original,@"",NO);
            NSString *reason = microphoneDenied() ? @"Allow Glance in Microphone settings" :
                [error componentsSeparatedByString:@". "].firstObject;
            leave(original.length ? @"Dictation stopped · Your words are in History" : reason);
        } else if (!original.length) leave(@"No speech heard");
        else if (utterance.target && !translated.length) {
            addToHistory(original,@"",NO);
            leave(@"Couldn’t translate · Your words are in History");
        } else {
            waitUntil(^{ return modifiersReleased(); },1,^(BOOL released) {
                if (current != attempt) return;
                rememberDictation(original,translated);
                // No synthetic keystroke if the shortcut modifiers are still down.
                paste(translated ?: original,released ? destination : nil,translated ? @"Translation pasted" : @"Pasted",utterance.target);
            });
        }
    }];
}

static void beginDictation(QuickAction action, NSTimeInterval time, NSString *target) {
    BOOL secure = NO;
    NSArray *destination = pasteTarget(&secure);
    if (secure) { showStatus(@"Can’t dictate into a password field",NO); return; }
    NSUInteger current = ++attempt;
    pressedAt = time;
    dictationKey = action;
    utterance = [[DictationText alloc] initWithTarget:target];
    utterance.changed = ^{ previewDictation(); };
    enter(QuickStarting);
    showStatus(@"Starting…",YES);
    startDictation([speechCodes() indexOfObject:LanguageChoice.current.source],^{
        if (current != attempt) return;
        enter(QuickListening);
        previewDictation();
    },^(BOOL final, NSUInteger language, NSString *text) {
        if (current == attempt) [utterance receive:text source:speechCodes()[language] final:final];
    },^(NSString *error) {
        if (current == attempt) finishDictation(destination,error);
    });
}

static void startDictating(QuickAction action, NSTimeInterval time) {
    NSString *target = action == DictateTranslated ?
        dictationTarget(NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier) : nil;
    if (!LanguageChoice.current.speechReady) { showStatus(@"Open Languages to download speech",NO); return; }
    if (action == DictateTranslated && !translationAvailable(target)) {
        showStatus(@"Open Shortcuts → Dictation to check languages",NO);
        return;
    }
    if (microphoneDenied()) { showStatus(@"Allow Glance in Microphone settings",NO); return; }
    if (needsAccessibility()) return;
    beginDictation(action,time,target);
}

static void repeatDictation(void) {
    NSString *text = lastDictation();
    if (!text.length) { showStatus(@"No recent dictation",NO); return; }
    if (needsAccessibility()) return;
    BOOL secure = NO;
    NSArray *destination = pasteTarget(&secure);
    if (secure) { showStatus(@"Can’t paste into a password field",NO); return; }
    if (!destination) { showStatus(@"Choose a text field to paste",NO); return; }
    NSUInteger current = ++attempt;
    enter(QuickRepeating);
    waitUntil(^{ return modifiersReleased(); },1,^(BOOL released) {
        if (current != attempt) return;
        if (!released) { leave(@"Release the shortcut and try again"); return; }
        if (!lastDictation() || ![destination isEqual:pasteTarget(NULL)]) { leave(@"Cancelled"); return; }
        paste(text,destination,@"Pasted last dictation",nil);
    });
}

static void cancelQuickAction(void) {
    if (stage == QuickIdle || stage == QuickPasting) return;
    attempt++;
    if (stage >= QuickStarting) stopDictation(NO);
    showStatus(@"Cancelled",NO);
    // A copy in flight still has to give the clipboard back.
    if (stage == QuickCopying) dropKey(&cancelKey);
    else enter(QuickIdle);
}

void handleQuickKey(uint32_t identifier, BOOL down, NSTimeInterval time) {
    if (identifier == CancelKey) {
        if (down) { stopReadingTranslation(); cancelQuickAction(); }
        return;
    }
    QuickAction action = identifier - FirstQuickKey;
    if (action >= QuickActionCount || !enabledAction(action) || quickHeld[action] == down) return;
    quickHeld[action] = down;
    if (stage == QuickIdle) {
        if (!down) return;
        stopReadingTranslation();
        if (action == TranslateSelection) startTranslating();
        else if (action == PasteLastDictation) repeatDictation();
        else startDictating(action,time);
        return;
    }
    if (!utterance || action != dictationKey) return;
    // Like Pause reading, a tap latches and a hold lasts until key-up.
    if (!down && time - pressedAt < .35) {
        previewDictation();
        return;
    }
    if (stage == QuickStarting) cancelQuickAction();
    else if (stage == QuickListening) {
        enter(QuickTranscribing);
        previewDictation();
        stopDictation(YES);
    }
}
