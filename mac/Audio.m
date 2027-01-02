#import "Glance.h"
#import "QuickActions.h"
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardware.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <stdatomic.h>
#import <os/lock.h>
#import <Accelerate/Accelerate.h>
#import <AudioToolbox/AudioToolbox.h>

static NSString *deviceString(AudioDeviceID device, AudioObjectPropertySelector key) {
    AudioObjectPropertyAddress address = {key,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    CFStringRef value = NULL;
    UInt32 size = sizeof(value);
    if (AudioObjectGetPropertyData(device,&address,0,NULL,&size,&value)) return nil;
    return CFBridgingRelease(value);
}

NSDictionary<NSString *,NSString *> *microphoneNames(void) {
    AudioObjectPropertyAddress devices = {kAudioHardwarePropertyDevices,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject,&devices,0,NULL,&size) || !size) return @{};
    NSMutableData *storage = [NSMutableData dataWithLength:size];
    AudioDeviceID *ids = storage.mutableBytes;
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject,&devices,0,NULL,&size,ids)) return @{};
    NSMutableDictionary *names = NSMutableDictionary.dictionary;
    AudioObjectPropertyAddress inputs = {kAudioDevicePropertyStreams,kAudioDevicePropertyScopeInput,kAudioObjectPropertyElementMain};
    for (NSUInteger i=0; i < size/sizeof(*ids); i++) {
        UInt32 bytes = 0;
        if (AudioObjectGetPropertyDataSize(ids[i],&inputs,0,NULL,&bytes) || !bytes) continue;
        NSString *uid = deviceString(ids[i],kAudioDevicePropertyDeviceUID);
        NSString *name = deviceString(ids[i],kAudioObjectPropertyName);
        if (uid.length && name.length) names[uid] = name;
    }
    return names;
}

// Resolve the persistent ID on every connection. Only this engine changes input.
static BOOL selectMicrophone(AVAudioInputNode *node, NSString *uid) {
    if (!uid.length) return YES;
    AudioObjectPropertyAddress address = {kAudioHardwarePropertyTranslateUIDToDevice,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    CFStringRef key = (__bridge CFStringRef)uid;
    AudioDeviceID device = kAudioObjectUnknown, actual = kAudioObjectUnknown;
    UInt32 size = sizeof(device);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject,&address,sizeof(key),&key,&size,&device) ||
        device == kAudioObjectUnknown || !node.audioUnit) return NO;
    return !AudioUnitSetProperty(node.audioUnit,kAudioOutputUnitProperty_CurrentDevice,kAudioUnitScope_Global,0,&device,size) &&
           !AudioUnitGetProperty(node.audioUnit,kAudioOutputUnitProperty_CurrentDevice,kAudioUnitScope_Global,0,&actual,&size) &&
           actual == device;
}

// Each audio source has a separate single-producer ring. Only the worker resamples,
// decodes or allocates buffers. System sound is never sent to a file.
enum { Capacity = 131072, Chunk = 4096 };
typedef struct {
    _Atomic uint64_t write, read;
    float samples[Capacity];
} Ring;

@interface AudioFeed : NSObject {
@public
    Ring ring;
@private
    AVAudioConverter *converter;
    AVAudioPCMBuffer *input, *output;
}
@property(readonly) NSMutableData *pending;
- (instancetype)initWithRate:(double)rate;
- (NSError *)drain;
@end

static void writeSamples(Ring *r, const AudioBufferList *list, BOOL silence) {
    if (!list || list->mNumberBuffers == 0) return;
    AudioBuffer b = list->mBuffers[0];
    if (!b.mData || b.mNumberChannels != 1) return;
    uint64_t start = atomic_load(&r->write);
    unsigned n = b.mDataByteSize/sizeof(float);
    if (n > Capacity - (start - atomic_load(&r->read))) return;
    unsigned pos = start % Capacity;
    unsigned first = MIN(n,Capacity-pos);
    if (silence) {
        memset(r->samples+pos,0,first*sizeof(float));
        if (n>first) memset(r->samples,0,(n-first)*sizeof(float));
    } else {
        memcpy(r->samples+pos,b.mData,first*sizeof(float));
        if (n>first) memcpy(r->samples,(float *)b.mData+first,(n-first)*sizeof(float));
    }
    atomic_store(&r->write,start+n);
}

static void receive(Ring *r, const AudioBufferList *list) {
    writeSamples(r,list,NO);
}

@implementation AudioFeed
- (instancetype)initWithRate:(double)rate {
    if (!(self = [super init]) || !(rate > 0)) return nil;
    AVAudioFormat *native = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:1];
    AVAudioFormat *speech = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:16000 channels:1];
    input = [[AVAudioPCMBuffer alloc] initWithPCMFormat:native frameCapacity:Chunk];
    output = [[AVAudioPCMBuffer alloc] initWithPCMFormat:speech frameCapacity:ceil(Chunk*16000/rate)+128];
    converter = [[AVAudioConverter alloc] initFromFormat:native toFormat:speech];
    if (!input || !output || !converter) return nil;
    _pending = NSMutableData.data;
    return self;
}
- (NSError *)drain {
    uint64_t end = atomic_load(&ring.write);
    uint64_t at = atomic_load(&ring.read);
    while (at < end) {
        unsigned n = (unsigned)MIN(MIN(Chunk,end-at),Capacity-(at%Capacity));
        input.frameLength = n;
        memcpy(input.floatChannelData[0],ring.samples+(at%Capacity),n*sizeof(float));
        at += n;
        atomic_store(&ring.read,at);
        __block BOOL consumed = NO;
        NSError *error = nil;
        output.frameLength = 0;
        [converter convertToBuffer:output error:&error withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount count, AVAudioConverterInputStatus *status) {
            if (consumed) { *status = AVAudioConverterInputStatus_NoDataNow; return nil; }
            consumed = YES;
            *status = AVAudioConverterInputStatus_HaveData;
            return self->input;
        }];
        if (error) return error;
        if (output.frameLength) [_pending appendBytes:output.floatChannelData[0] length:output.frameLength*sizeof(float)];
    }
    return nil;
}
@end

// Take exactly n samples. An input that has nothing yet was silent.
static NSData *take(AudioFeed *feed, NSUInteger n) {
    NSMutableData *pending = feed.pending, *chunk = [NSMutableData dataWithLength:n*sizeof(float)];
    NSRange ready = NSMakeRange(0,MIN(pending.length,chunk.length));
    memcpy(chunk.mutableBytes,pending.bytes,ready.length);
    [pending replaceBytesInRange:ready withBytes:NULL length:0];
    return chunk;
}

// The tap and microphone can run at different rates and callback sizes. Keep
// both sides on one clock after resampling, so an echo lines up with the call.
// Limit the wait for a missing partner to 100 ms, and send any unpaired tail on
// stop. Single-source sessions never wait for a partner.
static void deliver(AudioFeed *system, AudioFeed *mic, Recognizer *decoder, Recognizer *own, dispatch_queue_t lane, BOOL flush) {
    NSUInteger na = system.pending.length / sizeof(float), nb = mic.pending.length / sizeof(float);
    NSUInteger n = MAX(na,nb);
    if (own && !flush) n = MAX(MIN(na,nb), n > 1600 ? n-1600 : 0);
    if (!n) return;
    if (own) {
        NSData *call = take(system,n), *voice = take(mic,n);
        // Your side runs on its own queue and never holds up the live caption.
        dispatch_async(lane,^{ @autoreleasepool {
            [own feed:voice.bytes over:call.bytes count:n];
        } });
        [decoder feed:call.bytes count:n];
    } else [decoder feed:take(system ?: mic,n).bytes count:n];
}

// One hardware tap, including when captions start during a dictation. Main
// swaps feeds under the lock. The audio thread never waits on the UI.
@interface MicrophoneRoutes : NSObject {
@public
    os_unfair_lock lock;
    AudioFeed *captions, *typing;
    dispatch_source_t captionSignal, typingSignal;
}
@end
@implementation MicrophoneRoutes
- (BOOL)setFeed:(AudioFeed *)feed wake:(dispatch_source_t)signal dictation:(BOOL)forTyping {
    os_unfair_lock_lock(&lock);
    if (forTyping) { typing = feed; typingSignal = signal; }
    else { captions = feed; captionSignal = signal; }
    BOOL used = typing || captions;
    os_unfair_lock_unlock(&lock);
    return used;
}
@end

// Reserve the mic through startup and input changes, even before a dictation
// feed is ready. Silence keeps the caption echo reference aligned with the call.
static _Atomic bool reservingMic;
static void routeMicrophone(MicrophoneRoutes *routes, const AudioBufferList *list) {
    if (!os_unfair_lock_trylock(&routes->lock)) return;
    if (routes->captions) {
        writeSamples(&routes->captions->ring,list,routes->typing || atomic_load(&reservingMic));
        dispatch_source_merge_data(routes->captionSignal,1);
    }
    if (routes->typing) {
        receive(&routes->typing->ring,list);
        dispatch_source_merge_data(routes->typingSignal,1);
    }
    os_unfair_lock_unlock(&routes->lock);
}

@interface MicrophoneInput : NSObject {
@public
    AVAudioEngine *engine;
    MicrophoneRoutes *routes;
    double rate;
    BOOL micTap;
    NSString *deviceUID;
}
@end
static MicrophoneInput *sharedInput;
@implementation MicrophoneInput
- (NSString *)open:(NSString *)micUID {
    deviceUID = micUID;
    routes = MicrophoneRoutes.new;
    engine = [AVAudioEngine new];
    AVAudioInputNode *node = engine.inputNode;
    if (!selectMicrophone(node,micUID)) return @"Selected microphone unavailable. Choose another input in Glance.";
    AVAudioFormat *format = [node outputFormatForBus:0];
    if (!format.channelCount || format.sampleRate <= 0 || format.commonFormat != AVAudioPCMFormatFloat32 ||
        (format.interleaved && format.channelCount > 1))
        return @"No usable microphone. Choose another input in Glance, then start again.";
    rate = format.sampleRate;
    MicrophoneRoutes *outputs = routes;
    AVAudioNodeTapBlock capture = ^(AVAudioPCMBuffer *buffer, AVAudioTime *when) {
        routeMicrophone(outputs,buffer.audioBufferList);
    };
    NSError *error = nil;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
    if (@available(macOS 27, *)) {
        if (![node installTapOnBus:0 bufferSize:1024 format:nil error:&error block:capture])
            return error.localizedDescription ?: @"Couldn’t connect the microphone.";
    } else
#endif
    {
        [node installTapOnBus:0 bufferSize:1024 format:nil block:capture];
    }
    micTap = YES;
    if (![engine startAndReturnError:&error]) return error.localizedDescription ?: @"Couldn’t start the microphone.";
    return nil;
}
- (void)close {
    if (micTap) [engine.inputNode removeTapOnBus:0];
    [engine stop];
}
@end

@interface Sound : NSObject {
    AudioObjectID tap, aggregate;
    AudioDeviceIOProcID proc;
    AudioFeed *system, *mic;
    id inputObserver;
    dispatch_queue_t worker, lane;
    dispatch_source_t wake;
    Recognizer *decoder, *own;
    BOOL running, connected, attached, replacing;
    NSString *micUID;
    NSTimeInterval connectedAt;
    _Atomic float level;
    _Atomic double measuredAt;
    _Atomic bool hasSignal;
}
- (void)end:(NSString *)error;
- (void)tell:(Action)action arg:(uint64_t)arg text:(NSString *)text;
@end
static Sound *active;

@implementation Sound
// Captions hear about a session through its events. Dictation overrides this.
- (void)tell:(Action)action arg:(uint64_t)arg text:(NSString *)text { post(action,arg,text); }

// Sample only new audio, before padding the shorter side of a call. Never
// allocate, calculate levels or call AppKit on the real-time capture thread.
- (void)measure:(AudioFeed *)feed from:(NSUInteger)start {
    NSUInteger bytes = feed.pending.length - start;
    if (!bytes) return;
    float rms = 0;
    vDSP_rmsqv((const float *)feed.pending.bytes + start/sizeof(float),1,&rms,bytes/sizeof(float));
    if (rms > .0001f) atomic_store(&hasSignal,true);
    double now = NSProcessInfo.processInfo.systemUptime;
    // Fast attack, brief decay between callbacks. A stalled input goes flat.
    float previous = atomic_load(&level) * exp(-12 * (now - atomic_load(&measuredAt)));
    atomic_store(&level,fmaxf(previous,fminf(1,sqrtf(rms*3))));
    atomic_store(&measuredAt,now);
}
- (float)currentLevel {
    double age = NSProcessInfo.processInfo.systemUptime - atomic_load(&measuredAt);
    return age < .2 ? atomic_load(&level) : 0;
}
- (BOOL)silent {
    return connected && NSProcessInfo.processInfo.systemUptime-connectedAt >= 2 && !atomic_load(&hasSignal);
}

- (void)drain:(BOOL)flush {
    @autoreleasepool {
        NSUInteger systemStart = system.pending.length, micStart = mic.pending.length;
        NSError *error = [system drain] ?: [mic drain];
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self end:error.localizedDescription]; });
            return;
        }
        [self measure:system from:systemStart];
        [self measure:mic from:micStart];
        deliver(system,mic,decoder,own,lane,flush);
    }
}

- (OSStatus)connectSystem {
    CATapDescription *desc = [[CATapDescription alloc] initMonoGlobalTapButExcludeProcesses:@[]];
    desc.name = @"Glance captions";
    desc.privateTap = YES;
    desc.muteBehavior = CATapUnmuted;
    OSStatus result = AudioHardwareCreateProcessTap(desc,&tap);
    if (result) return result;
    AudioStreamBasicDescription format = {};
    UInt32 size = sizeof(format);
    AudioObjectPropertyAddress address = {kAudioTapPropertyFormat,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    result = AudioObjectGetPropertyData(tap,&address,0,NULL,&size,&format);
    if (result) return result;
    if (format.mFormatID != kAudioFormatLinearPCM || !(format.mFormatFlags & kAudioFormatFlagIsFloat) ||
        format.mBitsPerChannel != 32 || format.mChannelsPerFrame != 1 || format.mSampleRate <= 0) return kAudioFormatUnsupportedDataFormatError;
    system = [[AudioFeed alloc] initWithRate:format.mSampleRate];
    if (!system) return kAudioFormatUnsupportedDataFormatError;
    NSDictionary *config = @{
        @kAudioAggregateDeviceNameKey:@"Glance",
        @kAudioAggregateDeviceUIDKey:NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey:@YES,
        @kAudioAggregateDeviceTapAutoStartKey:@YES,
        @kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:desc.UUID.UUIDString,@kAudioSubTapDriftCompensationKey:@YES}]
    };
    result = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)config,&aggregate);
    if (result) return result;
    AudioFeed *feed = system;
    dispatch_source_t signal = wake;
    result = AudioDeviceCreateIOProcIDWithBlock(&proc,aggregate,NULL,
        ^(const AudioTimeStamp *now,const AudioBufferList *in,const AudioTimeStamp *start,AudioBufferList *out,const AudioTimeStamp *end){
            receive(&feed->ring,in);
            dispatch_source_merge_data(signal,1);
        });
    if (result) return result;
    return AudioDeviceStart(aggregate,proc);
}

- (BOOL)isDictation { return NO; }

- (NSString *)connectMicrophone {
    MicrophoneInput *input = sharedInput ?: MicrophoneInput.new;
    if (sharedInput && ![(input->deviceUID ?: @"") isEqual:(micUID ?: @"")])
        return @"Finish dictating before changing microphones.";
    if (!sharedInput) {
        NSString *error = [input open:micUID];
        if (error) { [input close]; return error; }
    }
    AudioFeed *feed = [[AudioFeed alloc] initWithRate:input->rate];
    if (!feed) {
        if (!sharedInput) [input close];
        return @"Glance couldn’t convert the microphone input to speech audio.";
    }
    sharedInput = input;
    [self useMicrophone:feed];
    [input->routes setFeed:feed wake:wake dictation:self.isDictation];
    attached = YES;
    __weak Sound *weakSelf = self;
    inputObserver = [NSNotificationCenter.defaultCenter addObserverForName:AVAudioEngineConfigurationChangeNotification
        object:input->engine queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (sharedInput != input) return;
            [weakSelf disconnectMicrophone];
            [weakSelf replaceMicrophone:0];
        }];
    return nil;
}

// The worker reads the feed once the session is connected.
- (void)useMicrophone:(AudioFeed *)feed {
    if (!connected) mic = feed;
    else dispatch_async(worker,^{ self->mic = feed; });
}

- (void)disconnectMicrophone {
    if (!attached) return;
    attached = NO;
    [NSNotificationCenter.defaultCenter removeObserver:inputObserver];
    inputObserver = nil;
    if (![sharedInput->routes setFeed:nil wake:nil dictation:self.isDictation]) {
        [sharedInput close];
        sharedInput = nil;
    }
}

// Without a microphone, still caption the other side.
- (void)dropMicrophone {
    [self disconnectMicrophone];
    [self useMicrophone:nil];
    [self tell:MicrophoneMissing arg:0 text:nil];
}

// Headphones came or went. Give the new input a moment, then carry on with it.
- (void)replaceMicrophone:(NSUInteger)attempt {
    if (replacing && !attempt) return;
    replacing = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (!self->running) return;
        [self disconnectMicrophone];
        NSString *error = [self connectMicrophone];
        if (error && attempt < 3) { [self replaceMicrophone:attempt+1]; return; }
        self->replacing = NO;
        if (error && self->system) [self dropMicrophone];
        else if (error) [self end:error];
    });
}

- (void)connect:(AudioSource)source {
    wake = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_ADD,0,0,worker);
    __weak Sound *weakSelf = self;
    dispatch_source_set_event_handler(wake, ^{ [weakSelf drain:NO]; });
    NSString *error = nil;
    if (source != Microphone) {
        OSStatus result = [self connectSystem];
        if (result) error = [NSString stringWithFormat:@"Couldn’t start system audio (%d). Check Glance under System Settings → Privacy & Security → Screen & System Audio Recording, then try again.",(int)result];
    }
    if (!error && source == Microphone) error = [self connectMicrophone];
    if (!error && source == BothSources && [self connectMicrophone]) {
        own = nil;
        [self dropMicrophone];
    }
    if (error) {
        dispatch_source_cancel(wake);
        dispatch_resume(wake);
        [self end:error];
        return;
    }
    connectedAt = NSProcessInfo.processInfo.systemUptime;
    connected = YES;
    [self tell:AudioReady arg:0 text:nil];
    dispatch_resume(wake);
}

- (void)load:(NSUInteger)language source:(AudioSource)source {
    dispatch_async(worker,^{
        self->decoder = [[Recognizer alloc] initWithLanguage:language output:^(BOOL final,NSUInteger lang,NSString *text) {
            dispatch_async(dispatch_get_main_queue(),^{ [self tell:final ? Final : Partial arg:lang text:text]; });
        }];
        // One recognizer on a mix of both loses whole sentences when people
        // talk at once. Give each side its own.
        if (source == BothSources && self->decoder) {
            self->lane = dispatch_queue_create("glance.own", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
            self->own = [[Recognizer alloc] initSharing:self->decoder output:^(BOOL final,NSUInteger lang,NSString *text) {
                if (final) dispatch_async(dispatch_get_main_queue(),^{ post(OwnWords,lang,text); });
            }];
            if (!self->own) self->decoder = nil;
        }
        dispatch_async(dispatch_get_main_queue(),^{
            if (!self->running) return;
            if (!self->decoder) { [self end:@"Couldn’t load the language pack. Choose the language again to retry the download."]; return; }
            if (!self->connected) [self connect:source];
        });
    });
}

- (void)requestMicrophoneAccess:(void (^)(BOOL))reply {
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:reply];
}

- (void)begin:(NSUInteger)language source:(AudioSource)source {
    running = YES;
    worker = dispatch_queue_create("glance.recognition", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    if (source == SystemSound) {
        [self load:language source:source];
        return;
    }
    if (source != Microphone && source != BothSources) {
        [self end:@"Choose an audio source before starting captions."];
        return;
    }
    micUID = [NSUserDefaults.standardUserDefaults stringForKey:MicrophonePreference];
    [self requestMicrophoneAccess:^(BOOL granted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self->running) return;
            if (granted) [self load:language source:source];
            else if (source == BothSources) {
                [self load:language source:SystemSound];
                [self tell:MicrophoneMissing arg:0 text:nil];
            }
            else [self end:@"Allow Glance under System Settings → Privacy & Security → Microphone, or select System audio."];
        });
    }];
}

- (void)end:(NSString *)error {
    if (!running) return;
    running = NO;
    [self disconnectMicrophone];
    if (proc) {
        AudioDeviceStop(aggregate,proc);
        AudioDeviceDestroyIOProcID(aggregate,proc);
    }
    if (wake) dispatch_source_cancel(wake);
    if (aggregate) AudioHardwareDestroyAggregateDevice(aggregate);
    if (tap) AudioHardwareDestroyProcessTap(tap);
    dispatch_async(worker,^{
        if (self->connected) [self drain:YES];
        [self->decoder finish];
        self->decoder = nil;
        // Your last words may still be in line behind it.
        dispatch_async(self->lane ?: self->worker,^{
            [self->own finish];
            self->own = nil;
            dispatch_async(dispatch_get_main_queue(),^{
                if (active == self) active = nil;
                [self tell:error ? Failed : Stopped arg:0 text:error];
            });
        });
    });
}
@end

// One microphone session that returns its words instead of captioning them.
// It exists only while you dictate.
@interface Dictation : Sound
@property(copy) void (^ready)(void);
@property(copy) DictationUpdate update;
@property(copy) void (^done)(NSString *error);
@end
static Dictation *dictation;

float captionLevel(void) { return active.currentLevel; }
float dictationLevel(void) { return dictation.currentLevel; }
BOOL dictationSilent(void) { return dictation.silent; }

@implementation Dictation
- (BOOL)isDictation { return YES; }
- (void)end:(NSString *)error {
    [super end:error];
    if (dictation == self) atomic_store(&reservingMic,false);
}

// Start the mic as the model loads so a cold start doesn't clip the first
// word. The ring is drained on the same serial worker, behind the load.
- (void)load:(NSUInteger)language source:(AudioSource)source {
    [super load:language source:source];
    [self connect:source];
}

- (void)tell:(Action)action arg:(uint64_t)arg text:(NSString *)text {
    if (action == AudioReady) self.ready();
    else if (action == Partial || action == Final) self.update(action == Final,arg,text);
    else if (action == Stopped || action == Failed) {
        if (dictation == self) dictation = nil;
        self.done(action == Failed ? text : self.silent ? @"No mic signal · Check your input" : nil);
        self.update = nil;
        self.ready = nil;
        self.done = nil;
    }
}
@end

void startDictation(NSUInteger language, void (^ready)(void), DictationUpdate update, void (^done)(NSString *error)) {
    atomic_store(&reservingMic,true);
    dictation = Dictation.new;
    dictation.ready = ready;
    dictation.done = done;
    dictation.update = update;
    [dictation begin:language source:Microphone];
}

void stopDictation(BOOL keep) {
    Dictation *ending = dictation;
    // Hand over at once when cancelled, so a new one can start while it closes.
    if (!keep) {
        [ending end:nil];
        dictation = nil;
    } else if (ending) {
        // Keep the last syllable. A delayed stop must never close a new mic.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if (dictation == ending) [ending end:nil];
        });
    }
}

void gc_start(uint64_t language, uint64_t source) {
    active = [Sound new];
    [active begin:language source:source];
}
void gc_stop(void) { [active end:nil]; }
