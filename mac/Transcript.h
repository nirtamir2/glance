#import <AppKit/AppKit.h>
#import "PanelMotion.h"

// The floating dark window behind the transcript and History: scrolling text,
// a status and one button at the bottom.
@interface ReaderWindow : NSObject <NSWindowDelegate> {
@protected
    NSPanel *_window;
    NSScrollView *_scroll;
    NSTextView *_text;
    NSTextField *_status;
    NSButton *_follow;
    PanelMotion *_motion;
}
@property NSPanel *window;
@property NSScrollView *scroll;
@property NSTextView *text;
@property NSTextField *status;
@property NSButton *follow;
@property PanelMotion *motion;
@property(readonly) BOOL hidden;
- (instancetype)initWithTitle:(NSString *)title autosave:(NSString *)name;
- (void)label:(NSString *)label strong:(BOOL)strong;
- (void)toggleFollow:(id)sender; // The button.
- (void)clear;                    // Also runs when the window closes.
- (void)present;
@end

// One line above its translation. Your side of a call has its own color.
NSAttributedString *readerPair(NSString *original, NSString *translated, BOOL mine);
