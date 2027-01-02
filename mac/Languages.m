#import "Languages.h"
#import <CommonCrypto/CommonDigest.h>
#import <zlib.h>

static NSDictionary *catalog(void) {
    static NSDictionary *data;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSBundle.mainBundle pathForResource:@"languages" ofType:@"json"];
#ifdef GLANCE_TEST
        path = @"assets/languages.json";
#endif
        data = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:path] options:0 error:nil];
    });
    return data;
}

NSString *speechName(NSString *code) {
    return [code isEqual:@"auto"] ? @"Auto" : catalog()[@"sources"][code][0];
}
NSString *speechBase(NSString *code) { return catalog()[@"sources"][code][2]; }
NSString *speechPack(NSString *code) { return [@"asr." stringByAppendingString:catalog()[@"sources"][code][1]]; }
NSDictionary *targetNames(void) { return catalog()[@"targets"]; }
NSString *targetToken(NSString *target) { return catalog()[@"tokens"][target]; }
NSArray *speechCodes(void) {
    static NSArray *codes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Keep the three original IDs for existing shortcuts and smoke tests.
        NSMutableArray *items = [catalog()[@"sources"] allKeys].mutableCopy;
        [items removeObjectsInArray:@[@"en",@"he"]];
        [items sortUsingComparator:^NSComparisonResult(NSString *a,NSString *b) {
            return [speechName(a) localizedStandardCompare:speechName(b)];
        }];
        codes = [@[@"en",@"he",@"auto"] arrayByAddingObjectsFromArray:items];
    });
    return codes;
}

BOOL sameLanguage(NSString *code, NSString *target) {
    return [speechBase(code) isEqual:[target componentsSeparatedByString:@"-"].firstObject];
}
NSString *speechVoice(NSString *code) {
    // Kurdish is the exception: the detector tells its two varieties apart.
    NSString *base = speechBase(code);
    return [base isEqual:@"ku"] ? code : base;
}
NSString *nativeName(NSString *code) {
    static NSMutableDictionary *names;
    if (!names) names = NSMutableDictionary.dictionary;
    if (!names[code]) {
        NSString *base = speechBase(code) ?: [code componentsSeparatedByString:@"-"].firstObject;
        NSLocale *locale = [NSLocale localeWithLocaleIdentifier:base];
        names[code] = [[locale localizedStringForLanguageCode:base] capitalizedStringWithLocale:locale] ?: @"";
    }
    return names[code];
}

NSArray *systemLanguages(void) {
    NSMutableOrderedSet *found = NSMutableOrderedSet.orderedSet;
    for (NSString *name in NSLocale.preferredLanguages) {
        NSLocale *locale = [NSLocale localeWithLocaleIdentifier:name];
        NSString *language = locale.languageCode;
        if ([@[@"nb",@"nn"] containsObject:language]) language = @"no";
        NSString *script = [NSString stringWithFormat:@"%@-%@",language,locale.scriptCode];
        NSString *match = [speechCodes() containsObject:script] ? script : [speechCodes() containsObject:language] ? language : nil;
        if (!match) for (NSString *code in speechCodes())
            if ([speechBase(code) isEqual:language]) { match = code; break; }
        if (match && ![match isEqual:@"auto"]) [found addObject:match];
    }
    return found.array;
}

NSArray *togglingLanguage(NSArray *codes, NSString *code) {
    NSMutableArray *result = codes.mutableCopy;
    if ([codes containsObject:code]) {
        if (codes.count > 1) [result removeObject:code];
        return result;
    }
    for (NSUInteger i=0; i<codes.count; i++) {
        if (![speechVoice(codes[i]) isEqual:speechVoice(code)]) continue;
        result[i] = code;
        return result;
    }
    [result addObject:code];
    return result;
}

// One named bilingual model when available. Otherwise use English as a
// pivot, and only use a multilingual decoder for a token in its vocabulary.
NSArray *translationRoute(NSString *code, NSString *target) {
    NSString *src = speechBase(code);
    if (!src || !target.length || sameLanguage(code,target)) return @[];
    NSDictionary *models = catalog()[@"models"];
    NSString *pair = [NSString stringWithFormat:@"%@-%@",src,target];
    if (models[pair]) return @[pair];
    NSMutableArray *route = NSMutableArray.array;
    if (![src isEqual:@"en"]) {
        NSString *first = [src stringByAppendingString:@"-en"];
        [route addObject:models[first] ? first : @"mul-en"];
    }
    if (![target isEqual:@"en"]) {
        NSString *last = [@"en-" stringByAppendingString:target];
        if (models[last]) [route addObject:last];
        else if (targetToken(target)) [route addObject:@"en-mul"];
        else return @[];
    }
    return route;
}

NSArray *requiredPacks(NSArray *codes, NSString *target) {
    NSMutableOrderedSet *packs = NSMutableOrderedSet.orderedSet;
    for (NSString *code in codes) [packs addObject:speechPack(code)];
    for (NSString *code in codes) [packs addObjectsFromArray:translationRoute(code,target)];
    return packs.array;
}

// English with Hebrew used to be the only combination, under the name auto.
static NSArray *legacyAuto(void) { return @[@"en",@"he"]; }
static NSString *const pairPrefix = @"Pair.";
static NSString *pairKey(NSArray *codes) {
    NSArray *sorted = [codes sortedArrayUsingSelector:@selector(compare:)];
    return [pairPrefix stringByAppendingString:[sorted isEqual:legacyAuto()] ? @"auto" : [sorted componentsJoinedByString:@"+"]];
}
static NSArray *pairCodes(NSString *key) {
    NSString *name = [key substringFromIndex:pairPrefix.length];
    return [name isEqual:@"auto"] ? legacyAuto() : [name componentsSeparatedByString:@"+"];
}
static BOOL knownLanguages(NSArray *codes) {
    if (![codes isKindOfClass:NSArray.class] || !codes.count) return NO;
    for (NSString *code in codes) if ([code isEqual:@"auto"] || ![speechCodes() containsObject:code]) return NO;
    return YES;
}

@interface LanguageChoice ()
@property (atomic, copy) NSArray<NSString *> *sources;
@end

@implementation LanguageChoice
+ (instancetype)current {
    static LanguageChoice *choice;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        choice = [LanguageChoice new];
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *saved = [defaults stringForKey:@"SpokenCode"];
        NSUInteger old = [defaults integerForKey:@"Options"];
        if (![speechCodes() containsObject:saved]) saved = nil;
        [choice chooseSource:saved ?: speechCodes()[MIN(2,old/10%10)]];
        // An earlier version can change the language without knowing about the
        // list. Its choice wins.
        NSArray *several = [defaults arrayForKey:@"SpokenCodes"];
        if (knownLanguages(several) && several.count > 1 && [saved isEqual:@"auto"]) [choice chooseSources:several];
        if (!saved && [defaults objectForKey:@"Options"] && old < 100 && ![choice.source isEqual:@"he"]) {
            choice.target = @"he";
            choice.enabled = YES;
        }
    });
    return choice;
}
- (NSArray *)targets {
    NSMutableArray *choices = NSMutableArray.array;
    for (NSString *code in targetNames()) {
        // Speech already in the target language needs no translation.
        NSUInteger same = 0, translated = 0;
        for (NSString *source in self.sources) {
            if (sameLanguage(source,code)) same++;
            else if (translationRoute(source,code).count) translated++;
        }
        if (translated && same < 2 && same + translated == self.sources.count) [choices addObject:code];
    }
    [choices sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [targetNames()[a] localizedStandardCompare:targetNames()[b]];
    }];
    return choices;
}
- (NSString *)source { return self.sources.count > 1 ? @"auto" : self.sources.firstObject; }
- (void)chooseSource:(NSString *)code {
    [self chooseSources:[code isEqual:@"auto"] ? legacyAuto() : @[code]];
}
- (void)chooseSources:(NSArray *)codes {
    self.sources = codes;
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:pairKey(codes)];
    _target = saved[@"target"];
    _enabled = [saved[@"enabled"] boolValue];
    NSArray *targets = self.targets;
    if (_target && [targets containsObject:_target]) return;
    // Translation stays off until you ask for it. Suggest a language you read.
    _enabled = NO;
    _target = [targets containsObject:@"en"] ? @"en" : [targets containsObject:@"es"] ? @"es" : targets.firstObject;
    for (NSString *code in systemLanguages()) {
        if (![targets containsObject:speechBase(code)]) continue;
        _target = speechBase(code);
        break;
    }
}
- (void)changeSources:(NSArray *)codes {
    NSString *target = _target;
    BOOL enabled = _enabled;
    [self chooseSources:codes];
    if (![self.targets containsObject:target]) return;
    _target = target;
    _enabled = enabled;
}
- (NSString *)title {
    NSMutableArray *names = NSMutableArray.array;
    for (NSString *code in self.sources) [names addObject:speechName(code)];
    return [names componentsJoinedByString:@", "];
}
- (NSString *)summary {
    NSArray *codes = self.sources;
    if (codes.count < 3) return self.title;
    return [NSString stringWithFormat:@"%@ + %lu more",speechName(codes[0]),(unsigned long)codes.count-1];
}
- (void)save {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:self.source forKey:@"SpokenCode"];
    [defaults setObject:self.sources forKey:@"SpokenCodes"];
    [defaults setObject:@{@"target":_target ?: @"",@"enabled":@(_enabled)} forKey:pairKey(self.sources)];
}
- (NSArray *)packs { return requiredPacks(self.sources, _enabled ? _target : nil); }
- (NSArray *)speechPacks { return requiredPacks(self.sources, nil); }
- (NSArray *)translationPacks {
    NSMutableArray *packs = self.packs.mutableCopy;
    [packs removeObjectsInArray:self.speechPacks];
    return packs;
}
- (BOOL)speechReady {
    for (NSString *pack in self.speechPacks) if (!packInstalled(pack)) return NO;
    return YES;
}
- (BOOL)translationReady {
    if (!_enabled) return NO;
    for (NSString *pack in self.translationPacks) if (!packInstalled(pack)) return NO;
    return YES;
}
@end

// ASR packs and OPUS pairs can share a name, for example fr-de.
static NSArray *speechMetadata(NSString *pack) {
    return [pack hasPrefix:@"asr."] ? catalog()[@"packs"][[pack substringFromIndex:4]] : nil;
}
static NSString *revision(NSString *pack) {
    return speechMetadata(pack) ? catalog()[@"asr"] : catalog()[@"models"][pack];
}
static NSString *repository(NSString *pack) {
    if (speechMetadata(pack)) return @"TelegramMessenger/TinyASR";
    if ([pack isEqual:@"en-ko"]) return @"ooeoeo/opus-mt-tc-big-en-ko-ct2-float16";
    return [NSString stringWithFormat:@"manancode/opus-mt-%@-ctranslate2-android",pack];
}
static NSString *modelRoot(void) {
    NSString *folder = NSProcessInfo.processInfo.environment[@"GLANCE_MODEL_DIR"];
    if (!folder) folder = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject
                           stringByAppendingPathComponent:@"Glance/Models"];
    return folder;
}
NSString *packFolder(NSString *pack) {
    return [modelRoot() stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@",pack,revision(pack)]];
}
static NSArray *filenames(NSString *pack) {
    return speechMetadata(pack) ? @[@"speech.tzf"] :
        @[@"config.json",@"shared_vocabulary.json",@"source.spm",@"target.spm",@"model.bin"];
}
static NSString *digest(NSData *data) {
    if (!data.length || data.length > UINT32_MAX) return nil;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,hash);
    NSMutableString *value = NSMutableString.string;
    for (int i=0;i<sizeof hash;i++) [value appendFormat:@"%02x",hash[i]];
    return value;
}
static NSData *readFile(NSString *path) {
    return [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
}
static BOOL checkPack(NSString *pack, BOOL verify) {
    NSString *dir = packFolder(pack);
    NSString *record = [dir stringByAppendingPathComponent:@"installed.plist"];
    NSDictionary *receipt = [NSDictionary dictionaryWithContentsOfFile:record];
    if (!receipt) return NO;
    for (NSString *file in filenames(pack)) {
        NSString *path = [dir stringByAppendingPathComponent:file];
        NSNumber *size = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil][NSFileSize];
        NSDictionary *entry = receipt[file];
        if (![entry isKindOfClass:NSDictionary.class] || ![size isEqual:entry[@"size"]]) return NO;
        if (verify && ![digest(readFile(path)) isEqual:entry[@"hash"]]) {
            // A same-size damaged file must also fail the lightweight UI check.
            [NSFileManager.defaultManager removeItemAtPath:record error:nil];
            return NO;
        }
    }
    return YES;
}
BOOL packInstalled(NSString *pack) { return checkPack(pack, NO); }
BOOL verifyPack(NSString *pack) { return checkPack(pack, YES); }

// Download totals use compressed speech files and the five pinned OPUS
// files. The storage view measures the unpacked files on this Mac instead.
uint64_t downloadBytes(NSArray *packs) {
    uint64_t total = 0;
    for (NSString *pack in packs) {
        if (packInstalled(pack)) continue;
        NSNumber *size = speechMetadata(pack).firstObject ?: catalog()[@"translationBytes"][pack];
        total += size.unsignedLongLongValue;
    }
    return total;
}
NSString *packSize(uint64_t bytes) {
    return [NSString stringWithFormat:@"%.0f MB",bytes/1e6];
}

NSArray *installedPacks(void) {
    NSMutableArray *result = NSMutableArray.array;
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:modelRoot() error:nil]) {
        NSRange split = [file rangeOfString:@"-" options:NSBackwardsSearch];
        if (split.location == NSNotFound) continue;
        NSString *pack = [file substringToIndex:split.location];
        if (revision(pack) && [packFolder(pack).lastPathComponent isEqual:file] && packInstalled(pack))
            [result addObject:pack];
    }
    return [result sortedArrayUsingSelector:@selector(compare:)];
}

NSString *packName(NSString *pack) {
    if (speechMetadata(pack)) {
        NSMutableOrderedSet *names = NSMutableOrderedSet.orderedSet;
        for (NSString *code in speechCodes()) {
            if ([code isEqual:@"auto"] || ![speechPack(code) isEqual:pack]) continue;
            [names addObject:targetNames()[speechBase(code)] ?: speechName(code)];
        }
        return [names.array componentsJoinedByString:@", "];
    }
    NSRange split = [pack rangeOfString:@"-"];
    NSString *from = [pack substringToIndex:split.location], *to = [pack substringFromIndex:split.location+1];
    NSString *(^name)(NSString *) = ^NSString *(NSString *code) {
        return [code isEqual:@"mul"] ? @"Multilingual" : targetNames()[code] ?: speechName(code) ?: code.uppercaseString;
    };
    return [NSString stringWithFormat:@"%@ → %@",name(from),name(to)];
}

uint64_t installedBytes(NSString *pack) {
    uint64_t total = 0;
    for (NSString *name in [filenames(pack) arrayByAddingObject:@"installed.plist"]) {
        NSString *file = [packFolder(pack) stringByAppendingPathComponent:name];
        total += [NSFileManager.defaultManager attributesOfItemAtPath:file error:nil].fileSize;
    }
    return total;
}

BOOL removePack(NSString *pack, NSError **error) {
    if (![installedPacks() containsObject:pack]) return NO;
    if (![NSFileManager.defaultManager removeItemAtPath:packFolder(pack) error:error]) return NO;
    // A shared translation pack may be selected for several spoken languages.
    // Re-selecting any of them should not undo a deliberate removal.
    if (!speechMetadata(pack)) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        for (NSString *key in defaults.dictionaryRepresentation.allKeys) {
            if (![key hasPrefix:pairPrefix] || !knownLanguages(pairCodes(key))) continue;
            NSDictionary *pair = [defaults dictionaryForKey:key];
            if ([pair[@"enabled"] boolValue] && [requiredPacks(pairCodes(key),pair[@"target"]) containsObject:pack])
                [defaults setObject:@{@"target":pair[@"target"],@"enabled":@NO} forKey:key];
        }
    }
    return YES;
}

static BOOL unpack(NSString *gzip, NSString *path) {
    gzFile input = gzopen(gzip.fileSystemRepresentation,"rb");
    if (!input) return NO;
    FILE *output = fopen(path.fileSystemRepresentation,"wb");
    if (!output) { gzclose(input); return NO; }
    unsigned char buf[65536];
    int n;
    while ((n = gzread(input,buf,sizeof buf)) > 0)
        if (fwrite(buf,1,n,output) != n) break;
    int written = fclose(output), read = gzclose(input);
    return n == 0 && !written && read == Z_OK;
}

// One job per selection. All network, decompression and verification runs
// off the UI thread. A cancelled job can never publish a partial pack.
@interface LanguageDownload ()
@property (atomic) NSURLSessionDownloadTask *task;
@property (atomic) BOOL cancelled;
@property (atomic) uint64_t total, completed;
@property (atomic, copy) NSString *label;
@end

@implementation LanguageDownload
- (void)cancel {
    self.cancelled = YES;
    [self.task cancel];
}
- (double)progress {
    uint64_t size = self.total;
    return size ? MIN(1,(double)(self.completed + self.task.countOfBytesReceived)/size) : 0;
}
- (NSString *)status {
    uint64_t size = self.total;
    NSString *label = self.label ?: @"Preparing languages…";
    if (!size) return label;
    uint64_t progress = self.completed + self.task.countOfBytesReceived;
    return [NSString stringWithFormat:@"%@ · %.0f / %@",label,MIN(progress,size)/1e6,packSize(size)];
}

// Serialize files within a pack to bound memory, including large TC models.
// Only the private download worker waits for URLSession's callback.
- (NSString *)fetch:(NSString *)url into:(NSString *)path {
    if (self.cancelled) return @"Cancelled";
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSString *failure;
    self.task = [NSURLSession.sharedSession downloadTaskWithURL:[NSURL URLWithString:url]
        completionHandler:^(NSURL *file, NSURLResponse *response, NSError *error) {
            NSInteger status = [(NSHTTPURLResponse *)response statusCode];
            if (error) failure = error.localizedDescription;
            else if (status != 200 || ![response.URL.scheme isEqual:@"https"])
                failure = [NSString stringWithFormat:@"Model server error (%ld)",(long)status];
            else if (![NSFileManager.defaultManager moveItemAtURL:file toURL:[NSURL fileURLWithPath:path] error:&error])
                failure = error.localizedDescription;
            dispatch_semaphore_signal(done);
        }];
    if (self.cancelled) [self.task cancel];
    [self.task resume];
    dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);
    self.task = nil;
    return failure;
}

- (NSString *)install:(NSString *)pack in:(NSString *)dir {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *repo = repository(pack), *rev = revision(pack);
    NSString *url = [NSString stringWithFormat:@"https://huggingface.co/%@/resolve/%@/",repo,rev];
    NSArray *asr = speechMetadata(pack);
    NSMutableDictionary *metadata = NSMutableDictionary.dictionary;
    if (!asr) {
        NSString *index = [dir stringByAppendingPathComponent:@"files.json"];
        NSString *error = [self fetch:[NSString stringWithFormat:
            @"https://huggingface.co/api/models/%@/revision/%@?blobs=true",repo,rev] into:index];
        if (error) return error;
        NSData *data = readFile(index);
        NSDictionary *info = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        [fm removeItemAtPath:index error:nil];
        if (![info isKindOfClass:NSDictionary.class] || ![info[@"sha"] isEqual:rev] ||
            ![info[@"siblings"] isKindOfClass:NSArray.class]) return @"Invalid model metadata";
        for (NSDictionary *entry in info[@"siblings"]) {
            if ([entry isKindOfClass:NSDictionary.class] && [filenames(pack) containsObject:entry[@"rfilename"]])
                metadata[entry[@"rfilename"]] = entry;
        }
    }
    NSMutableDictionary *receipt = NSMutableDictionary.dictionary;
    for (NSString *name in filenames(pack)) {
        NSString *remote = asr ? [NSString stringWithFormat:@"models/%@.tzf.gz",[pack substringFromIndex:4]] : name;
        NSString *dest = [dir stringByAppendingPathComponent:name];
        NSString *tmp = asr ? [dest stringByAppendingString:@".gz"] : dest;
        NSDictionary *meta = metadata[name];
        NSDictionary *lfs = meta[@"lfs"];
        if (lfs && ![lfs isKindOfClass:NSDictionary.class]) return @"Invalid file metadata";
        NSString *sha = asr ? asr[1] : lfs[@"sha256"];
        NSNumber *length = asr ? asr[0] : meta[@"size"];
        if (![length isKindOfClass:NSNumber.class] || !length.unsignedIntegerValue ||
            ((asr || lfs || [name isEqual:@"model.bin"]) && (![sha isKindOfClass:NSString.class] || sha.length != 64)))
            return @"Missing model metadata";
        NSString *error = [self fetch:[url stringByAppendingString:remote] into:tmp];
        if (error) return error;
        self.completed += length.unsignedLongLongValue;
        @autoreleasepool {
            NSData *bytes = readFile(tmp);
            NSString *hash = digest(bytes);
            if (bytes.length != length.unsignedIntegerValue || (sha && ![sha isEqual:hash]))
                return @"Model integrity check failed";
            if ([name hasSuffix:@".json"]) {
                id json = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil];
                Class expected = [name isEqual:@"config.json"] ? NSDictionary.class : NSArray.class;
                if (![json isKindOfClass:expected]) return @"Invalid translation data";
            }
            if (asr) {
                if (!unpack(tmp,dest)) return @"Couldn’t unpack speech model";
                [fm removeItemAtPath:tmp error:nil];
                bytes = readFile(dest);
                hash = digest(bytes);
            }
            if (!hash) return @"Empty model file";
            receipt[name] = @{@"hash":hash,@"size":@(bytes.length)};
        }
    }
    if (![receipt writeToFile:[dir stringByAppendingPathComponent:@"installed.plist"] atomically:YES])
        return @"Couldn’t save model";
    return nil;
}

- (void)start:(NSArray *)packs completion:(void (^)(NSString *))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *failure = nil;
        self.total = downloadBytes(packs);
        for (NSString *pack in packs) {
            if (self.cancelled) break;
            self.label = speechMetadata(pack) ? @"Speech" : @"Translation";
            if (verifyPack(pack)) continue;
            NSString *dest = packFolder(pack);
            NSString *dir = [dest.stringByDeletingLastPathComponent stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
            NSError *err;
            if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&err]) {
                failure = err.localizedDescription;
                break;
            }
            failure = [self install:pack in:dir];
            if (!failure && !self.cancelled) {
                if ([fm fileExistsAtPath:dest] && !verifyPack(pack)) [fm removeItemAtPath:dest error:nil];
                if (![fm moveItemAtPath:dir toPath:dest error:&err] && !verifyPack(pack)) failure = err.localizedDescription;
            }
            [fm removeItemAtPath:dir error:nil];
            if (failure) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ if (!self.cancelled) completion(failure); });
    });
}
@end
