#import <AppKit/AppKit.h>

// Preferences are explicit. No model is selected or contacted on launch.
@interface ReplyModel : NSObject
@property(copy) NSString *provider, *model, *instructions;
@property BOOL enabled;
+ (instancetype)current;
- (void)save;
@end

typedef void (^ReplyCompletion)(NSString *answer, NSString *error);
@interface ReplyRequest : NSObject
- (void)start:(ReplyModel *)model context:(NSString *)context language:(NSString *)language
    translateTo:(NSString *)target completion:(ReplyCompletion)completion;
- (void)cancel;
@end

void showCopilotSettings(void);
void copilotSettingsChanged(void);
void loadReplyModels(NSString *provider, void (^done)(NSArray<NSString *> *models, NSString *note));
NSString *replyExecutable(NSString *provider);

@interface ReplyButton : NSButton
@property BOOL active;
@end

@interface ReplyLine : NSView
- (void)clear;
- (CGFloat)show:(NSString *)answer translation:(NSString *)translation pending:(BOOL)pending width:(CGFloat)width;
@end
