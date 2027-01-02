#import "LanguageDecision.h"
#import "Vocabulary.h"
#import "Glance.h"
#import "Languages.h"
#import "CaptionWords.h"
#import "Phrases.h"
#import "tinyasr.h"
#import "tinylid.h"

extern bool gl_cached(const char *dir);
extern bool gl_prepare(const char *dir);
extern const char *gl_translate(const char *dir, const char *text, const char *prefix, bool final);

NSString *resource(NSString *relative) {
    return [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:relative];
}

// Called only on the translation queue or by the standalone smoke test.
static BOOL prepareRoute(NSArray<NSString *> *route) {
    if (!route.count) return NO;
    // Captions and outgoing dictation can alternate in opposite directions.
    // Verify every load, without re-hashing a resident model for every draft.
    for (NSString *pack in route) {
        NSString *folder = packFolder(pack);
        if (gl_cached(folder.fileSystemRepresentation)) continue;
        if (!verifyPack(pack) || !gl_prepare(folder.fileSystemRepresentation)) return NO;
    }
    return YES;
}

static NSString *translateText(NSString *text, NSString *code, NSString *target, bool final) {
    NSArray *route = translationRoute(code,target);
    if (!prepareRoute(route)) return nil;
    // Fast speech can commit several sentences together. OPUS sometimes ends
    // after the first one. Translate each sentence, keeping one caption ID.
    CFStringTokenizerRef sentences = CFStringTokenizerCreate(NULL,(__bridge CFStringRef)text,
        CFRangeMake(0,text.length),kCFStringTokenizerUnitSentence,
        (__bridge CFLocaleRef)[NSLocale localeWithLocaleIdentifier:speechBase(code)]);
    NSMutableArray *parts = NSMutableArray.array;
    while (CFStringTokenizerAdvanceToNextToken(sentences) != kCFStringTokenizerTokenNone) {
        CFRange r = CFStringTokenizerGetCurrentTokenRange(sentences);
        NSString *sentence = [[text substringWithRange:NSMakeRange(r.location,r.length)]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!sentence.length) continue;
        for (NSString *pack in route) {
            NSString *prefix = [pack isEqual:@"en-mul"] ? targetToken(target) : nil;
            const char *result = gl_translate(packFolder(pack).fileSystemRepresentation,sentence.UTF8String,prefix.UTF8String,final);
            if (!result || !*result) {
                CFRelease(sentences);
                return nil;
            }
            sentence = [NSString stringWithUTF8String:result];
        }
        [parts addObject:sentence];
    }
    CFRelease(sentences);
    return [parts componentsJoinedByString:@" "];
}

#define BYTES(x) const uint8_t *x, size_t x##Len
static uint64_t latestDraft;

static dispatch_queue_t translationQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("glance.translation", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

// Verify and load only the enabled pair while speech is starting. A failed
// preload is retried by the first request, without blocking audio capture.
void gc_prepare_translation(void) {
    NSArray *packs = LanguageChoice.current.translationPacks;
    dispatch_async(translationQueue(), ^{ @autoreleasepool { prepareRoute(packs); } });
}

// Translate a reply or quick action without altering the caption queue's latest draft token.
void translateSpeech(NSString *text, NSString *source, NSString *target, BOOL final, void (^done)(NSString *)) {
    dispatch_async(translationQueue(), ^{
        NSString *translation = translateText(text,source,target,final);
        dispatch_async(dispatch_get_main_queue(), ^{ done(translation); });
    });
}

// Only the live caption may cancel an older draft. Your own lines wait their turn.
void gc_request(BYTES(bytes), uint64_t token, bool final, uint64_t source, bool live) {
    @autoreleasepool {
        NSString *input = [[NSString alloc] initWithBytes:bytes length:bytesLen encoding:NSUTF8StringEncoding];
        NSString *code = speechCodes()[source], *target = LanguageChoice.current.target;
        if (live) __atomic_store_n(&latestDraft, token, __ATOMIC_RELEASE);
        dispatch_async(translationQueue(), ^{
            @autoreleasepool {
                if (!final && token != __atomic_load_n(&latestDraft, __ATOMIC_ACQUIRE)) return;
                NSString *result = translateText(input,code,target,final);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (result.length) post(Translated, token, result);
                    else if (final && [LanguageChoice.current.target isEqual:target] && LanguageChoice.current.enabled &&
                             token == __atomic_load_n(&latestDraft, __ATOMIC_ACQUIRE))
                        post(TranslationFailed, token, @"Couldn’t translate this language pair. Captions still work.");
                });
            }
        });
    }
}

enum { SpeechRate = 16000, StallLimit = 12*SpeechRate };

// A loaded speech model. Related languages and both sides of a call share it.
@interface SpeechModel : NSObject {
@public
    tinyasr_models *models;
}
@end
@implementation SpeechModel
+ (instancetype)load:(NSString *)pack {
    // Live captions and dictation keep independent streams but can share
    // read-only weights. The last session releases them, including on cancel.
    static NSMapTable<NSString *, SpeechModel *> *resident;
    @synchronized(self) {
        if (!resident) resident = NSMapTable.strongToWeakObjectsMapTable;
        SpeechModel *existing = [resident objectForKey:pack];
        if (existing) return existing;
    }
    if (!verifyPack(pack)) return nil;
    char error[512] = {};
    NSString *path = [packFolder(pack) stringByAppendingPathComponent:@"speech.tzf"];
    SpeechModel *model = SpeechModel.new;
    model->models = tinyasr_load_file(path.fileSystemRepresentation,
                                      resource(@"silero_vad.onnx").fileSystemRepresentation,error,sizeof(error));
    if (!model->models) return nil;
    tinyasr_set_threads(model->models,3);
    @synchronized(self) {
        // A second session may have started while this pack was loading.
        SpeechModel *existing = [resident objectForKey:pack];
        if (existing) return existing;
        [resident setObject:model forKey:pack];
    }
    return model;
}
// Load every pack at once, so more languages don't mean a longer wait.
+ (NSArray<SpeechModel *> *)loadFor:(NSArray<NSString *> *)codes {
    NSArray *packs = requiredPacks(codes,nil);
    NSMutableDictionary *loaded = NSMutableDictionary.dictionary;
    dispatch_apply(packs.count,DISPATCH_APPLY_AUTO,^(size_t i) { @autoreleasepool {
        SpeechModel *model = [self load:packs[i]];
        @synchronized(loaded) { loaded[packs[i]] = model; }
    } });
    if (loaded.count < packs.count) return nil;
    NSMutableArray *models = NSMutableArray.array;
    for (NSString *code in codes) [models addObject:loaded[speechPack(code)]];
    return models;
}
- (void)dealloc { if (models) tinyasr_free(models); }
@end

@implementation Recognizer {
    // One entry for each spoken language, in the same order.
    NSArray<NSString *> *spoken, *voices;
    NSArray<SpeechModel *> *models;
    tinyasr_session *stream;
    TinylidModel *identifier;
    NSUInteger choice, source, quiet;
    BOOL automatic, checkingAgain;
    NSInteger previousLanguage, firstGuess;
    NSString *terms;
    SpeechCorrection correct;
    double committedThrough;
    NSMutableData *pending, *probe;
    NSUInteger heard, probeStart, received, decodedThrough, quietThrough;
    NSString *mismatch;
    BOOL triedIdentifier, hasOpenWords;
    EchoTrack *echoes;
    void (^emit)(BOOL, NSUInteger, NSString *);
}

- (BOOL)loadIdentifier {
    if (!triedIdentifier) {
        triedIdentifier = YES;
        NSData *lid = [NSData dataWithContentsOfFile:resource(@"tinylid.bin")];
        NSData *vad = [NSData dataWithContentsOfFile:resource(@"silero_vad.onnx")];
        identifier = tinylid_load(lid.bytes,lid.length);
        if (identifier && tinylid_set_vad(identifier,vad.bytes,vad.length)) {
            tinylid_free(identifier);
            identifier = NULL;
        }
    }
    return identifier != NULL;
}

// The models are read-only. Each input keeps its own stream and language.
- (instancetype)initSharing:(Recognizer *)other output:(void (^)(BOOL, NSUInteger, NSString *))output {
    self = [super init];
    if (!self || !other) return nil;
    echoes = EchoTrack.new;
    emit = [output copy];
    terms = other->terms;
    correct = other->correct;
    previousLanguage = -1;
    spoken = other->spoken;
    voices = other->voices;
    models = other->models;
    return [self prepare] ? self : nil;
}

// With several languages, wait for speech to choose one. With a single
// language, start listening for it right away.
- (BOOL)prepare {
    automatic = spoken.count > 1;
    if (!automatic) return [self begin:0];
    pending = NSMutableData.data;
    return [self loadIdentifier];
}

- (instancetype)initWithLanguage:(NSUInteger)language output:(void (^)(BOOL, NSUInteger, NSString *))output {
    self = [super init];
    if (!self) return nil;
    emit = [output copy];
    terms = speechVocabulary();
    correct = speechCorrection();
    previousLanguage = -1;
    if (language >= speechCodes().count) return nil;
    NSString *code = speechCodes()[language];
    spoken = [code isEqual:@"auto"] ? LanguageChoice.current.sources : @[code];
    NSMutableArray *names = NSMutableArray.array;
    for (NSString *each in spoken) [names addObject:speechVoice(each)];
    voices = names;
    models = [SpeechModel loadFor:spoken];
    return models && [self prepare] ? self : nil;
}

- (BOOL)begin:(NSUInteger)index {
    char error[512] = {};
    choice = index;
    source = [speechCodes() indexOfObject:spoken[index]];
    committedThrough = 0; // TinyASR timestamps restart with each new stream.
    hasOpenWords = NO;
    received = decodedThrough = quietThrough = 0;
    stream = tinyasr_session_new(models[index]->models, spoken[index].UTF8String, NULL,4,0,error,sizeof(error));
    if (stream && terms.length) tinyasr_session_set_context(stream,NULL,NULL,terms.UTF8String,0);
    return stream != NULL;
}

- (void)events:(const char *)json {
    if (!json || !strcmp(json,"[]")) return;
    NSData *data = [NSData dataWithBytesNoCopy:(void *)json length:strlen(json) freeWhenDone:NO];
    NSArray *events = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    // Word times restart with each stream. Its audio always ends at the
    // last sample heard, including when a probe or held prefix is replayed.
    EchoTrack *track = echoes;
    NSUInteger began = heard - MIN(heard,received);
    BOOL (^echo)(double, double) = track ? ^BOOL(double start, double stop) {
        return [track echoFrom:began+(NSUInteger)(start*SpeechRate) to:began+(NSUInteger)(stop*SpeechRate)];
    } : nil;
    for (NSDictionary *event in events) {
        BOOL final = [event[@"type"] isEqual:@"commit"];
        if (!final && ![event[@"type"] isEqual:@"partial"]) continue;
        NSString *line = captionWords(event,final,&committedThrough,final ? echo : nil);
        // A growing streaming tail can be entirely phonetic guesses. Use
        // the full pass's word times, even when an older sentence stays open.
        NSArray *open = event[@"open"];
        hasOpenWords = open.count > 0;
        double end = MAX(committedThrough,[open.lastObject[@"end"] doubleValue]);
        decodedThrough = MAX(decodedThrough,(NSUInteger)llround(end*SpeechRate));
        if (line.length) emit(final, source, correct ? correct(line) : [line copy]);
    }
}

- (void)closeStream {
    if (!stream) return;
    [self events:tinyasr_session_finish(stream)];
    tinyasr_session_free(stream);
    stream = NULL;
}

- (void)resetProbe {
    probe.length = probeStart = 0;
    mismatch = nil;
}

- (void)flush {
    [self closeStream];
    [self resetProbe];
}

// Choose between your languages, or between all of them when you listen to one.
- (NSString *)identify:(const float *)pcm count:(NSUInteger)n confidence:(float *)confidence {
    char code[32] = {};
    NSString *candidates = automatic ? [voices componentsJoinedByString:@","] : nil;
    if (tinylid_detect(identifier,pcm,n,candidates.UTF8String,code,sizeof(code),confidence) != 1) return nil;
    NSString *guess = [NSString stringWithUTF8String:code];
    return automatic && ![voices containsObject:guess] ? nil : guess;
}

// Skip the language identifier during silence. After two strong votes,
// accept weaker evidence to stay suspended than to enter that state.
- (NSString *)foreignSpeech:(const float *)pcm count:(NSUInteger)n {
    NSUInteger i = 0;
    while (i < n && fabsf(pcm[i]) < .005f) i++;
    if (i == n) {
        quietThrough = received;
        return nil;
    }
    if (![self loadIdentifier]) return nil;
    float confidence = 0;
    NSString *guess = [self identify:pcm count:n confidence:&confidence];
    if (!guess || confidence < (stream ? .70f : .40f)) return nil;
    if (automatic) return [guess isEqual:voices[choice]] ? nil : guess;
    NSString *base = speechBase(guess) ?: guess;
    return [base isEqual:speechBase(spoken[choice])] ? nil : base;
}

- (void)replayProbeIn:(NSUInteger)language {
    if (![self begin:language]) return;
    received = probe.length/sizeof(float);
    [self events:tinyasr_session_push(stream,probe.bytes,received)];
}

// Keep at most two windows. While decoding, the votes must be disjoint.
// Once suspended, check a rolling two seconds once per second, keeping
// the overlap for the first word back. Stop also checks a short last turn.
- (void)checkProbeEnding:(BOOL)ending {
    NSUInteger n = probe.length/sizeof(float);
    NSUInteger offset = stream || ending ? probeStart : 0;
    NSUInteger window = automatic ? SpeechRate*3/2 : 2*SpeechRate;
    if (n <= offset || (!ending && n-offset < window)) return;
    const float *pcm = probe.bytes;
    NSString *other = [self foreignSpeech:pcm+offset count:n-offset];
    if (stream) {
        if (other && [other isEqual:mismatch]) {
            // Finish an earlier real sentence, never a tail of guesses alone.
            if (hasOpenWords) [self closeStream];
            else { tinyasr_session_free(stream); stream = NULL; }
            if (automatic) {
                previousLanguage = (NSInteger)[voices indexOfObject:other];
                [self replayProbeIn:(NSUInteger)previousLanguage];
            }
        } else if (received >= decodedThrough + StallLimit &&
                   (received == quietThrough || received >= quietThrough + StallLimit)) {
            // Trim a long idle stream during silence. When sound returns,
            // give it a full stall interval before forcing a final pass.
            [self closeStream];
            [self begin:choice];
        } else if (other) {
            // A different foreign language starts a fresh pair of votes.
            [probe replaceBytesInRange:NSMakeRange(0,offset*sizeof(float)) withBytes:NULL length:0];
            probeStart = n-offset;
            mismatch = other;
            return;
        }
    } else if (!other) [self replayProbeIn:choice];
    if (!stream && !automatic && !ending) {
        probeStart = SpeechRate;
        [probe replaceBytesInRange:NSMakeRange(0,(n-probeStart)*sizeof(float)) withBytes:NULL length:0];
        return;
    }
    [self resetProbe];
}

- (void)decode:(const float *)pcm count:(NSUInteger)n {
    if (!probe) probe = NSMutableData.data;
    [probe appendBytes:pcm length:n*sizeof(float)];
    if (stream) {
        received += n;
        [self events:tinyasr_session_push(stream,pcm,n)];
        // Remove only audio covered by the full pass. Keeping the tail
        // lets Auto replay a switch from its onset, even without a pause.
        NSUInteger held = probe.length/sizeof(float);
        NSUInteger remaining = received - MIN(received,decodedThrough);
        if (remaining < held) {
            [probe replaceBytesInRange:NSMakeRange(0,(held-remaining)*sizeof(float)) withBytes:NULL length:0];
            mismatch = nil;
            probeStart = 0;
        }
    }
    [self checkProbeEnding:NO];
}

// With several languages, keep the beginning of a turn until we have enough speech
// to identify it, then replay the entire prefix into the selected recognizer.
- (void)routeEnding:(BOOL)ending {
    NSUInteger n = pending.length/sizeof(float);
    if (!n) return;
    float probability = 0;
    NSString *found = [self identify:pending.bytes count:n confidence:&probability];
    if (found) {
        NSInteger guess = (NSInteger)[voices indexOfObject:found];
        NSInteger language = captionLanguage(previousLanguage, guess, probability, ending || checkingAgain,
                                             checkingAgain && firstGuess == guess);
        if (language < 0) {
            firstGuess = guess;
            checkingAgain = YES;
            return;
        }
        if ([self begin:(NSUInteger)language]) {
            previousLanguage = language;
            [self decode:pending.bytes count:n];
        }
    }
    checkingAgain = NO;
    pending.length = 0;
}

- (void)feed:(const float *)pcm count:(NSUInteger)n {
    if (!automatic) {
        while (n) {
            // When catching up after a busy tap, still evaluate short windows.
            NSUInteger block = MIN(n,SpeechRate/10);
            heard += block;
            [self decode:pcm count:block];
            pcm += block;
            n -= block;
        }
        return;
    }
    while (n) {
        NSUInteger block = MIN(320,n);
        heard += block;
        float peak = 0;
        for (NSUInteger i=0; i<block; i++) peak = fmaxf(peak, fabsf(pcm[i]));
        quiet = peak < 0.005 ? quiet + block : 0;
        if (stream) [self decode:pcm count:block];
        else {
            [pending appendBytes:pcm length:block*sizeof(float)];
            NSUInteger samples = checkingAgain ? 24000 : 16000;
            if (pending.length >= samples*sizeof(float) || quiet >= 8000)
                [self routeEnding:quiet >= 8000];
        }
        if (quiet >= 8000) { [self flush]; quiet = 0; }
        pcm += block;
        n -= block;
    }
}

- (void)feed:(const float *)mic over:(const float *)call count:(NSUInteger)n {
    NSData *voice = [echoes hear:mic over:call count:n];
    [self feed:voice.bytes count:voice.length/sizeof(float)];
}

- (void)finish {
    NSData *rest = echoes.rest;
    [self feed:rest.bytes count:rest.length/sizeof(float)];
    if (pending.length) [self routeEnding:YES];
    if (!automatic && !stream) [self checkProbeEnding:YES];
    [self flush];
}
- (void)dealloc {
    if (stream) tinyasr_session_free(stream);
    if (identifier) tinylid_free(identifier);
}
@end

// Exercise the actual bundled libraries without touching any live audio.
int smokeTest(NSString *path, NSUInteger language) {
    NSString *target = LanguageChoice.current.enabled ? LanguageChoice.current.target : nil;
    AVAudioFile *in = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:path] error:nil];
    // A stereo file stands in for a call: the other side on the left, you on the right.
    BOOL call = in.processingFormat.channelCount == 2;
    if (!in || in.processingFormat.sampleRate != 16000 || (!call && in.processingFormat.channelCount != 1)) return 2;
    __block BOOL partial = NO, final = NO, failed = NO;
    void (^show)(NSString *, NSUInteger, NSString *) = ^(NSString *who, NSUInteger lang, NSString *text) {
        final = YES;
        for (NSString *phrase in [captionPhrases(text) componentsSeparatedByString:@"\n"]) {
            printf("%s\t%s%s\n",speechCodes()[lang].UTF8String,who.UTF8String,phrase.UTF8String);
            if (!translationRoute(speechCodes()[lang],target).count) continue;
            NSString *result = translateText(phrase,speechCodes()[lang],target,true);
            if (![result length]) failed = YES;
            else printf("translation\t%s\n",result.UTF8String);
        }
    };
    Recognizer *r = [[Recognizer alloc] initWithLanguage:language output:^(BOOL done, NSUInteger lang, NSString *text) {
        if (!done) partial = YES;
        else show(call ? @"Them: " : @"",lang,text);
    }];
    Recognizer *own = !call ? nil : [[Recognizer alloc] initSharing:r output:^(BOOL done, NSUInteger lang, NSString *text) {
        if (done) show(@"Me: ",lang,text);
    }];
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:in.processingFormat frameCapacity:320];
    while ([in readIntoBuffer:buf error:nil] && buf.frameLength) {
        float *const *sides = buf.floatChannelData;
        [r feed:sides[0] count:buf.frameLength];
        if (own) [own feed:sides[1] over:sides[0] count:buf.frameLength];
    }
    [r finish];
    [own finish];
    return partial && final && !failed ? 0 : 1;
}
