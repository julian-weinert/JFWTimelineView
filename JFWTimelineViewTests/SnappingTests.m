//
//  SnappingTests.m
//  JFWTimelineViewTests
//
//  Moving and resizing items snaps to the playhead and to other items' edges, falling back to the grid.
//

#import "JFWTestSupport.h"

@interface SnapDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSMutableArray<NSMutableArray<NSValue *> *> *tracks;
@end

@implementation SnapDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return _tracks.count; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return _tracks[k].count; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWRangeFromValue(_tracks[p.track][p.item]); }
- (BOOL)timelineView:(JFWTimelineView *)tv canResizeItemAtIndexPath:(NSIndexPath *)p { return YES; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)r forItemAtIndexPath:(NSIndexPath *)p {
    _tracks[p.track][p.item] = JFWRangeValue(r.start, r.duration);
    return p;
}
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
@end

@interface SnappingTests : JFWTestCase
@end

@implementation SnappingTests {
    SnapDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
    NSView *_content;
}

/// One track with A = 10...14 s and B = 20.2...23.2 s at 20 pt/s; the playhead sits at 5.1 s.
- (void)setUp {
    [super setUp];
    _ds = [SnapDataSource new];
    _ds.tracks = [@[ [@[ JFWRangeValue(10, 4), JFWRangeValue(20.2, 3) ] mutableCopy] ] mutableCopy];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 700, 300) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 700, 300)];
    _timeline.pixelsPerSecond = 20;
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
    _content = _timeline.scrollView.documentView;
    _timeline.currentTime = 5.1;
}

- (JFWTimeRange)itemA { return JFWRangeFromValue(_ds.tracks[0][0]); }

- (void)dragFromX:(double)from toX:(double)to flags:(NSEventModifierFlags)flags {
    JFWDrag(_content, _window, NSMakePoint(from, 40), NSMakePoint(to, 40), flags);
}

- (void)testMoveSnapsItsStartToThePlayhead {
    // Start 0.3 s (6 px) from the playhead: snaps to 5.1 where the grid alone would say 5.
    [self dragFromX:10 * 20 + 40 toX:4.8 * 20 + 40 flags:0];
    CHECK(fabs(self.itemA.start - 5.1) < 1e-6, "start should snap to the playhead, got %.3f", self.itemA.start);
}

- (void)testOptionDisablesSnapping {
    [self dragFromX:10 * 20 + 40 toX:4.8 * 20 + 40 flags:NSEventModifierFlagOption];
    CHECK(fabs(self.itemA.start - 4.8) < 1e-6, "with Option the move is unsnapped, got %.3f", self.itemA.start);
}

- (void)testMoveSnapsItsEndToANeighboursStart {
    [self dragFromX:12 * 20 toX:(12 + 6.1) * 20 flags:0];   // raw start 16.1, end 20.1: 2 px from B's start (20.2)
    CHECK(fabs(JFWTimeRangeEnd(self.itemA) - 20.2) < 1e-6, "end should snap to B's start, got %.3f", JFWTimeRangeEnd(self.itemA));
}

- (void)testResizeSnapsToANeighbour {
    [self dragFromX:14 * 20 - 2 toX:20.0 * 20 - 2 flags:0];
    CHECK(fabs(JFWTimeRangeEnd(self.itemA) - 20.2) < 1e-6, "the resized end should snap to B's start, got %.3f", JFWTimeRangeEnd(self.itemA));
    CHECK(fabs(self.itemA.start - 10) < 1e-6, "the start stays, got %.3f", self.itemA.start);
}

- (void)testFarFromEverythingTheGridApplies {
    _timeline.currentTime = 40;
    [self dragFromX:12 * 20 toX:(12 - 4.6) * 20 flags:0];   // raw start 5.4, nothing within 8 px
    double s = self.itemA.start;
    CHECK(fabs(s - round(s * 4) / 4) < 1e-6, "grid snap expected, got %.3f", s);
}

@end
