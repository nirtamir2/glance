#import "Saving.h"
#import "Glance.h"
#import "Languages.h"
#import <fcntl.h>
#import <sys/stat.h>

// Each conversation gets one Markdown file. Glance only ever appends, so a
// crash keeps earlier lines and notes typed into the file are never replaced.
// A line waits briefly for its translation because it cannot be edited later.
static NSString *const EnabledKey = @"SaveTranscripts";
static NSString *const FolderKey = @"TranscriptFolder";
static NSTimeInterval patience = 20;
static const NSTimeInterval Quiet = 10 * 60;

@interface SavedRow : NSObject
@property NSDate *date;
@property NSString *text, *translation;
@property uint64_t speaker;
@property BOOL waiting;
@property NSTimeInterval deadline;
@end
@implementation SavedRow
@end

static NSMutableArray<SavedRow *> *queue;
// Rows below this index are in a file, or were said while saving was off.
static uint64_t written;
static BOOL skipping;
static AudioSource input;
static NSURL *file;
static NSDate *lastDate;
static NSString *lastTime, *problem;
static uint64_t lastSpeaker;
static NSTimer *retry;

static NSTimeInterval uptime(void) { return NSProcessInfo.processInfo.systemUptime; }

static NSString *stamp(NSDate *date, NSString *format) {
    NSDateFormatter *formatter = NSDateFormatter.new;
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = format;
    return [formatter stringFromDate:date];
}

static BOOL failed(int code) {
    problem = [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil].localizedDescription;
    return NO;
}

BOOL savingEnabled(void) { return [NSUserDefaults.standardUserDefaults boolForKey:EnabledKey]; }
NSString *savingProblem(void) { return savingEnabled() ? problem : nil; }
BOOL savingPending(void) { return queue.count > 0; }
NSURL *savedFile(void) { return file; }

NSURL *savingFolder(void) {
    NSString *path = [NSUserDefaults.standardUserDefaults stringForKey:FolderKey];
    if (path.length) return [NSURL fileURLWithPath:path isDirectory:YES];
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return [documents URLByAppendingPathComponent:@"Glance" isDirectory:YES];
}

// Creating a file is the only reliable check, and it brings up the macOS
// permission prompt now instead of in the middle of a conversation.
static BOOL canWrite(NSURL *folder) {
    NSError *error = nil;
    if (![NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:&error]) {
        problem = error.localizedDescription;
        return NO;
    }
    NSString *name = [@".glance-" stringByAppendingString:NSUUID.UUID.UUIDString];
    const char *path = [folder URLByAppendingPathComponent:name].fileSystemRepresentation;
    int fd = open(path,O_WRONLY|O_CREAT|O_EXCL,0600);
    if (fd < 0) return failed(errno);
    close(fd);
    unlink(path);
    problem = nil;
    return YES;
}

static NSString *heading(NSDate *date) {
    LanguageChoice *choice = LanguageChoice.current;
    NSString *languages = [speechName(choice.source) stringByReplacingOccurrencesOfString:@"Auto · " withString:@"Auto "];
    if (choice.enabled) languages = [NSString stringWithFormat:@"%@ → %@",languages,targetNames()[choice.target]];
    return [NSString stringWithFormat:@"# %@\n\n%@ · %@\n\n",stamp(date,@"d MMMM yyyy, HH:mm"),sourceName(input),languages];
}

// Never reuse a name. Two short sessions can start within the same minute.
static int createFile(NSDate *date) {
    NSURL *folder = savingFolder();
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *name = stamp(date,@"yyyy-MM-dd HH.mm");
    for (NSUInteger n = 1; n < 1000; n++) {
        NSString *unique = n == 1 ? name : [NSString stringWithFormat:@"%@ (%lu)",name,(unsigned long)n];
        NSURL *url = [folder URLByAppendingPathComponent:[unique stringByAppendingPathExtension:@"md"]];
        int fd = open(url.fileSystemRepresentation,O_WRONLY|O_APPEND|O_CREAT|O_EXCL,0600);
        if (fd >= 0) file = url;
        if (fd >= 0 || errno != EEXIST) return fd;
    }
    errno = EEXIST;
    return -1;
}

static BOOL append(SavedRow *row) {
    BOOL fresh = !file || [row.date timeIntervalSinceDate:lastDate] > Quiet;
    int fd = fresh ? -1 : open(file.fileSystemRepresentation,O_WRONLY|O_APPEND);
    if (!fresh && fd < 0 && errno == ENOENT) fresh = YES;
    if (fresh) fd = createFile(row.date);
    if (fd < 0) return failed(errno);

    NSString *time = stamp(row.date,@"HH:mm");
    NSMutableString *text = fresh ? heading(row.date).mutableCopy : NSMutableString.string;
    // A name on its own line keeps Hebrew and Arabic words right to left.
    if (row.speaker && (fresh || row.speaker != lastSpeaker))
        [text appendFormat:@"**%@ · %@**\n\n",row.speaker == 2 ? @"Me" : @"Them",time];
    else if (fresh || ![time isEqual:lastTime]) [text appendFormat:@"**%@** ",time];
    [text appendString:row.text];
    // Two spaces keep the pair on separate lines in every Markdown viewer.
    if (row.translation.length) [text appendFormat:@"  \n%@",row.translation];
    [text appendString:@"\n\n"];

    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    struct stat before;
    int error = fstat(fd,&before) ? errno : 0;
    for (size_t at = 0; !error && at < data.length;) {
        ssize_t n = write(fd,(const char *)data.bytes+at,data.length-at);
        if (n > 0) at += n;
        else if (n == 0 || errno != EINTR) error = n == 0 ? EIO : errno;
        // A retry writes the whole line again, so leave no partial copy.
        if (error) ftruncate(fd,before.st_size);
    }
    close(fd);
    if (error) {
        if (fresh) {
            unlink(file.fileSystemRepresentation);
            file = nil;
        }
        return failed(error);
    }
    lastDate = row.date;
    lastTime = time;
    lastSpeaker = row.speaker;
    problem = nil;
    return YES;
}

static void drain(BOOL all) {
    NSString *before = problem;
    BOOL pending = queue.count > 0;
    while (queue.count) {
        SavedRow *row = queue.firstObject;
        if (row.waiting && !all && row.deadline > uptime()) break;
        if (!append(row)) break;
        [queue removeObjectAtIndex:0];
        written++;
    }
    [retry invalidate];
    retry = nil;
    if (queue.count) {
        NSTimeInterval delay = problem ? patience : MAX(.1,queue.firstObject.deadline-uptime());
        retry = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) { drain(NO); }];
    }
    if (pending != (queue.count > 0) || (before != problem && ![before isEqual:problem])) refreshSaving();
}

void finishSaving(void) { drain(YES); }

BOOL setSaving(BOOL on) {
    if (on == savingEnabled()) return YES;
    if (on && !canWrite(savingFolder())) return NO;
    if (!on) {
        finishSaving();
        // Keep what is said from now on out of the file, even if saving is
        // turned on again. After a failed write, allow another attempt.
        skipping = !queue.count;
        [queue removeAllObjects];
        [retry invalidate];
        retry = nil;
        problem = nil;
    }
    [NSUserDefaults.standardUserDefaults setBool:on forKey:EnabledKey];
    return YES;
}

BOOL setSavingFolder(NSURL *folder) {
    NSString *before = problem;
    if (!canWrite(folder)) {
        // The current folder is still in use, so keep its own status.
        problem = before;
        return NO;
    }
    if (![folder.path isEqual:savingFolder().path]) {
        [NSUserDefaults.standardUserDefaults setObject:folder.path forKey:FolderKey];
        file = nil;
    }
    drain(NO);
    return YES;
}

void gc_save_begin(uint64_t source) {
    @autoreleasepool {
        finishSaving();
        [retry invalidate];
        retry = nil;
        queue = NSMutableArray.array;
        written = 0;
        skipping = NO;
        input = source;
        file = nil;
        lastDate = nil;
        lastTime = problem = nil;
        if (savingEnabled()) canWrite(savingFolder());
    }
}

void gc_save_row(uint64_t index, uint64_t speaker, uint64_t seen, bool waiting, const uint8_t *bytes, size_t len, const uint8_t *second, size_t n) {
    @autoreleasepool {
        if (!savingEnabled()) {
            if (skipping) written = MAX(written,index+1);
            return;
        }
        // Turning saving on sends the session again from its first line.
        // Ignore a new line that arrives just before that.
        if (index < written || index > written+queue.count) return;
        if (!queue) queue = NSMutableArray.array;
        SavedRow *row;
        if (index == written+queue.count) {
            row = SavedRow.new;
            row.date = [NSDate dateWithTimeIntervalSinceNow:seen/1000. - uptime()];
            row.deadline = uptime()+patience;
            [queue addObject:row];
        } else row = queue[index-written];
        row.text = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding] ?: @"";
        row.translation = [[NSString alloc] initWithBytes:second length:n encoding:NSUTF8StringEncoding];
        row.speaker = speaker;
        row.waiting = waiting;
        drain(NO);
    }
}
