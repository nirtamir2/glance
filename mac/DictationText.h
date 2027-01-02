#import <Foundation/Foundation.h>

// One dictation on the main thread. Only the current phrase is previewed.
// A nil target keeps the original speech. A failed translation never produces
// a partial paste, but the original words remain available for recovery.
@interface DictationText : NSObject
- (instancetype)initWithTarget:(NSString *)target;
@property(readonly) NSString *target, *words, *translation;
@property(copy) void (^changed)(void);
- (void)receive:(NSString *)text source:(NSString *)source final:(BOOL)final;
- (void)finish:(void (^)(NSString *original, NSString *translated))done;
@end
