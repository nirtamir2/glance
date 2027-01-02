#import <AppKit/AppKit.h>

// Translate the selection or dictate at the caret of the app in front. Nothing
// is loaded, asked for or timed until one of the shortcuts is pressed.
// Main thread only.
typedef NS_ENUM(NSUInteger, QuickAction) { TranslateSelection, DictateAtCaret, DictateTranslated, PasteLastDictation, QuickActionCount };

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
void handleQuickKey(uint32_t identifier, BOOL down, NSTimeInterval time);

BOOL dictationEnabled(void);
void setDictationEnabled(BOOL enabled);
NSString *dictationTarget(NSString *bundleID);
NSDictionary<NSString *,NSString *> *dictationRules(void);
void setDictationTarget(NSString *bundleID, NSString *target);
BOOL translationAvailable(NSString *target);
BOOL readTranslations(void);
void setReadTranslations(BOOL enabled);
void stopReadingTranslation(void);
BOOL accessibilityAllowed(BOOL ask);

// Implemented by the overlay. A busy status stays until the next one.
void showStatus(NSString *text, BOOL busy);
void showDictation(NSString *words, NSString *translation, NSString *target, NSString *hint, BOOL recording);
BOOL captionsActive(void);

// Microphone text for dictation, implemented next to the caption audio. The
// speech model and microphone are released before done is called.
typedef void (^DictationUpdate)(BOOL final, NSUInteger language, NSString *text);
void startDictation(NSUInteger language, void (^ready)(void), DictationUpdate update, void (^done)(NSString *error));
void stopDictation(BOOL keep);

// Source lines and translations from this session, in memory only.
void addToHistory(NSString *source, NSString *translation, BOOL caption);
void rememberDictation(NSString *source, NSString *translation);
NSString *lastDictation(void);
void forgetCaptions(void);
void showHistory(void);
