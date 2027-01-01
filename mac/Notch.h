#import <AppKit/AppKit.h>

// Normalize a trackpad gesture, Magic Mouse burst or wheel tick to one step.
@interface CaptionScroll : NSObject
- (NSInteger)stepX:(CGFloat)x y:(CGFloat)y precise:(BOOL)precise phase:(NSEventPhase)phase
          momentum:(NSEventPhase)momentum at:(NSTimeInterval)time;
- (void)reset;
@end

// Captions in the notch resist a pull, tear off past a short distance and then
// follow the pointer. A release springs back, or glides on with its own speed.
typedef NS_ENUM(NSInteger, DragPhase) { DragIdle, DragPull, DragRecoil, DragCarry, DragGlide };

@interface CaptionDrag : NSObject
@property(readonly) DragPhase phase;
@property(readonly) BOOL held;
@property(readonly) NSPoint spot;   // Top left of the captions, in screen points.
@property(readonly) NSPoint offset; // Distance from the notch before tearing off.
@property(copy) void (^moved)(void);
@property(copy) void (^tore)(void);
- (void)grab:(NSPoint)cursor spot:(NSPoint)spot rest:(NSPoint)rest docked:(BOOL)docked at:(NSTimeInterval)time;
- (void)moveTo:(NSPoint)cursor at:(NSTimeInterval)time;
- (NSPoint)throwAt:(NSTimeInterval)time; // Where the captions would come to rest.
- (void)glideTo:(NSPoint)target completion:(void (^)(void))completion;
- (void)stepTo:(CFTimeInterval)now;
- (void)cancel;
@end

// Where captions can go on one display. The dock is their top left corner
// when they hang from the notch or menu bar.
typedef struct { NSRect visible; NSPoint dock; } CaptionArea;
NSUInteger nearestArea(NSPoint spot, NSSize size, const CaptionArea *areas, NSUInteger count);
NSPoint keepInside(NSPoint spot, NSSize size, NSRect visible);
BOOL landCaptions(NSPoint *spot, NSSize size, const CaptionArea *areas, NSUInteger count, NSUInteger *area);

@interface CaptionPanel : NSPanel
@property(nonatomic) BOOL scrollEnabled;
@property(copy) void (^navigate)(NSInteger step);
@property(copy) BOOL (^pointer)(NSEvent *event, NSPoint cursor);
@end

// Shows where the captions would dock.
@interface DockOutline : NSView
@property(nonatomic) BOOL near;
@end

// Beside the camera in the notch, and in a small bar under floating captions.
@interface CaptionBar : NSView
@property BOOL floating;
@property(copy) NSString *languages;
@end

@interface LiveButton : NSButton
@property BOOL pauses;
@end
@interface ReturnButton : LiveButton
@end
