#import "CaptionStream.h"
#import <QuartzCore/QuartzCore.h>

@implementation CaptionStream {
    NSTextField *_field;
    NSColor *_ink;
    BOOL _translation;
    NSArray<NSString *> *_words;
    NSArray<NSTextCheckingResult *> *_ranges;
    NSMutableArray<NSNumber *> *_starts;
    NSAttributedString *_base;
    NSTimer *_timer;
}

- (instancetype)initWithField:(NSTextField *)field translation:(BOOL)translation {
    if ((self = [super init])) {
        _field = field;
        _ink = field.textColor;
        _translation = translation;
        _starts = NSMutableArray.array;
    }
    return self;
}

- (void)reset {
    [_timer invalidate];
    _timer = nil;
    if ([_base.string isEqual:_field.stringValue]) _field.attributedStringValue = _base;
    _base = nil;
    _words = nil;
    _ranges = nil;
    [_starts removeAllObjects];
}

// Only the ink changes. AppKit keeps a single layout for wrapping, bidirectional
// text, punctuation and accessibility. At 45% even the newest word is readable.
- (void)paintAt:(CFTimeInterval)now {
    NSMutableAttributedString *frame = nil;
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        for (NSUInteger i = 0; i < _ranges.count; ++i) {
            double t = (now - _starts[i].doubleValue) / .160;
            if (t >= 1) continue;
            if (!frame) frame = _base.mutableCopy;
            double alpha = 1 - .55 * pow(1 - MAX(0, t), 4);
            [frame addAttribute:NSForegroundColorAttributeName value:[_ink colorWithAlphaComponent:alpha]
                          range:_ranges[i].range];
        }
    }
    if (frame) {
        _field.attributedStringValue = frame;
    } else {
        [_timer invalidate];
        _timer = nil;
        if (_base) _field.attributedStringValue = _base;
        _base = nil;
    }
}

- (void)update {
    if (!_field.stringValue.length || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [self reset];
        return;
    }
    static NSRegularExpression *token;
    if (!token) token = [NSRegularExpression regularExpressionWithPattern:@"\\S+" options:0 error:nil];
    NSString *text = _field.stringValue;
    _ranges = [token matchesInString:text options:0 range:NSMakeRange(0,text.length)];
    NSMutableArray *words = [NSMutableArray arrayWithCapacity:_ranges.count];
    NSCharacterSet *punctuation = [NSCharacterSet characterSetWithCharactersInString:@".,!?…:;"];
    for (NSTextCheckingResult *match in _ranges) {
        NSString *word = [text substringWithRange:match.range];
        [words addObject:[word stringByTrimmingCharactersInSet:punctuation]];
    }

    // Foundation enumerates removals from the end, then insertions from the
    // beginning. Keep the original clocks of words on BOTH sides of an edit.
    CFTimeInterval now = CACurrentMediaTime();
    NSUInteger added = 0;
    for (NSOrderedCollectionChange *change in [words differenceFromArray:_words ?: @[]]) {
        if (change.changeType == NSCollectionChangeRemove) {
            [_starts removeObjectAtIndex:change.index];
        } else {
            double delay = _translation ? 0 : .032 * MIN(added, 2);
            [_starts insertObject:@(now + delay) atIndex:change.index];
            added++;
        }
    }
    _words = words;
    // Rebuild from the fitted, unanimated label, never from a previous fade.
    NSMutableAttributedString *plain = _field.attributedStringValue.mutableCopy;
    [plain addAttribute:NSForegroundColorAttributeName value:_ink range:NSMakeRange(0,plain.length)];
    _base = plain;
    [self paintAt:now];
    if (_base && !_timer) {
        __weak CaptionStream *weakSelf = self;
        _timer = [NSTimer timerWithTimeInterval:1.0/60 repeats:YES block:^(NSTimer *timer) {
            [weakSelf paintAt:CACurrentMediaTime()];
        }];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)dealloc { [_timer invalidate]; }
@end
