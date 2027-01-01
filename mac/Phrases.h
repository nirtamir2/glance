#import <AppKit/AppKit.h>

// Both the translator and the caption reader consume this partition. The
// newline is a wire delimiter, never text drawn into the original sentence.
NSString *captionPhrases(NSString *speech);
// Split turns first, then phrases. A phrase with a known speaker starts with
// "1" for the other side or "2" for you, followed by a tab.
NSString *captionTurns(NSString *speech);
