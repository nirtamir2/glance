#import "Phrases.h"
#import "Speakers.h"

static BOOL endsSentence(NSString *token) {
    static NSSet *abbreviations;
    static NSCharacterSet *quotes, *stops;
    if (!abbreviations) {
        abbreviations = [NSSet setWithArray:@[@"mr.",@"mrs.",@"ms.",@"dr.",@"prof.",@"e.g.",@"i.e.",@"vs.",@"st."]];
        quotes = [NSCharacterSet characterSetWithCharactersInString:@"\"'”’)]»"];
        stops = [NSCharacterSet characterSetWithCharactersInString:@".?!…;׃。？！؟۔।።"];
    }
    NSString *word = [token stringByTrimmingCharactersInSet:quotes];
    if (!word.length || ![stops characterIsMember:[word characterAtIndex:word.length-1]]) return NO;
    if ([word hasSuffix:@"."] && (word.length == 2 || [abbreviations containsObject:word.lowercaseString]))
        return NO;
    return YES;
}

NSString *captionPhrases(NSString *speech) {
    static NSSet *joins, *weak;
    static NSDictionary *attributes;
    if (!joins) {
        joins = [NSSet setWithArray:@[@"but",@"because",@"although",@"unless",@"while",@"whereas",@"however",
            @"אבל",@"כי",@"כשאנחנו",@"למרות",@"אלא",@"כדי",@"ואז",@"לכן",@"בגלל"]];
        weak = [NSSet setWithArray:@[@"and",@"so",@"if",@"when",@"which",@"that",@"then",@"or",
            @"אם",@"או",@"וגם",@"לפני",@"אחרי",@"אז"]];
        attributes = @{NSFontAttributeName:[NSFont systemFontOfSize:19 weight:NSFontWeightMedium]};
    }
    // Use the narrowest placement, even when floating. Moving between
    // screens or changing placement must not change the user's history.
    const CGFloat lineWidth = 542;
    CGFloat space = [@" " sizeWithAttributes:attributes].width;
    NSMutableArray *parts = NSMutableArray.array;
    NSMutableArray *words = NSMutableArray.array;
    CGFloat line = 0, total = 0;
    BOOL second = NO;
    // A Chinese, Japanese or Thai utterance may contain no spaces.
    // Break on sentence endings and cap unbroken runs without splitting
    // grapheme clusters or adding spaces to the actual transcript.
    NSMutableString *segmented = NSMutableString.string;
    if ([speech rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"。？！"]].location != NSNotFound ||
        [speech sizeWithAttributes:attributes].width > 887) {
        __block CGFloat runWidth = 0;
        [speech enumerateSubstringsInRange:NSMakeRange(0,speech.length)
            options:NSStringEnumerationByComposedCharacterSequences
            usingBlock:^(NSString *unit, NSRange range, NSRange enclosing, BOOL *stop) {
                CGFloat width = [unit sizeWithAttributes:attributes].width;
                if (runWidth + width > 887) { [segmented appendString:@"\u2028"]; runWidth = 0; }
                [segmented appendString:unit];
                if ([@"。？！" containsString:unit]) [segmented appendString:@"\u2028"];
                if ([unit rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound ||
                    [@"。？！" containsString:unit]) runWidth = 0;
                else runWidth += width;
            }];
        speech = segmented;
    }
    for (NSString *breath in [speech componentsSeparatedByString:@"\u2028"]) {
        BOOL pause = YES;
        for (NSString *word in [breath componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
            if (!word.length) continue;
            NSString *prev = words.lastObject, *lower = word.lowercaseString;
            CGFloat width = [word sizeWithAttributes:attributes].width;
            BOOL wrap = line && line + space + width > lineWidth;
            BOOL comma = [prev hasSuffix:@","] || [prev hasSuffix:@":"] || [prev hasSuffix:@"—"];
            // A hesitation before the last word is not a new clause. Keep it
            // with the sentence so the translator also gets its context.
            BOOL newBreath = pause && ![word isEqual:breath] && !endsSentence(word);
            BOOL clause = words.count >= 3 && (newBreath || (comma && (words.count >= 5 ||
                          [joins containsObject:lower] || [weak containsObject:lower])) ||
                          (words.count >= 5 && [joins containsObject:lower]) ||
                          (total >= 470 && [weak containsObject:lower]));
            // Decide at the first word of the NEXT clause. Never cut backward
            // through words already shown just because the draft grew.
            if (words.count && (clause || endsSentence(prev) || (pause && total > 840) || (wrap && second) ||
                                total+space+width > 887 || words.count >= 15)) {
                [parts addObject:[words componentsJoinedByString:@" "]];
                [words removeAllObjects];
                second = wrap = NO;
                line = total = 0;
            }
            if (wrap) { second = YES; line = 0; }
            line += (line ? space : 0) + width;
            total += (total ? space : 0) + width;
            [words addObject:word];
            pause = NO;
        }
    }
    if (words.count) [parts addObject:[words componentsJoinedByString:@" "]];
    return [parts componentsJoinedByString:@"\n"];
}

NSString *captionTurns(NSString *speech) {
    NSCharacterSet *marks = [NSCharacterSet characterSetWithCharactersInString:OtherMark OwnMark];
    NSMutableArray *rows = NSMutableArray.array;
    NSString *who = @"";
    NSUInteger at = 0;
    while (at < speech.length) {
        NSString *mark = [speech substringWithRange:NSMakeRange(at,1)];
        if ([mark isEqual:OtherMark] || [mark isEqual:OwnMark]) {
            who = [mark isEqual:OwnMark] ? @"2\t" : @"1\t";
            at++;
        }
        NSRange next = [speech rangeOfCharacterFromSet:marks options:0 range:NSMakeRange(at,speech.length-at)];
        NSUInteger end = next.length ? next.location : speech.length;
        NSString *phrases = captionPhrases([speech substringWithRange:NSMakeRange(at,end-at)]);
        for (NSString *phrase in [phrases componentsSeparatedByString:@"\n"])
            if (phrase.length) [rows addObject:[who stringByAppendingString:phrase]];
        at = end;
    }
    return [rows componentsJoinedByString:@"\n"];
}
