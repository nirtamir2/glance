#import <Foundation/Foundation.h>

// Optional text files for completed captions. Main thread only.
BOOL savingEnabled(void);
// Returns NO and leaves saving off when the folder cannot be written.
BOOL setSaving(BOOL on);
NSURL *savingFolder(void);
BOOL setSavingFolder(NSURL *folder);
// Why the latest write failed, until a later one succeeds.
NSString *savingProblem(void);
// Completed captions that still need a translation or a retry.
BOOL savingPending(void);
NSURL *savedFile(void);
// Write everything completed so far without waiting for translations.
void finishSaving(void);

// Implemented by the menu.
void refreshSaving(void);
