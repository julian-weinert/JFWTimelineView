//
//  CanSelectTests.m
//  JFWTimelineViewTests
//
//  The data source can make items unselectable: for the mouse they are not there (a click acts like empty space,
//  a rubber band and Select All skip them), but they are still drawn.
//

#import "JFWTestSupport.h"

@interface SelectDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSMutableArray<NSValue *> *ranges;
@property BOOL implementsCanSelect;
@end

@implementation SelectDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 1; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return _ranges.count; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWRangeFromValue(_ranges[p.item]); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (BOOL)timelineView:(JFWTimelineView *)tv canResizeItemAtIndexPath:(NSIndexPath *)p { return YES; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)r forItemAtIndexPath:(NSIndexPath *)p { _ranges[p.item] = JFWRangeValue(r.start, r.duration); return p; }
- (BOOL)timelineView:(JFWTimelineView *)tv canSelectItemAtIndexPath:(NSIndexPath *)p { return p.item != 1; }   // the middle one cannot be selected
- (BOOL)respondsToSelector:(SEL)s { return s == @selector(timelineView:canSelectItemAtIndexPath:) && !_implementsCanSelect ? NO : [super respondsToSelector:s]; }
@end

@interface CanSelectTests : JFWTestCase
@end

@implementation CanSelectTests {
    SelectDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
    NSView *_content;
}

/// Three regions at 20 pt/s: x 20...80, 120...180, 220...280.
- (void)setUp {
    [super setUp];
    _ds = [SelectDataSource new];
    _ds.ranges = [@[ JFWRangeValue(1, 3), JFWRangeValue(6, 3), JFWRangeValue(11, 3) ] mutableCopy];
    _ds.implementsCanSelect = YES;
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

- (NSIndexPath *)path:(NSInteger)i { return [NSIndexPath indexPathForItem:i inTrack:0]; }
- (NSPoint)middleOf:(NSInteger)i { NSRect r = [_timeline frameOfItemAtIndexPath:[self path:i]]; return NSMakePoint(NSMidX(r), NSMidY(r)); }

- (void)testClickingASelectableItemSelectsIt {
    NSPoint m = [self middleOf:0];
    JFWDrag(_content, _window, m, m, 0);
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:[NSSet setWithObject:[self path:0]]], "selected");
}

- (void)testClickingAnUnselectableItemActsLikeEmptySpace {
    _timeline.selectedItemIndexPaths = [NSSet setWithObject:[self path:0]];
    NSPoint m = [self middleOf:1];
    JFWDrag(_content, _window, m, m, 0);
    CHECK(_timeline.selectedItemIndexPaths.count == 0, "nothing selected, and the old selection is cleared like by a click on the background");
    CHECK([_timeline viewForItemAtIndexPath:[self path:1]] != nil, "it is still there");
}

- (void)testAnUnselectableItemCannotBeDraggedOrResized {
    NSRect r = [_timeline frameOfItemAtIndexPath:[self path:1]];
    JFWDrag(_content, _window, NSMakePoint(NSMidX(r), NSMidY(r)), NSMakePoint(NSMidX(r) + 40, NSMidY(r)), 0);   // a drag starts a rubber band instead
    JFWDrag(_content, _window, NSMakePoint(NSMaxX(r) - 1, NSMidY(r)), NSMakePoint(NSMaxX(r) + 39, NSMidY(r)), 0);
    CHECK(JFWTimeRangeEqual(JFWRangeFromValue(_ds.ranges[1]), JFWTimeRangeMake(6, 3)), "unchanged");
}

- (void)testTheRubberBandSkipsUnselectableItems {
    NSRect r = [_timeline frameOfItemAtIndexPath:[self path:1]];
    JFWDrag(_content, _window, NSMakePoint(5, 5), NSMakePoint(NSMaxX(r) + 20 + 100, 120), 0);   // over all three
    NSSet *want = [NSSet setWithObjects:[self path:0], [self path:2], nil];
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:want], "the first and the last, got %@", _timeline.selectedItemIndexPaths);
}

- (void)testSelectAllSkipsUnselectableItems {
    [_content selectAll:nil];
    NSSet *want = [NSSet setWithObjects:[self path:0], [self path:2], nil];
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:want], "the first and the last, got %@", _timeline.selectedItemIndexPaths);
}

- (void)testTheClientMayStillSelectInCode {
    _timeline.selectedItemIndexPaths = [NSSet setWithObject:[self path:1]];
    CHECK([_timeline.selectedItemIndexPaths containsObject:[self path:1]], "programmatic selection is the client's call");
}

- (void)testEverythingIsSelectableWithoutTheMethod {
    _ds.implementsCanSelect = NO;
    [_content selectAll:nil];
    CHECK(_timeline.selectedItemIndexPaths.count == 3, "all three");
    NSPoint m = [self middleOf:1];
    JFWDrag(_content, _window, m, m, 0);
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:[NSSet setWithObject:[self path:1]]], "and a click selects the middle one");
}
@end
