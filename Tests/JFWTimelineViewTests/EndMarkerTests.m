//
//  EndMarkerTests.m
//  JFWTimelineViewTests
//
//  The draggable end marker (song end): present only when the client lets the duration change, client-driven
//  like the track heights, snapped like item edits, with an extent just past the marker.
//

#import "JFWTestSupport.h"

typedef NS_ENUM(int, EndMode) { EndNone, EndCannot, EndStore, EndIgnore, EndNoDidChange, EndClamp };

@interface EndDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property EndMode mode;
@property JFWTime duration;
@property JFWTime itemEnd;   // end of the single item; 15 s if 0
@property NSMutableArray<NSNumber *> *proposals;
@property JFWTime scrubbed;
@end

@implementation EndDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 1; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 1; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(10, (_itemEnd > 0 ? _itemEnd : 15) - 10); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (void)timelineView:(JFWTimelineView *)tv requestedScrubTime:(JFWTime)t { _scrubbed = t; }
- (BOOL)respondsToSelector:(SEL)s {
    if (s == @selector(durationOfTimelineView:) || s == @selector(canChangeDurationOfTimelineView:)) return _mode != EndNone;
    if (s == @selector(timelineView:didChangeDuration:)) return _mode != EndNoDidChange;
    return [super respondsToSelector:s];
}
- (JFWTime)durationOfTimelineView:(JFWTimelineView *)tv { return _duration; }
- (BOOL)canChangeDurationOfTimelineView:(JFWTimelineView *)tv { return _mode != EndCannot; }
- (void)timelineView:(JFWTimelineView *)tv didChangeDuration:(JFWTime)d {
    [_proposals addObject:@(d)];
    if (_mode == EndStore) _duration = d;
    else if (_mode == EndClamp) _duration = MIN(MAX(d, 20), 50);
}
@end

@interface EndMarkerTests : JFWTestCase
@end

@implementation EndMarkerTests {
    EndDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

/// An 800 pt wide timeline at `pps`, with the data source in `mode` and the given duration. The ruler is 800 pt wide.
- (void)setUpWithMode:(EndMode)mode duration:(JFWTime)duration pps:(double)pps {
    _ds = [EndDataSource new];
    _ds.mode = mode;
    _ds.duration = duration;
    _ds.proposals = [NSMutableArray array];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 300) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 300)];
    _timeline.snapsToGrid = NO;
    _timeline.minimumDuration = 0;
    _timeline.pixelsPerSecond = pps;
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (NSView *)ruler { return [_timeline valueForKey:@"header"]; }
- (CALayer *)layerNamed:(NSString *)key { return [_timeline valueForKey:key]; }
- (double)contentWidth { return _timeline.scrollView.documentView.frame.size.width; }
- (double)lineX { return [self layerNamed:@"endLine"].frame.origin.x; }

- (void)scrollToOffset:(double)x {
    NSClipView *clip = _timeline.scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(x, 0)];
    [_timeline.scrollView reflectScrolledClipView:clip];
}

/// Mouse down at `grabX` in the ruler (header coordinates), drag to `toX`, release.
- (void)dragHandleFrom:(double)grabX to:(double)toX flags:(NSEventModifierFlags)flags {
    NSView *h = [self ruler];
    NSPoint (^at)(double) = ^NSPoint(double x) { return [h convertPoint:NSMakePoint(x, 5) toView:nil]; };
    [h mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, at(grabX), _window, flags)];
    [h mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, at(toX), _window, flags)];
    [h mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, at(toX), _window, flags)];
}

#pragma mark Presence and extent

- (void)testNoMarkerWithoutTheMethodsOrWhenTheClientRefuses {
    [self setUpWithMode:EndNone duration:30 pps:10];
    CHECK([[self layerNamed:@"endLine"] isHidden] && [[self layerNamed:@"endShade"] isHidden], "no marker without the methods");
    CHECK(self.contentWidth == 800, "no duration method: the extent is unchanged (800), got %.0f", self.contentWidth);
    [self setUpWithMode:EndCannot duration:100 pps:10];   // 1000 pt: wider than the 800 pt viewport
    CHECK([[self layerNamed:@"endLine"] isHidden], "canChange NO: no marker");
    CHECK(self.contentWidth == 1000, "marker off: the extent is exactly duration*pps (1000), got %.0f", self.contentWidth);
}

- (void)testMarkerLineDimmingAndExtent {
    [self setUpWithMode:EndStore duration:100 pps:10];
    CALayer *line = [self layerNamed:@"endLine"], *shade = [self layerNamed:@"endShade"];
    CHECK(![line isHidden] && ![shade isHidden], "the marker is shown");
    CHECK(line.frame.origin.x == 1000 && line.frame.size.width == 1, "the line at floor(duration*pps): x=%.0f", line.frame.origin.x);
    CHECK(fabs(self.contentWidth - (1000 + 48)) < 1, "the extent is the end plus a 48 pt margin, got %.0f", self.contentWidth);
    CHECK(fabs(shade.frame.origin.x - 1001) < 0.5 && NSMaxX(NSRectFromCGRect(shade.frame)) >= self.contentWidth + 500, "the dimmed area runs from the line past the end of the content (elastic overscroll shows what is beyond it): maxX %.0f, content %.0f", NSMaxX(NSRectFromCGRect(shade.frame)), self.contentWidth);
}

- (void)testMinimumDurationDoesNotStretchTheExtentWhileTheMarkerIsShown {
    [self setUpWithMode:EndStore duration:30 pps:50];
    _timeline.minimumDuration = 60;
    [_timeline noteDurationChanged];
    CHECK(fabs(self.contentWidth - (30 * 50 + 48)) < 1, "end + margin although minimumDuration is 60 s: %.0f (want 1548)", self.contentWidth);
}

- (void)testAnItemPastTheEndStaysReachable {
    _ds = nil;
    [self setUpWithMode:EndStore duration:40 pps:10];
    _ds.itemEnd = 150;
    [_timeline reloadData];
    CHECK(self.contentWidth >= 1500 + 48, "the extent covers an item ending at 150 s plus the margin, got %.0f", self.contentWidth);
}

- (void)testTheMarkerStaysAtTheDurationWhenZooming {
    [self setUpWithMode:EndStore duration:100 pps:10];
    _timeline.pixelsPerSecond = 4;
    CHECK(self.lineX == 400, "after zooming the line is at floor(duration*pps) = 400, got %.0f", self.lineX);
}

- (void)testTheRulerIsDimmedBeyondTheEndLikeTheTracks {
    [self setUpWithMode:EndStore duration:50 pps:10];   // the end at 500 pt in an 800 pt ruler
    CALayer *shade = nil;
    for (CALayer *l in [self ruler].layer.sublayers) if (l.zPosition == 0.5) shade = l;
    CHECK(shade && !shade.hidden && fabs(shade.frame.origin.x - 501) < 0.5 && fabs(shade.frame.size.width - 299) < 1,
          "dimmed from the end line to the right edge: %s", shade ? NSStringFromRect(NSRectFromCGRect(shade.frame)).UTF8String : "no layer");
}

#pragma mark Dragging

- (void)testDraggingProposesTheTimeUnderTheLineWithTheGrabOffsetApplied {
    [self setUpWithMode:EndStore duration:100 pps:10];
    [self scrollToOffset:400];
    const double lineX = 1000 - 400;   // the line, in ruler coordinates
    [self dragHandleFrom:lineX + 6 to:lineX + 6 + 100 flags:0];   // grabbed 6 pt right of the line, dragged 100 pt right
    CHECK(_ds.proposals.count == 1 && fabs([_ds.proposals[0] doubleValue] - 110) < 0.01, "duration + offset = 110 s: %s", _ds.proposals.description.UTF8String);
    CHECK(fabs(self.lineX - 1100) < 1, "the client stored it: the line moved to x=%.0f", self.lineX);
    CHECK(fabs(self.contentWidth - (1100 + 48)) < 1, "the extent grew with the duration: %.0f", self.contentWidth);
}

- (void)testAnIgnoredCallbackLeavesTheMarkerAlone {
    [self setUpWithMode:EndIgnore duration:100 pps:10];
    [self scrollToOffset:400];
    [self dragHandleFrom:606 to:706 flags:0];
    CHECK(_ds.proposals.count == 1 && self.lineX == 1000, "called, but the marker stays at 1000 (x=%.0f)", self.lineX);
}

- (void)testAMissingDidChangeMeansNothingMovesAndNothingCrashes {
    [self setUpWithMode:EndNoDidChange duration:100 pps:10];
    [self scrollToOffset:400];
    [self dragHandleFrom:606 to:706 flags:0];
    CHECK(_ds.proposals.count == 0 && self.lineX == 1000, "nothing moves");
}

- (void)testTheClientsClampIsRespected {
    [self setUpWithMode:EndClamp duration:40 pps:10];
    [self dragHandleFrom:406 to:406 + 300 flags:0];   // asks for 70 s; the client allows at most 50
    CHECK(fabs([_ds.proposals[0] doubleValue] - 70) < 0.01 && self.lineX == 500, "clamped to 50 s (x=%.0f)", self.lineX);
}

- (void)testSnappingToThePlayheadWithOptionDisablingIt {
    [self setUpWithMode:EndStore duration:40 pps:10];
    _timeline.snapsToGrid = YES;
    _timeline.currentTime = 52.3;
    [self dragHandleFrom:406 to:406 + 120 flags:0];   // raw 52.0, 3 pt from the playhead
    CHECK(fabs([_ds.proposals[0] doubleValue] - 52.3) < 1e-9, "snaps to the playhead (52.3), got %.3f", [_ds.proposals[0] doubleValue]);
    CHECK(_timeline.snapsToGrid == YES, "the drag does not touch snapsToGrid");
    [self setUpWithMode:EndStore duration:40 pps:10];
    _timeline.snapsToGrid = YES;
    _timeline.currentTime = 52.3;
    [self dragHandleFrom:406 to:406 + 120 flags:NSEventModifierFlagOption];
    CHECK(fabs([_ds.proposals[0] doubleValue] - 52.0) < 1e-9, "Option disables snapping (52.0), got %.3f", [_ds.proposals[0] doubleValue]);
}

- (void)testNoSnappingWhileTheDragScrollsTheView {
    [self setUpWithMode:EndStore duration:78 pps:10];
    _timeline.snapsToGrid = YES;
    _timeline.currentTime = 81.68;   // 0.2 pt from where this drag lands
    const double viewportWidth = _timeline.scrollView.contentSize.width;
    [self dragHandleFrom:780 + 6 to:viewportWidth + 40 flags:0];
    double p = [_ds.proposals[0] doubleValue];
    CHECK(fabs(p - 81.68) > 1e-6 && fabs(p - 81.7) < 1e-6, "raw 81.7 while scrolling, not the playhead 81.68, got %.4f", p);
}

- (void)testDraggingLeftWhileScrolledFullyRightDoesNotRunAway {
    [self setUpWithMode:EndStore duration:100 pps:10];
    [self scrollToOffset:400];   // the maximum offset
    NSView *h = [self ruler];
    const double lx = 1000 - 400;
    NSPoint (^at)(double) = ^NSPoint(double x) { return [h convertPoint:NSMakePoint(x, 5) toView:nil]; };
    [h mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, at(lx + 6), _window, 0)];
    [h mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, at(lx + 6 - 50), _window, 0)];
    [h mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, at(lx + 6 - 100), _window, 0)];
    CHECK(_ds.proposals.count == 2 && fabs([_ds.proposals[0] doubleValue] - 95) < 0.01 && fabs([_ds.proposals[1] doubleValue] - 90) < 0.01,
          "two 50 pt drags left give 95 then 90 (not 85): %s", _ds.proposals.description.UTF8String);
    [h mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, at(lx + 6 - 100), _window, 0)];
    NSClipView *clip = _timeline.scrollView.contentView;
    CHECK(fabs(self.contentWidth - (900 + 48)) < 1 && fabs(clip.bounds.origin.x - (948 - 800)) < 1,
          "on release the extent shrinks to 948 and the view settles at 148: width %.0f, offset %.0f", self.contentWidth, clip.bounds.origin.x);
}

#pragma mark The ruler

- (void)testTheHandleIsAnArrowRightOfTheLine {
    [self setUpWithMode:EndStore duration:100 pps:6];   // the line at 600
    [self dragHandleFrom:600 - 6 to:600 - 6 + 50 flags:0];
    CHECK(_ds.proposals.count == 0, "left of the line there is nothing to grab (a scrub, not an end drag)");
    [self dragHandleFrom:600 + 8 to:600 + 8 + 12 flags:0];
    CHECK(_ds.proposals.count == 1 && fabs([_ds.proposals[0] doubleValue] - 102) < 0.01, "the arrow right of the line drags it: %s", _ds.proposals.description.UTF8String);
}

- (void)testClicksElsewhereInTheRulerStillScrub {
    [self setUpWithMode:EndStore duration:100 pps:10];
    NSView *h = [self ruler];
    _ds.scrubbed = -1;
    [h mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, [h convertPoint:NSMakePoint(200, 5) toView:nil], _window, 0)];
    CHECK(fabs(_ds.scrubbed - 20) < 0.01 && _ds.proposals.count == 0, "a click away from the handle scrubs (20 s), got %.2f", _ds.scrubbed);
    _ds.scrubbed = -1;
    [h mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, [h convertPoint:NSMakePoint(200, 30) toView:nil], _window, 0)];
    CHECK(fabs(_ds.scrubbed - 20) < 0.01, "the lower ruler row scrubs too");
}

@end
