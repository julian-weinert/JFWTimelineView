//
//  PlayheadTests.m
//  JFWTimelineViewTests
//
//  The playhead line is one layer over the whole track area, floating and sinking tracks included, positioned from
//  the scroll offset and hidden while the playhead is out of view.
//

#import "JFWTestSupport.h"

@interface PlayheadDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@end

@implementation PlayheadDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 6; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 0; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(0, 1); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return nil; }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return 50; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackFloats:(NSInteger)t { return t == 0; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackSinks:(NSInteger)t { return t == 5; }
@end

@interface PlayheadTests : JFWTestCase
@end

@implementation PlayheadTests {
    PlayheadDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUp {
    [super setUp];
    _ds = [PlayheadDataSource new];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 420)];
    _timeline.pixelsPerSecond = 60;
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}

- (CALayer *)line { return [_timeline valueForKey:@"playheadLine"]; }

- (void)testOneLayerSpansTheWholeTrackArea {
    _timeline.currentTime = 2;                 // x = 120 in the content
    CALayer *line = self.line;
    NSRect area = _timeline.scrollView.frame;
    CHECK(!line.hidden, "visible");
    CHECK(fabs(line.frame.origin.x - (area.origin.x + 120)) < 0.5 && line.frame.size.width == 1, "at the playhead's x: %@", NSStringFromRect(NSRectFromCGRect(line.frame)));
    CHECK(fabs(line.frame.size.height - _timeline.scrollView.contentSize.height) < 0.5, "as tall as the track area, strips included: %.0f vs %.0f", line.frame.size.height, _timeline.scrollView.contentSize.height);
    // No band's content has a line of its own any more.
    NSView *content = _timeline.scrollView.documentView;
    for (CALayer *l in content.layer.sublayers) CHECK(!(l.zPosition == 1 && l.frame.size.width == 1 && !l.hidden), "no playhead layer in the document");
}

- (void)testItFollowsScrollingAndZoom {
    _timeline.currentTime = 10;                // x = 600
    _timeline.pixelsPerSecond = 120;           // x = 1200
    NSClipView *clip = _timeline.scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(1000, 0)];
    [_timeline.scrollView reflectScrolledClipView:clip];
    CHECK(fabs(self.line.frame.origin.x - (_timeline.scrollView.frame.origin.x + 200)) < 0.5, "scrolled by 1000: the line sits 200 pt into the track area: %.1f", self.line.frame.origin.x);
}

- (void)testItIsHiddenOutsideTheVisibleTimeAndShownAgain {
    _timeline.currentTime = 100;               // x = 6000, far right of the 640 pt viewport
    CHECK(self.line.hidden, "hidden while the playhead is beyond the right edge");
    NSClipView *clip = _timeline.scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(5800, 0)];
    [_timeline.scrollView reflectScrolledClipView:clip];
    CHECK(!self.line.hidden, "shown when scrolled into view");
    [clip scrollToPoint:NSMakePoint(0, 0)];
    [_timeline.scrollView reflectScrolledClipView:clip];
    CHECK(self.line.hidden, "and hidden again");
}

/// Rendered through Core Animation: the line is one unbroken column over the whole track area, in whichever
/// direction layer y runs.
- (void)testTheRenderedLineIsAnUnbrokenColumn {
    _timeline.currentTime = 4;                 // x = 240
    const double scale = 2;
    const size_t w = (size_t)(_timeline.bounds.size.width * scale), h = (size_t)(_timeline.bounds.size.height * scale);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    CGContextScaleCTM(ctx, scale, scale);
    [_timeline.layer renderInContext:ctx];
    const uint8_t *px = CGBitmapContextGetData(ctx);
    const NSRect area = _timeline.scrollView.frame;
    const size_t col = (size_t)((area.origin.x + 240 + 0.5) * scale);
    size_t bright = 0, longestRun = 0, run = 0;
    for (size_t row = 0; row < h; row++) {
        const uint8_t *p = px + row * w * 4 + col * 4;
        const BOOL on = p[3] > 200 && p[0] > 200 && p[1] > 200 && p[2] > 200;
        run = on ? run + 1 : 0;
        longestRun = MAX(longestRun, run);
        if (on) bright++;
    }
    const size_t expected = (size_t)(_timeline.scrollView.contentSize.height * scale);
    CHECK(bright >= expected - 2 && bright <= expected + 2, "as many bright pixels as the track area is tall: %zu vs %zu", bright, expected);
    CHECK(longestRun == bright, "all in one run, no gaps between the bands: longest %zu of %zu", longestRun, bright);
    CGContextRelease(ctx);
}
@end
