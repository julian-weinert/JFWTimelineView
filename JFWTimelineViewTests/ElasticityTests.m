//
//  ElasticityTests.m
//  JFWTimelineViewTests
//
//  The tracks rubber-band in both directions, and the track headers follow the tracks, including the bounce.
//

#import "JFWTestSupport.h"

@interface ElasticDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSInteger tracks;
@end

@implementation ElasticDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return _tracks; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 1; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(1, 3); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)tv viewForHeaderOfTrack:(NSInteger)t { return [tv makeViewWithIdentifier:@"h"]; }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return 50; }
@end

@interface ElasticityTests : JFWTestCase
@end

@implementation ElasticityTests {
    ElasticDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUpTracks:(NSInteger)n {
    _ds = [ElasticDataSource new];
    _ds.tracks = n;
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 420)];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    [_timeline registerClass:[JFWTimelineTrackHeaderView class] forIdentifier:@"h"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (void)testBothDirectionsRubberBandEvenWhenEverythingFits {
    [self setUpTracks:2];   // 100 pt of tracks in a 380 pt viewport: nothing to scroll
    CHECK(_timeline.scrollView.verticalScrollElasticity == NSScrollElasticityAllowed, "vertical bounce always allowed");
    CHECK(_timeline.scrollView.horizontalScrollElasticity == NSScrollElasticityAllowed, "horizontal too");
}

- (void)testTheHeadersFollowTheTracksDuringTheBounce {
    [self setUpTracks:12];
    NSClipView *tracks = _timeline.scrollView.contentView;
    NSClipView *headers = [[_timeline valueForKey:@"headerScroll"] contentView];
    for (NSNumber *y in @[ @(-25), @0, @60, @(220 + 30), @100 ]) {   // above the top, at rest, scrolled, below the bottom (600 - 380 = 220 is the maximum)
        [tracks scrollToPoint:NSMakePoint(0, y.doubleValue)];   // what the rubber band does: an origin outside the range (not constrained)
        [_timeline.scrollView reflectScrolledClipView:tracks];
        CHECK(tracks.bounds.origin.y == y.doubleValue, "the tracks really are outside their range: %.1f", tracks.bounds.origin.y);
        CHECK(headers.bounds.origin.y == tracks.bounds.origin.y, "headers follow at %@: %.1f vs %.1f", y, headers.bounds.origin.y, tracks.bounds.origin.y);
    }
}
@end
