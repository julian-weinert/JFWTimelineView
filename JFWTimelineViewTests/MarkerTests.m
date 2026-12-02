//
//  MarkerTests.m
//  JFWTimelineViewTests
//
//  Items with zero duration are markers: a minimum-width frame centred on their time, culled with a margin,
//  movable but not resizable. Regions in the same timeline resize normally.
//

#import "JFWTestSupport.h"

@interface MarkerDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSMutableArray<NSMutableArray<NSValue *> *> *tracks;
@property NSIndexPath *immovable;   // canMoveItemAtIndexPath: says NO for this item
@property int resizeMode;   // 0: resizing allowed, 1: canResizeItemAtIndexPath: says NO, 2: not implemented
@end

@implementation MarkerDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return _tracks.count; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return _tracks[k].count; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWRangeFromValue(_tracks[p.track][p.item]); }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)k { return k == 0 ? 24 : 76; }
- (BOOL)timelineView:(JFWTimelineView *)tv canResizeItemAtIndexPath:(NSIndexPath *)p { return _resizeMode == 0; }
- (BOOL)timelineView:(JFWTimelineView *)tv canMoveItemAtIndexPath:(NSIndexPath *)p { return ![p isEqual:_immovable]; }
- (BOOL)respondsToSelector:(SEL)s { return s == @selector(timelineView:canResizeItemAtIndexPath:) && _resizeMode == 2 ? NO : [super respondsToSelector:s]; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)r forItemAtIndexPath:(NSIndexPath *)p {
    _tracks[p.track][p.item] = JFWRangeValue(r.start, r.duration);
    return p;
}
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p {
    return [tv makeViewWithIdentifier:JFWRangeFromValue(_tracks[p.track][p.item]).duration == 0 ? @"m" : @"r"];
}
@end

@interface MarkerTests : JFWTestCase
@end

@implementation MarkerTests {
    MarkerDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
    NSView *_content;
    NSIndexPath *_markerAtZero;   // marker at 0.05 s, track 0
    NSIndexPath *_markerFar;      // marker at 10 s, track 0
    NSIndexPath *_region;         // region 10...14 s, track 1
}

/// Track 0 (24 pt) holds two markers, track 1 two regions; 100 pt/s in a 600 pt wide view.
- (void)setUp {
    [super setUp];
    _ds = [MarkerDataSource new];
    _ds.tracks = [@[ [@[ JFWRangeValue(0.05, 0), JFWRangeValue(10, 0) ] mutableCopy],
                     [@[ JFWRangeValue(10, 4), JFWRangeValue(20, 5) ] mutableCopy] ] mutableCopy];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 300) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
    _timeline.snapsToGrid = NO;
    _timeline.pixelsPerSecond = 100;
    [_timeline registerClass:[JFWTimelineMarkerView class] forIdentifier:@"m"];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline layoutSubtreeIfNeeded];
    [_timeline reloadData];
    _content = _timeline.scrollView.documentView;
    _markerAtZero = [NSIndexPath indexPathForItem:0 inTrack:0];
    _markerFar = [NSIndexPath indexPathForItem:1 inTrack:0];
    _region = [NSIndexPath indexPathForItem:0 inTrack:1];
}

- (void)testOnlyItemsNearTheViewportHaveViews {
    CHECK([_timeline viewForItemAtIndexPath:_markerAtZero] != nil, "a marker near time 0 is visible");
    CHECK([_timeline viewForItemAtIndexPath:_markerFar] == nil, "a marker at 10 s is culled (the view shows 0...6 s)");
}

- (void)testMarkerFrameIsMinimumWidthCentredOnItsTime {
    NSRect f = [_timeline frameOfItemAtIndexPath:_markerAtZero];
    CHECK(fabs(NSMidX(f) - 5) < 0.5 && fabs(f.size.width - 14) < 0.5, "centred on x=5, 14 pt wide: %s", NSStringFromRect(f).UTF8String);
    NSView *view = [_timeline viewForItemAtIndexPath:_markerAtZero];
    CHECK(fabs(view.frame.size.width - 14) < 0.5 && fabs(NSMidX(view.frame) - 5) < 0.5, "the view has that frame: %s", NSStringFromRect(view.frame).UTF8String);
}

- (void)testAMarkerReachingIntoTheViewportIsCreated {
    _ds.tracks[0][1] = JFWRangeValue(6.03, 0);   // x = 603: its frame starts at 596, inside the 600 pt viewport
    [_timeline reloadData];
    CHECK([_timeline viewForItemAtIndexPath:_markerFar] != nil, "a marker reaching into the viewport by its width must exist");
    _ds.tracks[0][1] = JFWRangeValue(6.5, 0);
    [_timeline reloadData];
    CHECK([_timeline viewForItemAtIndexPath:_markerFar] == nil, "a marker beyond the cull margin is not created");
}

- (void)testMarkersAreNotResizable {
    JFWTimelineItemView *view = [_timeline viewForItemAtIndexPath:_markerAtZero];
    CHECK(!view.isResizable && [view isKindOfClass:[JFWTimelineMarkerView class]], "a marker view is not resizable");
}

- (void)testHitTestingUsesTheFrame {
    NSPoint inside = [_timeline convertPoint:[_content convertPoint:NSMakePoint(5 + 6, 12) toView:nil] fromView:nil];
    NSPoint outside = [_timeline convertPoint:[_content convertPoint:NSMakePoint(5 + 10, 12) toView:nil] fromView:nil];
    CHECK([_timeline indexPathOfItemAtPoint:inside] != nil, "6 pt from the marker's time is within its 14 pt frame");
    CHECK([_timeline indexPathOfItemAtPoint:outside] == nil, "10 pt away is outside it");
}

- (void)testDraggingAMarkerEdgeMovesItAndKeepsZeroDuration {
    JFWDrag(_content, _window, NSMakePoint(0, 12), NSMakePoint(50, 12), 0);   // grabbed at its left edge
    JFWTimeRange m = JFWRangeFromValue(_ds.tracks[0][0]);
    CHECK(m.duration == 0, "the duration stays 0");
    CHECK(fabs(m.start - 0.55) < 0.02, "moved by 0.5 s, got %.3f", m.start);
}

- (void)testDraggingARegionsRightEdgeResizesIt {
    [_timeline scrollTimeToVisible:10];
    [_timeline reloadData];
    NSRect rf = [_timeline frameOfItemAtIndexPath:_region];
    CHECK([_timeline viewForItemAtIndexPath:_region] != nil, "the region is visible after scrolling");
    JFWDrag(_content, _window, NSMakePoint(NSMaxX(rf) - 2, NSMidY(rf)), NSMakePoint(NSMaxX(rf) - 2 + 100, NSMidY(rf)), 0);
    JFWTimeRange r = JFWRangeFromValue(_ds.tracks[1][0]);
    CHECK(fabs(r.start - 10) < 0.01 && fabs(r.duration - 5) < 0.02, "resized to 5 s, got %.3f + %.3f", r.start, r.duration);
}

/// Without the data source's yes the edge is just part of the region: dragging it moves the region.
- (void)testWithoutPermissionTheRightEdgeMovesTheRegionInstead {
    for (NSNumber *mode in @[ @1, @2 ]) {
        _ds.resizeMode = mode.intValue;
        _ds.tracks[1][0] = JFWRangeValue(10, 4);
        [_timeline scrollTimeToVisible:10];
        [_timeline reloadData];
        NSRect rf = [_timeline frameOfItemAtIndexPath:_region];
        JFWDrag(_content, _window, NSMakePoint(NSMaxX(rf) - 2, NSMidY(rf)), NSMakePoint(NSMaxX(rf) - 2 + 100, NSMidY(rf)), 0);
        JFWTimeRange r = JFWRangeFromValue(_ds.tracks[1][0]);
        CHECK(fabs(r.start - 11) < 0.02 && fabs(r.duration - 4) < 0.001, "mode %@: moved by 1 s, still 4 s long, got %.3f + %.3f", mode, r.start, r.duration);
    }
}

/// Moving in time is per item: an item the data source forbids moving cannot be dragged, the others can.
- (void)testAnItemTheDataSourceForbidsMovingStaysPut {
    _timeline.pixelsPerSecond = 20;                          // regions at x 200...280 and 400...500
    NSIndexPath *second = [NSIndexPath indexPathForItem:1 inTrack:1];
    _ds.immovable = _region;
    [_timeline reloadData];
    NSRect f0 = [_timeline frameOfItemAtIndexPath:_region], f1 = [_timeline frameOfItemAtIndexPath:second];
    JFWDrag(_content, _window, NSMakePoint(NSMidX(f0), NSMidY(f0)), NSMakePoint(NSMidX(f0) + 40, NSMidY(f0)), 0);
    CHECK(JFWTimeRangeEqual(JFWRangeFromValue(_ds.tracks[1][0]), JFWTimeRangeMake(10, 4)), "the forbidden region did not move");
    JFWDrag(_content, _window, NSMakePoint(NSMidX(f1), NSMidY(f1)), NSMakePoint(NSMidX(f1) + 40, NSMidY(f1)), 0);
    CHECK(fabs(JFWRangeFromValue(_ds.tracks[1][1]).start - 22) < 0.02, "the other one moved by 2 s, got %.3f", JFWRangeFromValue(_ds.tracks[1][1]).start);
}

- (void)testSelectedItemsThatMayNotMoveStayWhileTheOthersMove {
    _timeline.pixelsPerSecond = 20;
    NSIndexPath *second = [NSIndexPath indexPathForItem:1 inTrack:1];
    _ds.immovable = _region;
    [_timeline reloadData];
    _timeline.selectedItemIndexPaths = [NSSet setWithObjects:_region, second, nil];
    NSRect f1 = [_timeline frameOfItemAtIndexPath:second];
    JFWDrag(_content, _window, NSMakePoint(NSMidX(f1), NSMidY(f1)), NSMakePoint(NSMidX(f1) + 40, NSMidY(f1)), 0);
    CHECK(JFWTimeRangeEqual(JFWRangeFromValue(_ds.tracks[1][0]), JFWTimeRangeMake(10, 4)), "the forbidden region stays");
    CHECK(fabs(JFWRangeFromValue(_ds.tracks[1][1]).start - 22) < 0.02, "the other region moved");
}

@end
