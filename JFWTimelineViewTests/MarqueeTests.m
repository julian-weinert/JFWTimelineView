//
//  MarqueeTests.m
//  JFWTimelineViewTests
//
//  Drag selection: pressing on empty space and dragging draws a rubber band; the items it touches become
//  the selection (Command / Shift flip them instead), across the floating, scrolling and sinking bands.
//

#import "JFWTestSupport.h"

@interface MarqueeDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property BOOL pinned;       // track 0 floats, track 4 sinks
@property int notifications;
@end

@implementation MarqueeDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 5; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return k == 1 ? 2 : 1; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p {
    return p.item == 0 ? JFWTimeRangeMake(1, 3) : JFWTimeRangeMake(20, 2);   // x 60..240 and 1200..1320 at 60 pt/s
}
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return 50; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackFloats:(NSInteger)t { return _pinned && t == 0; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackSinks:(NSInteger)t { return _pinned && t == 4; }
- (void)timelineViewSelectionDidChange:(JFWTimelineView *)tv { _notifications++; }
@end

@interface MarqueeTests : JFWTestCase
@end

@implementation MarqueeTests {
    MarqueeDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUpPinned:(BOOL)pinned {
    _ds = [MarqueeDataSource new];
    _ds.pinned = pinned;
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 420)];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (NSIndexPath *)path:(NSInteger)track :(NSInteger)item { return [NSIndexPath indexPathForItem:item inTrack:track]; }
- (NSView *)document { return _timeline.scrollView.documentView; }

/// Press at `from`, drag to `to`, release (points in the document's coordinates).
- (void)bandFrom:(NSPoint)from to:(NSPoint)to flags:(NSEventModifierFlags)flags {
    JFWDrag([self document], _window, from, to, flags);
}

- (void)testTheRubberBandSelectsTheItemsItTouches {
    [self setUpPinned:NO];
    // From the empty space right of the first items, down-left across tracks 0 and 1 (rows 0..100).
    [self bandFrom:NSMakePoint(400, 20) to:NSMakePoint(200, 70) flags:0];
    NSSet *want = [NSSet setWithObjects:[self path:0 :0], [self path:1 :0], nil];
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:want], "tracks 0 and 1, first items, got %@", _timeline.selectedItemIndexPaths);
    CHECK(_ds.notifications >= 1, "the delegate is told");
}

- (void)testABandThatTouchesNothingClearsTheSelection {
    [self setUpPinned:NO];
    _timeline.selectedItemIndexPaths = [NSSet setWithObject:[self path:2 :0]];
    [self bandFrom:NSMakePoint(500, 20) to:NSMakePoint(400, 40) flags:0];
    CHECK(_timeline.selectedItemIndexPaths.count == 0, "nothing under the band: nothing selected");
}

- (void)testBandsSmallerThanThreePointsAreClicks {
    [self setUpPinned:NO];
    _timeline.selectedItemIndexPaths = [NSSet setWithObject:[self path:2 :0]];
    [self bandFrom:NSMakePoint(100, 20) to:NSMakePoint(101, 21) flags:0];   // starts on an item: this is an item click/drag, not a band
    CHECK([_timeline.selectedItemIndexPaths containsObject:[self path:0 :0]], "pressing on an item still selects it");
    [self bandFrom:NSMakePoint(500, 20) to:NSMakePoint(501, 21) flags:0];
    CHECK(_timeline.selectedItemIndexPaths.count == 0, "a click on empty space clears the selection");
}

- (void)testShiftFlipsTheItemsInsideTheBand {
    [self setUpPinned:NO];
    _timeline.selectedItemIndexPaths = [NSSet setWithObjects:[self path:0 :0], [self path:2 :0], nil];
    [self bandFrom:NSMakePoint(400, 20) to:NSMakePoint(200, 70) flags:NSEventModifierFlagShift];   // touches tracks 0 and 1
    NSSet *want = [NSSet setWithObjects:[self path:1 :0], [self path:2 :0], nil];
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:want], "track 0 flipped off, track 1 on, track 2 kept, got %@", _timeline.selectedItemIndexPaths);
}

- (void)testTheBandSpansTheFloatingScrollingAndSinkingBands {
    [self setUpPinned:YES];
    // Track 0 floats (strip above the document), track 4 sinks (strip below the scrolling area).
    // Press in the scrolling area's empty space, drag up into the floating strip and down into the sinking one.
    NSView *doc = [self document];
    const NSRect clip = _timeline.scrollView.contentView.bounds;   // origin y == -50 at rest
    const double top = clip.origin.y + 10;                          // inside the floating strip's rows
    [self bandFrom:NSMakePoint(400, 20) to:NSMakePoint(200, top) flags:0];
    NSSet *up = [NSSet setWithObjects:[self path:0 :0], [self path:1 :0], nil];
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:up], "up into the floating strip: tracks 0, 1, got %@", _timeline.selectedItemIndexPaths);
    const double bottom = 280 + 20;                                  // document coordinates of the sinking strip's first row (the 380 pt viewport minus the two pinned rows)
    [self bandFrom:NSMakePoint(400, 120) to:NSMakePoint(200, bottom) flags:0];
    NSSet *down = [NSSet setWithObjects:[self path:3 :0], [self path:4 :0], nil];
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:down], "down into the sinking strip: tracks 3, 4, got %@", _timeline.selectedItemIndexPaths);
    (void)doc;
}

- (void)testTheRubberBandIsDrawnWhileDraggingAndGoneAfterwards {
    [self setUpPinned:NO];
    NSView *doc = [self document];
    CALayer *layer = nil;
    for (CALayer *l in _timeline.layer.sublayers) if (l.zPosition == 101) layer = l;   // the rubber band: above the playhead (100)
    CHECK(layer != nil && layer.hidden, "a hidden rubber band layer exists on the timeline view");
    CHECK(layer.zPosition > [[_timeline valueForKey:@"playheadLine"] zPosition], "above the playhead");
    NSPoint a = [doc convertPoint:NSMakePoint(400, 20) toView:nil], b = [doc convertPoint:NSMakePoint(200, 70) toView:nil];
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    const NSRect expected = [_timeline convertRect:NSMakeRect(200, 20, 200, 50) fromView:doc];   // the dragged rectangle, in the timeline view
    const NSRect got = NSRectFromCGRect(layer.frame);
    CHECK(!layer.hidden && fabs(got.origin.x - expected.origin.x) < 0.5 && fabs(got.size.width - 200) < 0.5 && fabs(got.size.height - 50) < 0.5
          && (fabs(got.origin.y - expected.origin.y) < 0.5 || fabs(got.origin.y - (_timeline.bounds.size.height - NSMaxY(expected))) < 0.5),
          "the band covers the dragged rectangle: %@ vs %@", NSStringFromRect(got), NSStringFromRect(expected));
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
    CHECK(layer.hidden, "hidden again after the release");
}
/// The band is one rectangle across all bands and is clipped to the track area.
- (void)testTheBandIsClippedToTheTrackArea {
    [self setUpPinned:YES];
    NSView *doc = [self document];
    CALayer *layer = nil;
    for (CALayer *l in _timeline.layer.sublayers) if (l.zPosition == 101) layer = l;   // the rubber band: above the playhead (100)
    const NSRect area = _timeline.scrollView.frame;
    NSPoint a = [doc convertPoint:NSMakePoint(300, 100) toView:nil], b = [doc convertPoint:NSMakePoint(-500, -300) toView:nil];   // far left and up: over the header column and the ruler
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    const NSRect got = NSRectFromCGRect(layer.frame);
    CHECK(!layer.hidden && got.origin.x >= area.origin.x - 0.5 && got.size.height <= area.size.height + 0.5, "inside the track area: %@ vs %@", NSStringFromRect(got), NSStringFromRect(area));
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
}

@end
