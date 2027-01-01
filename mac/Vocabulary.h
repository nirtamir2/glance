#import <AppKit/AppKit.h>

// One local, user-edited list. Never populate it from captured content.
NSString *speechVocabulary(void);
void editSpeechVocabulary(void);
void testSpeechVocabulary(NSString *snapshot);
