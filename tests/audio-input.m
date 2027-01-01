// Exercise both native paths without opening a microphone or a system tap.
#import "Audio.m"
#import "Speakers.m"

static NSMutableData *received;
static Action event;
void post(Action action, uint64_t arg, NSString *text) {
    NSCAssert(NSThread.isMainThread && !event, @"Unexpected extra audio event");
    event = action;
}

static void expectEvent(Action expected) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!event && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    NSCAssert(event == expected, @"Expected event %llu, got %llu",expected,event);
    event = 0;
}

// Exercise the real startup and teardown queues, substituting only the
// permission prompt, device connections and speech model.
@interface TestSound : Sound
@property BOOL openedSystem, openedMic;
@property(copy) void (^permissionReply)(BOOL);
@end

@implementation TestSound
- (void)requestMicrophoneAccess:(void (^)(BOOL))reply { self.permissionReply = reply; }
- (OSStatus)connectSystem { self.openedSystem = YES; return noErr; }
- (NSString *)connectMicrophone { self.openedMic = YES; return nil; }
@end

static void testStartup(void) {
    for (AudioSource source=SystemSound; source<=BothSources; source++) {
        TestSound *sound = TestSound.new;
        [sound begin:0 source:source];
        NSCAssert((sound.permissionReply != nil) == (source != SystemSound),@"Request access only for mic modes");
        if (sound.permissionReply) {
            sound.permissionReply(YES);
            sound.permissionReply = nil;
        }
        expectEvent(AudioReady);
        NSCAssert(sound.openedSystem == (source != Microphone) && sound.openedMic == (source != SystemSound),
                  @"Connect only the chosen inputs for %@",sourceName(source));
        [sound end:nil];
        expectEvent(Stopped);
    }
    for (int cancel=0; cancel<=1; ++cancel) {
        TestSound *sound = TestSound.new;
        [sound begin:0 source:BothSources];
        if (cancel) [sound end:nil];
        sound.permissionReply(cancel); // Grant arrives after cancellation, otherwise deny.
        sound.permissionReply = nil;
        expectEvent(cancel ? Stopped : Failed);
        NSCAssert(!sound.openedMic && !sound.openedSystem,@"No partial capture on denial or cancellation");
    }
    TestSound *invalid = TestSound.new;
    [invalid begin:0 source:(AudioSource)NSNotFound];
    expectEvent(Failed);
    NSCAssert(!invalid.permissionReply && !invalid.openedSystem && !invalid.openedMic,@"Invalid input cannot start capture");
}

@implementation Recognizer
- (instancetype)initWithLanguage:(NSUInteger)language output:(void (^)(BOOL, NSUInteger, NSString *))output {
    return [super init];
}
- (void)feed:(const float *)samples count:(NSUInteger)count {
    [received appendBytes:samples length:count*sizeof(float)];
}
- (void)finish {}
@end

static void supply(AudioFeed *feed, unsigned n, float value) {
    float samples[4800];
    NSCAssert(n <= 4800, @"Test input too large");
    for (unsigned i = 0; i < n; i++) samples[i] = value;
    AudioBufferList list = {.mNumberBuffers=1,.mBuffers[0]={1,n*sizeof(float),samples}};
    receive(&feed->ring,&list);
    NSError *error = [feed drain];
    NSCAssert(!error,@"Resampling failed: %@",error);
}

int main(void) {
    @autoreleasepool {
        testStartup();
        received = NSMutableData.data;
        Recognizer *decoder = Recognizer.new;
        for (AudioSource source=SystemSound; source<=BothSources; source++) {
            AudioFeed *system = source == Microphone ? nil : [[AudioFeed alloc] initWithRate:48000];
            AudioFeed *mic = source == SystemSound ? nil : [[AudioFeed alloc] initWithRate:44100];
            received.length = 0;
            // Three seconds also exercises wraparound in both input rings.
            for (int i = 0; i < 300; ++i) {
                if (system) supply(system,480,.12);
                if (mic && i%10 == 9) supply(mic,4410,.31);
                deliver(system,mic,decoder,NO);
            }
            deliver(system,mic,decoder,YES);
            NSUInteger n = received.length/sizeof(float);
            NSCAssert(n > 47800 && n <= 48000,@"Input duration changed for %@ (%lu samples)",sourceName(source),(unsigned long)n);
            const float *out = received.bytes;
            float expected = source == SystemSound ? .12 : source == Microphone ? .31 : .43;
            for (NSUInteger i = 500; i < n-500; i++)
                NSCAssert(fabsf(out[i]-expected)<.012,@"Unexpected sample for %@ at %lu",sourceName(source),(unsigned long)i);
            NSCAssert(!system.pending.length && !mic.pending.length,@"Stop must flush both tails");
        }
        AudioFeed *a = [[AudioFeed alloc] initWithRate:16000];
        AudioFeed *b = [[AudioFeed alloc] initWithRate:16000];
        received.length = 0;
        supply(a,3200,.8);
        deliver(a,b,decoder,NO);
        NSCAssert(received.length == 1600*sizeof(float),@"Silent partner cannot block the other input");
        supply(b,1600,.8);
        deliver(a,b,decoder,YES);
        NSCAssert(((const float *)received.bytes)[1700] == 1.0f,@"Summed samples must not exceed full scale");
        // Track levels on the same clock the recognizer hears: their turn with
        // some echo in the mic, then yours over line noise, then silence.
        decoder.speakers = SpeakerTrack.new;
        AudioFeed *theirs = [[AudioFeed alloc] initWithRate:48000], *yours = [[AudioFeed alloc] initWithRate:44100];
        for (int i = 0; i < 300; i++) {
            supply(theirs,480,i < 100 ? .1 : i < 200 ? .004 : 0);
            supply(yours,441,i < 100 ? .06 : i < 200 ? .1 : 0);
            deliver(theirs,yours,decoder,NO);
        }
        deliver(theirs,yours,decoder,YES);
        NSCAssert([decoder.speakers from:3200 to:9600] == OtherSpeaker,@"Echo in the mic is still the other side");
        NSCAssert([decoder.speakers from:19200 to:25600] == OwnSpeaker,@"Line noise doesn't claim your voice");
        NSCAssert([decoder.speakers from:36800 to:43200] == UnknownSpeaker && [decoder.speakers from:90000 to:99999] == UnknownSpeaker,
                  @"Silence and the future have no speaker");
        for (int i = 0; i < 125; i++) [decoder.speakers addSystem:NULL count:0 mic:NULL count:0 total:16000];
        NSCAssert([decoder.speakers from:3200 to:9600] == UnknownSpeaker,@"Overwritten audio can't name a speaker");
        puts("System, mic and combined input passed: permission, cancellation, routing, 48/44.1 kHz mixing and stop.");
    }
}
