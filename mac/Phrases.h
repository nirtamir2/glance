#import <AppKit/AppKit.h>

// Both the translator and the caption reader consume this partition. The
// newline is a wire delimiter, never text drawn into the original sentence.
NSString *captionPhrases(NSString *speech);
