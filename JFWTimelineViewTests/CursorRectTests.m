//
//  CursorRectTests.m
//  JFWTimelineViewTests
//
//  The resize cursors are standard cursor rects: item edges, the header column's right edge and the bottom
//  edges of resizable tracks, and the end marker's handle. These tests record what the views register.
//

#import "JFWTestSupport.h"
#import <objc/runtime.h>

static NSMutableArray<NSDictionary *> *sRegistered;   // {view, rect, cursor}

@implementation NSView (CursorRectSpy)
- (void)spy_addCursorRect:(NSRect)r cursor:(NSCursor *)c {
    [sRegistered addObject:@{ @"view": self, @"rect": [NSValue valueWithRect:r], @"cursor": c }];
    [self spy_addCursorRect:r cursor:c];
}
@end

@interface CursorDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property JFWTime duration;   // the song end; 8 s puts the end marker inside the 640 pt ruler at 50 pt/s
@property int resizeMode;     // 0: every item may be resized, 1: only the second region of a track, 2: canResizeItemAtIndexPath: is not implemented
@end
@implementation CursorDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 3; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return k == 0 ? 1 : 2; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p {
    if (p.track == 0) return JFWTimeRangeMake(3, 0);                                // a marker
    return JFWTimeRangeMake(p.item == 0 ? 1 : 6, 3);                                // regions 1...4 and 6...9
}
- (BOOL)timelineView:(JFWTimelineView *)tv canResizeItemAtIndexPath:(NSIndexPath *)p { return _resizeMode == 0 || p.item == 1; }
- (BOOL)respondsToSelector:(SEL)s { return s == @selector(timelineView:canResizeItemAtIndexPath:) && _resizeMode == 2 ? NO : [super respondsToSelector:s]; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)r forItemAtIndexPath:(NSIndexPath *)p { return p; }   // editing enabled
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:p.track == 0 ? @"m" : @"r"]; }
- (JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)tv viewForHeaderOfTrack:(NSInteger)t { return [tv makeViewWithIdentifier:@"h"]; }
- (BOOL)timelineView:(JFWTimelineView *)tv canChangeHeightOfTrack:(NSInteger)t { return t != 0; }
- (JFWTime)durationOfTimelineView:(JFWTimelineView *)tv { return _duration; }
- (BOOL)canChangeDurationOfTimelineView:(JFWTimelineView *)tv { return YES; }
@end

@interface ReadOnlyDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@end

@interface CursorRectTests : JFWTestCase
@end

@implementation CursorRectTests {
    CursorDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUp {
    [super setUp];
    _ds = [CursorDataSource new];
    _ds.duration = 8;
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 340) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 340)];
    _timeline.pixelsPerSecond = 50;
    [_timeline registerClass:[JFWTimelineMarkerView class] forIdentifier:@"m"];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    [_timeline registerClass:[JFWTimelineTrackHeaderView class] forIdentifier:@"h"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
    sRegistered = [NSMutableArray array];
    method_exchangeImplementations(class_getInstanceMethod([NSView class], @selector(addCursorRect:cursor:)),
                                   class_getInstanceMethod([NSView class], @selector(spy_addCursorRect:cursor:)));
}

- (void)tearDown {
    method_exchangeImplementations(class_getInstanceMethod([NSView class], @selector(addCursorRect:cursor:)),
                                   class_getInstanceMethod([NSView class], @selector(spy_addCursorRect:cursor:)));
    sRegistered = nil;
    [super tearDown];
}

- (NSArray<NSDictionary *> *)registeredFor:(NSView *)view {
    NSMutableArray *rects = [NSMutableArray array];
    for (NSDictionary *d in sRegistered) if (d[@"view"] == view) [rects addObject:d];
    return rects;
}

- (void)testRegionEdgesGetResizeCursorsAndMarkersDoNot {
    NSView *content = _timeline.scrollView.documentView;
    [content resetCursorRects];
    NSArray<NSDictionary *> *rects = [self registeredFor:content];
    CHECK(rects.count == 8, "two edge zones for each of the four regions and none for the marker: %lu rects", (unsigned long)rects.count);
    NSRect first = [self frameOfFirstRegion];
    BOOL foundLeft = NO, foundRight = NO;
    for (NSDictionary *d in rects) {
        NSRect r = [d[@"rect"] rectValue];
        CHECK(d[@"cursor"] == NSCursor.resizeLeftRightCursor, "item edges use the left/right resize cursor");
        CHECK(r.size.width == 8, "edge zones are 8 pt wide, got %.0f", r.size.width);
        if (fabs(r.origin.x - first.origin.x) < 0.5) foundLeft = YES;
        if (fabs(NSMaxX(r) - NSMaxX(first)) < 0.5) foundRight = YES;
    }
    CHECK(foundLeft && foundRight, "zones sit on the first region's left and right edges");
}

- (NSRect)frameOfFirstRegion { return [_timeline frameOfItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:1]]; }

- (void)testNoResizeCursorsUnlessTheDataSourceAllowsResizing {
    _ds.resizeMode = 2;   // canResizeItemAtIndexPath: not implemented: editing is on, resizing is off
    [_timeline reloadData];
    NSView *content = _timeline.scrollView.documentView;
    [content resetCursorRects];
    CHECK([self registeredFor:content].count == 0, "no resize cursors without canResizeItemAtIndexPath:");
}

- (void)testResizeCursorsOnlyOnTheItemsTheDataSourceAllows {
    _ds.resizeMode = 1;   // only each track's second region
    [_timeline reloadData];
    NSView *content = _timeline.scrollView.documentView;
    [content resetCursorRects];
    NSArray<NSDictionary *> *rects = [self registeredFor:content];
    CHECK(rects.count == 4, "two edge zones for each of the two second regions, got %lu", (unsigned long)rects.count);
    const NSRect firstRegion = [self frameOfFirstRegion];
    for (NSDictionary *d in rects) CHECK([d[@"rect"] rectValue].origin.x > NSMaxX(firstRegion), "none on the first regions");
}

- (void)testNoEditingMeansNoItemCursors {
    // a fresh timeline whose data source lacks setTimeRange: (the data source above implements it)
    JFWTimelineView *readOnly = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 340)];
    [readOnly registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    ReadOnlyDataSource *ro = [ReadOnlyDataSource new];
    readOnly.delegate = ro;
    readOnly.dataSource = ro;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 340) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    w.contentView = readOnly;
    [readOnly reloadData];
    NSView *c = readOnly.scrollView.documentView;
    [c resetCursorRects];
    CHECK([self registeredFor:c].count == 0, "items that cannot be edited get no resize cursors");
}

- (void)testHeaderColumnWidthEdgeAndResizableTrackBottoms {
    NSView *doc = [[_timeline valueForKey:@"headerScroll"] documentView];
    [doc resetCursorRects];
    NSArray<NSDictionary *> *rects = [self registeredFor:doc];
    int leftRight = 0, upDown = 0;
    for (NSDictionary *d in rects) {
        if (d[@"cursor"] == NSCursor.resizeLeftRightCursor) leftRight++;
        if (d[@"cursor"] == NSCursor.resizeUpDownCursor) upDown++;
    }
    CHECK(leftRight == 1, "one width strip on the column's right edge, got %d", leftRight);
    CHECK(upDown == 2, "bottom edges of the two resizable tracks (track 0 refuses), got %d", upDown);
}

- (void)testTheEndMarkersHandleHasACursorRectThatFollowsIt {
    NSView *ruler = [_timeline valueForKey:@"header"];
    [ruler resetCursorRects];
    NSArray<NSDictionary *> *rects = [self registeredFor:ruler];
    CHECK(rects.count == 1 && rects[0][@"cursor"] == NSCursor.resizeLeftRightCursor, "one left/right rect for the end handle");
    NSRect r = [rects[0][@"rect"] rectValue];
    const double lineX = floor(8 * 50);   // 8 s at 50 pt/s, in an unscrolled view
    CHECK(fabs(r.origin.x - (lineX + 1 - 2)) < 1 && r.size.width >= 16, "the rect starts at the line: %s", NSStringFromRect(r).UTF8String);
}

- (void)testNoCursorRectForAnEndHandleThatIsScrolledOutOfView {
    _ds.duration = 20;   // 1000 pt: beyond the 640 pt ruler
    [_timeline noteDurationChanged];
    NSView *ruler = [_timeline valueForKey:@"header"];
    [sRegistered removeAllObjects];
    [ruler resetCursorRects];
    CHECK([self registeredFor:ruler].count == 0, "an offscreen handle registers no (empty) cursor rect");
}

@end

@implementation ReadOnlyDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 1; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 1; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(1, 3); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
@end
