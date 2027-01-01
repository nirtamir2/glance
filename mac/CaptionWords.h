#import "Speakers.h"

// Only audio intervals can identify a replay. Identical words with later
// timestamps are real repetitions and must stay in the transcript.
static inline NSString *captionWords(NSDictionary *event, BOOL final, double *committedThrough,
                                     Speaker (^speaker)(double start, double stop)) {
    NSArray *words = final ? event[@"words"] :
        [(event[@"open"] ?: @[]) arrayByAddingObjectsFromArray:event[@"tail"] ?: @[]];
    double end = *committedThrough;
    // Each row is the text, its separator and who said it.
    NSMutableArray<NSMutableArray *> *rows = NSMutableArray.array;
    for (NSDictionary *word in words) {
        double start = [word[@"start"] doubleValue], stop = [word[@"end"] doubleValue];
        if (stop > start && stop <= end) continue;
        BOOL joined = rows.count && [word[@"join"] boolValue];
        Speaker who = speaker && !joined ? speaker(start,stop) : UnknownSpeaker;
        if (!who) who = [rows.lastObject[2] unsignedIntegerValue];
        [rows addObject:[@[word[@"text"],joined ? @"" : start - end >= .38 ? @"\u2028" : @" ",@(who)] mutableCopy]];
        end = MAX(end,stop);
    }
    if (final) *committedThrough = end;
    // One word between two turns is usually a timing error. A short answer
    // after a real pause stands on its own.
    for (NSUInteger i = 0; speaker && i < rows.count;) {
        NSUInteger next = i+1, spoken = 1;
        while (next < rows.count && [rows[next][2] isEqual:rows[i][2]]) spoken += [rows[next++][1] length] > 0;
        BOOL unknown = ![rows[i][2] unsignedIntegerValue];
        NSNumber *who = nil;
        if (i && spoken < 2 && ![rows[i][1] isEqual:@"\u2028"]) who = rows[i-1][2];
        else if (!i && next < rows.count && (unknown || (spoken < 2 && ![rows[next][1] isEqual:@"\u2028"]))) who = rows[next][2];
        if (who) for (NSUInteger j = i; j < next; j++) rows[j][2] = who;
        i = next;
    }
    NSMutableString *line = NSMutableString.string;
    NSNumber *current = @(UnknownSpeaker);
    for (NSArray *row in rows) {
        if (![row[2] isEqual:current]) {
            current = row[2];
            [line appendString:current.unsignedIntegerValue == OwnSpeaker ? OwnMark : OtherMark];
        } else if (line.length) [line appendString:row[1]];
        [line appendString:row[0]];
    }
    return line;
}
