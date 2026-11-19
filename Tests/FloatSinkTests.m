//
//  FloatSinkTests.m
//  JFWTimeLineViewTests
//
//  Floating tracks stick to the top and sinking tracks to the bottom; they shrink the scrollable area.
//

#import "JFWTestSupport.h"

@interface FloatDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property (copy) NSSet<NSNumber *> *floats, *sinks;
@property NSInteger tracks;
@property NSInteger movedTo;
@property BOOL canMove;
@end

@implementation FloatDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return _tracks; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 1; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(1, 3); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return 50; }
- (JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)tv viewForHeaderOfTrack:(NSInteger)t { return [tv makeViewWithIdentifier:@"h"]; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv moveItemAtIndexPath:(NSIndexPath *)p toTrack:(NSInteger)t timeRange:(JFWTimeRange)r { _movedTo = t; return p; }
- (BOOL)timelineView:(JFWTimelineView *)tv canMoveItemAtIndexPath:(NSIndexPath *)p toTrack:(NSInteger)t { return YES; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackFloats:(NSInteger)t { return [_floats containsObject:@(t)]; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackSinks:(NSInteger)t { return [_sinks containsObject:@(t)]; }
@end

@interface FloatSinkTests : JFWTestCase
@end

@implementation FloatSinkTests {
    FloatDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUpTracks:(NSInteger)n floats:(NSArray *)f sinks:(NSArray *)s {
    _ds = [FloatDataSource new];
    _ds.tracks = n;
    _ds.floats = [NSSet setWithArray:f];
    _ds.sinks = [NSSet setWithArray:s];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 420)];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    [_timeline registerClass:[JFWTimelineTrackHeaderView class] forIdentifier:@"h"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (NSView *)superOfTrack:(NSInteger)t { return [_timeline viewForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:t]].superview; }

- (void)testPinnedStripsAndInsets {
    [self setUpTracks:10 floats:@[ @3 ] sinks:@[ @0, @7 ]];   // track 3 floats; tracks 0 and 7 sink
    NSScrollView *sv = _timeline.scrollView;
    NSEdgeInsets in = sv.contentInsets;
    CHECK(in.top == 50 && in.bottom == 100, "insets top 50 / bottom 100, got %.0f / %.0f", in.top, in.bottom);
    NSView *doc = sv.documentView;
    CHECK(doc.frame.size.height == 7 * 50, "document holds the 7 scrolling tracks, got %.0f", doc.frame.size.height);
    NSView *top = [self superOfTrack:3], *bottom = [self superOfTrack:0];
    CHECK(top != doc && bottom != doc && top != bottom, "pinned tracks live in their own strips");
    CHECK([self superOfTrack:7] == bottom && [self superOfTrack:1] == doc, "strips by band");
    CHECK(top.frame.size.height == 50 && top.frame.origin.y == -50, "top strip above the document, got %@", NSStringFromRect(top.frame));
    CHECK(bottom.frame.size.height == 100, "bottom strip is two tracks high");
    // Display order inside the sinking strip: data-source order (track 0 above track 7).
    NSRect f0 = [_timeline frameOfItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:0]];
    NSRect f7 = [_timeline frameOfItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:7]];
    CHECK(f0.origin.y < f7.origin.y, "sinking tracks keep data-source order, got %.0f / %.0f", f0.origin.y, f7.origin.y);
}

- (void)testNoPinnedTracksLeavesInsetsAlone {
    [self setUpTracks:10 floats:@[] sinks:@[]];
    NSEdgeInsets in = _timeline.scrollView.contentInsets;
    CHECK(in.top == 0 && in.bottom == 0, "no insets without pinned tracks");
    CHECK(_timeline.scrollView.documentView.frame.size.height == 500, "all tracks scroll");
}

- (void)testFloatingWinsOverSinking {
    [self setUpTracks:3 floats:@[ @1 ] sinks:@[ @1 ]];
    CHECK(_timeline.scrollView.contentInsets.top == 50 && _timeline.scrollView.contentInsets.bottom == 0, "floats wins");
}

- (void)testPinnedStripsFollowHorizontalScrollOnly {
    [self setUpTracks:10 floats:@[ @3 ] sinks:@[]];
    _timeline.pixelsPerSecond = 400;   // content wider than the viewport
    NSClipView *clip = _timeline.scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(100, 80)];
    [_timeline.scrollView reflectScrolledClipView:clip];
    NSView *top = [self superOfTrack:3];
    NSRect r = [top convertRect:top.bounds toView:_timeline];
    CHECK(fabs(NSMinY(r) - fabs(NSMinY([_timeline convertRect:_timeline.scrollView.frame toView:_timeline]))) < 100, "strip stays put vertically");
    NSPoint a = [top convertPoint:NSMakePoint(0, 0) toView:nil];
    [clip scrollToPoint:NSMakePoint(100, 200)];
    [_timeline.scrollView reflectScrolledClipView:clip];
    NSPoint b = [top convertPoint:NSMakePoint(0, 0) toView:nil];
    CHECK(a.y == b.y, "vertical scroll does not move the strip (%.1f vs %.1f)", a.y, b.y);
}

- (void)testHeadersOfPinnedTracksSitInPinnedStrips {
    [self setUpTracks:10 floats:@[ @3 ] sinks:@[ @0 ]];
    NSScrollView *hs = [_timeline valueForKey:@"headerScroll"];
    NSView *column = hs.superview;
    // Find the header views by their track; each pinned header must be outside the scrolling header document.
    NSMutableDictionary<NSNumber *, NSView *> *byTrack = [NSMutableDictionary dictionary];
    for (NSView *v in [[_timeline valueForKey:@"visibleHeaders"] allValues]) byTrack[@([(JFWTimelineTrackHeaderView *)v track])] = v;
    CHECK(byTrack[@3].superview != hs.documentView && byTrack[@0].superview != hs.documentView, "pinned headers live in strips");
    CHECK(byTrack[@1].superview == hs.documentView, "scrolling headers in the scroll view");
    NSRect top = [byTrack[@3] convertRect:byTrack[@3].bounds toView:column];
    NSRect bottom = [byTrack[@0] convertRect:byTrack[@0].bounds toView:column];
    NSRect scroll = hs.frame;
    CHECK(NSMaxY(top) == NSMinY(scroll), "floating header sits right above the scrolling headers: %@ / %@", NSStringFromRect(top), NSStringFromRect(scroll));
    CHECK(NSMinY(bottom) == NSMaxY(scroll), "sinking header right below them: %@ / %@", NSStringFromRect(bottom), NSStringFromRect(scroll));
    // Scrolling headers line up with the tracks: track 1 is the first scrolling track.
    NSRect h1 = [byTrack[@1] convertRect:byTrack[@1].bounds toView:column];
    NSRect t1 = [[_timeline viewForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:1]] convertRect:NSMakeRect(0, 0, 1, 50) toView:_timeline];
    NSRect h1InTimeline = [column convertRect:h1 toView:_timeline];
    CHECK(fabs(h1InTimeline.origin.y - (t1.origin.y - 2)) < 0.5, "headers align with their tracks: %.1f vs %.1f", h1InTimeline.origin.y, t1.origin.y);
}

- (void)testDraggingStaysInsideItsBand {
    [self setUpTracks:6 floats:@[] sinks:@[ @3, @4, @5 ]];
    _ds.movedTo = -1;
    NSIndexPath *p = [NSIndexPath indexPathForItem:0 inTrack:3];
    NSView *strip = [self superOfTrack:3];
    NSRect f = [_timeline frameOfItemAtIndexPath:p];
    NSPoint from = NSMakePoint(NSMidX(f), NSMidY(f));
    JFWDrag(strip, _window, from, NSMakePoint(from.x, from.y + 50), 0);   // one row down
    CHECK(_ds.movedTo == 4, "moved to the next sinking track, got %ld", (long)_ds.movedTo);
    _ds.movedTo = -1;
    JFWDrag(strip, _window, from, NSMakePoint(from.x, from.y - 300), 0);   // far up: into the scrolling area
    CHECK(_ds.movedTo == -1 || _ds.movedTo == 3, "a pinned track never leaves its strip, got %ld", (long)_ds.movedTo);
}
@end
