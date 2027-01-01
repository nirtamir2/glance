#import <Foundation/Foundation.h>

// Without headphones the microphone hears the call as well, and the other
// side's words would be saved a second time as yours. Compare how both inputs
// rise and fall to tell a replay from someone talking over the call.
// Use on one queue only. Positions are 16 kHz samples.
@interface EchoTrack : NSObject
// Returns your voice with the recognized echo silenced. It runs up to 120 ms
// late, so the start of a word is kept. Ask for the rest when sound stops.
- (NSData *)hear:(const float *)mic over:(const float *)system count:(NSUInteger)n;
- (NSData *)rest;
- (BOOL)echoFrom:(NSUInteger)start to:(NSUInteger)end;
@end
