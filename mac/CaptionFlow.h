#import <AppKit/AppKit.h>

// Lay out a single phrase. Its beginning stays pinned while words arrive.
@interface CaptionFlow : NSObject
- (instancetype)initWithField:(NSTextField *)field;
- (BOOL)show:(NSString *)text width:(CGFloat)width rtl:(BOOL)rtl;
- (void)reset;
@end
