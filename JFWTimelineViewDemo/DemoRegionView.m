//
//  DemoRegionView.m
//  JFWTimelineViewDemo
//

#import "DemoRegionView.h"

static inline double DemoHash(NSUInteger seed, NSInteger i) {
    uint64_t x = (uint64_t)seed * 0x9E3779B97F4A7C15ULL + (uint64_t)i * 0xBF58476D1CE4E5B9ULL;
    x ^= x >> 30; x *= 0xBF58476D1CE4E5B9ULL;
    x ^= x >> 27; x *= 0x94D049BB133111EBULL;
    x ^= x >> 31;
    return (double)(x >> 11) / (double)(1ULL << 53);   // [0,1)
}

@implementation DemoRegionView

- (void)setSeed:(NSUInteger)seed {
    if (_seed == seed) return;
    _seed = seed;
    self.needsDisplay = YES;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _seed = 0;
}

- (void)drawContentInRect:(NSRect)content dirtyRect:(NSRect)dirty {
    if (content.size.height < 6 || dirty.size.width <= 0) return;

    const CGFloat barWidth = 2;
    CGFloat midY = NSMidY(content);
    CGFloat maxHalf = content.size.height * 0.5 - 3;

    NSColor *wave = self.selected ? [NSColor colorWithWhite:0 alpha:0.55] : [NSColor colorWithWhite:1 alpha:0.78];
    [wave setFill];

    NSInteger i0 = (NSInteger)floor(NSMinX(dirty) / barWidth);
    NSInteger i1 = (NSInteger)ceil(NSMaxX(dirty) / barWidth);
    for (NSInteger i = i0; i <= i1; i++) {
        // Slow envelope * fast noise, so it reads like audio.
        double env = 0.35 + 0.65 * fabs(sin((double)i * 0.045 + (double)_seed));
        double amp = env * (0.25 + 0.75 * DemoHash(_seed, i));
        CGFloat half = MAX(0.5, amp * maxHalf);
        NSRectFill(NSMakeRect(i * barWidth, midY - half, barWidth - 0.5, half * 2));
    }
}

@end
