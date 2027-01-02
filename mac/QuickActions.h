#import <AppKit/AppKit.h>

// Translate the selection or dictate at the caret of the app in front. Nothing
// is loaded, asked for or timed until one of the two shortcuts is pressed.
// Main thread only.
typedef NS_ENUM(NSUInteger, QuickAction) { TranslateSelection, DictateAtCaret };

NSString *quickActionName(QuickAction action);
// Registered at launch and rebindable. The keys are nil when cleared.
NSString *quickKeys(QuickAction action);
// Returns why the keys can't be used, or nil once they are saved.
NSString *setQuickKeys(QuickAction action, NSEvent *event);
void clearQuickKeys(QuickAction action);
void resetQuickKeys(void);
BOOL quickKeysChanged(void);
// Suspended while a new shortcut is typed, so the current one can be pressed.
void listenForQuickKeys(BOOL on);
void pressedQuickKey(uint32_t identifier);

BOOL accessibilityAllowed(BOOL ask);

// Implemented by the overlay. A busy status stays until the next one.
void showStatus(NSString *text, BOOL busy);
BOOL captionsActive(void);

// Microphone text for dictation, implemented next to the caption audio. The
// speech model and microphone are released before done is called.
void startDictation(NSUInteger language, void (^ready)(void), void (^done)(NSString *text, NSString *error));
void stopDictation(BOOL keep);

// Source lines and translations from this session, in memory only.
void addToHistory(NSString *source, NSString *translation, BOOL caption);
void forgetCaptions(void);
void showHistory(void);
