#import "Speakers.h"

// Two minutes of 20 ms steps at 16 kHz. Older words are already committed.
enum { Step = 320, Steps = 6000 };

@implementation SpeakerTrack {
    float _system[Steps], _mic[Steps];
    NSUInteger _count;
}
- (void)addSystem:(const float *)system count:(NSUInteger)systemCount
              mic:(const float *)mic count:(NSUInteger)micCount total:(NSUInteger)total {
    for (NSUInteger i = 0; i < total; i++, _count++) {
        NSUInteger slot = (_count/Step) % Steps;
        if (_count % Step == 0) _system[slot] = _mic[slot] = 0;
        if (i < systemCount) _system[slot] += system[i]*system[i];
        if (i < micCount) _mic[slot] += mic[i]*mic[i];
    }
}
- (Speaker)from:(NSUInteger)start to:(NSUInteger)end {
    end = MIN(end,_count);
    if (end <= start || _count - start > (Steps-1)*Step) return UnknownSpeaker;
    double system = 0, mic = 0;
    NSUInteger first = start/Step, last = (end-1)/Step;
    for (NSUInteger i = first; i <= last; i++) {
        system += _system[i % Steps];
        mic += _mic[i % Steps];
    }
    double samples = (last-first+1)*Step;
    system = sqrt(system/samples);
    mic = sqrt(mic/samples);
    // Without headphones the microphone hears the other side too, so their
    // sound wins. Line noise far below your own voice doesn't count as them.
    if (system > .003 && system*4 > mic) return OtherSpeaker;
    return mic > .0005 ? OwnSpeaker : UnknownSpeaker;
}
@end
