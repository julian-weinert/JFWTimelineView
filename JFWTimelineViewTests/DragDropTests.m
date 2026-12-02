//
//  DragDropTests.m
//  JFWTimelineViewTests
//
//  AppDelegate-style drag and drop for crossing the view boundary: drops are validated on every dragging update and
//  accepted on release only after a yes; without both methods the timeline registers for nothing; items can be dragged
//  out when the data source has writers for them.
//

#import "JFWTestSupport.h"

#import <objc/runtime.h>

#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-protocol-property-synthesis"

/// A minimal dragging info: a location in window coordinates and a pasteboard.
@interface FakeDraggingInfo : NSObject <NSDraggingInfo>
@property (nonatomic) NSPoint draggingLocation;
@property (nonatomic, strong) NSPasteboard *draggingPasteboard;
@end
@implementation FakeDraggingInfo
- (NSDragOperation)draggingSourceOperationMask { return NSDragOperationCopy | NSDragOperationMove; }
- (NSWindow *)draggingDestinationWindow { return nil; }
- (NSInteger)draggingSequenceNumber { return 1; }
- (id)draggingSource { return nil; }
@end

/// A real dragging session would wait for mouse events from the window server, so the tests record the request instead.
static NSArray<NSDraggingItem *> *sSessionItems;
@implementation NSView (DraggingSessionSpy)
- (NSDraggingSession *)spy_beginDraggingSessionWithItems:(NSArray<NSDraggingItem *> *)items event:(NSEvent *)event source:(id<NSDraggingSource>)source {
    sSessionItems = items;
    return nil;
}
@end

@interface DropDataSource : NSObject <JFWTimelineViewDataSource, JFWTimelineViewDelegate>
@property BOOL implementsValidate, implementsAccept, implementsWriter;
@property NSDragOperation answer;                   // what validation returns
@property NSInteger retargetTrack;                  // -1: leave the proposal alone
@property JFWTime retargetTime;                     // < 0: leave it alone
@property NSMutableArray<NSArray *> *proposals;     // {track, time} for every validation
@property NSMutableArray<NSArray *> *accepted;      // {track, time} for every accept
@property BOOL acceptResult;
@property int writerRequests, rangeSets, tracksReads;
@end

@implementation DropDataSource
- (instancetype)init {
    self = [super init];
    _implementsValidate = _implementsAccept = YES;
    _answer = NSDragOperationCopy;
    _retargetTrack = -1;
    _retargetTime = -1;
    _acceptResult = YES;
    _proposals = [NSMutableArray array];
    _accepted = [NSMutableArray array];
    return self;
}
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)tv { _tracksReads++; return 4; }
- (NSInteger)timelineView:(JFWTimelineView *)tv numberOfItemsInTrack:(NSInteger)k { return k == 1 ? 1 : 0; }
- (JFWTimeRange)timelineView:(JFWTimelineView *)tv timeRangeForItemAtIndexPath:(NSIndexPath *)p { return JFWTimeRangeMake(1, 3); }
- (JFWTimelineItemView *)timelineView:(JFWTimelineView *)tv viewForItemAtIndexPath:(NSIndexPath *)p { return [tv makeViewWithIdentifier:@"r"]; }
- (CGFloat)timelineView:(JFWTimelineView *)tv heightOfTrack:(NSInteger)t { return 50; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackFloats:(NSInteger)t { return t == 0; }
- (BOOL)timelineView:(JFWTimelineView *)tv trackSinks:(NSInteger)t { return t == 3; }
- (NSIndexPath *)timelineView:(JFWTimelineView *)tv setTimeRange:(JFWTimeRange)r forItemAtIndexPath:(NSIndexPath *)p { _rangeSets++; return p; }

- (NSDragOperation)timelineView:(JFWTimelineView *)tv validateDrop:(id<NSDraggingInfo>)info proposedTrack:(NSInteger *)track proposedTime:(JFWTime *)time {
    [_proposals addObject:@[ @(*track), @(*time) ]];
    if (_retargetTrack >= 0) *track = _retargetTrack;
    if (_retargetTime >= 0) *time = _retargetTime;
    return _answer;
}
- (BOOL)timelineView:(JFWTimelineView *)tv acceptDrop:(id<NSDraggingInfo>)info onTrack:(NSInteger)track atTime:(JFWTime)time {
    [_accepted addObject:@[ @(track), @(time) ]];
    return _acceptResult;
}
- (id<NSPasteboardWriting>)timelineView:(JFWTimelineView *)tv pasteboardWriterForItemAtIndexPath:(NSIndexPath *)p { _writerRequests++; return @"a region"; }

- (BOOL)respondsToSelector:(SEL)s {
    if (s == @selector(timelineView:validateDrop:proposedTrack:proposedTime:) && !_implementsValidate) return NO;
    if (s == @selector(timelineView:acceptDrop:onTrack:atTime:) && !_implementsAccept) return NO;
    if (s == @selector(timelineView:pasteboardWriterForItemAtIndexPath:) && !_implementsWriter) return NO;
    return [super respondsToSelector:s];
}
@end

@interface DragDropTests : JFWTestCase
@end

@implementation DragDropTests {
    DropDataSource *_ds;
    NSWindow *_window;
    JFWTimelineView *_timeline;
}

- (void)setUpWith:(void (^)(DropDataSource *))configure {
    _ds = [DropDataSource new];
    if (configure) configure(_ds);
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    _timeline = [[JFWTimelineView alloc] initWithFrame:NSMakeRect(0, 0, 800, 420)];
    _timeline.snapsToGrid = NO;
    _timeline.pixelsPerSecond = 60;
    [_timeline registerClass:[JFWTimelineRegionView class] forIdentifier:@"r"];
    [_timeline registerForDraggedTypes:@[ NSPasteboardTypeString ]];
    _timeline.delegate = _ds;
    _timeline.dataSource = _ds;
    _window.contentView = _timeline;
    [_timeline reloadData];
}
- (void)setUp { [super setUp]; [self setUpWith:nil]; }

- (NSView *)document { return _timeline.scrollView.documentView; }
- (FakeDraggingInfo *)infoAtDocPoint:(NSPoint)p inView:(NSView *)view {
    FakeDraggingInfo *i = [FakeDraggingInfo new];
    i.draggingLocation = [view convertPoint:p toView:nil];
    i.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
    return i;
}
- (NSArray<CALayer *> *)indicatorLayers {   // the row and the line: zPosition 99
    NSMutableArray *a = [NSMutableArray array];
    for (CALayer *l in _timeline.layer.sublayers) if (l.zPosition == 99) [a addObject:l];
    return a;
}
- (NSArray<CALayer *> *)visibleIndicators {
    NSMutableArray *a = [NSMutableArray array];
    for (CALayer *l in [self indicatorLayers]) if (!l.hidden) [a addObject:l];
    return a;
}

- (void)testNoRegistrationWithoutBothMethods {
    CHECK([[self document] registeredDraggedTypes].count > 0, "registers with both methods and registered types");
    for (int variant = 0; variant < 2; variant++) {
        [self setUpWith:^(DropDataSource *d) { d.implementsValidate = variant != 0; d.implementsAccept = variant != 1; }];
        CHECK([[self document] registeredDraggedTypes].count == 0, "variant %d: only one of the two methods: no registration", variant);
    }
    [self setUpWith:nil];
    [_timeline unregisterDraggedTypes];
    CHECK([[self document] registeredDraggedTypes].count == 0, "no types registered by the client: nothing to register");
    [_timeline registerForDraggedTypes:@[ NSPasteboardTypeFileURL ]];
    CHECK([[[self document] registeredDraggedTypes] containsObject:NSPasteboardTypeFileURL], "the client's types are the ones registered");
}

- (void)testStripsRegisterToo {
    NSView *strip = [_timeline valueForKey:@"floatContent"];
    CHECK(strip && strip.registeredDraggedTypes.count > 0, "the floating strip takes drops");
}

- (void)testValidationRunsOnEveryUpdateWithTheTrackAndTimeUnderThePointer {
    NSView *doc = [self document];
    FakeDraggingInfo *info = [self infoAtDocPoint:NSMakePoint(240, 25) inView:doc];   // time 4 s, the first scrolling track (1)
    CHECK([doc draggingEntered:info] == NSDragOperationCopy, "entering asks");
    [doc draggingUpdated:info];
    [doc draggingUpdated:info];
    CHECK(_ds.proposals.count == 3, "asked on every update: %lu", (unsigned long)_ds.proposals.count);
    CHECK([_ds.proposals.lastObject[0] integerValue] == 1 && fabs([_ds.proposals.lastObject[1] doubleValue] - 4) < 1e-6, "track 1 at 4 s, got %@", _ds.proposals.lastObject);
    [doc draggingUpdated:[self infoAtDocPoint:NSMakePoint(240, 75) inView:doc]];
    CHECK([_ds.proposals.lastObject[0] integerValue] == 2, "the next row down is track 2");
    [doc draggingUpdated:[self infoAtDocPoint:NSMakePoint(240, 900) inView:doc]];
    CHECK([_ds.proposals.lastObject[0] integerValue] == 2, "below the last scrolling row: the nearest scrolling track");
}

- (void)testThePointerOverAPinnedStripProposesATrackOfThatBand {
    NSView *top = [_timeline valueForKey:@"floatContent"], *bottom = [_timeline valueForKey:@"sinkContent"];
    [top draggingUpdated:[self infoAtDocPoint:NSMakePoint(100, 20) inView:top]];
    CHECK([_ds.proposals.lastObject[0] integerValue] == 0, "the floating strip: track 0");
    [bottom draggingUpdated:[self infoAtDocPoint:NSMakePoint(100, 20) inView:bottom]];
    CHECK([_ds.proposals.lastObject[0] integerValue] == 3, "the sinking strip: track 3");
}

- (void)testTheClientCanRetargetAndTheIndicatorFollows {
    NSView *doc = [self document];
    FakeDraggingInfo *info = [self infoAtDocPoint:NSMakePoint(240, 25) inView:doc];
    [doc draggingUpdated:info];
    CALayer *row = nil;
    for (CALayer *l in [self visibleIndicators]) if (l.frame.size.width > 100) row = l;
    CHECK(row != nil && [self visibleIndicators].count == 2, "a row highlight and a line are shown");
    const CGFloat y1 = row.frame.origin.y;
    _ds.retargetTrack = 2;
    _ds.retargetTime = 7;
    [doc draggingUpdated:info];
    for (CALayer *l in [self visibleIndicators]) if (l.frame.size.width > 100) row = l;
    CHECK(fabs(fabs(row.frame.origin.y - y1) - 50) < 0.5, "the indicator moved one row (50 pt): %.1f -> %.1f", y1, row.frame.origin.y);
    CALayer *line = nil;
    for (CALayer *l in [self visibleIndicators]) if (l.frame.size.width < 5) line = l;
    CHECK(line && fabs(line.frame.origin.x - (_timeline.scrollView.frame.origin.x + 7 * 60 - 1)) < 0.5, "and the line is at 7 s: x %.1f", line.frame.origin.x);
}

- (void)testNoneMeansNoDropAndNoIndicator {
    NSView *doc = [self document];
    _ds.answer = NSDragOperationNone;
    FakeDraggingInfo *info = [self infoAtDocPoint:NSMakePoint(240, 25) inView:doc];
    CHECK([doc draggingUpdated:info] == NSDragOperationNone, "refused");
    CHECK([self visibleIndicators].count == 0, "no indicator");
}

- (void)testAcceptOnlyAfterAYes {
    NSView *doc = [self document];
    _ds.answer = NSDragOperationNone;
    FakeDraggingInfo *info = [self infoAtDocPoint:NSMakePoint(240, 75) inView:doc];
    [doc draggingUpdated:info];
    CHECK(![doc performDragOperation:info] && _ds.accepted.count == 0, "after a no, release accepts nothing");
    _ds.answer = NSDragOperationCopy;
    [doc draggingUpdated:info];
    const int reads = _ds.tracksReads;
    CHECK([doc performDragOperation:info], "after a yes, release takes the drop");
    CHECK(_ds.accepted.count == 1 && [_ds.accepted[0][0] integerValue] == 2 && fabs([_ds.accepted[0][1] doubleValue] - 4) < 1e-6, "with the validated track and time: %@", _ds.accepted.firstObject);
    CHECK(_ds.tracksReads > reads, "and the timeline re-read the data source");
    CHECK([self visibleIndicators].count == 0, "the indicator is gone");
    CHECK(![doc performDragOperation:info] && _ds.accepted.count == 1, "a second release without a validation accepts nothing");
}

- (void)testARetargetedDropIsAcceptedWhereTheClientSaid {
    NSView *doc = [self document];
    _ds.retargetTrack = 1;
    _ds.retargetTime = 9;
    FakeDraggingInfo *info = [self infoAtDocPoint:NSMakePoint(240, 75) inView:doc];
    [doc draggingUpdated:info];
    [doc performDragOperation:info];
    CHECK([_ds.accepted.firstObject[0] integerValue] == 1 && [_ds.accepted.firstObject[1] doubleValue] == 9, "retargeted: %@", _ds.accepted.firstObject);
}

- (void)testARefusedAcceptChangesNothing {
    NSView *doc = [self document];
    _ds.acceptResult = NO;
    FakeDraggingInfo *info = [self infoAtDocPoint:NSMakePoint(240, 25) inView:doc];
    [doc draggingUpdated:info];
    const int reads = _ds.tracksReads;
    CHECK(![doc performDragOperation:info], "the client refused");
    CHECK(_ds.tracksReads == reads, "no reload");
}

- (void)testHoveringAtTheEdgeScrolls {
    NSClipView *clip = _timeline.scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(300, 0)];
    [_timeline.scrollView reflectScrolledClipView:clip];
    FakeDraggingInfo *info = [FakeDraggingInfo new];
    info.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
    info.draggingLocation = [clip convertPoint:NSMakePoint(4, 100) toView:nil];
    [[self document] draggingUpdated:info];
    CHECK(_timeline.scrollView.contentView.bounds.origin.x < 300, "scrolled left: %.1f", _timeline.scrollView.contentView.bounds.origin.x);
}

#pragma mark Dragging out

- (void)swapSessionSpy {
    method_exchangeImplementations(class_getInstanceMethod([NSView class], @selector(beginDraggingSessionWithItems:event:source:)),
                                   class_getInstanceMethod([NSView class], @selector(spy_beginDraggingSessionWithItems:event:source:)));
}

- (void)dragRegionOutOfTheTimeline {
    NSRect f = [_timeline frameOfItemAtIndexPath:[NSIndexPath indexPathForItem:0 inTrack:1]];
    NSView *doc = [self document];
    NSPoint from = NSMakePoint(NSMidX(f), NSMidY(f));
    NSPoint far = NSMakePoint(from.x + 100, from.y - 3000);   // far above the timeline view
    [doc mouseDown:JFWMouseEvent(NSEventTypeLeftMouseDown, [doc convertPoint:from toView:nil], _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, [doc convertPoint:NSMakePoint(from.x + 30, from.y) toView:nil], _window, 0)];
    [doc mouseDragged:JFWMouseEvent(NSEventTypeLeftMouseDragged, [doc convertPoint:far toView:nil], _window, 0)];
    [doc mouseUp:JFWMouseEvent(NSEventTypeLeftMouseUp, [doc convertPoint:far toView:nil], _window, 0)];
}

- (void)testLeavingTheTimelineWithAWriterStartsADragOutInsteadOfAMove {
    [self setUpWith:^(DropDataSource *d) { d.implementsWriter = YES; }];
    sSessionItems = nil;
    [self swapSessionSpy];
    [self dragRegionOutOfTheTimeline];
    [self swapSessionSpy];
    CHECK(_ds.writerRequests >= 1, "the writer was asked for the dragged item");
    CHECK(sSessionItems.count == 1 && [sSessionItems[0].item isEqual:@"a region"], "one dragging item, with the writer's payload");
    CHECK(_ds.rangeSets == 0, "the timeline's own move was cancelled");
}

- (void)testWithoutWritersTheMoveGoesOn {
    [self setUpWith:^(DropDataSource *d) { d.implementsWriter = NO; }];
    sSessionItems = nil;
    [self swapSessionSpy];
    [self dragRegionOutOfTheTimeline];
    [self swapSessionSpy];
    CHECK(sSessionItems == nil, "no session");
    CHECK(_ds.writerRequests == 0 && _ds.rangeSets == 1, "an ordinary move: %d writer requests, %d range sets", _ds.writerRequests, _ds.rangeSets);
}
@end
