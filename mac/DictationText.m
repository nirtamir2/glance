#import "DictationText.h"
#import "Glance.h"
#import "Languages.h"

// Recognition may revise the open phrase many times. Only completed phrases
// join the result. Keep their language so a bilingual turn can pass through.
@interface DictatedPhrase : NSObject
@property(copy) NSString *text, *source, *output;
@end
@implementation DictatedPhrase
@end

@implementation DictationText {
    NSMutableArray<DictatedPhrase *> *committed;
    DictatedPhrase *draft, *visible;
    NSUInteger next;
    BOOL translating, failed;
    void (^completion)(NSString *, NSString *);
}

- (instancetype)initWithTarget:(NSString *)target {
    if ((self = [super init])) {
        _target = target.copy;
        committed = NSMutableArray.array;
    }
    return self;
}

- (NSString *)words { return visible.text; }
- (NSString *)translation { return visible.output; }

- (void)receive:(NSString *)text source:(NSString *)source final:(BOOL)final {
    text = [[text stringByReplacingOccurrencesOfString:@"\u2028" withString:@" "]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length || completion) return;
    if (!final && [draft.text isEqual:text] && [draft.source isEqual:source]) return;
    DictatedPhrase *phrase = DictatedPhrase.new;
    phrase.text = text;
    phrase.source = source;
    if (final) [committed addObject:phrase];
    // Keep a complete pair together during a revision. If the translator
    // falls a second update behind, show the new words on their own.
    BOOL keepPair = draft && draft == visible && visible.output.length && [visible.source isEqual:source];
    draft = final ? nil : phrase;
    if (_target && sameLanguage(source,_target)) phrase.output = text;
    if (!keepPair || phrase.output || failed) {
        visible = phrase;
        if (self.changed) self.changed();
    }
    [self advance];
}

- (void)finish:(void (^)(NSString *, NSString *))done {
    draft = nil;
    completion = [done copy];
    [self advance];
}

// At most one job on the shared translator. Coalesce drafts, prioritize
// commits and discard replies for corrected text or a cancelled session.
- (void)advance {
    if (translating) return;
    if (_target && !failed) {
        while (next < committed.count && committed[next].output) next++;
        BOOL final = next < committed.count;
        DictatedPhrase *phrase = final ? committed[next] : draft;
        if (phrase && !phrase.output) {
            translating = YES;
            __weak DictationText *weakSelf = self;
            translateSpeech(phrase.text,phrase.source,_target,final,^(NSString *result) {
                [weakSelf resolved:result phrase:phrase final:final];
            });
            return;
        }
    }
    if (!completion) return;
    NSMutableArray *originals = NSMutableArray.array, *translations = NSMutableArray.array;
    for (DictatedPhrase *phrase in committed) {
        [originals addObject:phrase.text];
        if (phrase.output.length) [translations addObject:phrase.output];
    }
    void (^done)(NSString *, NSString *) = completion;
    completion = nil;
    done([originals componentsJoinedByString:@" "],
         _target && !failed ? [translations componentsJoinedByString:@" "] : nil);
}

- (void)resolved:(NSString *)result phrase:(DictatedPhrase *)phrase final:(BOOL)final {
    translating = NO;
    if (final && !result.length) failed = YES;
    // An empty draft waits for more speech instead of retrying in a loop.
    phrase.output = result ?: @"";
    if (phrase == (draft ?: committed.lastObject)) {
        visible = phrase;
        if (self.changed) self.changed();
    }
    [self advance];
}
@end
