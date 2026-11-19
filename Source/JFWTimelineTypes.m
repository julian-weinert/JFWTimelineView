//
//  JFWTimelineTypes.m
//  JFWTimeLineView
//

#import "JFWTimelineTypes.h"

@implementation NSIndexPath (JFWTimeline)

+ (NSIndexPath *)jfw_indexPathForItem:(NSInteger)item inTrack:(NSInteger)track {
    return [NSIndexPath indexPathForItem:item inSection:track];
}

- (NSInteger)jfw_track  { return self.section; }
- (NSInteger)jfw_item { return self.item; }

@end

JFWGridSpec JFWGridSpecForPixelsPerSecond(double pps) {
    static const struct { JFWTime major; NSInteger div; } steps[] = {
        {0.01, 5}, {0.02, 4}, {0.05, 5}, {0.1, 5}, {0.2, 4}, {0.5, 5},
        {1, 4}, {2, 4}, {5, 5}, {10, 5}, {15, 3}, {30, 6},
        {60, 6}, {120, 4}, {300, 5}, {600, 5}, {1800, 6}, {3600, 6},
    };
    const size_t count = sizeof(steps) / sizeof(steps[0]);
    const double minMajorPixels = 90.0;
    for (size_t i = 0; i < count; i++) {
        if (steps[i].major * pps >= minMajorPixels) {
            JFWGridSpec s = { steps[i].major, steps[i].div };
            return s;
        }
    }
    JFWGridSpec s = { steps[count - 1].major, steps[count - 1].div };
    return s;
}

NSString *JFWDefaultTimeLabel(JFWTime time, JFWTime majorStep) {
    double a = time < 0 ? 0 : time;
    long total = (long)floor(a + 1e-9);
    long hours = total / 3600;
    long mins = (total % 3600) / 60;
    long secs = total % 60;

    NSString *base = hours > 0
        ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", hours, mins, secs]
        : [NSString stringWithFormat:@"%ld:%02ld", mins, secs];

    if (majorStep < 1.0) {
        int decimals = majorStep < 0.1 ? 2 : 1;
        double scale = decimals == 2 ? 100.0 : 10.0;
        double frac = a - (double)total;
        if (frac < 0) frac = 0;
        long f = (long)llround(frac * scale);
        if (f >= (long)scale) f = (long)scale - 1;
        return [base stringByAppendingFormat:@".%0*ld", decimals, f];
    }
    return base;
}
