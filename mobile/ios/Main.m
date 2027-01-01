#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import "BloodViewController.h"
#import "../voice.h"
#if TARGET_OS_SIMULATOR
#import "Smoke.h"
#endif

static void capture(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer,
                    const AudioTimeStamp *time, UInt32 packets, const AudioStreamPacketDescription *descriptions) {
    uint64_t token = (uint64_t)context;
    if (token != mobile_microphone()) return;
    mobile_samples(token, buffer->mAudioData, buffer->mAudioDataByteSize / 2);
    if (AudioQueueEnqueueBuffer(queue, buffer, 0, NULL))
        mobile_failed(token, "Microphone disconnected.");
}

@interface Glance : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

@implementation Glance {
    AudioQueueRef _queue;
    NSTimer *_monitor;
    uint64_t _token;
}
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    mobile_configure([NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"Models"].fileSystemRepresentation);
    NSURL *empty = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"no-snapshot"];
    BloodViewController *screen = [[BloodViewController alloc] initWithSnapshotURL:empty];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.rootViewController = screen;
    screen.view.backgroundColor = [UIColor colorWithRed:16/255.0 green:20/255.0 blue:24/255.0 alpha:1];
    [self.window makeKeyAndVisible];
#if TARGET_OS_SIMULATOR
    smoke(screen.view);
#endif
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interrupted:)
        name:AVAudioSessionInterruptionNotification object:nil];
    return YES;
}
- (void)releaseInput {
    if (_queue) {
        AudioQueueDispose(_queue, true);
        _queue = NULL;
    }
    if (_token) [AVAudioSession.sharedInstance setActive:NO error:nil];
    _token = 0;
}
- (void)interrupted:(NSNotification *)note {
    if (_token && [note.userInfo[AVAudioSessionInterruptionTypeKey] integerValue] == AVAudioSessionInterruptionTypeBegan) {
        mobile_failed(_token, "Audio interrupted. Start again to resume.");
        [self releaseInput];
    }
}
- (void)openInput:(uint64_t)token {
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    AudioStreamBasicDescription format = {16000, kAudioFormatLinearPCM,
        kLinearPCMFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 2, 1, 2, 1, 16, 0};
    BOOL ok = [audio setCategory:AVAudioSessionCategoryRecord mode:AVAudioSessionModeMeasurement options:0 error:nil] &&
        [audio setActive:YES error:nil] &&
        !AudioQueueNewInput(&format, capture, (void *)token, NULL, NULL, 0, &_queue);
    for (int i = 0; ok && i < 3; ++i) {
        AudioQueueBufferRef buffer;
        ok = !AudioQueueAllocateBuffer(_queue, 3200, &buffer) && !AudioQueueEnqueueBuffer(_queue, buffer, 0, NULL);
    }
    if (ok && !AudioQueueStart(_queue, NULL)) {
        mobile_connected(token);
    } else {
        [self releaseInput];
        mobile_failed(token, "Microphone unavailable. Check your audio input.");
    }
}
- (void)syncInput {
    uint64_t token = mobile_microphone();
    if (_token == token) return;
    [self releaseInput];
    if (!token) return;
    _token = token;
    [AVAudioApplication requestRecordPermissionWithCompletionHandler:^(BOOL granted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != self->_token || token != mobile_microphone()) return;
            if (granted) [self openInput:token];
            else mobile_failed(token, "Enable microphone access in Settings to listen.");
        });
    }];
}
- (void)applicationDidBecomeActive:(UIApplication *)app {
    if (!_monitor) _monitor = [NSTimer scheduledTimerWithTimeInterval:0.1 target:self selector:@selector(syncInput) userInfo:nil repeats:YES];
}
- (void)applicationDidEnterBackground:(UIApplication *)app {
    [_monitor invalidate];
    _monitor = nil;
    gc_mobile_stop();
    [self releaseInput];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(Glance.class)); }
}
