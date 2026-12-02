//
//  TrackReorderTests.m
//  JFWTimelineViewTests
//
//  Reordering tracks by dragging a track header: the client owns the order (canMoveTrack: / moveTrack:toIndex:),
//  the drop slot is the boundary nearest the pointer, a drag stays inside its band, and the selection follows.
//

#import "JFWTestSupport.h"

@interface ReorderDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSMutableArray<NSString *> *names;    // the model's track order; "F…" tracks float, "S…" tracks sink
@property BOOL canMove;
@property (copy) NSSet<NSString *> *immovable;   // tracks (by name) for which canMoveTrack: says NO
@property (copy) NSDictionary<NSString *, NSNumber *> *heights;   // by track name; 50 by default
@property BOOL accept;                          // moveTrack:toIndex: returns this (and moves only if YES)
@property NSMutableArray<NSArray<NSNumber *> *> *calls;
@property int selectionNotifications;
@property (copy) NSSet<NSString *> *hiddenSelectors;   // selectors the data source pretends not to implement
@end

@implementation ReorderDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return _names.count; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 1; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(1, 3); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)tv viewForHeaderOfTrack:(NSInteger)t {
    JFWTimelineTrackHeaderView *h = [tv makeViewWithIdentifier:@"h"];
    h.title = _names[t];
    return h;
}
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return _heights[_names[t]] ? _heights[_names[t]].doubleValue : 50; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackFloats:(NSInteger)t { return [_names[t] hasPrefix:@"F"]; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackSinks:(NSInteger)t { return [_names[t] hasPrefix:@"S"]; }
- (BOOL)timelineView:(JFWTimelineView *)tv canMoveTrack:(NSInteger)t { return _canMove && ![_immovable containsObject:_names[t]]; }
- (BOOL)timelineView:(JFWTimelineView *)tv moveTrack:(NSInteger)t toIndex:(NSInteger)index {
    [_calls addObject:@[ @(t), @(index) ]];
    if (!_accept) return NO;
    NSString *n = _names[t];
    [_names removeObjectAtIndex:t];
    [_names insertObject:n atIndex:index];
    return YES;
}
- (void)timelineViewSelectionDidChange:(JFWTimelineView *)tv { _selectionNotifications++; }
- (BOOL)respondsToSelector:(SEL)s { return [_hiddenSelectors containsObject:NSStringFromSelector(s)] ? NO : [super respondsToSelector:s]; }
@end

@interface TrackReorderTests : JFWTestCase
@end

@implementation TrackReorderTests {
    ReorderDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUpNames:(NSArray<NSString *> *)names {
    _ds = [ReorderDataSource new];
    _ds.names = [names mutableCopy];
    _ds.canMove = YES;
    _ds.accept = YES;
    _ds.calls = [NSMutableArray array];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 420)];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    [_timeline registerClass:[JFWTimelineTrackHeaderView class] forIdentifier:@"h"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (NSView *)headerDocForBand:(NSInteger)band {
    if (band == 1) return [[_timeline valueForKey:@"headerScroll"] documentView];
    return [_timeline valueForKey:band == 0 ? @"headerFloatDoc" : @"headerSinkDoc"];
}
- (NSIndexPath *)path:(NSInteger)track { return [NSIndexPath indexPathForItem:0 inTrack:track]; }
- (NSArray *)call:(NSInteger)t :(NSInteger)i { return @[ @(t), @(i) ]; }

/// Press at (40, fromY), drag to (40, toY), release; coordinates are those of the band's header document.
- (void)dragBand:(NSInteger)band from:(double)fromY to:(double)toY {
    JFWDrag([self headerDocForBand:band], _window, NSMakePoint(40, fromY), NSMakePoint(40, toY), 0);
}

- (void)testDraggingDownDropsAtTheNearestBoundary {
    [self setUpNames:@[ @"A", @"B", @"C", @"D", @"E" ]];
    [self dragBand:1 from:25 to:140];   // track 0 down to the boundary at 150: below track 2
    CHECK([_ds.calls isEqual:@[ [self call:0 :2] ]], "track 0 moves to index 2, got %@", _ds.calls);
    CHECK([_ds.names isEqual:(@[ @"B", @"C", @"A", @"D", @"E" ])], "model updated: %@", _ds.names);
    NSView *doc = [self headerDocForBand:1];
    NSMutableArray *titles = [NSMutableArray array];
    for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) [titles addObject:@[ @(h.frame.origin.y), h.title ]];
    CHECK([titles containsObject:(@[ @100, @"A" ])], "the header column shows the new order: %@", titles);
}

- (void)testDraggingUp {
    [self setUpNames:@[ @"A", @"B", @"C", @"D", @"E" ]];
    [self dragBand:1 from:175 to:60];   // track 3 up to the boundary at 50: above track 1
    CHECK([_ds.calls isEqual:@[ [self call:3 :1] ]], "track 3 moves to index 1, got %@", _ds.calls);
    CHECK([_ds.names isEqual:(@[ @"A", @"D", @"B", @"C", @"E" ])], "model updated: %@", _ds.names);
}

- (void)testDroppingInPlaceAsksNothing {
    [self setUpNames:@[ @"A", @"B", @"C" ]];
    [self dragBand:1 from:75 to:70];    // nearest boundary: 50, directly above track 1
    [self dragBand:1 from:75 to:90];    // nearest boundary: 100, directly below track 1
    CHECK(_ds.calls.count == 0, "no call for a drop in place: %@", _ds.calls);
}

- (void)testSmallMovementsAreClicks {
    [self setUpNames:@[ @"A", @"B", @"C" ]];
    [self dragBand:1 from:25 to:27];
    CHECK(_ds.calls.count == 0, "under 3 pt does not start a reorder");
}

- (void)testNoReorderingWithoutCanMoveTrack {
    [self setUpNames:@[ @"A", @"B", @"C" ]];
    _ds.canMove = NO;
    [self dragBand:1 from:25 to:140];
    CHECK(_ds.calls.count == 0, "canMoveTrack: NO: nothing is asked");
}

- (void)testARefusedMoveChangesNothingButTheSelectionStaysValid {
    [self setUpNames:@[ @"A", @"B", @"C" ]];
    _ds.accept = NO;
    _timeline.selectedItemIndexPaths = [NSSet setWithObject:[self path:0]];
    _ds.selectionNotifications = 0;
    [self dragBand:1 from:25 to:140];
    CHECK(_ds.calls.count == 1, "the client was asked");
    CHECK([_ds.names isEqual:(@[ @"A", @"B", @"C" ])], "order unchanged");
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:[NSSet setWithObject:[self path:0]]] && _ds.selectionNotifications == 0,
          "selection untouched, nobody notified");
}

- (void)testTheSelectionFollowsTheMove {
    [self setUpNames:@[ @"A", @"B", @"C", @"D" ]];
    _timeline.selectedItemIndexPaths = [NSSet setWithObjects:[self path:0], [self path:2], [self path:3], nil];
    _ds.selectionNotifications = 0;
    [self dragBand:1 from:25 to:140];   // track 0 to index 2: B and C move up, D stays
    NSSet *want = [NSSet setWithObjects:[self path:2], [self path:1], [self path:3], nil];   // A -> 2, C -> 1, D -> 3
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:want], "A's items followed it, C's shifted up: %@", _timeline.selectedItemIndexPaths);
    CHECK(_ds.selectionNotifications == 1, "the delegate hears about it once, got %d", _ds.selectionNotifications);
    [self dragBand:1 from:125 to:20];   // track 2 (now A) back to the top: index 0
    want = [NSSet setWithObjects:[self path:0], [self path:2], [self path:3], nil];
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:want], "and back again: %@", _timeline.selectedItemIndexPaths);
}

- (void)testASinkingTrackMovesAmongTheSinkingTracksOnly {
    [self setUpNames:@[ @"A", @"B", @"S1", @"S2", @"S3" ]];   // the strip below holds tracks 2, 3, 4
    [self dragBand:2 from:25 to:5000];                         // S1 far below its strip: the end of the band
    CHECK([_ds.calls isEqual:@[ [self call:2 :4] ]], "S1 goes to the last sinking position: index 4, got %@", _ds.calls);
    [_ds.calls removeAllObjects];
    [self dragBand:2 from:125 to:-5000];                       // S3 (now at the bottom) far above: the strip's first position
    CHECK([_ds.calls isEqual:@[ [self call:4 :2] ]], "S3 to the first sinking position: index 2, got %@", _ds.calls);
}

- (void)testAFloatingBandWithGapsMapsSlotsToDataSourceIndices {
    [self setUpNames:@[ @"F1", @"A", @"B", @"C", @"F2" ]];     // floating tracks 0 and 4
    [self dragBand:0 from:75 to:-30];                          // F2 above F1
    CHECK([_ds.calls isEqual:@[ [self call:4 :0] ]], "F2 takes index 0, got %@", _ds.calls);
    CHECK([_ds.names isEqual:(@[ @"F2", @"F1", @"A", @"B", @"C" ])], "model: %@", _ds.names);
}

/// While dragging, whole tracks move: the lifted one follows the pointer, translucent and above the others, and the
/// tracks between its old and its new place slide apart. Headers and items move together.
- (void)testTheWholeTrackMovesWhileDragging {
    [self setUpNames:@[ @"A", @"B", @"C", @"D" ]];
    NSView *doc = [self headerDocForBand:1];
    NSView *tracks = _timeline.scrollView.documentView;
    NSPoint a = [doc convertPoint:NSMakePoint(40, 25) toView:nil], b = [doc convertPoint:NSMakePoint(40, 140) toView:nil];
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    NSMutableDictionary<NSNumber *, JFWTimelineTrackHeaderView *> *header = [NSMutableDictionary dictionary];
    for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) header[@(h.track)] = h;
    NSView *(^item)(NSInteger) = ^NSView *(NSInteger t) { return [self->_timeline viewForItemAtIndexPath:[self path:t]]; };
    // The pointer went 115 pt down (grabbed at 25, now at 140): the lifted header is at 115; tracks 1 and 2 slid up by 50.
    CHECK(header[@0].frame.origin.y == 115 && header[@0].alphaValue < 1, "lifted header follows the pointer, semi-transparent: %@ %.2f", NSStringFromRect(header[@0].frame), header[@0].alphaValue);
    CHECK(fabs(item(0).frame.origin.y - (115 + 2)) < 0.5 && item(0).alphaValue < 1, "and so does its item (inset 2 pt): y %.1f alpha %.2f", item(0).frame.origin.y, item(0).alphaValue);
    CHECK(doc.subviews.lastObject == header[@0], "header above the others");
    CHECK(item(0).layer == nil || item(0).layer.zPosition > item(1).layer.zPosition, "item above the others (layer-backed views only)");
    CHECK(header[@1].frame.origin.y == 0 && header[@2].frame.origin.y == 50 && header[@3].frame.origin.y == 150, "headers made room: %.0f %.0f %.0f", header[@1].frame.origin.y, header[@2].frame.origin.y, header[@3].frame.origin.y);
    CHECK(fabs(item(1).frame.origin.y - 2) < 0.5 && fabs(item(2).frame.origin.y - 52) < 0.5 && fabs(item(3).frame.origin.y - 152) < 0.5,
          "and the items with them: %.0f %.0f %.0f", item(1).frame.origin.y, item(2).frame.origin.y, item(3).frame.origin.y);
    CHECK(header[@1].alphaValue == 1 && item(1).alphaValue == 1, "the others stay opaque");
    CALayer *lift = nil;
    for (CALayer *l in tracks.layer.sublayers) if (!l.hidden && l.zPosition == 0.1) lift = l;
    CHECK(lift && fabs(lift.frame.origin.y - 115) < 0.5 && lift.frame.size.height == 50, "the lifted lane follows too: %@", lift ? NSStringFromRect(NSRectFromCGRect(lift.frame)) : @"none");
    // Back over its own row: nothing is displaced.
    NSPoint c0 = [doc convertPoint:NSMakePoint(40, 10) toView:nil];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, c0, _window, 0)];
    CHECK(header[@1].frame.origin.y == 50 && fabs(item(1).frame.origin.y - 52) < 0.5, "back at its own place nobody is displaced");
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
    for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) CHECK(h.alphaValue == 1, "no header stays transparent");
    for (int t = 0; t < 4; t++) CHECK(item(t).alphaValue == 1 && item(t).layer.zPosition == 0, "no item stays lifted");
    for (CALayer *l in tracks.layer.sublayers) CHECK(l.zPosition != 0.1 || l.hidden, "the lifted lane is gone");
}

- (void)testDroppingInPlaceReturnsEverythingToItsRow {
    [self setUpNames:@[ @"A", @"B", @"C" ]];
    [self dragBand:1 from:75 to:80];
    NSView *item1 = [_timeline viewForItemAtIndexPath:[self path:1]];
    CHECK(fabs(item1.frame.origin.y - 52) < 0.5 && item1.alphaValue == 1, "the item is back at its row, opaque: y %.1f", item1.frame.origin.y);
}

- (void)testReloadDataCancelsADragInProgress {
    [self setUpNames:@[ @"A", @"B", @"C" ]];
    NSView *doc = [self headerDocForBand:1];
    NSPoint a = [doc convertPoint:NSMakePoint(40, 25) toView:nil], b = [doc convertPoint:NSMakePoint(40, 140) toView:nil];
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    [_timeline reloadData];
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
    CHECK(_ds.calls.count == 0, "the reload ended the drag: the release asks nothing");
    for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) CHECK(h.alphaValue == 1, "no header left lifted");
}

- (void)testThePressOnTheWidthEdgeResizesTheColumnInstead {
    [self setUpNames:@[ @"A", @"B", @"C" ]];
    JFWDrag([self headerDocForBand:1], _window, NSMakePoint(158, 25), NSMakePoint(190, 140), 0);
    CHECK(_ds.calls.count == 0 && _timeline.trackHeaderWidth > 160, "the width edge still resizes (width %.0f), no reorder", _timeline.trackHeaderWidth);
}

- (void)testDraggingBelowTheVisibleRowsScrollsTheTracks {
    [self setUpNames:@[ @"A", @"B", @"C", @"D", @"E", @"G", @"H", @"I", @"J", @"K" ]];   // 500 pt of tracks in a 380 pt viewport
    NSView *doc = [self headerDocForBand:1];
    NSClipView *clip = _timeline.scrollView.contentView;
    NSPoint a = [doc convertPoint:NSMakePoint(40, 25) toView:nil], b = [doc convertPoint:NSMakePoint(40, 400) toView:nil];   // 20 pt below the last visible row
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    CHECK(clip.bounds.origin.y > 0, "the tracks scrolled, offset %.1f", clip.bounds.origin.y);
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
    CHECK(_ds.calls.count == 1 && [_ds.calls[0][0] integerValue] == 0, "and the drop still reorders: %@", _ds.calls);
}

/// Off by default: both methods are needed.
- (void)testReorderingNeedsBothMethods {
    for (NSString *hidden in @[ @"timelineView:canMoveTrack:", @"timelineView:moveTrack:toIndex:" ]) {
        [self setUpNames:@[ @"A", @"B", @"C" ]];
        _ds.hiddenSelectors = [NSSet setWithObject:hidden];
        NSView *doc = [self headerDocForBand:1];
        NSPoint a = [doc convertPoint:NSMakePoint(40, 25) toView:nil], b = [doc convertPoint:NSMakePoint(40, 140) toView:nil];
        [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
        [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
        for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) CHECK(h.alphaValue == 1, "without %@ no header is lifted", hidden);
        [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
        CHECK(_ds.calls.count == 0, "without %@ nothing is asked", hidden);
    }
}

/// The first scrolling track below a floating one: a lower track can be dropped above it, and while another
/// track is dragged it stays where it is.
- (void)testALowerTrackCanBeDroppedAboveTheFirstScrollingTrack {
    [self setUpNames:@[ @"F1", @"A", @"B", @"C" ]];     // F1 floats; A, B, C scroll
    NSView *doc = [self headerDocForBand:1];
    NSPoint a = [doc convertPoint:NSMakePoint(40, 75) toView:nil], b = [doc convertPoint:NSMakePoint(40, 20) toView:nil];   // B (y 50..100) up into A's row
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    NSMutableDictionary<NSNumber *, JFWTimelineTrackHeaderView *> *header = [NSMutableDictionary dictionary];
    for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) header[@(h.track)] = h;
    CHECK(header[@1].frame.origin.y == 50, "A makes room: it moves down to 50, at %.0f", header[@1].frame.origin.y);
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
    CHECK([_ds.calls isEqual:@[ [self call:2 :1] ]], "B goes to index 1, above A, got %@", _ds.calls);
}

- (void)testTheFirstScrollingTrackStaysPutWhileALowerOneIsDraggedBelowIt {
    [self setUpNames:@[ @"F1", @"A", @"B", @"C" ]];
    NSView *doc = [self headerDocForBand:1];
    NSPoint a = [doc convertPoint:NSMakePoint(40, 125) toView:nil], b = [doc convertPoint:NSMakePoint(40, 110) toView:nil];   // C a little up
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    NSMutableDictionary<NSNumber *, JFWTimelineTrackHeaderView *> *header = [NSMutableDictionary dictionary];
    for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) header[@(h.track)] = h;
    CHECK(header[@1].frame.origin.y == 0 && header[@2].frame.origin.y == 50, "A and B stay: %.0f %.0f", header[@1].frame.origin.y, header[@2].frame.origin.y);
    NSView *item = [_timeline viewForItemAtIndexPath:[self path:1]];
    CHECK(fabs(item.frame.origin.y - 2) < 0.5, "and A's item with it: y %.1f", item.frame.origin.y);
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
}

/// The band's first and last track can always be passed: the lifted header stops at the band's ends, so it is
/// its leading edge, not its middle, that has to cross a neighbour. Taller tracks used to get stuck below a
/// shorter first track.
- (void)testATallerTrackCanBeDroppedAboveAShorterFirstTrack {
    [self setUpNames:@[ @"F", @"T1", @"T2", @"T3", @"S" ]];
    _ds.heights = @{ @"F": @24, @"T1": @76, @"T2": @140, @"T3": @76, @"S": @40 };
    [_timeline reloadData];
    [self dragBand:1 from:76 + 70 to:5];       // T2 up to the top of the scrolling area
    CHECK([_ds.calls isEqual:@[ [self call:2 :1] ]], "T2 goes above T1: index 1, got %@", _ds.calls);
}

- (void)testATallerTrackCanBeDroppedBelowAShorterLastTrack {
    [self setUpNames:@[ @"F", @"T1", @"T2", @"T3", @"S" ]];
    _ds.heights = @{ @"F": @24, @"T1": @140, @"T2": @76, @"T3": @76, @"S": @40 };
    [_timeline reloadData];
    [self dragBand:1 from:70 to:900];          // T1 down past the end
    CHECK([_ds.calls isEqual:@[ [self call:1 :3] ]], "T1 goes below T3: index 3, got %@", _ds.calls);
}

/// Only the tracks the lifted one has really passed move; the first track below a floating lane stays put until
/// then, whatever the heights.
- (void)testNothingMovesUntilTheLiftedEdgeCrossesAMiddle {
    [self setUpNames:@[ @"F", @"T1", @"T2", @"T3", @"S" ]];
    _ds.heights = @{ @"F": @24, @"T1": @76, @"T2": @76, @"T3": @76, @"S": @40 };
    [_timeline reloadData];
    NSView *doc = [self headerDocForBand:1];
    NSPoint a = [doc convertPoint:NSMakePoint(40, 114) toView:nil];            // T2, pressed at its middle
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    void (^dragTo)(double) = ^(double y) {
        [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, [doc convertPoint:NSMakePoint(40, y) toView:nil], self->_window, 0)];
    };
    NSMutableDictionary<NSNumber *, JFWTimelineTrackHeaderView *> *header = [NSMutableDictionary dictionary];
    for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) header[@(h.track)] = h;
    dragTo(114 - 30);   // up by 30: T2's top (46) is below T1's middle (38)
    CHECK(header[@1].frame.origin.y == 0 && header[@3].frame.origin.y == 152, "T1 and T3 have not moved: %.0f %.0f", header[@1].frame.origin.y, header[@3].frame.origin.y);
    dragTo(114 - 45);   // up by 45: T2's top (31) crossed T1's middle
    CHECK(header[@1].frame.origin.y == 76, "now T1 makes room: %.0f", header[@1].frame.origin.y);
    dragTo(114);
    CHECK(header[@1].frame.origin.y == 0, "and returns when T2 goes back");
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, a, _window, 0)];
    CHECK(_ds.calls.count == 0, "dropped in place: nothing asked");
}

/// A track that may not move stays where it is and cannot be passed: tracks move within the run of movable
/// tracks around them.
- (void)testAnImmovableTrackIsNeitherMovedNorPassed {
    [self setUpNames:@[ @"F", @"U", @"A", @"B" ]];       // F floats; U may not move
    _ds.immovable = [NSSet setWithObject:@"U"];
    NSView *doc = [self headerDocForBand:1];
    NSPoint a = [doc convertPoint:NSMakePoint(40, 125) toView:nil], b = [doc convertPoint:NSMakePoint(40, -200) toView:nil];   // B far above everything
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, a, _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, b, _window, 0)];
    NSMutableDictionary<NSNumber *, JFWTimelineTrackHeaderView *> *header = [NSMutableDictionary dictionary];
    for (JFWTimelineTrackHeaderView *h in doc.subviews) if ([h isKindOfClass:[JFWTimelineTrackHeaderView class]]) header[@(h.track)] = h;
    CHECK(header[@1].frame.origin.y == 0, "U stays at the top: %.0f", header[@1].frame.origin.y);
    CHECK(header[@3].frame.origin.y == 50, "the lifted B stops below U: %.0f", header[@3].frame.origin.y);
    CHECK(header[@2].frame.origin.y == 100, "A makes room: %.0f", header[@2].frame.origin.y);
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, b, _window, 0)];
    CHECK([_ds.calls isEqual:@[ [self call:3 :2] ]], "B goes above A but not above U: index 2, got %@", _ds.calls);
}

- (void)testAnImmovableTrackCannotBeDragged {
    [self setUpNames:@[ @"F", @"U", @"A", @"B" ]];
    _ds.immovable = [NSSet setWithObject:@"U"];
    [self dragBand:1 from:25 to:140];
    CHECK(_ds.calls.count == 0, "U is not moved");
}

- (void)testATrackBetweenImmovableOnesCannotBeDragged {
    [self setUpNames:@[ @"F", @"U", @"A", @"V" ]];
    _ds.immovable = [NSSet setWithObjects:@"U", @"V", nil];
    [self dragBand:1 from:75 to:-300];
    [self dragBand:1 from:75 to:400];
    CHECK(_ds.calls.count == 0, "A is boxed in: nothing to do");
}

- (void)testTracksAreReorderedOnBothSidesOfAnImmovableOne {
    [self setUpNames:@[ @"A", @"B", @"U", @"C", @"D" ]];
    _ds.immovable = [NSSet setWithObject:@"U"];
    [self dragBand:1 from:225 to:-500];     // D to the top of its run: below U
    CHECK([_ds.calls isEqual:@[ [self call:4 :3] ]], "D goes above C, not above U: index 3, got %@", _ds.calls);
    [_ds.calls removeAllObjects];
    [self dragBand:1 from:25 to:900];       // A down: below B, not below U
    CHECK([_ds.calls isEqual:@[ [self call:0 :1] ]], "A goes below B, not below U: index 1, got %@", _ds.calls);
}
@end
