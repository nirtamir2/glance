#import <Foundation/Foundation.h>

// Only audio intervals can identify a replay. Identical words with later
// timestamps are real repetitions and must stay in the transcript.
// Words that are an echo of the call are left out of your own side.
static inline NSString *captionWords(NSDictionary *event, BOOL final, double *committedThrough,
                                     BOOL (^echo)(double start, double stop)) {
    NSArray *words = final ? event[@"words"] :
        [(event[@"open"] ?: @[]) arrayByAddingObjectsFromArray:event[@"tail"] ?: @[]];
    NSMutableArray<NSDictionary *> *spoken = NSMutableArray.array;
    NSMutableArray<NSNumber *> *echoes = NSMutableArray.array;
    double end = *committedThrough;
    for (NSDictionary *word in words) {
        double start = [word[@"start"] doubleValue], stop = [word[@"end"] doubleValue];
        if (stop > start && stop <= end) continue;
        // Part of a word follows the rest of it.
        BOOL joined = spoken.count && [word[@"join"] boolValue];
        [spoken addObject:word];
        [echoes addObject:joined ? echoes.lastObject : @(echo && echo(start,stop))];
        end = MAX(end,stop);
    }
    NSMutableString *line = NSMutableString.string;
    double last = *committedThrough;
    for (NSUInteger i = 0; i < spoken.count; i++) {
        double start = [spoken[i][@"start"] doubleValue], stop = [spoken[i][@"end"] doubleValue];
        if (echoes[i].boolValue) continue;
        // A lone word in the middle of an echo is a missed match.
        if (i && i+1 < spoken.count && echoes[i-1].boolValue && echoes[i+1].boolValue &&
            start - [spoken[i-1][@"end"] doubleValue] < .38 && [spoken[i+1][@"start"] doubleValue] - stop < .38) continue;
        if (line.length && ![spoken[i][@"join"] boolValue])
            [line appendString:start - last >= .38 ? @"\u2028" : @" "];
        [line appendString:spoken[i][@"text"]];
        last = MAX(last,stop);
    }
    if (final) *committedThrough = end;
    return line;
}
