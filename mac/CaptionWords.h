#import <Foundation/Foundation.h>

// Only audio intervals can identify a replay. Identical words with later
// timestamps are real repetitions and must stay in the transcript.
static inline NSString *captionWords(NSDictionary *event, BOOL final, double *committedThrough) {
    NSArray *words = final ? event[@"words"] :
        [(event[@"open"] ?: @[]) arrayByAddingObjectsFromArray:event[@"tail"] ?: @[]];
    NSMutableString *line = NSMutableString.string;
    double end = *committedThrough;
    for (NSDictionary *word in words) {
        double start = [word[@"start"] doubleValue], stop = [word[@"end"] doubleValue];
        if (stop > start && stop <= end) continue;
        if (line.length && ![word[@"join"] boolValue])
            [line appendString:start - end >= .38 ? @"\u2028" : @" "];
        [line appendString:word[@"text"]];
        end = MAX(end,stop);
    }
    if (final) *committedThrough = end;
    return line;
}
