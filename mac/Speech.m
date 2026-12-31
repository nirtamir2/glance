#import "Glance.h"
#import "CaptionWords.h"
#import "Phrases.h"
#import "tinyasr.h"
#import "tinylid.h"

extern const char *gl_hebrew(const char *dir, const char *text);

NSString *resource(NSString *relative) {
    return [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:relative];
}

NSString *translateText(NSString *text) {
    // Fast speech can commit several sentences together. OPUS sometimes ends
    // after the first one. Translate each sentence, keeping one caption ID.
    CFStringTokenizerRef sentences = CFStringTokenizerCreate(NULL,(__bridge CFStringRef)text,
        CFRangeMake(0,text.length),kCFStringTokenizerUnitSentence,
        (__bridge CFLocaleRef)[NSLocale localeWithLocaleIdentifier:@"en"]);
    NSMutableArray *parts = NSMutableArray.array;
    while (CFStringTokenizerAdvanceToNextToken(sentences) != kCFStringTokenizerTokenNone) {
        CFRange r = CFStringTokenizerGetCurrentTokenRange(sentences);
        NSString *sentence = [[text substringWithRange:NSMakeRange(r.location,r.length)]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!sentence.length) continue;
        const char *result = gl_hebrew(resource(@"opus").fileSystemRepresentation,sentence.UTF8String);
        if (!result || !*result) {
            CFRelease(sentences);
            return nil;
        }
        [parts addObject:[NSString stringWithUTF8String:result]];
    }
    CFRelease(sentences);
    return [parts componentsJoinedByString:@" "];
}

#define BYTES(x) const uint8_t *x, size_t x##Len
static uint64_t latestDraft;

void gc_request(BYTES(bytes), uint64_t token, bool final) {
    @autoreleasepool {
        static dispatch_queue_t queue;
        if (!queue) queue = dispatch_queue_create("glance.translation", DISPATCH_QUEUE_SERIAL);
        NSString *input = [[NSString alloc] initWithBytes:bytes length:bytesLen encoding:NSUTF8StringEncoding];
        __atomic_store_n(&latestDraft, token, __ATOMIC_RELEASE);
        dispatch_async(queue, ^{
            @autoreleasepool {
                if (!final && token != __atomic_load_n(&latestDraft, __ATOMIC_ACQUIRE)) return;
                NSString *result = translateText(input);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (result.length) post(Translated, token, result);
                    else post(TranslationFailed, 0, @"Hebrew translation failed. Check the bundled OPUS model. Captions still work.");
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
    double committedThrough;
    NSMutableData *pending;
    void (^emit)(BOOL, NSUInteger, NSString *);
}

- (instancetype)initWithLanguage:(NSUInteger)language output:(void (^)(BOOL, NSUInteger, NSString *))output {
    self = [super init];
    if (!self) return nil;
    emit = [output copy];
    char error[512] = {};
    NSString *vadPath = resource(@"silero_vad.onnx");
    for (int i=0; i<2; i++) {
        if (language != 2 && i != language) continue;
        models[i] = tinyasr_load_file(resource(i ? @"he.tzf" : @"en-ru-uk.tzf").fileSystemRepresentation,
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
    stream = tinyasr_session_new(models[lang], lang ? "he" : "en", NULL,4,0,error,sizeof(error));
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
- (void)route {
    NSUInteger n = pending.length/sizeof(float);
    if (!n) return;
    char code[32] = {};
    int found = tinylid_detect(identifier, pending.bytes, n, "en,he", code, sizeof(code), NULL);
    if (found == 1 && [self begin:!strcmp(code,"he")])
        [self events:tinyasr_session_push(stream,pending.bytes,n)];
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
            if (pending.length >= 16000*sizeof(float) || quiet >= 8000) [self route];
        }
        if (quiet >= 8000) { [self flush]; quiet = 0; }
        pcm += block;
        n -= block;
    }
}

- (void)finish {
    if (pending.length) [self route];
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
    AVAudioFile *in = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:path] error:nil];
    if (!in || in.processingFormat.sampleRate != 16000 || in.processingFormat.channelCount != 1) return 2;
    __block BOOL partial = NO, final = NO, failed = NO;
    Recognizer *r = [[Recognizer alloc] initWithLanguage:language output:^(BOOL done, NSUInteger lang, NSString *text) {
        if (!done) { partial = YES; return; }
        final = YES;
        for (NSString *phrase in [captionPhrases(text) componentsSeparatedByString:@"\n"]) {
            printf("%s\t%s\n",lang ? "he" : "en",phrase.UTF8String);
            if (lang) continue;
            NSString *result = translateText(phrase);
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
