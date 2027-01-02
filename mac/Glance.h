#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import "Echo.h"

// Event kinds mirror src/main.blood. Only this bridge crosses the Blood ABI.
typedef NS_ENUM(uint64_t, Action) {
    Quit, Toggle, Position, Language, Translate, Preview, CopyText, SaveText, Clear,
    Partial, Final, Translated, Stopped, Failed, Hide, TranslationFailed,
    AudioReady, LookBack, ReturnToLive, InputSource, ReadTranscript, PreviousCaption, NextCaption, AdvancePhrase, FinalWithTail,
    ReviewExpired, SuggestReply, AutoSave, OwnWords,
    MicrophoneMissing // Handled by the host. The session goes on with Mac audio.
};
typedef NS_ENUM(uint64_t, AudioSource) { SystemSound, Microphone, BothSources };
static inline NSString *sourceName(AudioSource source) {
    return @[@"System audio", @"Microphone", @"System + mic"][source];
}
void post(Action action, uint64_t arg, NSString *text);
NSString *resource(NSString *relative);
void gc_stop(void);
// A saved Core Audio UID survives reconnects. No preference follows macOS.
#define MicrophonePreference @"MicrophoneUID"
NSDictionary<NSString *,NSString *> *microphoneNames(void);
float captionLevel(void);
float dictationLevel(void);
BOOL dictationSilent(void);
void translateSpeech(NSString *text, NSString *source, NSString *target, BOOL final, void (^done)(NSString *));
void gc_start(uint64_t lang, uint64_t source);
BOOL speechReady(void);
void showWelcome(void);
void downloadLanguages(NSButton *anchor);
int smokeTest(NSString *path, NSUInteger language);

@interface Recognizer : NSObject
- (instancetype)initWithLanguage:(NSUInteger)language
                         output:(void (^)(BOOL final, NSUInteger source, NSString *text))output;
// Recognize your side of a call in the same language with the same loaded
// models. Feed it over the call's audio, so an echo isn't saved as your words.
- (instancetype)initSharing:(Recognizer *)other
                     output:(void (^)(BOOL final, NSUInteger source, NSString *text))output;
- (void)feed:(const float *)pcm count:(NSUInteger)count;
- (void)feed:(const float *)mic over:(const float *)call count:(NSUInteger)count;
- (void)finish;
@end

typedef NS_OPTIONS(NSUInteger, ReviewState) {
    CanPause = 1, Paused = 2, CanRewind = 4, CanAdvance = 8, ScrollReview = 16
};
void prepareControls(void);
void microphoneMissing(BOOL missing);
void confirmCopy(void);
void showControls(NSButton *anchor);
void placeCaptions(NSUInteger layout);
void updateControls(BOOL live, BOOL starting, BOOL finishing, BOOL hasShortcut, BOOL hasHistoryKey,
                    NSUInteger pos, NSUInteger lang, BOOL translate, NSUInteger count, AudioSource source, ReviewState review);
void updateReader(BOOL live, NSUInteger count);
BOOL rightToLeft(NSString *text);
NSArray<NSString *> *samplePhrases(NSString *language);
NSImage *statusIcon(BOOL listening);
