//
//  LockTests.m
//  JFWTimelineViewTests
//
//  A locked item can be selected but not moved or resized: a convenience for answering NO to both permissions, with
//  a locked look (the region view draws a lock icon and darkens itself).
//

#import "JFWTestSupport.h"

@interface LockDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property NSMutableArray<NSValue *> *ranges;          // one track of regions
@property NSMutableSet<NSNumber *> *locked;           // item indices
@property BOOL implementsLocked;
@property int selectionNotifications;
@end

@implementation LockDataSource
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { return 1; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return _ranges.count; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWRangeFromValue(_ranges[p.item]); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (BOOL)timelineView:(JFWTimelineView *)tv canResizeItemAtIndexPath:(NSIndexPath *)p { return YES; }   // would allow it
- (BOOL)timelineView:(JFWTimelineView *)tv canMoveItemAtIndexPath:(NSIndexPath *)p { return YES; }     // would allow it
- (BOOL)timelineView:(JFWTimelineView *)tv isItemLockedAtIndexPath:(NSIndexPath *)p { return [_locked containsObject:@(p.item)]; }
- (BOOL)respondsToSelector:(SEL)s { return s == @selector(timelineView:isItemLockedAtIndexPath:) && !_implementsLocked ? NO : [super respondsToSelector:s]; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)r forItemAtIndexPath:(NSIndexPath *)p {
    _ranges[p.item] = JFWRangeValue(r.start, r.duration);
    return p;
}
- (void)timelineViewSelectionDidChange:(JFWTimelineView *)tv { _selectionNotifications++; }
@end

@interface LockTests : JFWTestCase
@end

@implementation LockTests {
    LockDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
    NSView *_content;
}

/// Three regions at 20 pt/s: 1...4 s (x 20...80), 6...9 s (x 120...180), 11...14 s (x 220...280). The middle one is locked.
- (void)setUp {
    [super setUp];
    _ds = [LockDataSource new];
    _ds.ranges = [@[ JFWRangeValue(1, 3), JFWRangeValue(6, 3), JFWRangeValue(11, 3) ] mutableCopy];
    _ds.locked = [NSMutableSet setWithObject:@1];
    _ds.implementsLocked = YES;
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
- (JFWTimeRange)range:(NSInteger)i { return JFWRangeFromValue(_ds.ranges[i]); }

- (void)dragItem:(NSInteger)i fromFraction:(double)f by:(double)dx {
    NSRect r = [_timeline frameOfItemAtIndexPath:[self path:i]];
    NSPoint a = NSMakePoint(NSMinX(r) + r.size.width * f, NSMidY(r));
    JFWDrag(_content, _window, a, NSMakePoint(a.x + dx, a.y), 0);
}

- (void)testTheViewKnowsItIsLocked {
    CHECK(((JFWTimelineItemView *)[_timeline viewForItemAtIndexPath:[self path:1]]).locked, "the locked item's view is locked");
    CHECK(!((JFWTimelineItemView *)[_timeline viewForItemAtIndexPath:[self path:0]]).locked, "the others are not");
}

- (void)testALockedItemCannotBeMoved {
    [self dragItem:1 fromFraction:0.5 by:40];
    CHECK(JFWTimeRangeEqual([self range:1], JFWTimeRangeMake(6, 3)), "unchanged");
    [self dragItem:0 fromFraction:0.5 by:40];
    CHECK(fabs([self range:0].start - 3) < 0.02, "an unlocked one moves by 2 s");
}

- (void)testALockedItemCannotBeResizedAndItsEdgesAreJustEdges {
    [self dragItem:1 fromFraction:0.98 by:40];   // the right edge
    CHECK(JFWTimeRangeEqual([self range:1], JFWTimeRangeMake(6, 3)), "neither resized nor moved");
    [self dragItem:0 fromFraction:0.98 by:40];
    CHECK(fabs([self range:0].duration - 5) < 0.02 && fabs([self range:0].start - 1) < 0.01, "an unlocked one resizes: 5 s long");
}

- (void)testALockedItemCanStillBeSelected {
    _ds.selectionNotifications = 0;
    [self dragItem:1 fromFraction:0.5 by:0];     // a click
    CHECK([_timeline.selectedItemIndexPaths isEqualToSet:[NSSet setWithObject:[self path:1]]] && _ds.selectionNotifications == 1, "selected by a click");
    [self dragItem:1 fromFraction:0.5 by:40];    // and the drag still selects it
    CHECK([_timeline.selectedItemIndexPaths containsObject:[self path:1]], "still selected after a refused drag");
}

- (void)testSelectedLockedItemsStayWhileTheOthersMove {
    _timeline.selectedItemIndexPaths = [NSSet setWithObjects:[self path:1], [self path:2], nil];
    [self dragItem:2 fromFraction:0.5 by:40];
    CHECK(JFWTimeRangeEqual([self range:1], JFWTimeRangeMake(6, 3)), "the locked one stays");
    CHECK(fabs([self range:2].start - 13) < 0.02, "the other moved by 2 s");
}

- (void)testUnlockingAfterReloadingTheItem {
    [_ds.locked removeAllObjects];
    [_timeline reloadItemAtIndexPath:[self path:1]];
    CHECK(!((JFWTimelineItemView *)[_timeline viewForItemAtIndexPath:[self path:1]]).locked, "the view is unlocked after reloading the item");
    [self dragItem:1 fromFraction:0.5 by:40];
    CHECK(fabs([self range:1].start - 8) < 0.02, "and it moves");
    [_ds.locked addObject:@1];
    [_timeline reloadItemAtIndexPath:[self path:1]];
    CHECK(((JFWTimelineItemView *)[_timeline viewForItemAtIndexPath:[self path:1]]).locked, "locked again");
}

- (void)testNothingIsLockedWithoutTheMethod {
    _ds.implementsLocked = NO;
    [_timeline reloadData];
    CHECK(!((JFWTimelineItemView *)[_timeline viewForItemAtIndexPath:[self path:1]]).locked, "not locked");
    [self dragItem:1 fromFraction:0.5 by:40];
    CHECK(fabs([self range:1].start - 8) < 0.02, "it moves");
}

/// The region view's locked look: darker, with a lock icon left of the title.
- (void)testALockedRegionIsDarkerAndShowsALockIcon {
    JFWTimelineRegionView *view = [[JFWTimelineRegionView alloc] initWithFrame:NSMakeRect(0, 0, 200, 60)];
    view.title = @"Locked";
    NSColor *(^pixel)(JFWTimelineRegionView *, NSInteger, NSInteger) = ^NSColor *(JFWTimelineRegionView *v, NSInteger x, NSInteger y) {
        NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
        [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
        const double scale = rep.pixelsWide / v.bounds.size.width;
        return [[rep colorAtX:(NSInteger)(x * scale) y:(NSInteger)(y * scale)] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    };
    NSColor *bodyOpen = pixel(view, 100, 45), *stripOpen = pixel(view, 100, 3), *iconSpotOpen = pixel(view, 8, 9);
    view.locked = YES;
    NSColor *bodyLocked = pixel(view, 100, 45), *stripLocked = pixel(view, 100, 3), *iconSpotLocked = pixel(view, 8, 9);
    CHECK(bodyLocked.brightnessComponent < bodyOpen.brightnessComponent - 0.02, "the body is darker: %.3f vs %.3f", bodyLocked.brightnessComponent, bodyOpen.brightnessComponent);
    CHECK(stripLocked.brightnessComponent < stripOpen.brightnessComponent - 0.02, "so is the title strip");
    CHECK(iconSpotLocked.brightnessComponent < stripLocked.brightnessComponent - 0.2 && iconSpotOpen.brightnessComponent > 0.4,
          "a dark lock icon sits at the left of the strip: %.3f on a strip of %.3f", iconSpotLocked.brightnessComponent, stripLocked.brightnessComponent);
}
@end
