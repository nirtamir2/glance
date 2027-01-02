#import "QuickActions.h"
#import "Transcript.h"

// A short list for this session. It is never written to disk.
enum { HistoryLimit = 200 };

@interface HistoryEntry : NSObject
@property(copy) NSString *source, *translation;
@property BOOL caption;
@end
@implementation HistoryEntry
@end

@interface HistoryReader : ReaderWindow
@end

static NSMutableArray<HistoryEntry *> *history;
static HistoryReader *historyReader;
// Clearing History or evicting this entry also forgets the paste shortcut.
static __weak HistoryEntry *recentDictation;

@implementation HistoryReader
- (instancetype)init {
    if (!(self = [super initWithTitle:@"Glance · History" autosave:@"GlanceHistory"])) return nil;
    [_text setAccessibilityLabel:@"Recent translations and dictation"];
    [self label:@"Clear" strong:NO];
    _status.frame = NSMakeRect(18,18,300,18);
    return self;
}
- (void)reload {
    NSMutableAttributedString *text = NSMutableAttributedString.new;
    for (HistoryEntry *entry in history) [text appendAttributedString:readerPair(entry.source,entry.translation,NO)];
    [_text.textStorage setAttributedString:text];
    _status.stringValue = history.count ? @"In memory until you quit" : @"Nothing yet";
    _follow.hidden = !history.count;
    [_text layoutSubtreeIfNeeded];
    [_text scrollPoint:NSMakePoint(0,NSHeight(_text.bounds))];
}
- (void)toggleFollow:(id)sender {
    recentDictation = nil;
    [history removeAllObjects];
    [self reload];
}
@end

// Lay out nothing while the window is closed.
static void refreshHistory(void) {
    if (historyReader && !historyReader.hidden) [historyReader reload];
}

void addToHistory(NSString *source, NSString *translation, BOOL caption) {
    if (!history) history = NSMutableArray.array;
    // Looking back at a caption translates it again.
    if (caption) for (HistoryEntry *entry in history)
        if (entry.caption && [entry.source isEqual:source] && [entry.translation isEqual:translation]) return;
    HistoryEntry *entry = HistoryEntry.new;
    entry.source = source;
    entry.translation = translation;
    entry.caption = caption;
    [history addObject:entry];
    if (history.count > HistoryLimit) {
        if (recentDictation == history.firstObject) recentDictation = nil;
        [history removeObjectAtIndex:0];
    }
    refreshHistory();
}

void rememberDictation(NSString *source, NSString *translation) {
    addToHistory(source,translation ?: @"",NO);
    recentDictation = history.lastObject;
}

NSString *lastDictation(void) {
    HistoryEntry *entry = recentDictation;
    return entry.translation.length ? entry.translation : entry.source;
}

void forgetCaptions(void) {
    [history filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(HistoryEntry *entry, NSDictionary *bindings) {
        return !entry.caption;
    }]];
    refreshHistory();
}

void showHistory(void) {
    if (!historyReader) historyReader = HistoryReader.new;
    [historyReader present];
    [historyReader reload];
}

// Called once per completed caption, when its translation arrives.
void gc_history_row(const uint8_t *bytes, size_t len, const uint8_t *second, size_t n) {
    @autoreleasepool {
        NSString *source = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
        NSString *translation = [[NSString alloc] initWithBytes:second length:n encoding:NSUTF8StringEncoding];
        if (source.length && translation.length) addToHistory(source,translation,YES);
    }
}
