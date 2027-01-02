#import <Foundation/Foundation.h>

// Numeric IDs cross the Blood ABI only. Preferences and files use stable codes.
NSArray<NSString *> *speechCodes(void);
NSString *speechName(NSString *code);
NSString *speechBase(NSString *code);
NSString *speechPack(NSString *code);
NSDictionary<NSString *, NSString *> *targetNames(void);
NSArray<NSString *> *translationRoute(NSString *code, NSString *target);
NSArray<NSString *> *requiredPacks(NSArray<NSString *> *codes, NSString *target);
BOOL sameLanguage(NSString *code, NSString *target);
// What the language detector calls this speech. Spelling variants and regional
// dialects of one language sound the same to it.
NSString *speechVoice(NSString *code);
NSString *nativeName(NSString *code);
// The languages set up in macOS that Glance can caption, in the same order.
NSArray<NSString *> *systemLanguages(void);
// Add or remove one language. A variant replaces the one it sounds like, and
// the last language always stays.
NSArray<NSString *> *togglingLanguage(NSArray<NSString *> *codes, NSString *code);
NSString *targetToken(NSString *target);
NSString *packFolder(NSString *pack);
BOOL packInstalled(NSString *pack);
BOOL verifyPack(NSString *pack);
uint64_t downloadBytes(NSArray<NSString *> *packs);
NSString *packSize(uint64_t bytes);
NSArray<NSString *> *installedPacks(void);
NSString *packName(NSString *pack);
uint64_t installedBytes(NSString *pack);
BOOL removePack(NSString *pack, NSError **error);

@interface LanguageDownload : NSObject
@property (readonly) NSString *status;
@property (readonly) double progress; // From 0 to 1.
- (void)start:(NSArray<NSString *> *)packs completion:(void (^)(NSString *error))completion;
- (void)cancel;
@end

// Main-thread selection. Workers receive a snapshot of the pair.
@interface LanguageChoice : NSObject
// Everything you expect to hear. Locked while a session runs, so its worker
// can read the list too.
@property (atomic, copy, readonly) NSArray<NSString *> *sources;
// The only language, or "auto" when Glance picks one of several for each turn.
@property (nonatomic, readonly) NSString *source;
@property (nonatomic, copy) NSString *target;
@property (nonatomic) BOOL enabled;
+ (instancetype)current;
// Restores the translation last used with these languages.
- (void)chooseSource:(NSString *)code;
- (void)chooseSources:(NSArray<NSString *> *)codes;
// Keeps the current translation as long as it still works.
- (void)changeSources:(NSArray<NSString *> *)codes;
- (NSString *)title;   // Every name.
- (NSString *)summary; // Short enough for a menu row.
- (void)save;
- (NSArray<NSString *> *)packs;
- (NSArray<NSString *> *)speechPacks;
- (NSArray<NSString *> *)translationPacks;
- (BOOL)speechReady;
- (BOOL)translationReady;
- (NSArray<NSString *> *)targets;
@end
