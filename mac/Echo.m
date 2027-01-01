#import "Echo.h"
#import <Accelerate/Accelerate.h>

// 20 ms steps, kept for two minutes.
enum { Step = 320, Steps = 6000, Recent = 1500, Early = 6, Late = 30, Tail = 12, Around = 5, Often = 25 };
static const float Quiet = .0005f, Speaking = .003f;

@implementation EchoTrack {
    float _system[Steps], _mic[Steps], _call[Steps]; // _call fades like a room.
    double _systemSum, _micSum;
    NSUInteger _samples, _steps, _measured, _passed;
    NSMutableData *_waiting;
    BOOL _replaying;
    NSInteger _delay;
    float _gain;
}

- (instancetype)init {
    if ((self = [super init])) _waiting = NSMutableData.data;
    return self;
}

- (NSData *)hear:(const float *)mic over:(const float *)system count:(NSUInteger)n {
    [_waiting appendBytes:mic length:n*sizeof(float)];
    for (NSUInteger i = 0; i < n; i++) {
        _systemSum += system[i]*system[i];
        _micSum += mic[i]*mic[i];
        if (++_samples % Step) continue;
        float level = sqrt(_systemSum/Step), fading = _steps ? _call[(_steps-1) % Steps]*.8f : 0;
        _system[_steps % Steps] = level;
        _call[_steps % Steps] = fmaxf(level,fading);
        _mic[_steps % Steps] = sqrt(_micSum/Step);
        _systemSum = _micSum = 0;
        _steps++;
    }
    if (_steps >= _measured+Often) [self measure];
    return [self passThrough:_steps > Around ? _steps-Around : 0];
}

- (NSData *)rest {
    NSMutableData *rest = [self passThrough:_steps];
    [rest appendData:_waiting];
    _waiting.length = 0;
    return rest;
}

- (NSMutableData *)passThrough:(NSUInteger)end {
    NSMutableData *voice = NSMutableData.data;
    if (end <= _passed) return voice;
    NSRange ready = NSMakeRange(0,(end-_passed)*Step*sizeof(float));
    [voice appendBytes:_waiting.bytes length:ready.length];
    [_waiting replaceBytesInRange:ready withBytes:NULL length:0];
    float *samples = voice.mutableBytes;
    for (; _passed < end; _passed++, samples += Step)
        if ([self replayedFrom:_passed > Around ? _passed-Around : 0 to:_passed+Around])
            memset(samples,0,Step*sizeof(float));
    return voice;
}

// A replay follows the call's loudness at a steady delay. Two people talking
// at once don't, even when both are loud. Your own voice only adds to an echo,
// so judge by the quieter moments and ignore those where you talk over it.
- (void)measure {
    _measured = _steps;
    _replaying = NO;
    NSInteger first = MAX((NSInteger)_steps-Recent,Late), last = (NSInteger)_steps-Early;
    double best = 0, kept = 0;
    for (NSInteger delay = -Early+1; delay < Late; delay++) {
        float said[Recent], heard[Recent], ratio[Recent], sorted[Recent];
        NSUInteger count = 0, loud = 0;
        NSInteger spoke = -1000;
        for (NSInteger k = first; k < last; k++) {
            float s = _system[(k-delay) % Steps];
            if (s > Speaking) spoke = k;
            if (k-spoke > 15) continue;
            said[count] = log(s+Quiet);
            heard[count] = log(_mic[k % Steps]+Quiet);
            ratio[count] = heard[count]-log(_call[(k-delay) % Steps]+Quiet);
            if (s > Speaking) sorted[loud++] = ratio[count];
            count++;
        }
        if (loud < 25) continue;
        vDSP_vsort(sorted,loud,1);
        float limit = sorted[loud/5]+.8f, level = 0;
        NSUInteger quiet = 0;
        while (quiet < loud && sorted[quiet] < limit) level += sorted[quiet++];
        double n = 0, x = 0, y = 0, xx = 0, yy = 0, xy = 0;
        for (NSUInteger i = 0; i < count; i++) {
            if (ratio[i] >= limit) continue;
            double a = said[i], b = heard[i];
            n++; x += a; y += b; xx += a*a; yy += b*b; xy += a*b;
        }
        double spread = (n*xx-x*x)*(n*yy-y*y);
        double match = n >= 70 && spread > 0 ? (n*xy-x*y)/sqrt(spread) : 0;
        if (match <= best) continue;
        best = match;
        kept = n;
        _delay = delay;
        _gain = exp(level/quiet);
    }
    // A few seconds of two voices can rise and fall together by chance. Until
    // there is more to go on, a repeated line is better than a lost one.
    _replaying = best > (kept < 150 ? .94 : kept < 250 ? .85 : .68);
}

// How loud the microphone is over these steps, and how loud the call alone
// would make it in this room.
- (void)from:(NSUInteger)first to:(NSUInteger)last mic:(float *)mic call:(float *)call {
    double heard = 0, expected = 0;
    NSUInteger n = 0;
    for (NSUInteger k = first; k <= last && k < _steps; k++) {
        NSInteger said = (NSInteger)k-_delay;
        if (_steps-k > Steps-Late || said < 0 || said >= (NSInteger)_steps) continue;
        float level = _gain*_call[said % Steps];
        heard += _mic[k % Steps]*_mic[k % Steps];
        expected += level*level;
        n++;
    }
    *mic = heard/MAX(n,1);
    *call = expected/MAX(n,1);
}

- (BOOL)replayedFrom:(NSUInteger)first to:(NSUInteger)last {
    float mic, call;
    [self from:first to:last mic:&mic call:&call];
    return _replaying && mic < call*3;
}

- (BOOL)echoFrom:(NSUInteger)start to:(NSUInteger)end {
    if (_measured != _steps) [self measure];
    if (!_replaying || end <= start) return NO;
    NSUInteger first = start/Step, last = (end-1)/Step;
    float mic, call, micBefore, before, micAfter, after;
    [self from:first to:last mic:&mic call:&call];
    if (mic < call*3) return YES;
    // A scrap between two stretches of echo belongs to them, unless it is
    // louder than either.
    [self from:first > Around*4 ? first-Around*4 : 0 to:first mic:&micBefore call:&before];
    [self from:last to:last+Around*4 mic:&micAfter call:&after];
    return micBefore < before*3 && micAfter < after*3 && mic < MAX(before,after)*3;
}
@end
