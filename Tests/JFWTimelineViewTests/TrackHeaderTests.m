//
//  TrackHeaderTests.m
//  JFWTimelineViewTests
//
//  The optional track header column: header views only for visible tracks (reused), a header scroll view that
//  follows the tracks, wheel events routed to the main scroll view, and a clamped, KVO-visible width.
//

#import "JFWTestSupport.h"
#import <objc/runtime.h>

static int sHeaderInits;

@interface CountingHeader : JFWTimelineTrackHeaderView
@end
@implementation CountingHeader
- (instancetype)initWithFrame:(NSRect)f { sHeaderInits++; return [super initWithFrame:f]; }
@end

@interface HeaderDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property BOOL withHeaders;
@end
@implementation HeaderDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 12; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return 0; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(0, 1); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return nil; }
- (BOOL)respondsToSelector:(SEL)s {
    if (s == @selector(timelineView:viewForHeaderOfTrack:)) return _withHeaders;
    return [super respondsToSelector:s];
}
- (JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)tv viewForHeaderOfTrack:(NSInteger)t {
    JFWTimelineTrackHeaderView *h = [tv makeViewWithIdentifier:@"h"];
    h.title = [NSString stringWithFormat:@"Track %ld", (long)t];
    return h;
}
@end

@interface KVOWidthObserver : NSObject
@property int count;
@end
@implementation KVOWidthObserver
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context { _count++; }
@end

static NSMutableArray *sWheelReceivers;
@implementation NSScrollView (WheelSpy)
- (void)spy_scrollWheel:(NSEvent *)e { [sWheelReceivers addObject:self]; [self spy_scrollWheel:e]; }
@end

@interface TrackHeaderTests : JFWTestCase
@end

@implementation TrackHeaderTests {
    HeaderDataSource *_ds;
    NSWindow *_window;
}

- (JFWTimelineView *)makeTimelineWithHeaders:(BOOL)withHeaders {
    _ds = [HeaderDataSource new];
    _ds.withHeaders = withHeaders;
    sHeaderInits = 0;
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 340) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    JFWTimelineView *tv = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 340)];
    [tv registerClass:[CountingHeader class] forIdentifier:@"h"];
    tv.delegate = _ds;
    tv.dataSource = _ds;
    _window.contentView = tv;
    [tv reloadData];
    return tv;
}

- (NSScrollView *)headerScroll:(JFWTimelineView *)tv { return [tv valueForKey:@"headerScroll"]; }

- (NSArray<JFWTimelineTrackHeaderView *> *)visibleHeaders:(JFWTimelineView *)tv {
    NSMutableArray *headers = [NSMutableArray array];
    for (NSView *v in [self headerScroll:tv].documentView.subviews) {
        if ([v isKindOfClass:[JFWTimelineTrackHeaderView class]] && !v.hidden) [headers addObject:v];
    }
    return headers;
}

- (void)testWithoutTheDelegateMethodThereIsNoColumn {
    JFWTimelineView *tv = [self makeTimelineWithHeaders:NO];
    CHECK(tv.scrollView.frame.origin.x == 0, "the scroll view starts at x=0, got %.0f", tv.scrollView.frame.origin.x);
    CHECK([[tv valueForKey:@"headerColumn"] isHidden], "the column is hidden");
    CHECK([self visibleHeaders:tv].count == 0, "no header views");
}

- (void)testHeadersExistOnlyForVisibleTracks {
    JFWTimelineView *tv = [self makeTimelineWithHeaders:YES];
    CHECK(tv.trackHeaderWidth == 160, "the default width is 160");
    CHECK(tv.scrollView.frame.origin.x == 160, "the scroll view starts after the column, got %.0f", tv.scrollView.frame.origin.x);
    NSArray<JFWTimelineTrackHeaderView *> *visible = [self visibleHeaders:tv];
    CHECK(visible.count >= 3 && visible.count <= 5, "headers only for visible tracks (12 exist), got %lu", (unsigned long)visible.count);
    for (JFWTimelineTrackHeaderView *h in visible) {
        CHECK(fabs(h.frame.origin.y - h.track * 80) < 0.5 && h.frame.size.height == 80 && h.frame.size.width == 160,
              "header frame for track %ld: %s", (long)h.track, NSStringFromRect(h.frame).UTF8String);
    }
}

- (void)testScrollingFollowsTheTracksAndReusesHeaders {
    JFWTimelineView *tv = [self makeTimelineWithHeaders:YES];
    NSClipView *clip = tv.scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(0, 12 * 80 - clip.bounds.size.height)];
    [tv.scrollView reflectScrolledClipView:clip];
    NSScrollView *headerScroll = [self headerScroll:tv];
    CHECK(fabs(clip.bounds.origin.y - headerScroll.contentView.bounds.origin.y) < 0.01 && clip.bounds.origin.y > 100,
          "the header clip follows the tracks (%.1f / %.1f)", clip.bounds.origin.y, headerScroll.contentView.bounds.origin.y);
    NSInteger lo = 99, hi = -1;
    for (JFWTimelineTrackHeaderView *h in [self visibleHeaders:tv]) { lo = MIN(lo, h.track); hi = MAX(hi, h.track); }
    CHECK(hi == 11 && lo >= 7, "headers of the last tracks (%ld...%ld)", (long)lo, (long)hi);
    CHECK(sHeaderInits <= 9, "headers are reused, %d were created", sHeaderInits);
}

- (void)testWheelOverAHeaderGoesToTheMainScrollViewOnly {
    JFWTimelineView *tv = [self makeTimelineWithHeaders:YES];
    NSScrollView *headerScroll = [self headerScroll:tv];
    NSView *header = [self visibleHeaders:tv].firstObject;
    sWheelReceivers = [NSMutableArray array];
    Method original = class_getInstanceMethod([NSScrollView class], @selector(scrollWheel:));
    Method spy = class_getInstanceMethod([NSScrollView class], @selector(spy_scrollWheel:));
    method_exchangeImplementations(original, spy);
    CGEventRef cg = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, -60);
    NSEvent *event = [NSEvent eventWithCGEvent:cg];
    CFRelease(cg);
    [header scrollWheel:event];
    method_exchangeImplementations(original, spy);   // restore
    CHECK(sWheelReceivers.count == 1 && sWheelReceivers.firstObject == tv.scrollView, "the wheel goes to the main scroll view only (%lu receivers)", (unsigned long)sWheelReceivers.count);
    CHECK(![sWheelReceivers containsObject:headerScroll], "the header scroll view never handles wheel events itself");
}

- (void)testWidthIsClampedAndObservable {
    JFWTimelineView *tv = [self makeTimelineWithHeaders:YES];
    KVOWidthObserver *observer = [KVOWidthObserver new];
    [tv addObserver:observer forKeyPath:@"trackHeaderWidth" options:0 context:NULL];
    tv.trackHeaderWidth = 9999;
    CHECK(tv.trackHeaderWidth == 400 && tv.scrollView.frame.origin.x == 400, "clamped to the maximum 400, got %.0f", tv.trackHeaderWidth);
    tv.trackHeaderWidth = 10;
    CHECK(tv.trackHeaderWidth == 80 && tv.scrollView.frame.origin.x == 80, "clamped to the minimum 80, got %.0f", tv.trackHeaderWidth);
    CHECK(observer.count == 2, "KVO sees both changes, saw %d", observer.count);
    for (JFWTimelineTrackHeaderView *h in [self visibleHeaders:tv]) CHECK(h.frame.size.width == 80, "headers follow the width");
    [tv removeObserver:observer forKeyPath:@"trackHeaderWidth"];
}

@end
