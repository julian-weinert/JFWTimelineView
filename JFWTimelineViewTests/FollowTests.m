//
//  FollowTests.m
//  JFWTimelineViewTests
//
//  Following the playhead: the user's setting (followsPlayhead), auto follow, and the playback session (playing).
//  Scrolling horizontally during playback stops following without changing the setting.
//

#import "JFWTestSupport.h"

@interface FollowDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@end

@implementation FollowDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 3; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 1; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(1, 3); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return 200; }   // taller than the viewport: vertical scrolling is possible
@end

@interface FollowTests : JFWTestCase
@end

@implementation FollowTests {
    FollowDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
    int _kvoCount;
}

- (void)setUp {
    [super setUp];
    _ds = [FollowDataSource new];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 420)];
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (double)offsetX { return _timeline.scrollView.contentView.bounds.origin.x; }

/// A scroll wheel event as the trackpad sends it: direct (fingers down) or its inertia (a momentum phase), moving
/// sideways and/or vertically.
- (NSEvent *)scrollEventWithMomentum:(BOOL)momentum sideways:(BOOL)sideways vertically:(BOOL)vertically {
    CGEventRef cg = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, vertically ? -20 : 0, sideways ? -20 : 0);
    CGEventSetIntegerValueField(cg, kCGScrollWheelEventScrollPhase, momentum ? 0 : kCGScrollPhaseChanged);
    CGEventSetIntegerValueField(cg, kCGScrollWheelEventMomentumPhase, momentum ? kCGMomentumScrollPhaseContinue : 0);
    CGEventSetIntegerValueField(cg, kCGScrollWheelEventIsContinuous, 1);
    NSEvent *e = [NSEvent eventWithCGEvent:cg];
    CFRelease(cg);
    return e;
}

/// What the user's scroll does while fingers are down (`inertia` NO) or the momentum goes on (YES): the scroll view
/// moves the clip view. The event is sideways if x changes, vertical if y does.
- (void)scrollsToX:(double)x y:(double)y inertia:(BOOL)inertia {
    NSClipView *clip = _timeline.scrollView.contentView;
    const BOOL sideways = x != clip.bounds.origin.x, vertically = y != clip.bounds.origin.y;
    [_timeline handleScrollWheelEvent:[self scrollEventWithMomentum:inertia sideways:sideways vertically:vertically] passingOn:^{
        [clip scrollToPoint:NSMakePoint(x, y)];
        [self->_timeline.scrollView reflectScrolledClipView:clip];
    }];
}

/// The user scrolls directly.
- (void)userScrollsToX:(double)x y:(double)y {
    [self scrollsToX:x y:y inertia:NO];
}

/// Moves the playhead far enough right to leave the viewport, as playback eventually does. Returns whether it scrolled.
- (BOOL)playheadMovesPastTheViewport {
    const double before = self.offsetX;
    _timeline.currentTime = _timeline.currentTime + 30;   // 1800 pt further
    return self.offsetX != before;
}

- (void)testManualFollowScrollsOnSeekingEvenWithoutPlayback {
    _timeline.followsPlayhead = YES;
    CHECK(_timeline.following, "following when enabled");
    CHECK([self playheadMovesPastTheViewport], "the view follows a seek");
}

- (void)testNotFollowingByDefault {
    CHECK(!_timeline.followsPlayhead && !_timeline.autoFollowsPlayhead && !_timeline.playing && !_timeline.following, "all off by default");
    CHECK(![self playheadMovesPastTheViewport], "the view stays");
}

- (void)testScrollingDuringPlaybackStopsFollowingButKeepsTheSetting {
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    CHECK(_timeline.following && [self playheadMovesPastTheViewport], "following during playback");
    [self userScrollsToX:0 y:0];
    CHECK(!_timeline.following, "the user's scroll stops following");
    CHECK(_timeline.followsPlayhead, "the setting itself is untouched");
    CHECK(![self playheadMovesPastTheViewport], "the view no longer follows");
    _timeline.playing = NO;
    CHECK(_timeline.following && _timeline.followsPlayhead, "after playback the setting applies again");
    CHECK([self playheadMovesPastTheViewport], "and follows a seek again");
}

- (void)testAutoFollowStartsFollowingWithPlaybackWhateverTheSetting {
    _timeline.followsPlayhead = NO;
    _timeline.autoFollowsPlayhead = YES;
    CHECK(!_timeline.following, "not following while stopped: the user's setting rules outside playback");
    CHECK(![self playheadMovesPastTheViewport], "seeking does not scroll");
    _timeline.playing = YES;
    CHECK(_timeline.following && [self playheadMovesPastTheViewport], "playback starts following");
    _timeline.playing = NO;
    CHECK(!_timeline.following && !_timeline.followsPlayhead, "stopped: back to the setting (off), which was never changed");
}

- (void)testScrollingStopsAutoFollowToo {
    _timeline.autoFollowsPlayhead = YES;
    _timeline.playing = YES;
    [self userScrollsToX:100 y:0];
    CHECK(!_timeline.following && ![self playheadMovesPastTheViewport], "scrolled away: not following although auto follow is on");
}

- (void)testWithoutAutoFollowPlaybackFollowsTheSetting {
    _timeline.playing = YES;
    CHECK(!_timeline.following && ![self playheadMovesPastTheViewport], "setting off, auto off: no following");
    _timeline.followsPlayhead = YES;   // enabled during playback
    CHECK(_timeline.following && [self playheadMovesPastTheViewport], "enabled during playback: follows");
}

- (void)testEnablingAfterScrollingAwayResumesFollowing {
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    [self userScrollsToX:100 y:0];
    CHECK(!_timeline.following, "stopped");
    _timeline.followsPlayhead = YES;   // the Follow control clicked on again
    CHECK(_timeline.following && [self playheadMovesPastTheViewport], "resumed");
}

- (void)testTurningFollowOffDuringAutoFollowedPlaybackStopsIt {
    _timeline.autoFollowsPlayhead = YES;
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    _timeline.followsPlayhead = NO;
    CHECK(!_timeline.following && ![self playheadMovesPastTheViewport], "an explicit off wins over auto follow during this playback");
    _timeline.playing = NO;
    CHECK(!_timeline.followsPlayhead && !_timeline.following, "and stays off afterwards");
    _timeline.playing = YES;
    CHECK(_timeline.following, "but auto follow starts the next playback following again");
}

- (void)testEveryPlaybackStartsAFreshSession {
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    [self userScrollsToX:100 y:0];
    CHECK(!_timeline.following, "stopped by the scroll");
    _timeline.playing = NO;
    _timeline.playing = YES;
    CHECK(_timeline.following, "scrolling away only lasts for one playback");
}

- (void)testProgrammaticAndVerticalScrollsDoNotStopFollowing {
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    [_timeline scrollTimeToVisible:50];
    CHECK(_timeline.following, "scrollTimeToVisible: is not the user");
    _timeline.pixelsPerSecond = 120;
    CHECK(_timeline.following, "zooming is not scrolling");
    [self userScrollsToX:self.offsetX y:50];   // vertical only
    CHECK(_timeline.following, "a vertical scroll does not stop following");
    _window.contentView.frame = NSMakeRect(0, 0, 700, 380);
    CHECK(_timeline.following, "neither does resizing");
    [self userScrollsToX:self.offsetX + 40 y:0];
    CHECK(!_timeline.following, "a horizontal scroll does");
}

- (void)testScrollingOutsidePlaybackChangesNothing {
    _timeline.followsPlayhead = YES;
    [self userScrollsToX:100 y:0];
    CHECK(_timeline.following && _timeline.followsPlayhead, "no playback: scrolling is free and following stays enabled");
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context { _kvoCount++; }

- (void)testFollowingIsKeyValueObservable {
    [_timeline addObserver:self forKeyPath:@"following" options:0 context:NULL];
    _timeline.followsPlayhead = YES;
    CHECK(_kvoCount >= 1, "enabling is observed");
    _kvoCount = 0;
    _timeline.playing = YES;
    _kvoCount = 0;
    [self userScrollsToX:100 y:0];
    CHECK(_kvoCount >= 1 && !_timeline.following, "the scroll that stops following is observed");
    _kvoCount = 0;
    _timeline.playing = NO;
    CHECK(_kvoCount >= 1 && _timeline.following, "and so is the end of playback restoring it");
    [_timeline removeObserver:self forKeyPath:@"following"];
}

- (void)testInertiaDoesNotStopFollowing {
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    [self scrollsToX:100 y:0 inertia:YES];   // momentum of an earlier gesture
    CHECK(_timeline.following, "inertia does not stop following");
    [self userScrollsToX:150 y:0];           // a finger on the trackpad again
    CHECK(!_timeline.following, "a direct event does");
}

- (void)testScrollingNotCausedByAnEventDoesNotStopFollowing {
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    NSClipView *clip = _timeline.scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(100, 0)];   // like the springing back of the rubber band: no event
    [_timeline.scrollView reflectScrolledClipView:clip];
    CHECK(_timeline.following, "no event, no user: following goes on");
}

/// Scroll views may move the content later than the event that asked for it (responsive scrolling): the event is what
/// stops following, wherever the scrolling happens.
- (void)testTheEventStopsFollowingEvenIfTheContentMovesLater {
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    [_timeline handleScrollWheelEvent:[self scrollEventWithMomentum:NO sideways:YES vertically:NO] passingOn:^{ /* the scroll view moves the content later */ }];
    CHECK(!_timeline.following, "stopped by the event itself");
}

- (void)testAVerticalDirectEventDoesNotStopFollowing {
    _timeline.followsPlayhead = YES;
    _timeline.playing = YES;
    [_timeline handleScrollWheelEvent:[self scrollEventWithMomentum:NO sideways:NO vertically:YES] passingOn:^{}];
    CHECK(_timeline.following, "vertical scrolling leaves following alone");
    [_timeline handleScrollWheelEvent:[self scrollEventWithMomentum:NO sideways:YES vertically:YES] passingOn:^{}];   // equal parts: mainly sideways counts
    CHECK(!_timeline.following, "a diagonal swipe that is as much sideways as vertical does");
}
@end
