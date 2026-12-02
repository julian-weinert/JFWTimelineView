//
//  ReusePoolTests.m
//  JFWTimelineViewTests
//
//  The reuse queues keep at most max(48, 2 x the views in use): a dense timeline reuses its views on scroll and
//  reload, and the surplus is released when few views are in use.
//

#import "JFWTestSupport.h"

static int sRegionInits;

@interface CountingRegion : JFWTimelineRegionView
@end
@implementation CountingRegion
- (instancetype)initWithFrame:(NSRect)f { sRegionInits++; return [super initWithFrame:f]; }
@end

@interface PoolDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSInteger items;
@end
@implementation PoolDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 1; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return _items; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(p.item * 1.0, 0.8); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
@end

@interface ReusePoolTests : JFWTestCase
@end

@implementation ReusePoolTests {
    PoolDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

/// One track at 4 pt/s in an 800 pt view: 200 s are visible, so about 200 items at once.
- (void)setUpWithItems:(NSInteger)items {
    sRegionInits = 0;
    _ds = [PoolDataSource new];
    _ds.items = items;
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 200) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 200)];
    _timeline.pixelsPerSecond = 4;
    [_timeline registerClass:[CountingRegion class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (NSUInteger)poolSize { return [[[_timeline valueForKey:@"reuseQueues"] objectForKey:@"r"] count]; }
- (NSUInteger)liveViews { return [[_timeline valueForKey:@"visibleViews"] count]; }

- (void)scrollBackAndForth {
    NSClipView *clip = _timeline.scrollView.contentView;
    for (int round = 0; round < 3; round++) {
        [clip scrollToPoint:NSMakePoint(400, 0)];
        [_timeline.scrollView reflectScrolledClipView:clip];
        [clip scrollToPoint:NSMakePoint(0, 0)];
        [_timeline.scrollView reflectScrolledClipView:clip];
    }
}

- (void)testAdenseTimelineReusesViewsWhileScrolling {
    [self setUpWithItems:400];
    CHECK(self.liveViews > 150, "well over 48 items visible, got %lu", (unsigned long)self.liveViews);
    int created = sRegionInits;
    [self scrollBackAndForth];
    CHECK(sRegionInits - created <= 2, "scrolling reuses views, but %d new ones were allocated", sRegionInits - created);
}

- (void)testReloadingReusesThePooledViews {
    [self setUpWithItems:400];
    int created = sRegionInits;
    [_timeline reloadData];
    [_timeline reloadData];
    CHECK(sRegionInits - created == 0, "two full reloads allocated %d views", sRegionInits - created);
}

- (void)testThePoolShrinksWhenFewViewsAreInUse {
    [self setUpWithItems:400];
    _timeline.pixelsPerSecond = 200;
    CHECK(self.liveViews < 20, "zoomed in: only a few views in use, got %lu", (unsigned long)self.liveViews);
    CHECK(self.poolSize <= 48, "the pool shrinks to the floor of 48, got %lu", (unsigned long)self.poolSize);
}

- (void)testTheCapFollowsTheContentWhenItemsAreAddedAtRuntime {
    [self setUpWithItems:30];
    CHECK(self.liveViews == 30, "30 views for 30 items, got %lu", (unsigned long)self.liveViews);
    _ds.items = 400;
    [_timeline reloadData];
    CHECK(self.liveViews > 150, "the grown timeline shows about 200 views, got %lu", (unsigned long)self.liveViews);
    int created = sRegionInits;
    [self scrollBackAndForth];
    CHECK(sRegionInits - created <= 2, "after growing at runtime scrolling still reuses (%d new)", sRegionInits - created);
    _ds.items = 30;
    [_timeline reloadData];
    CHECK(self.poolSize <= 60, "with 30 views in use the pool is at most max(48, 60) = 60, got %lu", (unsigned long)self.poolSize);
}

@end
