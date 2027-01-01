#import <AppKit/AppKit.h>

// One local, user-edited list. Never populate it from captured content.
NSString *speechVocabulary(void);
// A snapshot for the recognition worker. Nil when no rules are configured.
typedef NSString *(^SpeechCorrection)(NSString *line);
SpeechCorrection speechCorrection(void);
void editSpeechVocabulary(void);
void testSpeechVocabulary(NSString *snapshot);
