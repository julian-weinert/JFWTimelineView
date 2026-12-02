//
//  TrackChangeTests.m
//  JFWTimelineViewTests
//
//  Which items may change track while dragging: the item views' default (regions yes, markers no) and
//  the data source's canMoveItemAtIndexPath:toTrack: override, asked per proposed target track.
//

#import "JFWTestSupport.h"

typedef NS_ENUM(int, TrackChangeMode) { ModeDefault, ModeMarkersOnlyToTrack2, ModeRegionsNotToTrack2 };

@interface TrackChangeDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSMutableArray<NSMutableArray<NSValue *> *> *tracks;
@property TrackChangeMode mode;
@property NSMutableArray<NSString *> *asked;
@end

@implementation TrackChangeDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return _tracks.count; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return _tracks[k].count; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWRangeFromValue(_tracks[p.track][p.item]); }
- (BOOL)timelineView:(JFWTimelineView *)tv canResizeItemAtIndexPath:(NSIndexPath *)p { return YES; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)r forItemAtIndexPath:(NSIndexPath *)p {
    _tracks[p.track][p.item] = JFWRangeValue(r.start, r.duration);
    return p;
}
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv moveItemAtIndexPath:(NSIndexPath *)p toTrack:(NSInteger)k timeRange:(JFWTimeRange)r {
    [_tracks[p.track] removeObjectAtIndex:p.item];
    [_tracks[k] addObject:JFWRangeValue(r.start, r.duration)];
    return [NSIndexPath indexPathForItem:_tracks[k].count - 1 inTrack:k];
}
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p {
    return [tv makeViewWithIdentifier:JFWRangeFromValue(_tracks[p.track][p.item]).duration == 0 ? @"m" : @"r"];
}
- (BOOL)respondsToSelector:(SEL)s {
    if (s == @selector(timelineView:canMoveItemAtIndexPath:toTrack:)) return _mode != ModeDefault;
    return [super respondsToSelector:s];
}
- (BOOL)timelineView:(JFWTimelineView *)tv canMoveItemAtIndexPath:(NSIndexPath *)p toTrack:(NSInteger)track {
    [_asked addObject:[NSString stringWithFormat:@"%ld.%ld->%ld", (long)p.track, (long)p.item, (long)track]];
    BOOL marker = JFWRangeFromValue(_tracks[p.track][p.item]).duration == 0;
    if (_mode == ModeMarkersOnlyToTrack2) return marker ? track == 2 : YES;
    return marker ? YES : track != 2;
}
@end

@interface TrackChangeTests : JFWTestCase
@end

@implementation TrackChangeTests {
    TrackChangeDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
    NSView *_content;
}

/// Track 0: a marker at 10 s; track 1: a region 10...14 s; track 2: empty. 80 pt tracks, 20 pt/s.
- (void)setUpWithMode:(TrackChangeMode)mode {
    _ds = [TrackChangeDataSource new];
    _ds.mode = mode;
    _ds.asked = [NSMutableArray array];
    _ds.tracks = [@[ [@[ JFWRangeValue(10, 0) ] mutableCopy], [@[ JFWRangeValue(10, 4) ] mutableCopy], [NSMutableArray array] ] mutableCopy];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 700, 400) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 700, 400)];
    _timeline.snapsToGrid = NO;
    _timeline.defaultTrackHeight = 80;
    _timeline.pixelsPerSecond = 20;
    [_timeline registerClass:[JFWTimelineMarkerView class] forIdentifier:@"m"];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
    _content = _timeline.scrollView.documentView;
}

- (NSString *)counts {
    return [NSString stringWithFormat:@"%lu/%lu/%lu", (unsigned long)_ds.tracks[0].count, (unsigned long)_ds.tracks[1].count, (unsigned long)_ds.tracks[2].count];
}

- (void)dragFrom:(NSPoint)from to:(NSPoint)to { JFWDrag(_content, _window, from, to, 0); }

- (void)testByDefaultMarkersStayAndRegionsMove {
    [self setUpWithMode:ModeDefault];
    [self dragFrom:NSMakePoint(200, 40) to:NSMakePoint(200, 200)];   // the marker, two tracks down
    CHECK(_ds.tracks[0].count == 1 && _ds.tracks[2].count == 0, "the marker stays in track 0 (%s)", self.counts.UTF8String);
    [self setUpWithMode:ModeDefault];
    [self dragFrom:NSMakePoint(240, 120) to:NSMakePoint(240, 200)];  // the region, one track down
    CHECK(_ds.tracks[1].count == 0 && _ds.tracks[2].count == 1, "the region moves to track 2 (%s)", self.counts.UTF8String);
}

- (void)testAMarkerMayBeRefusedForOneTrackButAllowedForAnother {
    [self setUpWithMode:ModeMarkersOnlyToTrack2];
    [self dragFrom:NSMakePoint(200, 40) to:NSMakePoint(200, 120)];
    CHECK(_ds.tracks[0].count == 1 && _ds.tracks[1].count == 1, "marker to track 1 is refused (%s)", self.counts.UTF8String);
    CHECK([_ds.asked containsObject:@"0.0->1"], "the callback receives the proposed track");
    CHECK(![_ds.asked containsObject:@"0.0->0"], "it is never asked about the item's own track");
    [self setUpWithMode:ModeMarkersOnlyToTrack2];
    [self dragFrom:NSMakePoint(200, 40) to:NSMakePoint(200, 200)];
    CHECK(_ds.tracks[0].count == 0 && _ds.tracks[2].count == 1, "marker to track 2 is allowed (%s)", self.counts.UTF8String);
}

- (void)testARegionMayBeRefusedForATrack {
    [self setUpWithMode:ModeRegionsNotToTrack2];
    [self dragFrom:NSMakePoint(240, 120) to:NSMakePoint(240, 200)];
    CHECK(_ds.tracks[1].count == 1 && _ds.tracks[2].count == 0, "region to track 2 is refused (%s)", self.counts.UTF8String);
}

- (void)testInAMixedSelectionEachItemFollowsItsOwnRule {
    [self setUpWithMode:ModeMarkersOnlyToTrack2];
    _timeline.selectedItemIndexPaths = [NSSet setWithObjects:[NSIndexPath indexPathForItem:0 inTrack:0], [NSIndexPath indexPathForItem:0 inTrack:1], nil];
    [self dragFrom:NSMakePoint(240, 120) to:NSMakePoint(240, 200)];   // everything one track down
    CHECK(_ds.tracks[0].count == 1 && _ds.tracks[1].count == 0 && _ds.tracks[2].count == 1, "region moves, marker (refused for track 1) stays (%s)", self.counts.UTF8String);
}

- (void)testTheDataSourceIsNotAskedRepeatedly {
    [self setUpWithMode:ModeMarkersOnlyToTrack2];
    [self dragFrom:NSMakePoint(200, 40) to:NSMakePoint(200, 200)];
    CHECK(_ds.asked.count <= 6, "few questions per drag, got %lu", (unsigned long)_ds.asked.count);
}

@end
