#import <Foundation/Foundation.h>

// Numeric IDs cross the Blood ABI only. Preferences and files use stable codes.
NSArray<NSString *> *speechCodes(void);
NSString *speechName(NSString *code);
NSString *speechBase(NSString *code);
NSString *speechPack(NSString *code);
NSDictionary<NSString *, NSString *> *targetNames(void);
NSArray<NSString *> *translationRoute(NSString *code, NSString *target);
NSArray<NSString *> *requiredPacks(NSString *code, NSString *target);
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
- (void)start:(NSArray<NSString *> *)packs completion:(void (^)(NSString *error))completion;
- (void)cancel;
@end

// Main-thread selection. Workers receive a snapshot of the pair.
@interface LanguageChoice : NSObject
@property (nonatomic, copy) NSString *source, *target;
@property (nonatomic) BOOL enabled;
+ (instancetype)current;
- (void)chooseSource:(NSString *)code;
- (void)save;
- (NSArray<NSString *> *)packs;
- (NSArray<NSString *> *)speechPacks;
- (NSArray<NSString *> *)translationPacks;
- (BOOL)speechReady;
- (BOOL)translationReady;
- (NSArray<NSString *> *)targets;
@end
