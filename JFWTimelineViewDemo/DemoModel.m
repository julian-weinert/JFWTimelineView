//
//  DemoModel.m
//  JFWTimelineViewDemo
//

#import "DemoModel.h"

@implementation DemoRegion
@end

@implementation DemoTrack

- (instancetype)init {
    self = [super init];
    if (self) _regions = [NSMutableArray array];
    return self;
}

- (NSInteger)insertRegion:(DemoRegion *)region {
    NSInteger i = 0;
    while (i < (NSInteger)_regions.count && _regions[i].range.start <= region.range.start) i++;
    [_regions insertObject:region atIndex:i];
    return i;
}

@end

@implementation DemoModel

- (instancetype)init {
    self = [super init];
    if (self) _tracks = [NSMutableArray array];
    return self;
}

- (JFWTime)duration {
    JFWTime d = 0;
    for (DemoTrack *t in _tracks) {
        for (DemoRegion *r in t.regions) d = MAX(d, JFWTimeRangeEnd(r.range));
    }
    return d;
}

+ (instancetype)sampleModel {
    struct { const char *name; double h, s, b; } spec[] = {
        {"Track 1", 0.02, 0.62, 0.95},
        {"Track 2", 0.60, 0.55, 0.92},
        {"Track 3", 0.10, 0.65, 0.95},
    };
    DemoModel *m = [[DemoModel alloc] init];
    m.songDuration = 40;
    srand48(7);
    NSUInteger seed = 1;

    DemoTrack *markers = [[DemoTrack alloc] init];
    markers.name = @"Markers";
    markers.isMarkerLane = YES;
    markers.height = 24;
    markers.color = [NSColor colorWithCalibratedRed:1.0 green:0.80 blue:0.25 alpha:1];
    const double markerTimes[] = { 2.5, 9, 17.25, 26 };
    for (size_t i = 0; i < sizeof(markerTimes) / sizeof(markerTimes[0]); i++) {
        DemoRegion *r = [[DemoRegion alloc] init];
        r.range = JFWTimeRangeMake(markerTimes[i], 0);
        r.name = [NSString stringWithFormat:@"Marker %zu", i + 1];
        [markers.regions addObject:r];
    }
    [m.tracks addObject:markers];

    for (size_t i = 0; i < sizeof(spec) / sizeof(spec[0]); i++) {
        DemoTrack *t = [[DemoTrack alloc] init];
        t.name = @(spec[i].name);
        t.height = 76;
        t.color = [NSColor colorWithCalibratedHue:spec[i].h saturation:spec[i].s brightness:spec[i].b alpha:1];
        JFWTime cursor = drand48() * 4;
        int n = 2 + (int)(drand48() * 2);   // two or three mock regions per track
        for (int k = 0; k < n; k++) {
            DemoRegion *r = [[DemoRegion alloc] init];
            JFWTime dur = 2 + drand48() * 10;
            r.range = JFWTimeRangeMake(round(cursor * 4) / 4, round(dur * 4) / 4);
            r.name = [NSString stringWithFormat:@"Region %lu", (unsigned long)seed];
            r.seed = seed++;
            [t.regions addObject:r];
            cursor = JFWTimeRangeEnd(r.range) + drand48() * 6;
        }
        [m.tracks addObject:t];
    }

    DemoTrack *master = [[DemoTrack alloc] init];   // a sinking track: always visible at the bottom
    master.name = @"Master";
    master.sinks = YES;
    master.height = 40;
    master.color = [NSColor colorWithCalibratedWhite:0.7 alpha:1];
    DemoRegion *intro = [[DemoRegion alloc] init];
    intro.range = JFWTimeRangeMake(0, 12);
    intro.name = @"Master";
    intro.seed = seed++;
    [master.regions addObject:intro];
    [m.tracks addObject:master];
    if (m.tracks.count > 3 && m.tracks[3].regions.count > 0) m.tracks[3].regions[0].locked = YES;   // one locked region, to show the look
    return m;
}

@end
