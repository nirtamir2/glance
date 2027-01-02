// Exercise both native paths without opening a microphone or a system tap.
#import "Audio.m"
#import "Echo.m"

static NSUInteger opened, finished;
static Action event;
static BOOL missing;
void post(Action action, uint64_t arg, NSString *text) {
    if (action == MicrophoneMissing) { missing = YES; return; }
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
@property NSUInteger refusals; // Attempts that find no usable microphone.
@property(copy) void (^permissionReply)(BOOL);
@end

@implementation TestSound
- (void)requestMicrophoneAccess:(void (^)(BOOL))reply { self.permissionReply = reply; }
- (OSStatus)connectSystem {
    self.openedSystem = YES;
    system = [[AudioFeed alloc] initWithRate:48000];
    return noErr;
}
- (NSString *)connectMicrophone {
    if (self.refusals) { self.refusals--; return @"No microphone"; }
    self.openedMic = YES;
    return nil;
}
@end

static void testStartup(void) {
    for (AudioSource source=SystemSound; source<=BothSources; source++) {
        opened = finished = 0;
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
        NSCAssert(opened == (source == BothSources ? 2 : 1),@"One recognizer for each side");
        [sound end:nil];
        expectEvent(Stopped);
        NSCAssert(finished == opened,@"Both sides finish before captions stop");
    }
    for (int cancel=0; cancel<=1; ++cancel) {
        TestSound *sound = TestSound.new;
        [sound begin:0 source:cancel ? BothSources : Microphone];
        if (cancel) [sound end:nil];
        sound.permissionReply(cancel); // Grant arrives after cancellation, otherwise deny.
        sound.permissionReply = nil;
        expectEvent(cancel ? Stopped : Failed);
        NSCAssert(!sound.openedMic && !sound.openedSystem && !missing,@"No partial capture on denial or cancellation");
    }
    // Both inputs are the default. Someone who refuses the microphone, or has
    // none, still gets captions for the other side.
    for (int refused=0; refused<=1; ++refused) {
        opened = finished = 0;
        missing = NO;
        TestSound *sound = TestSound.new;
        sound.refusals = !refused;
        [sound begin:0 source:BothSources];
        sound.permissionReply(!refused);
        sound.permissionReply = nil;
        expectEvent(AudioReady);
        NSCAssert(missing && sound.openedSystem && !sound.openedMic,@"Carry on with Mac audio");
        [sound end:nil];
        expectEvent(Stopped);
        NSCAssert(finished == 1,@"Only the other side is recognized");
    }
    // Headphones change the input in the middle of a call. Several notices can
    // arrive at once, and the new input can take a moment to appear.
    for (AudioSource source=Microphone; source<=BothSources; source++) for (NSUInteger refusals=0; refusals<=4; refusals+=2) {
        missing = NO;
        TestSound *sound = TestSound.new;
        [sound begin:0 source:source];
        sound.permissionReply(YES);
        sound.permissionReply = nil;
        expectEvent(AudioReady);
        sound.openedMic = NO;
        sound.refusals = refusals;
        [sound replaceMicrophone:0];
        [sound replaceMicrophone:0];
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:3];
        while (!sound.openedMic && !missing && !event && limit.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        NSCAssert(sound.refusals == 0,@"Try again until the input settles, but not forever");
        NSCAssert(sound.openedMic == (refusals < 4),@"Continue with the new microphone");
        NSCAssert(missing == (refusals == 4 && source == BothSources),@"Or with the other side alone");
        if (refusals == 4 && source == Microphone) expectEvent(Failed);
        else {
            [sound end:nil];
            expectEvent(Stopped);
        }
    }
    TestSound *invalid = TestSound.new;
    [invalid begin:0 source:(AudioSource)NSNotFound];
    expectEvent(Failed);
    NSCAssert(!invalid.permissionReply && !invalid.openedSystem && !invalid.openedMic,@"Invalid input cannot start capture");
}

@interface TestDictation : Dictation
@property NSUInteger connections;
@end
@implementation TestDictation
- (void)requestMicrophoneAccess:(void (^)(BOOL))reply { reply(YES); }
- (NSString *)connectMicrophone {
    self.connections++;
    mic = [[AudioFeed alloc] initWithRate:16000];
    return nil;
}
- (void)simulateSilence { connectedAt -= 3; }
- (void)inject:(float)value {
    float samples[512];
    for (int i=0; i < 512; i++) samples[i] = value;
    AudioBufferList list = {.mNumberBuffers=1,.mBuffers[0]={1,sizeof(samples),samples}};
    receive(&mic->ring,&list);
    dispatch_sync(worker,^{ [self drain:NO]; });
}
- (BOOL)listening { return running; }
@end

static void testDictation(void) {
    __block BOOL ready = NO;
    __block NSString *heard = nil;
    TestDictation *sound = TestDictation.new;
    NSMutableArray *updates = NSMutableArray.array;
    sound.ready = ^{ ready = YES; };
    sound.update = ^(BOOL final, NSUInteger language, NSString *text) {
        [updates addObject:@[@(final),@(language),text]];
    };
    sound.done = ^(NSString *error) { heard = error ?: @"done"; };
    [sound begin:0 source:Microphone];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!ready && limit.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    NSCAssert(ready,@"Dictation starts");
    [sound tell:Partial arg:0 text:@"Draft"];
    [sound tell:Final arg:0 text:@"First."];
    [sound tell:Final arg:1 text:@"Second."];
    [sound end:nil];
    while (!heard && limit.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    NSCAssert([heard isEqual:@"done"] && sound.connections == 1 && !event && !sound.update,@"Dictation stays separate from captions");
    NSCAssert([updates isEqual:(@[@[@NO,@0,@"Draft"],@[@YES,@0,@"First."],@[@YES,@1,@"Second."]])],
              @"Preserve draft, final and language for every turn");
}

static void runUntil(BOOL (^finished)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!finished() && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    NSCAssert(finished(),@"Mic did not settle");
}

static TestDictation *testMicrophone(void (^done)(NSString *)) {
    __block BOOL ready = NO;
    TestDictation *sound = TestDictation.new;
    dictation = sound;
    sound.ready = ^{ ready = YES; };
    sound.update = ^(BOOL final, NSUInteger language, NSString *text) {};
    sound.done = done;
    [sound begin:0 source:Microphone];
    runUntil(^BOOL{ return ready; });
    return sound;
}

static void testSharedMic(void) {
    // Drive the same input callback used by the native tap in both start orders.
    for (int first = 0; first <= 1; first++) {
        MicrophoneRoutes *routes = MicrophoneRoutes.new;
        AudioFeed *caption = [[AudioFeed alloc] initWithRate:16000];
        AudioFeed *reply = [[AudioFeed alloc] initWithRate:16000];
        dispatch_source_t wake = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_ADD,0,0,dispatch_get_main_queue());
        dispatch_resume(wake);
        float sample = .25;
        AudioBufferList list = {.mNumberBuffers=1,.mBuffers[0]={1,sizeof(sample),&sample}};
        if (first) [routes setFeed:reply wake:wake dictation:YES];
        [routes setFeed:caption wake:wake dictation:NO];
        if (!first) {
            atomic_store(&reservingMic,true);
            routeMicrophone(routes,&list);
            [routes setFeed:reply wake:wake dictation:YES];
            atomic_store(&reservingMic,false);
        }
        routeMicrophone(routes,&list);
        NSCAssert(atomic_load(&reply->ring.write) == 1 && reply->ring.samples[0] == sample,@"Reply hears the mic");
        NSCAssert(atomic_load(&caption->ring.write) == 2-first && !caption->ring.samples[0] && !caption->ring.samples[1],
                  @"Real-time caption stream gets silence during startup and dictation");
        NSCAssert([routes setFeed:nil wake:nil dictation:!first],@"Keep shared hardware open");
        routeMicrophone(routes,&list);
        NSCAssert(first ? reply->ring.samples[1] == sample : caption->ring.samples[2] == sample,
                  @"Survivor keeps receiving input");
        NSCAssert(![routes setFeed:nil wake:nil dictation:first],@"Last user closes the tap");
        dispatch_source_cancel(wake);
    }
}

// Use the real attach/detach paths with a synthetic hardware tap.
@interface CallInput : Sound
@end
@implementation CallInput
- (void)requestMicrophoneAccess:(void (^)(BOOL))reply { reply(YES); }
@end
@interface ReplyInput : Dictation
@end
@implementation ReplyInput
- (void)requestMicrophoneAccess:(void (^)(BOOL))reply { reply(YES); }
@end

static void testOverlappingSessions(void) {
    for (int first = 0; first <= 1; first++) {
        __block BOOL ready = NO, done = NO;
        sharedInput = MicrophoneInput.new;
        sharedInput->deviceUID = [NSUserDefaults.standardUserDefaults stringForKey:MicrophonePreference];
        sharedInput->rate = 16000;
        MicrophoneRoutes *outputs = sharedInput->routes = MicrophoneRoutes.new;
        active = CallInput.new;
        dictation = ReplyInput.new;
        dictation.ready = ^{ ready = YES; };
        dictation.done = ^(NSString *error) { NSCAssert(!error,@"Clean shutdown"); done = YES; };
        dictation.update = ^(BOOL final, NSUInteger language, NSString *text) {};
        if (first) {
            [dictation begin:0 source:Microphone];
            runUntil(^BOOL{ return ready; });
        }
        [active begin:0 source:Microphone];
        expectEvent(AudioReady);
        if (!first) {
            [dictation begin:0 source:Microphone];
            runUntil(^BOOL{ return ready; });
        }
        NSCAssert(outputs->captions && outputs->typing && outputs == sharedInput->routes,@"One tap for both sessions");
        if (first) {
            gc_stop();
            expectEvent(Stopped);
            NSCAssert(!outputs->captions && outputs->typing && sharedInput && !done,@"Keep dictation alive");
        }
        stopDictation(NO);
        runUntil(^BOOL{ return done; });
        if (!first) {
            NSCAssert(outputs->captions && !outputs->typing && sharedInput && active,@"Keep captions alive");
            gc_stop();
            expectEvent(Stopped);
        }
        NSCAssert(!active && !dictation && !sharedInput && !atomic_load(&reservingMic),@"Last consumer releases hardware");
    }
}

static void testInputFeedback(void) {
    NSCAssert(selectMicrophone(nil,nil) && !selectMicrophone(nil,@"nonexistent.test.input"),
              @"A missing device never falls through to a different microphone");
    __block NSUInteger completions = 0;
    TestDictation *sound = testMicrophone(^(NSString *error) {
        NSCAssert(!error,@"Speech during the tail counts"); completions++;
    });
    NSCAssert(!dictationSilent(),@"Allow startup time");
    [sound simulateSilence];
    NSCAssert(dictationSilent(),@"Detect a mic with no callbacks");
    [sound inject:0];
    NSCAssert(dictationSilent() && dictationLevel() == 0,@"Silent PCM");
    stopDictation(YES);
    NSCAssert(sound.listening,@"Keep the end of the last syllable");
    [sound inject:.05];
    NSCAssert(!dictationSilent() && dictationLevel() > .3 && !captionLevel(),@"Live input, separate meters");
    runUntil(^BOOL{ return completions == 1; });
    NSCAssert(!dictation && !dictationLevel(),@"Input ends with the session");
    sound = testMicrophone(^(NSString *error) { completions++; });
    stopDictation(YES);
    stopDictation(NO);
    NSCAssert(!sound.listening && !dictation,@"Escape cancels immediately, even after release");
    TestDictation *next = testMicrophone(^(NSString *error) {
        NSCAssert([error hasPrefix:@"No mic signal"],@"Give a specific silent-input error");
        completions++;
    });
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.21]];
    NSCAssert(dictation == next && next.listening && completions == 2,@"Stale release leaves next session alone");
    [next simulateSilence];
    stopDictation(YES);
    runUntil(^BOOL{ return completions == 3; });
}

@interface Recognizer ()
@property NSMutableData *received;
@end
@implementation Recognizer
- (instancetype)init {
    if ((self = [super init])) _received = NSMutableData.data;
    return self;
}
- (instancetype)initWithLanguage:(NSUInteger)language output:(void (^)(BOOL, NSUInteger, NSString *))output {
    opened++;
    return [self init];
}
- (instancetype)initSharing:(Recognizer *)other output:(void (^)(BOOL, NSUInteger, NSString *))output {
    NSCAssert(other,@"Load the models first");
    opened++;
    return [self init];
}
- (void)feed:(const float *)samples count:(NSUInteger)count {
    [_received appendBytes:samples length:count*sizeof(float)];
}
- (void)feed:(const float *)mic over:(const float *)call count:(NSUInteger)count { [self feed:mic count:count]; }
- (void)finish { finished++; }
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

static void expectLevel(Recognizer *side, NSUInteger from, NSUInteger to, float level) {
    const float *out = side.received.bytes;
    for (NSUInteger i = from; i < to; i++) NSCAssert(fabsf(out[i]-level) < .012,@"Sample %lu is %f, not %f",(unsigned long)i,out[i],level);
}

static void testRouting(void) {
    dispatch_queue_t lane = dispatch_queue_create("test",DISPATCH_QUEUE_SERIAL);
    for (AudioSource source=SystemSound; source<=BothSources; source++) {
        AudioFeed *system = source == Microphone ? nil : [[AudioFeed alloc] initWithRate:48000];
        AudioFeed *mic = source == SystemSound ? nil : [[AudioFeed alloc] initWithRate:44100];
        Recognizer *main = Recognizer.new, *own = source == BothSources ? Recognizer.new : nil;
        // Three seconds also exercises wraparound in both input rings.
        for (int i = 0; i < 300; ++i) {
            if (system) supply(system,480,.12);
            if (mic && i%10 == 9) supply(mic,4410,.31);
            deliver(system,mic,main,own,lane,NO);
        }
        deliver(system,mic,main,own,lane,YES);
        dispatch_sync(lane,^{});
        NSUInteger n = main.received.length/sizeof(float);
        NSCAssert(n > 47800 && n <= 48000,@"Input duration changed for %@ (%lu samples)",sourceName(source),(unsigned long)n);
        expectLevel(main,500,n-500,source == Microphone ? .31 : .12);
        if (own) {
            NSCAssert(own.received.length == main.received.length,@"Both sides share one clock");
            expectLevel(own,500,n-500,.31);
        }
        NSCAssert(!system.pending.length && !mic.pending.length,@"Stop must flush both tails");
    }
    AudioFeed *a = [[AudioFeed alloc] initWithRate:16000], *b = [[AudioFeed alloc] initWithRate:16000];
    Recognizer *theirs = Recognizer.new, *yours = Recognizer.new;
    supply(a,3200,.8);
    deliver(a,b,theirs,yours,lane,NO);
    dispatch_sync(lane,^{});
    NSCAssert(theirs.received.length == 1600*sizeof(float) && yours.received.length == theirs.received.length,
              @"A silent partner cannot block the other input");
    expectLevel(yours,0,1600,0);
    supply(b,1600,.8);
    deliver(a,b,theirs,yours,lane,YES);
    dispatch_sync(lane,^{});
    expectLevel(theirs,1650,3100,.8);
    expectLevel(yours,1650,3100,.8);
}

// Noise with the rhythm of speech: words of random loudness with short gaps.
static NSData *talk(unsigned seed, double seconds, float level) {
    srand48(seed);
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)(seconds*16000)*sizeof(float)];
    float *out = data.mutableBytes;
    for (NSUInteger i = 0, n = data.length/sizeof(float); i < n;) {
        NSUInteger word = 2400+drand48()*4800, gap = 400+drand48()*3200;
        float loud = level*(.2+.8*drand48());
        for (NSUInteger k = 0; k < word && i < n; k++) out[i++] = loud*sin(M_PI*k/word)*(2*drand48()-1);
        i += gap;
    }
    return data;
}

// The microphone hears the call a little later and quieter, over its own noise.
static EchoTrack *hear(NSData *call, NSData *voice, float leak, NSUInteger delay, NSMutableData *kept) {
    NSUInteger n = call.length/sizeof(float);
    const float *x = call.bytes, *y = voice.bytes;
    NSMutableData *mic = [NSMutableData dataWithLength:call.length];
    float *out = mic.mutableBytes;
    for (NSUInteger i = 0; i < n; i++) out[i] = (i >= delay ? x[i-delay]*leak : 0) + (i < voice.length/sizeof(float) ? y[i] : 0) + .001*(2*drand48()-1);
    EchoTrack *track = EchoTrack.new;
    for (NSUInteger i = 0; i < n; i += 700) [kept appendData:[track hear:out+i over:x+i count:MIN(700,n-i)]];
    [kept appendData:track.rest];
    return track;
}

static double echoed(EchoTrack *track, double from, double to) {
    NSUInteger hits = 0, words = 0;
    for (double at = from; at+.3 <= to; at += .3, words++) hits += [track echoFrom:at*16000 to:(at+.3)*16000];
    return (double)hits/words;
}

static float level(NSData *sound, double from, double to) {
    const float *x = sound.bytes;
    double sum = 0;
    for (NSUInteger i = from*16000; i < to*16000; i++) sum += x[i]*x[i];
    return sqrt(sum/((to-from)*16000));
}

static void testEcho(void) {
    NSMutableData *call = talk(1,20,.3).mutableCopy;
    NSData *silence = [NSMutableData dataWithLength:call.length];
    for (NSNumber *leak in @[@1,@.3,@.08]) for (NSNumber *delay in @[@480,@2400,@6400]) {
        NSMutableData *kept = NSMutableData.data;
        NSCAssert(echoed(hear(call,silence,leak.floatValue,delay.unsignedIntegerValue,kept),0,20) > .9,@"Echo at %@ after %@ samples",leak,delay);
        NSCAssert(kept.length == call.length,@"Every sample keeps its place");
        NSCAssert(level(kept,10,20) < .2*leak.floatValue*level(call,10,20),@"Recognize %f of an echo at %@",level(kept,10,20),leak);
    }
    // Headphones: talking over the call for its whole length loses nothing.
    for (unsigned seed = 2; seed < 30; seed++) {
        NSData *voice = talk(seed,20,.3);
        NSMutableData *kept = NSMutableData.data;
        NSCAssert(echoed(hear(call,voice,0,0,kept),0,20) == 0,@"Your words are not an echo (%u)",seed);
        NSCAssert(level(kept,0,20) >= .99*level(voice,0,20),@"Nothing is silenced (%u)",seed);
    }
    // Speakers: you talk over the call from 8 s, louder than its echo.
    for (unsigned seed = 300; seed < 320; seed++) {
        NSMutableData *voice = [NSMutableData dataWithLength:8*16000*sizeof(float)], *kept = NSMutableData.data;
        [voice appendData:talk(seed,12,.3)];
        hear(call,voice,.1,1600,kept);
        NSCAssert(level(kept,5,8) < .2*.1*level(call,5,8),@"Silence the echo before you talk (%u)",seed);
        NSCAssert(level(kept,8,20) > .95*level(voice,8,20),@"Keep your voice over the echo (%u)",seed);
    }
    // Speakers: the call stops at 12 s, then you answer.
    NSMutableData *answer = [NSMutableData dataWithLength:(NSUInteger)(12.6*16000)*sizeof(float)];
    [answer appendData:talk(40,7,.2)];
    memset((float *)call.mutableBytes+12*16000,0,8*16000*sizeof(float));
    EchoTrack *track = hear(call,answer,.4,1600,nil);
    NSCAssert(echoed(track,0,12) > .9 && echoed(track,12.6,19.5) == 0,@"Keep the answer, drop the echo");
    NSCAssert(![track echoFrom:400*16000 to:401*16000] && ![track echoFrom:5 to:5],@"Nothing heard there");
    // Two short openings can match by chance, but hardly ever.
    NSUInteger lost = 0;
    for (unsigned seed = 50; seed < 250; seed++)
        lost += echoed(hear(talk(seed,2.5,.3),talk(seed+1000,2.5,.3),0,0,nil),0,2.4) > 0;
    NSCAssert(lost <= 1,@"Lost your words in %lu of 200 openings",(unsigned long)lost);
}

int main(void) {
    @autoreleasepool {
        testStartup();
        testDictation();
        testInputFeedback();
        testSharedMic();
        testOverlappingSessions();
        testRouting();
        testEcho();
        puts("System, mic and combined input passed: permission, cancellation, routing, 48/44.1 kHz clocks, echo and stop.");
    }
}
