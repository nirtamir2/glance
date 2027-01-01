#import "Vocabulary.h"

static NSURL *termsURL(void) {
    NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [base URLByAppendingPathComponent:@"Speech Vocabulary/terms.txt"];
}

// TinyASR considers at most 32 hints. Preserve the spelling of the first copy.
static NSString *normalized(NSString *input) {
    NSMutableOrderedSet *keys = NSMutableOrderedSet.orderedSet;
    NSMutableArray *terms = NSMutableArray.array;
    for (NSString *line in [input componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *term = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!term.length || [keys containsObject:term.lowercaseString]) continue;
        if (term.length > 64 || terms.count >= 32 ||
            [term rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].length) return nil;
        [keys addObject:term.lowercaseString];
        [terms addObject:term];
    }
    return [terms componentsJoinedByString:@"\n"];
}

static NSString *readList(NSURL *url) {
    NSError *error = nil;
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:&error];
    if ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError) return @"";
    if (![attrs.fileType isEqual:NSFileTypeRegular] || attrs.fileSize > 16384) return nil;
    return [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil];
}

NSString *speechVocabulary(void) {
    return normalized(readList(termsURL())) ?: @"";
}

static BOOL saveList(NSURL *url, NSString *original, NSString *value) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dir = url.URLByDeletingLastPathComponent;
    if (![fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]) return NO;
    __block BOOL saved = NO;
    [NSFileCoordinator.new coordinateWritingItemAtURL:url options:0 error:nil byAccessor:^(NSURL *path) {
        if (![readList(path) isEqual:original]) return;
        saved = [value writeToURL:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }];
    return saved;
}

// Shared hints are input to TinyASR. Exact corrections are private to Glance
// and operate on complete words in the output, before phrasing or translation.
static NSString *const CorrectionsKey = @"SpeechCorrections";

static NSDictionary<NSString *,NSString *> *correctionRules(NSString *text) {
    NSMutableDictionary *rules = NSMutableDictionary.dictionary;
    NSCharacterSet *spaces = NSCharacterSet.whitespaceCharacterSet;
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if (![line stringByTrimmingCharactersInSet:spaces].length) continue;
        NSArray *pair = [line componentsSeparatedByString:@"="];
        if (pair.count != 2 || rules.count >= 32 ||
            [line rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].length) return nil;
        NSString *heard = [pair[0] stringByTrimmingCharactersInSet:spaces];
        NSString *written = [pair[1] stringByTrimmingCharactersInSet:spaces];
        if (!heard.length || !written.length || heard.length > 64 || written.length > 64 ||
            rules[heard.lowercaseString]) return nil;
        rules[heard.lowercaseString] = written;
    }
    return rules;
}

static SpeechCorrection correctionFor(NSString *text) {
    NSDictionary *rules = correctionRules(text);
    if (!rules.count) return nil;
    NSArray *keys = [rules.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [@(b.length) compare:@(a.length)];
    }];
    NSMutableArray *choices = NSMutableArray.array;
    for (NSString *key in keys) [choices addObject:[NSRegularExpression escapedPatternForString:key]];
    NSString *pattern = [NSString stringWithFormat:@"(?<![\\p{L}\\p{M}\\p{N}_])(?:%@)(?![\\p{L}\\p{M}\\p{N}_])",
                         [choices componentsJoinedByString:@"|"]];
    NSRegularExpression *matcher = [NSRegularExpression regularExpressionWithPattern:pattern
        options:NSRegularExpressionCaseInsensitive error:nil];
    return ^NSString *(NSString *line) {
        // A breath marker takes one space in the lookup. Preserve all other
        // punctuation and apply literal replacements once, without chaining.
        NSString *lookup = [line stringByReplacingOccurrencesOfString:@"\u2028" withString:@" "];
        NSArray *hits = [matcher matchesInString:lookup options:0 range:NSMakeRange(0,lookup.length)];
        if (!hits.count) return [line copy];
        NSMutableString *result = line.mutableCopy;
        for (NSTextCheckingResult *hit in hits.reverseObjectEnumerator) {
            NSString *value = rules[[lookup substringWithRange:hit.range].lowercaseString];
            if (value) [result replaceCharactersInRange:hit.range withString:value];
        }
        return [result copy];
    };
}

SpeechCorrection speechCorrection(void) {
    return correctionFor([NSUserDefaults.standardUserDefaults stringForKey:CorrectionsKey]);
}

// A menu bar app has no standard Edit menu to dispatch these shortcuts.
@interface VocabularyText : NSTextView
@end
@implementation VocabularyText
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ((event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) == NSEventModifierFlagCommand) {
        NSString *action = @{@"a":@"selectAll:",@"c":@"copy:",@"x":@"cut:",@"v":@"paste:"}[event.charactersIgnoringModifiers];
        if (action) return [NSApp sendAction:NSSelectorFromString(action) to:self from:self];
    }
    return [super performKeyEquivalent:event];
}
@end

static NSTextView *addList(NSView *parent, CGFloat y, NSString *label, NSString *hint, NSString *text) {
    NSTextField *title = [NSTextField labelWithString:label];
    title.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    title.frame = NSMakeRect(0,y+131,376,18);
    [parent addSubview:title];
    NSTextField *help = [NSTextField labelWithString:hint];
    help.font = [NSFont systemFontOfSize:12];
    help.textColor = NSColor.secondaryLabelColor;
    help.frame = NSMakeRect(0,y+110,376,18);
    [parent addSubview:help];
    NSScrollView *box = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,y,376,104)];
    box.hasVerticalScroller = YES;
    box.borderType = NSBezelBorder;
    NSTextView *view = [[VocabularyText alloc] initWithFrame:(NSRect){NSZeroPoint,box.contentSize}];
    view.richText = NO;
    view.allowsUndo = YES;
    view.automaticSpellingCorrectionEnabled = NO;
    view.automaticTextReplacementEnabled = NO;
    view.automaticQuoteSubstitutionEnabled = NO;
    view.automaticDashSubstitutionEnabled = NO;
    view.textContainerInset = NSMakeSize(6,8);
    view.font = [NSFont systemFontOfSize:14];
    view.string = text;
    view.accessibilityLabel = label;
    view.accessibilityHelp = hint;
    box.documentView = view;
    [parent addSubview:box];
    return view;
}

static NSAlert *editor(NSString *text, NSString *rules, NSTextView **field, NSTextView **corrections) {
    NSAlert *alert = NSAlert.new;
    alert.messageText = @"Speech vocabulary";
    alert.informativeText = @"Use up to 32 lines in each list. Changes apply the next time you start captions.";
    [alert addButtonWithTitle:@"Save"];
    [alert addButtonWithTitle:@"Cancel"];
    NSView *lists = [[NSView alloc] initWithFrame:NSMakeRect(0,0,376,314)];
    *field = addList(lists,165,@"Names and terms",@"Shared with Reblood and, if enabled, Pairly on this Mac.",text);
    *corrections = addList(lists,0,@"Corrections in Glance",@"Fix captions before translation, like Versal = Vercel.",rules);
    alert.accessoryView = lists;
    alert.window.initialFirstResponder = *field;
    return alert;
}

void editSpeechVocabulary(void) {
    NSURL *url = termsURL();
    NSString *original = readList(url);
    if (!original) {
        NSAlert *error = NSAlert.new;
        error.messageText = @"Couldn’t read the vocabulary";
        error.informativeText = url.path;
        [error runModal];
        return;
    }
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSTextView *field, *corrections;
    NSAlert *alert = editor(original,[prefs stringForKey:CorrectionsKey] ?: @"",&field,&corrections);
    while (alert.runModal == NSAlertFirstButtonReturn) {
        NSString *terms = normalized(field.string);
        if (!correctionRules(corrections.string)) {
            alert.informativeText = @"Use up to 32 unique corrections like Versal = Vercel. Each side needs 1–64 characters.";
            continue;
        }
        if (terms && ([original isEqual:terms] || saveList(url,original,terms))) {
            if (corrections.string.length) [prefs setObject:corrections.string forKey:CorrectionsKey];
            else [prefs removeObjectForKey:CorrectionsKey];
            return;
        }
        alert.informativeText = terms ?
            @"Couldn’t save. The list may have changed in another app. Copy your edits and reopen the vocabulary." :
            @"Use up to 32 lines of plain text, each up to 64 characters. Remove tabs and other control characters.";
    }
}

void testSpeechVocabulary(NSString *snapshot) {
    NSURL *dir = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSURL *url = [dir URLByAppendingPathComponent:@"terms.txt"];
    NSString *sample = @"Pairly\nReblood\nSupabase\nורצל";
    NSCAssert([normalized(@"  Pairly\r\npairly\n\nורצל ") isEqual:@"Pairly\nורצל"],@"Deduplicate names");
    NSCAssert(!normalized([@"" stringByPaddingToLength:65 withString:@"a" startingAtIndex:0]),@"Long term");
    NSCAssert(saveList(url,@"",sample) && !saveList(url,@"",@"conflict") && [readList(url) isEqual:sample],@"Save without losing edits");
    NSCAssert(saveList(url,sample,@"") && !readList(url).length,@"Clear terms");
    [NSFileManager.defaultManager removeItemAtURL:dir error:nil];
    NSString *rules = @"Versal = Vercel\nopen coat = OpenCode";
    SpeechCorrection correct = correctionFor(rules);
    NSCAssert(!correctionFor(@"") && !correctionRules(@"bad") && !correctionRules(@"=Vercel") &&
              !correctionRules(@"old = ") && !correctionRules(@"x = y\nX = z"),@"Validate corrections");
    NSCAssert([correct(@"Versal, OPEN\u2028coat. Universal.") isEqual:@"Vercel, OpenCode. Universal."],@"Match whole phrases");
    SpeechCorrection literal = correctionFor(@"a = b\nb = c\na b = $1\nC++ = CPP\nורצל = Vercel");
    NSCAssert([literal(@"A b, a. B! C++ ורצל") isEqual:@"$1, b. c! CPP Vercel"],@"Longest literal match, once");
    NSTextView *field, *corrections;
    NSAlert *alert = editor(sample,rules,&field,&corrections);
    [alert layout];
    NSView *view = alert.window.contentView;
    NSBitmapImageRep *image = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
    NSCAssert([[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:snapshot atomically:YES],@"Preview vocabulary");
}
