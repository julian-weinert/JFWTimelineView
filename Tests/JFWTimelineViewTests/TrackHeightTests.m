//
//  TrackHeightTests.m
//  JFWTimeLineViewTests
//
//  Resizing track heights by dragging the bottom edge of a track header: entirely client-driven. The timeline
//  reports the proposed height and re-reads heightOfTrack:; a client that ignores it gets no resize.
//

#import "JFWTestSupport.h"

typedef NS_ENUM(int, HeightMode) { HeightStore, HeightIgnore, HeightNoDidChange, HeightCannot, HeightClamp };

@interface HeightDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property HeightMode mode;
@property NSMutableArray<NSNumber *> *heights;
@property NSMutableArray<NSNumber *> *proposals;
@property int calls;
@end

@implementation HeightDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 4; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return k == 2 ? 1 : 0; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(1, 3); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)tv viewForHeaderOfTrack:(NSInteger)t { return [tv makeViewWithIdentifier:@"h"]; }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return _heights[t].doubleValue; }
- (BOOL)timelineView:(JFWTimelineView *)tv canChangeHeightOfTrack:(NSInteger)t { return _mode != HeightCannot && t == 1; }
- (BOOL)respondsToSelector:(SEL)s {
    if (s == @selector(timelineView:didChangeHeight:ofTrack:)) return _mode != HeightNoDidChange;
    return [super respondsToSelector:s];
}
- (void)timelineView:(JFWTimelineView *)tv didChangeHeight:(CGFloat)height ofTrack:(NSInteger)t {
    _calls++;
    [_proposals addObject:@(height)];
    if (_mode == HeightStore) _heights[t] = @(height);
    else if (_mode == HeightClamp) _heights[t] = @(MIN(MAX(height, 40), 120));
    // HeightIgnore: do nothing
}
@end

@interface TrackHeightTests : JFWTestCase
@end

@implementation TrackHeightTests {
    HeightDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUpWithMode:(HeightMode)mode {
    _ds = [HeightDataSource new];
    _ds.mode = mode;
    _ds.heights = [@[ @80, @80, @80, @80 ] mutableCopy];
    _ds.proposals = [NSMutableArray array];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 420)];
    [_timeline registerClass:[JFWTimelineTrackHeaderView class] forIdentifier:@"h"];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (NSView *)headerDocument { return [[_timeline valueForKey:@"headerScroll"] documentView]; }

/// Drags the bottom edge at `edgeY` (header document coordinates) by dy1, and then to dy2 (0 = no second event).
- (void)dragEdgeAtY:(double)edgeY by:(double)dy1 then:(double)dy2 {
    NSView *doc = [self headerDocument];
    NSPoint (^at)(double) = ^NSPoint(double y) { return [doc convertPoint:NSMakePoint(40, y) toView:nil]; };
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, at(edgeY), _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, at(edgeY + dy1), _window, 0)];
    if (dy2 != 0) [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, at(edgeY + dy2), _window, 0)];
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, at(edgeY + (dy2 ?: dy1)), _window, 0)];
}

- (double)headerYForTrack:(NSInteger)track {
    for (NSView *v in [self headerDocument].subviews) {
        if ([v isKindOfClass:[JFWTimelineTrackHeaderView class]] && !v.hidden && ((JFWTimelineTrackHeaderView *)v).track == track) return v.frame.origin.y;
    }
    return -1;
}

- (void)testProposalsAreTheOriginalHeightPlusThePointerOffset {
    [self setUpWithMode:HeightStore];
    [self dragEdgeAtY:160 by:10 then:30];   // the bottom edge of track 1
    CHECK(_ds.proposals.count == 2 && [_ds.proposals[0] doubleValue] == 90 && [_ds.proposals[1] doubleValue] == 110,
          "original height + offset, not cumulative: %s", _ds.proposals.description.UTF8String);
    CHECK([self headerYForTrack:2] == 80 + 110, "later tracks move: track 2 starts at %.0f", [self headerYForTrack:2]);
    NSRect f = [_timeline frameOfItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:2]];
    CHECK(fabs(f.origin.y - (190 + 2)) < 0.5, "items of later tracks move with them: y %.1f", f.origin.y);
}

- (void)testAnIgnoredCallbackLeavesTheTrackAlone {
    [self setUpWithMode:HeightIgnore];
    [self dragEdgeAtY:160 by:25 then:0];
    CHECK(_ds.calls == 1 && [self headerYForTrack:2] == 160, "called, but nothing resizes (track 2 at %.0f)", [self headerYForTrack:2]);
}

- (void)testAMissingDidChangeMeansNoResizeAndNoCrash {
    [self setUpWithMode:HeightNoDidChange];
    [self dragEdgeAtY:160 by:25 then:0];
    CHECK(_ds.calls == 0 && [self headerYForTrack:2] == 160, "no resize");
}

- (void)testOnlyTracksTheClientAllowsCanBeResized {
    [self setUpWithMode:HeightCannot];
    [self dragEdgeAtY:160 by:25 then:0];
    CHECK(_ds.calls == 0 && [self headerYForTrack:2] == 160, "canChange NO: nothing happens");
    [self setUpWithMode:HeightStore];
    [self dragEdgeAtY:240 by:25 then:0];   // track 2's edge: the client says no for it
    CHECK(_ds.calls == 0, "only track 1 is resizable");
}

- (void)testTheClientsClampIsRespectedButProposalsAreRaw {
    [self setUpWithMode:HeightClamp];
    [self dragEdgeAtY:160 by:500 then:0];
    CHECK([_ds.proposals[0] doubleValue] == 580 && [self headerYForTrack:2] == 80 + 120, "client clamp to 120: track 2 at %.0f", [self headerYForTrack:2]);
    [self setUpWithMode:HeightStore];
    [self dragEdgeAtY:160 by:-500 then:0];
    CHECK([_ds.proposals[0] doubleValue] == 1 && [self headerYForTrack:2] == 81, "proposals are at least 1 pt (%.0f, track 2 at %.0f)", [_ds.proposals[0] doubleValue], [self headerYForTrack:2]);
}

- (void)testNoteHeightOfTracksChangedAppliesChangesMadeInCode {
    [self setUpWithMode:HeightStore];
    _ds.heights[0] = @200;
    [_timeline noteHeightOfTracksChanged];
    CHECK([self headerYForTrack:1] == 200, "a height changed in code is applied (track 1 at %.0f)", [self headerYForTrack:1]);
    _ds.heights[0] = @0;
    [_timeline noteHeightOfTracksChanged];
    CHECK([self headerYForTrack:1] == 1, "heights below 1 pt count as 1 (track 1 at %.0f)", [self headerYForTrack:1]);
}

@end
