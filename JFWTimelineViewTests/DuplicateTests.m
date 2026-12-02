//
//  DuplicateTests.m
//  JFWTimelineViewTests
//
//  Option-dragging items duplicates them, when the data source can: the originals stay (shown dimmed while dragging),
//  the copies are asked for on release and become the selection. Option then no longer disables snapping.
//

#import "JFWTestSupport.h"

@interface DuplicateDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSMutableArray<NSMutableArray<NSValue *> *> *tracks;
@property BOOL implementsDuplicate;
@property BOOL refuse;                                  // duplicate returns nil
@property NSIndexPath *immovable;
@property NSMutableArray<NSArray *> *duplicates;        // {path, track, start, duration}
@property int rangeSets, moves;
@end

@implementation DuplicateDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return _tracks.count; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return _tracks[k].count; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWRangeFromValue(_tracks[p.track][p.item]); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return 50; }
- (BOOL)timelineView:(JFWTimelineView *)tv canMoveItemAtIndexPath:(NSIndexPath *)p { return ![p isEqual:_immovable]; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)r forItemAtIndexPath:(NSIndexPath *)p { _rangeSets++; _tracks[p.track][p.item] = JFWRangeValue(r.start, r.duration); return p; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv moveItemAtIndexPath:(NSIndexPath *)p toTrack:(NSInteger)k timeRange:(JFWTimeRange)r { _moves++; return p; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv duplicateItemAtIndexPath:(NSIndexPath *)p toTrack:(NSInteger)track timeRange:(JFWTimeRange)r {
    [_duplicates addObject:@[ p, @(track), @(r.start), @(r.duration) ]];
    if (_refuse) return nil;
    [_tracks[track] addObject:JFWRangeValue(r.start, r.duration)];   // appended
    return [NSIndexPath indexPathForItem:_tracks[track].count - 1 inTrack:track];
}
- (BOOL)respondsToSelector:(SEL)s { return s == @selector(timelineView:duplicateItemAtIndexPath:toTrack:timeRange:) && !_implementsDuplicate ? NO : [super respondsToSelector:s]; }
@end

@interface DuplicateTests : JFWTestCase
@end

@implementation DuplicateTests {
    DuplicateDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
    NSView *_content;
}

/// Two tracks (50 pt each) at 20 pt/s; track 0: 1...4 s (x 20...80) and 6...9 s (x 120...180); track 1: 1...4 s.
- (void)setUp {
    [super setUp];
    _ds = [DuplicateDataSource new];
    _ds.implementsDuplicate = YES;
    _ds.duplicates = [NSMutableArray array];
    _ds.tracks = [@[ [@[ JFWRangeValue(1, 3), JFWRangeValue(6, 3) ] mutableCopy], [@[ JFWRangeValue(1, 3) ] mutableCopy] ] mutableCopy];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 300) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
    _timeline.snapsToGrid = NO;
    _timeline.pixelsPerSecond = 20;
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
    _content = _timeline.scrollView.documentView;
}

- (NSIndexPath *)path:(NSInteger)track :(NSInteger)i { return [NSIndexPath indexPathForItem:i inTrack:track]; }
- (void)dragItem:(NSIndexPath *)p by:(NSPoint)d flags:(NSEventModifierFlags)flags {
    NSRect r = [_timeline frameOfItemAtIndexPath:p];
    NSPoint a = NSMakePoint(NSMidX(r), NSMidY(r));
    JFWDrag(_content, _window, a, NSMakePoint(a.x + d.x, a.y + d.y), flags);
}

- (void)testOptionDragDuplicatesAndLeavesTheOriginal {
    [self dragItem:[self path:0 :0] by:NSMakePoint(200, 0) flags:NSEventModifierFlagOption];   // +10 s
    CHECK(_ds.duplicates.count == 1, "one copy asked for");
    NSArray *d = _ds.duplicates[0];
    CHECK([d[0] isEqual:[self path:0 :0]] && [d[1] integerValue] == 0 && fabs([d[2] doubleValue] - 11) < 0.02 && fabs([d[3] doubleValue] - 3) < 1e-9, "at 11 s on track 0: %@", d);
    CHECK(JFWTimeRangeEqual(JFWRangeFromValue(_ds.tracks[0][0]), JFWTimeRangeMake(1, 3)), "the original is where it was");
    CHECK(_ds.rangeSets == 0 && _ds.moves == 0, "no move: %d / %d", _ds.rangeSets, _ds.moves);
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:[NSSet setWithObject:[self path:0 :2]]], "the copy is selected, got %@", _timeline.selectedItemIndexPaths);
}

- (void)testWithoutOptionItIsAMove {
    [self dragItem:[self path:0 :0] by:NSMakePoint(200, 0) flags:0];
    CHECK(_ds.duplicates.count == 0 && _ds.rangeSets == 1, "a move: %lu duplicates, %d range sets", (unsigned long)_ds.duplicates.count, _ds.rangeSets);
}

- (void)testToAnotherTrack {
    [self dragItem:[self path:0 :0] by:NSMakePoint(0, 50) flags:NSEventModifierFlagOption];
    CHECK(_ds.duplicates.count == 1 && [_ds.duplicates[0][1] integerValue] == 1, "the copy goes to track 1: %@", _ds.duplicates.firstObject);
}

- (void)testDroppedWhereItWasNothingIsDuplicated {
    NSRect r = [_timeline frameOfItemAtIndexPath:[self path:0 :0]];
    NSPoint a = NSMakePoint(NSMidX(r), NSMidY(r));
    [_content mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, [_content convertPoint:a toView:nil], _window, NSEventModifierFlagOption)];
    [_content mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, [_content convertPoint:NSMakePoint(a.x + 40, a.y) toView:nil], _window, NSEventModifierFlagOption)];
    [_content mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, [_content convertPoint:a toView:nil], _window, NSEventModifierFlagOption)];   // back where it started
    [_content mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, [_content convertPoint:a toView:nil], _window, NSEventModifierFlagOption)];
    CHECK(_ds.duplicates.count == 0, "no copy on top of the original");
}

- (void)testASelectionIsDuplicatedTogether {
    _timeline.selectedItemIndexPaths = [NSSet setWithObjects:[self path:0 :0], [self path:1 :0], nil];
    [self dragItem:[self path:0 :0] by:NSMakePoint(400, 0) flags:NSEventModifierFlagOption];
    CHECK(_ds.duplicates.count == 2, "both are copied: %lu", (unsigned long)_ds.duplicates.count);
    CHECK(_timeline.selectedItemIndexPaths.count == 2, "and both copies are selected");
}

- (void)testARefusedCopyChangesNothing {
    _ds.refuse = YES;
    [self dragItem:[self path:0 :0] by:NSMakePoint(200, 0) flags:NSEventModifierFlagOption];
    CHECK(_ds.duplicates.count == 1 && [_timeline.selectedItemIndexPaths isEqualToSet:[NSSet setWithObject:[self path:0 :0]]], "nothing was copied: the original stays selected");
}

- (void)testItemsThatMayNotMoveCannotBeDuplicatedByDragging {
    _ds.immovable = [self path:0 :0];
    [self dragItem:[self path:0 :0] by:NSMakePoint(200, 0) flags:NSEventModifierFlagOption];
    CHECK(_ds.duplicates.count == 0, "refused");
}

- (void)testWithoutTheMethodOptionStillDisablesSnappingAndMoves {
    _ds.implementsDuplicate = NO;
    _timeline.snapsToGrid = YES;
    [self dragItem:[self path:0 :1] by:NSMakePoint(7, 0) flags:NSEventModifierFlagOption];   // 0.35 s: off the grid
    JFWTimeRange r = JFWRangeFromValue(_ds.tracks[0][1]);
    CHECK(_ds.duplicates.count == 0 && fabs(r.start - 6.35) < 0.02, "an unsnapped move: start %.3f", r.start);
}

- (void)testWithTheMethodOptionNoLongerDisablesSnapping {
    _timeline.snapsToGrid = YES;
    [self dragItem:[self path:0 :1] by:NSMakePoint(27, 0) flags:NSEventModifierFlagOption];   // raw: 7.35 s
    NSArray *d = _ds.duplicates.firstObject;
    CHECK(d && fabs([d[2] doubleValue] - 7.35) > 0.02, "snapped although Option is down: %@", d);
}

- (void)testCommandMovesWithoutSnapping {
    _timeline.snapsToGrid = YES;
    [self dragItem:[self path:0 :1] by:NSMakePoint(27, 0) flags:NSEventModifierFlagCommand];
    CHECK(_ds.rangeSets == 1 && fabs(JFWRangeFromValue(_ds.tracks[0][1]).start - 7.35) < 0.02, "Command moves without snapping: %.3f", JFWRangeFromValue(_ds.tracks[0][1]).start);
}

/// While dragging with Option the originals are left behind as they were and the dragged copy is a little transparent.
- (void)testTheOriginalsShowWhileOptionIsDown {
    NSRect r = [_timeline frameOfItemAtIndexPath:[self path:0 :0]];
    NSPoint a = NSMakePoint(NSMidX(r), NSMidY(r));
    NSEventModifierFlags opt = NSEventModifierFlagOption;
    [_content mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, [_content convertPoint:a toView:nil], _window, opt)];
    [_content mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, [_content convertPoint:NSMakePoint(a.x + 100, a.y) toView:nil], _window, opt)];
    int ghosts = 0;
    for (CALayer *l in _content.layer.sublayers) if (l.zPosition == 0.05 && l.opacity == 1) ghosts++;
    CHECK(ghosts == 1, "one original left behind, at full opacity: %d", ghosts);
    NSView *dragged = [_timeline viewForItemAtIndexPath:[self path:0 :0]];
    CHECK(dragged.alphaValue < 1 && dragged.alphaValue > 0.5, "the dragged copy is slightly transparent: %.2f", dragged.alphaValue);
    CHECK(dragged.layer == nil || dragged.layer.zPosition > 0.05, "and above its original");
    // The content view draws its lanes in a sublayer at z 0: the original must be above it to be seen at all.
    for (CALayer *l in _content.layer.sublayers) if (l.zPosition == 0.05) CHECK(l.zPosition > 0, "above the content view's own drawing layer");
    [_content mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, [_content convertPoint:NSMakePoint(a.x + 110, a.y) toView:nil], _window, 0)];   // Option released
    ghosts = 0;
    for (CALayer *l in _content.layer.sublayers) if (l.zPosition == 0.05) ghosts++;
    CHECK(ghosts == 0 && dragged.alphaValue == 1, "gone, and the item opaque again, when Option is released");
    [_content mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, [_content convertPoint:NSMakePoint(a.x + 110, a.y) toView:nil], _window, 0)];
}
@end
