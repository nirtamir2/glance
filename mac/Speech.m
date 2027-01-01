#import "LanguageDecision.h"
#import "Vocabulary.h"
#import "Glance.h"
#import "Languages.h"
#import "CaptionWords.h"
#import "Phrases.h"
#import "tinyasr.h"
#import "tinylid.h"

extern bool gl_prepare(const char *dir);
extern const char *gl_translate(const char *dir, const char *text, const char *prefix, bool final);

NSString *resource(NSString *relative) {
    return [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:relative];
}

// Called only on the translation queue or by the standalone smoke test.
static BOOL prepareRoute(NSArray<NSString *> *route) {
    static NSArray *verified;
    if (!route.count) return NO;
    if ([verified isEqual:route]) return YES;
    for (NSString *pack in route) {
        if (!verifyPack(pack) || !gl_prepare(packFolder(pack).fileSystemRepresentation)) return NO;
    }
    verified = route;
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

// Translate the completed reply without altering the caption queue's latest draft token.
void translateReply(NSString *text, NSString *source, NSString *target, void (^done)(NSString *)) {
    dispatch_async(translationQueue(), ^{
        NSString *translation = translateText(text,source,target,true);
        dispatch_async(dispatch_get_main_queue(), ^{ done(translation); });
    });
}

void gc_request(BYTES(bytes), uint64_t token, bool final, uint64_t source) {
    @autoreleasepool {
        NSString *input = [[NSString alloc] initWithBytes:bytes length:bytesLen encoding:NSUTF8StringEncoding];
        NSString *code = speechCodes()[source], *target = LanguageChoice.current.target;
        __atomic_store_n(&latestDraft, token, __ATOMIC_RELEASE);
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

@implementation Recognizer {
    tinyasr_models *models[2];
    tinyasr_session *stream;
    TinylidModel *identifier;
    NSUInteger source, quiet;
    BOOL automatic, checkingAgain;
    NSInteger previousLanguage, firstGuess;
    NSString *terms;
    double committedThrough;
    NSMutableData *pending;
    void (^emit)(BOOL, NSUInteger, NSString *);
}

- (instancetype)initWithLanguage:(NSUInteger)language output:(void (^)(BOOL, NSUInteger, NSString *))output {
    self = [super init];
    if (!self) return nil;
    emit = [output copy];
    terms = speechVocabulary();
    char error[512] = {};
    NSString *vadPath = resource(@"silero_vad.onnx");
    previousLanguage = -1;
    automatic = language == 2;
    if (language >= speechCodes().count) return nil;
    for (int i=0; i<(automatic ? 2 : 1); i++) {
        NSString *pack = speechPack(speechCodes()[automatic ? i : language]);
        if (!verifyPack(pack)) return nil;
        NSString *path = [packFolder(pack) stringByAppendingPathComponent:@"speech.tzf"];
        models[i] = tinyasr_load_file(path.fileSystemRepresentation,
                                      vadPath.fileSystemRepresentation,error,sizeof(error));
        if (!models[i]) return nil;
        tinyasr_set_threads(models[i], 3);
    }
    if (language == 2) {
        NSData *lid = [NSData dataWithContentsOfFile:resource(@"tinylid.bin")];
        NSData *vad = [NSData dataWithContentsOfFile:vadPath];
        identifier = tinylid_load(lid.bytes, lid.length);
        if (!identifier || tinylid_set_vad(identifier,vad.bytes,vad.length)) return nil;
        pending = NSMutableData.data;
    } else if (![self begin:language]) return nil;
    return self;
}

- (BOOL)begin:(NSUInteger)lang {
    char error[512] = {};
    source = lang;
    committedThrough = 0; // TinyASR timestamps restart with each new stream.
    stream = tinyasr_session_new(models[automatic ? lang : 0], speechCodes()[lang].UTF8String, NULL,4,0,error,sizeof(error));
    if (stream && terms.length) tinyasr_session_set_context(stream,NULL,NULL,terms.UTF8String,0);
    return stream != NULL;
}

- (void)events:(const char *)json {
    if (!json || !strcmp(json,"[]")) return;
    NSData *data = [NSData dataWithBytesNoCopy:(void *)json length:strlen(json) freeWhenDone:NO];
    NSArray *events = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    for (NSDictionary *event in events) {
        BOOL final = [event[@"type"] isEqual:@"commit"];
        if (!final && ![event[@"type"] isEqual:@"partial"]) continue;
        NSString *line = captionWords(event,final,&committedThrough);
        if (line.length) emit(final, source, [line copy]);
    }
}

- (void)flush {
    if (!stream) return;
    [self events:tinyasr_session_finish(stream)];
    tinyasr_session_free(stream);
    stream = NULL;
}

// In bilingual mode keep the beginning of a turn until we have enough speech
// to identify it, then replay the entire prefix into the selected recognizer.
- (void)routeEnding:(BOOL)ending {
    NSUInteger n = pending.length/sizeof(float);
    if (!n) return;
    char code[32] = {};
    float probability = 0;
    int found = tinylid_detect(identifier, pending.bytes, n, "en,he", code, sizeof(code), &probability);
    if (found == 1) {
        NSInteger guess = !strcmp(code,"he");
        NSInteger language = captionLanguage(previousLanguage, guess, probability, ending || checkingAgain,
                                             checkingAgain && firstGuess == guess);
        if (language < 0) {
            firstGuess = guess;
            checkingAgain = YES;
            return;
        }
        if ([self begin:language]) {
            previousLanguage = language;
            [self events:tinyasr_session_push(stream,pending.bytes,n)];
        }
    }
    checkingAgain = NO;
    pending.length = 0;
}

- (void)feed:(const float *)pcm count:(NSUInteger)n {
    if (!identifier) {
        [self events:tinyasr_session_push(stream,pcm,n)];
        return;
    }
    while (n) {
        NSUInteger block = MIN(320,n);
        float peak = 0;
        for (NSUInteger i=0; i<block; i++) peak = fmaxf(peak, fabsf(pcm[i]));
        quiet = peak < 0.005 ? quiet + block : 0;
        if (stream) [self events:tinyasr_session_push(stream,pcm,block)];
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

- (void)finish {
    if (pending.length) [self routeEnding:YES];
    [self flush];
}
- (void)dealloc {
    if (stream) tinyasr_session_free(stream);
    for (int i=0; i<2; i++) if (models[i]) tinyasr_free(models[i]);
    if (identifier) tinylid_free(identifier);
}
@end

// Exercise the actual bundled libraries without touching any live audio.
int smokeTest(NSString *path, NSUInteger language) {
    NSString *target = LanguageChoice.current.enabled ? LanguageChoice.current.target : nil;
    AVAudioFile *in = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:path] error:nil];
    if (!in || in.processingFormat.sampleRate != 16000 || in.processingFormat.channelCount != 1) return 2;
    __block BOOL partial = NO, final = NO, failed = NO;
    Recognizer *r = [[Recognizer alloc] initWithLanguage:language output:^(BOOL done, NSUInteger lang, NSString *text) {
        if (!done) { partial = YES; return; }
        final = YES;
        for (NSString *phrase in [captionPhrases(text) componentsSeparatedByString:@"\n"]) {
            printf("%s\t%s\n",speechCodes()[lang].UTF8String,phrase.UTF8String);
            if (!translationRoute(speechCodes()[lang],target).count) continue;
            NSString *result = translateText(phrase,speechCodes()[lang],target,true);
            if (![result length]) failed = YES;
            else printf("translation\t%s\n",result.UTF8String);
        }
    }];
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:in.processingFormat frameCapacity:320];
    while ([in readIntoBuffer:buf error:nil] && buf.frameLength)
        [r feed:buf.floatChannelData[0] count:buf.frameLength];
    [r finish];
    return partial && final && !failed ? 0 : 1;
}
