#import <AppKit/AppKit.h>

// Apply to the final, fitted string. Never hold a recognition result in a queue.
@interface CaptionStream : NSObject
- (instancetype)initWithField:(NSTextField *)field translation:(BOOL)translation;
- (void)update;
- (void)reset;
@end
