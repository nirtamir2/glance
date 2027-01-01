#import <Foundation/Foundation.h>

typedef NS_ENUM(NSUInteger, Speaker) { UnknownSpeaker, OtherSpeaker, OwnSpeaker };

// Private-use characters mark the start of a turn. They never reach the
// overlay, the transcript or a model.
#define OtherMark @"\uE001"
#define OwnMark @"\uE002"

// Captions come from one mix of both inputs. Remember how loud each input was,
// so a recognized word can be traced back to the side that said it.
// Use on the recognition queue only.
@interface SpeakerTrack : NSObject
- (void)addSystem:(const float *)system count:(NSUInteger)systemCount
              mic:(const float *)mic count:(NSUInteger)micCount total:(NSUInteger)total;
- (Speaker)from:(NSUInteger)start to:(NSUInteger)end;
@end
