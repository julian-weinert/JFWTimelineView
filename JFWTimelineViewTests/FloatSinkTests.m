//
//  FloatSinkTests.m
//  JFWTimelineViewTests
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
    NSView *strip = [self superOfTrack:3];
    NSView *scrolling = [self superOfTrack:1];
    NSPoint s0 = [strip convertPoint:NSZeroPoint toView:nil], d0 = [scrolling convertPoint:NSZeroPoint toView:nil];
    [clip scrollToPoint:NSMakePoint(100, 80)];
    [_timeline.scrollView reflectScrolledClipView:clip];
    NSPoint s1 = [strip convertPoint:NSZeroPoint toView:nil], d1 = [scrolling convertPoint:NSZeroPoint toView:nil];
    CHECK(s1.x == d1.x && s0.x - s1.x == 100, "the strip follows horizontal scroll with the document (%.1f vs %.1f)", s1.x, d1.x);
    CHECK(s1.y == s0.y, "but not vertical scroll (%.1f vs %.1f)", s0.y, s1.y);
    CHECK(d1.y != d0.y, "while the scrolling band moves (%.1f vs %.1f)", d0.y, d1.y);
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

/// The scrolling header (and its item) must line up at every scroll offset, the pinned ones never move.
- (void)testHeadersStayAlignedWhileScrollingVertically {
    [self setUpTracks:12 floats:@[ @3 ] sinks:@[ @0 ]];   // 10 scrolling tracks of 50 = 500 in a 260 - 100 viewport
    NSScrollView *hs = [_timeline valueForKey:@"headerScroll"];
    NSClipView *clip = _timeline.scrollView.contentView;
    NSView *top = nil;
    for (double y = -50; y <= 500 - 160; y += 170) {   // at rest, middle, and the maximum offset
        [clip scrollToPoint:NSMakePoint(0, y)];
        [_timeline.scrollView reflectScrolledClipView:clip];
        NSMutableDictionary<NSNumber *, NSView *> *byTrack = [NSMutableDictionary dictionary];
        for (NSView *v in [[_timeline valueForKey:@"visibleHeaders"] allValues]) byTrack[@([(JFWTimelineTrackHeaderView *)v track])] = v;
        for (NSNumber *k in byTrack) {
            NSView *h = byTrack[k], *item = [_timeline viewForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:k.integerValue]];
            if (!item) continue;
            double hy = [h convertPoint:NSZeroPoint toView:_timeline].y, iy = [item convertPoint:NSZeroPoint toView:_timeline].y - 2;
            CHECK(fabs(hy - iy) < 0.5, "offset %.0f: header of track %@ at %.1f, its item at %.1f", y, k, hy, iy);
        }
        NSView *t = byTrack[@3];
        if (top) CHECK([t convertPoint:NSZeroPoint toView:_timeline].y == [top convertPoint:NSZeroPoint toView:_timeline].y, "pinned header does not move");
        top = t;
        (void)hs;
    }
}

- (void)testPinnedHeightsLargerThanTheViewportLeaveNoNegativeFrames {
    [self setUpTracks:12 floats:@[ @1, @2, @3 ] sinks:@[ @8, @9, @10, @11 ]];   // 350 of pinned rows in a 260 pt viewport
    NSView *doc = _timeline.scrollView.documentView;
    CHECK(doc.frame.size.height >= 0 && doc.frame.size.width > 0, "document frame sane: %@", NSStringFromRect(doc.frame));
    NSView *bottom = [self superOfTrack:8];
    CHECK(bottom.frame.origin.y >= 0, "the sinking strip does not start above the scrolling area: %@", NSStringFromRect(bottom.frame));
    NSScrollView *hs = [_timeline valueForKey:@"headerScroll"];
    CHECK(hs.frame.size.height >= 0, "header scroll view height %.0f", hs.frame.size.height);
}

/// Rendering: the pinned strips and the document must all paint their items (a strip's backing layer once
/// painted over everything else).
- (void)testEveryBandPaintsItsItems {
    [self setUpTracks:8 floats:@[ @0 ] sinks:@[ @7 ]];
    NSBitmapImageRep *rep = [_timeline bitmapImageRepForCachingDisplayInRect:_timeline.bounds];
    [_timeline cacheDisplayInRect:_timeline.bounds toBitmapImageRep:rep];
    const double scale = rep.pixelsWide / _timeline.bounds.size.width;
    NSColor *(^pixel)(NSView *) = ^NSColor *(NSView *v) {   // a point inside the item's body
        NSRect r = [v convertRect:v.bounds toView:self->_timeline];
        return [rep colorAtX:(NSInteger)((NSMidX(r)) * scale) y:(NSInteger)((NSMaxY(r) - 10) * scale)];
    };
    for (NSNumber *t in @[ @0, @1, @7 ]) {
        NSView *item = [_timeline viewForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:t.integerValue]];
        NSColor *c = [pixel(item) colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        CHECK(c.blueComponent > 0.25 && c.blueComponent > c.redComponent, "item of track %@ is painted (blue-ish body), got %@", t, c);
    }
}

/// The end marker's dimming (when there is one) must reach past the right edge of the pinned strips too.
- (void)testPinnedStripsAreWiderThanTheDocumentForTheOverscroll {
    [self setUpTracks:4 floats:@[ @0 ] sinks:@[ @3 ]];
    NSView *doc = _timeline.scrollView.documentView, *top = [self superOfTrack:0], *bottom = [self superOfTrack:3];
    CHECK(top.frame.size.width >= doc.frame.size.width + 500 && bottom.frame.size.width >= doc.frame.size.width + 500,
          "strips %.0f / %.0f wide vs the document's %.0f", top.frame.size.width, bottom.frame.size.width, doc.frame.size.width);
}
@end
