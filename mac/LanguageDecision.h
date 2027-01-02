#import <Foundation/Foundation.h>

// The candidates share a probability distribution. Require a three-to-one lead
// over the rest to switch, and give uncertain turns one more half second.
static inline NSInteger captionLanguage(NSInteger previous, NSInteger guess,
                                         float confidence, BOOL lastChance, BOOL repeated) {
    // A second matching vote can confirm a switch with a smaller lead.
    if (confidence >= .75f || (repeated && confidence >= .60f) || previous == guess) return guess;
    if (!lastChance) return -1;
    return previous < 0 ? guess : previous;
}
