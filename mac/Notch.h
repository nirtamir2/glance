#import <AppKit/AppKit.h>

// Normalize a trackpad gesture, Magic Mouse burst or wheel tick to one step.
@interface CaptionScroll : NSObject
- (NSInteger)stepX:(CGFloat)x y:(CGFloat)y precise:(BOOL)precise phase:(NSEventPhase)phase
          momentum:(NSEventPhase)momentum at:(NSTimeInterval)time;
- (void)reset;
@end

@interface CaptionPanel : NSPanel
@property(nonatomic) BOOL scrollEnabled;
@property(copy) void (^navigate)(NSInteger step);
@end

@interface LiveButton : NSButton
@end
