#import <AppKit/AppKit.h>

// Preferences are explicit. No model is selected or contacted on launch.
@interface ReplyModel : NSObject
@property(copy) NSString *provider, *model, *instructions;
@property BOOL enabled;
+ (instancetype)current;
- (void)save;
@end

typedef void (^ReplyProgress)(NSString *text);
typedef void (^ReplyCompletion)(NSString *answer, NSString *error);
@interface ReplyRequest : NSObject
+ (void)prepare:(ReplyModel *)model;
+ (instancetype)requestForModel:(ReplyModel *)model;
- (void)start:(NSString *)context language:(NSString *)language
    progress:(ReplyProgress)progress completion:(ReplyCompletion)completion;
- (void)cancel;
@end

void showCopilotSettings(void);
void copilotSettingsChanged(void);
void loadReplyModels(NSString *provider, void (^done)(NSArray<NSString *> *models, NSString *note));
NSString *replyExecutable(NSString *provider);

@interface ReplyButton : NSButton
@property BOOL active;
@end

typedef NS_ENUM(NSUInteger, ReplyState) { ReplyWaiting, ReplyStreaming, ReplyReady, ReplyFailed };
@interface ReplyLine : NSView
- (void)clear;
- (CGFloat)show:(NSString *)answer translation:(NSString *)translation state:(ReplyState)state width:(CGFloat)width;
@end
