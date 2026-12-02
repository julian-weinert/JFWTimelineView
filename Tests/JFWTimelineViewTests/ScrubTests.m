//
//  ScrubTests.m
//  JFWTimelineViewTests
//
//  Scrubbing in the ruler snaps to item edges, except while the drag runs past the track area and scrolls
//  the view; that decision never touches the public snapsToGrid property.
//

#import "JFWTestSupport.h"

@interface ScrubDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property JFWTime lastScrub;
@end

@implementation ScrubDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 1; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 1; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(34.9, 3); }   // an edge at 34.9 s
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (void)timelineView:(JFWTimelineView *)tv requestedScrubTime:(JFWTime)t { _lastScrub = t; }
@end

@interface KVOCounter : NSObject
@property int count;
@end
@implementation KVOCounter
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context { _count++; }
@end

@interface ScrubTests : JFWTestCase
@end

@implementation ScrubTests {
    ScrubDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUp {
    [super setUp];
    _ds = [ScrubDataSource new];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 700, 300) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 700, 300)];
    _timeline.pixelsPerSecond = 20;
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (void)testScrubbingInsideTheViewportSnapsToAnItemEdge {
    [_timeline scrubToHeaderX:34.95 * 20 modifierFlags:0];
    CHECK(fabs(_ds.lastScrub - 34.9) < 1e-9, "snaps to the edge at 34.9, got %.3f", _ds.lastScrub);
}

- (void)testNoSnappingWhileTheDragScrollsTheView {
    const double viewportWidth = _timeline.scrollView.contentSize.width;
    [_timeline scrubToHeaderX:viewportWidth + 1 modifierFlags:0];   // past the right edge: the view scrolls by half a point
    CHECK(fabs(_ds.lastScrub - 34.9) > 1e-6, "must not snap while scrolling, got %.3f", _ds.lastScrub);
    CHECK(_timeline.snapsToGrid == YES, "snapsToGrid is untouched");
    [_timeline scrubToHeaderX:34.95 * 20 - _timeline.scrollOffsetX modifierFlags:0];
    CHECK(fabs(_ds.lastScrub - 34.9) < 1e-9, "snapping resumes once the pointer is back inside, got %.3f", _ds.lastScrub);
}

- (void)testSnapsToGridIsNeverWritten {
    KVOCounter *counter = [KVOCounter new];
    [_timeline addObserver:counter forKeyPath:@"snapsToGrid" options:0 context:NULL];
    [_timeline scrubToHeaderX:_timeline.scrollView.contentSize.width + 30 modifierFlags:0];
    [_timeline removeObserver:counter forKeyPath:@"snapsToGrid"];
    CHECK(counter.count == 0, "observers saw %d changes of snapsToGrid; the scrub must not write it", counter.count);
}

@end
