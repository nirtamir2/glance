#import <AppKit/AppKit.h>

// Preferences are explicit. No model is selected or contacted on launch.
@interface ReplyModel : NSObject
@property(copy) NSString *provider, *model, *instructions;
@property(copy) NSString *effort;
@property(copy) NSArray<NSString *> *favorites;
@property BOOL enabled, fast;
+ (instancetype)current;
- (void)save;
@end

typedef void (^ReplyProgress)(NSString *text);
typedef void (^ReplyCompletion)(NSString *answer, NSString *error);
@interface ReplyRequest : NSObject
+ (void)prepare:(ReplyModel *)model;
+ (instancetype)requestForModel:(ReplyModel *)model;
// Live suggestions may pass. Preview should demonstrate a reply.
- (void)start:(NSString *)conversation language:(NSString *)language mayPass:(BOOL)mayPass
    progress:(ReplyProgress)progress completion:(ReplyCompletion)completion;
- (void)cancel;
@end

void showCopilotSettings(void);
void copilotSettingsChanged(void);
@interface ReplyChoice : NSObject
@property(copy) NSString *provider, *model, *name;
@property(copy) NSArray<NSString *> *efforts;
@property BOOL supportsFast;
@property(readonly) NSString *key;
+ (instancetype)provider:(NSString *)provider model:(NSString *)model name:(NSString *)name;
@end

BOOL replyPassed(NSString *answer);
NSArray<NSString *> *replyProviders(void);
BOOL validReplyID(NSString *provider, NSString *model);
void loadReplyModels(NSString *provider, void (^done)(NSArray<ReplyChoice *> *models, NSString *note));
void loadOllamaModels(void (^done)(NSArray<NSString *> *models, NSString *note));
NSString *replyExecutable(NSString *provider);
NSMutableDictionary *replyEnvironment(NSString *path);

@interface ReplyButton : NSButton
- (CGFloat)titleWidth;
@end

typedef NS_ENUM(NSUInteger, ReplyState) { ReplyWaiting, ReplyStreaming, ReplyReady, ReplyFailed };
@interface ReplyLine : NSView
@property(readonly) ReplyButton *stop;
- (void)clear;
- (CGFloat)show:(NSString *)answer translation:(NSString *)translation state:(ReplyState)state
         status:(NSString *)status width:(CGFloat)width minimum:(CGFloat)minimum;
@end
