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

static NSAlert *editor(NSString *text, NSTextView **field) {
    NSAlert *alert = NSAlert.new;
    alert.messageText = @"Speech vocabulary";
    alert.informativeText = @"Add up to 32 names or terms, one per line. Reblood and Glance share this list on this Mac. Pairly can use it if you turn it on there.";
    [alert addButtonWithTitle:@"Save"];
    [alert addButtonWithTitle:@"Cancel"];
    NSScrollView *box = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,350,182)];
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
    view.accessibilityLabel = @"Names and terms";
    box.documentView = view;
    alert.accessoryView = box;
    alert.window.initialFirstResponder = view;
    *field = view;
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
    NSTextView *field;
    NSAlert *alert = editor(original,&field);
    while (alert.runModal == NSAlertFirstButtonReturn) {
        NSString *terms = normalized(field.string);
        if (terms && ([original isEqual:terms] || saveList(url,original,terms))) return;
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
    NSTextView *field;
    NSAlert *alert = editor(sample,&field);
    [alert layout];
    NSView *view = alert.window.contentView;
    NSBitmapImageRep *image = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
    NSCAssert([[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:snapshot atomically:YES],@"Preview vocabulary");
}
