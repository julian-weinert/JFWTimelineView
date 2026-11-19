//
//  JFWTimelineView.m
//  JFWTimeLineView
//

#import <QuartzCore/QuartzCore.h>
#import "JFWTimelineView.h"
#import "JFWTimelineView+Internal.h"
#import "JFWTimelineHeaderView.h"
#import "JFWTimelineItemMetrics.h"

#pragma mark - Layout cache

typedef struct {
    NSInteger index;   // item index as known to the data source
    JFWTime start;
    JFWTime end;
} JFWItemEntry;

/// Per-track cache of item time ranges, sorted by start time. Only numbers are cached,
/// never views, so it stays cheap for thousands of regions.
@interface JFWTrackCache : NSObject {
@public
    JFWItemEntry *entries;
    NSInteger *positionForIndex;   // item index -> position in `entries`
    NSInteger count;
    JFWTime maxLength;             // longest item (bounds the visible-range scan)
    CGFloat y;
    CGFloat height;
}
@end

@implementation JFWTrackCache
- (void)dealloc {
    free(entries);
    free(positionForIndex);
}
@end

static int JFWEntryCompare(const void *a, const void *b) {
    const JFWItemEntry *x = a, *y = b;
    if (x->start < y->start) return -1;
    if (x->start > y->start) return 1;
    if (x->index < y->index) return -1;
    return x->index > y->index;
}

#pragma mark - Drag state

typedef NS_ENUM(NSInteger, JFWDragMode) {
    JFWDragModeNone = 0,
    JFWDragModeMove,
    JFWDragModeResizeLeft,
    JFWDragModeResizeRight,
};

@interface JFWDragItem : NSObject
@property (nonatomic, strong) NSIndexPath *path;
@property (nonatomic) JFWTimeRange origRange;
@property (nonatomic) NSInteger origTrack;
@property (nonatomic) JFWTimeRange curRange;
@property (nonatomic) NSInteger curTrack;
@end
@implementation JFWDragItem
@end

#pragma mark - Content (document) view

@interface JFWTimelineContentView : NSView
@property (nonatomic, weak) JFWTimelineView *owner;
@end

// Methods of JFWTimelineView used by the content view; implemented below.
@interface JFWTimelineView (ContentViewSupport)
- (void)drawContentInRect:(NSRect)dirty;
- (void)contentMouseDown:(NSEvent *)event;
- (void)contentMouseDragged:(NSEvent *)event;
- (void)contentMouseUp:(NSEvent *)event;
- (void)contentKeyDown:(NSEvent *)event;
- (BOOL)contentHandlesZoomForScroll:(NSEvent *)event atPoint:(NSPoint)point;
- (void)contentMagnify:(NSEvent *)event atPoint:(NSPoint)point;
- (void)contentSelectAll;
- (void)contentDeleteSelection;
- (void)contentAddCursorRects;
- (void)contentMouseMoved:(NSEvent *)event;
@end

@implementation JFWTimelineContentView {
    NSTrackingArea *_tracking;
}

/// Mouse-moved tracking re-asserts the resize cursor inside an edge zone. Cursor rects alone
/// proved fragile inside an NSSplitView, whose own cursor handling can set the arrow again
/// right after ours.
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                             options:NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                               owner:self
                                            userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseMoved:(NSEvent *)e { [self.owner contentMouseMoved:e]; }

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)drawRect:(NSRect)dirtyRect { [self.owner drawContentInRect:dirtyRect]; }

/// Resize cursors are cursor rects (AppKit keeps them in sync with the mouse) rather than
/// being set from mouseMoved:, which AppKit can override at any time.
- (void)resetCursorRects {
    [super resetCursorRects];
    [self.owner contentAddCursorRects];
}

- (void)mouseDown:(NSEvent *)e    { [self.owner contentMouseDown:e]; }
- (void)mouseDragged:(NSEvent *)e { [self.owner contentMouseDragged:e]; }
- (void)mouseUp:(NSEvent *)e      { [self.owner contentMouseUp:e]; }
- (void)keyDown:(NSEvent *)e      { [self.owner contentKeyDown:e]; }
- (void)selectAll:(id)sender      { [self.owner contentSelectAll]; }
- (void)delete:(id)sender         { [self.owner contentDeleteSelection]; }

- (void)scrollWheel:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (![self.owner contentHandlesZoomForScroll:event atPoint:p]) {
        [super scrollWheel:event];
    }
}

- (void)magnifyWithEvent:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    [self.owner contentMagnify:event atPoint:p];
}

@end

#pragma mark - Playhead overlay

/// Transparent overlay (above header + tracks) holding a single layer group that is moved
/// to follow the playhead. Moving it touches only a CALayer position.
@interface JFWPlayheadView : NSView
@property (nonatomic, assign) CGFloat headerHeight;
@property (nonatomic, assign) CGFloat labelRowHeight;   // top row of the ruler (the playhead handle sits below it)
- (void)setPlayheadX:(CGFloat)x visible:(BOOL)visible;
@end

@implementation JFWPlayheadView {
    CALayer *_group;
    CALayer *_line;
    CAShapeLayer *_handle;
    BOOL _visible;
}

static const CGFloat kPlayheadGroupWidth = 17;   // odd: the 1 pt line is the centre pixel, 8 pt on each side

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        self.layer.masksToBounds = YES;

        _group = [CALayer layer];
        _group.anchorPoint = CGPointMake(0.5, 0);
        _group.hidden = YES;

        _line = [CALayer layer];
        _line.backgroundColor = [NSColor colorWithWhite:1 alpha:0.9].CGColor;

        _handle = [CAShapeLayer layer];
        _handle.fillColor = [NSColor colorWithWhite:0.96 alpha:1].CGColor;
        _handle.strokeColor = [NSColor colorWithWhite:0 alpha:0.35].CGColor;
        _handle.lineWidth = 1;

        [_group addSublayer:_line];
        [_group addSublayer:_handle];
        [self.layer addSublayer:_group];
        _headerHeight = 40;
        _labelRowHeight = JFWRulerLabelRowHeight(40);
    }
    return self;
}

- (BOOL)isFlipped { return NO; }
- (NSView *)hitTest:(NSPoint)point { return nil; }

- (void)setHeaderHeight:(CGFloat)h {
    _headerHeight = h;
    [self relayoutLayers];
}

- (void)setLabelRowHeight:(CGFloat)h {
    _labelRowHeight = h;
    [self relayoutLayers];
}

- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    [self relayoutLayers];
}

- (void)relayoutLayers {
    CGFloat h = self.bounds.size.height;
    CGFloat hh = _headerHeight;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _group.bounds = CGRectMake(0, 0, kPlayheadGroupWidth, h);
    _handle.frame = _group.bounds;
    // Wide handle with rounded top corners, sitting in the ruler's lower row, tip on the ruler's
    // bottom edge (y grows upwards).
    CGMutablePathRef path = CGPathCreateMutable();
    CGFloat top = h - _labelRowHeight, tip = h - hh + 1;   // top touches the ruler divider
    _line.frame = CGRectMake(8, 0, 1, tip + 1);   // ends at the tip, never pokes out above the handle
    CGFloat shoulder = tip + (top - tip) * 0.45;
    const CGFloat r = 3, left = 0.5, right = kPlayheadGroupWidth - 0.5, mid = (left + right) / 2;
    CGPathMoveToPoint(path, NULL, left + r, top);
    CGPathAddLineToPoint(path, NULL, right - r, top);
    CGPathAddArcToPoint(path, NULL, right, top, right, top - r, r);
    CGPathAddLineToPoint(path, NULL, right, shoulder);
    CGPathAddLineToPoint(path, NULL, mid, tip);
    CGPathAddLineToPoint(path, NULL, left, shoulder);
    CGPathAddLineToPoint(path, NULL, left, top - r);
    CGPathAddArcToPoint(path, NULL, left, top, left + r, top, r);
    CGPathCloseSubpath(path);
    _handle.path = path;
    CGPathRelease(path);
    [CATransaction commit];
}

- (void)setPlayheadX:(CGFloat)x visible:(BOOL)visible {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (visible != _visible) {
        _visible = visible;
        _group.hidden = !visible;
    }
    if (visible) {
        // The layer is centred on the line's pixel; align that to a pixel centre so it stays crisp.
        _group.position = CGPointMake(floor(x) + 0.5, 0);
    }
    [CATransaction commit];
}

@end

#pragma mark - Timeline view

@implementation JFWTimelineView {
    NSScrollView *_scrollView;
    JFWTimelineContentView *_content;
    JFWTimelineHeaderView *_header;
    JFWPlayheadView *_playhead;

    NSMutableArray<JFWTrackCache *> *_tracks;
    CGFloat _totalHeight;
    JFWTime _maxEnd;

    NSMutableDictionary<NSIndexPath *, JFWTimelineItemView *> *_visibleViews;
    NSMutableDictionary<NSString *, Class> *_registeredClasses;
    NSMutableDictionary<NSString *, NSMutableArray<JFWTimelineItemView *> *> *_reuseQueues;
    NSMutableSet<NSIndexPath *> *_selection;

    JFWDragMode _dragMode;
    NSMutableDictionary<NSIndexPath *, JFWDragItem *> *_dragItems;
    NSArray<JFWDragItem *> *_dragOrder;
    JFWDragItem *_dragAnchor;
    NSPoint _dragStart;
    BOOL _dragActive;
    BOOL _clickCollapsesSelection;

    BOOL _inLayout;
    NSUInteger _lastCursorItemCount;

    // Zoom session (pivot chosen once when zooming begins)
    BOOL _zoomSessionActive;
    JFWTime _zoomAnchorTime;
    CGFloat _zoomAnchorViewportX;
    BOOL _zoomPinToEnd;
}

@synthesize pixelsPerSecond = _pixelsPerSecond;

static const CGFloat kItemVerticalInset = 2;
static const CGFloat kEdgeGrabWidth = 8;
static const JFWTime kMinimumItemDuration = 0.05;
static const CGFloat kEditSnapPixels = 8;    // same for moving and resizing items
static const CGFloat kScrubSnapPixels = 8;   // how close (in points) the scrub position must be to a region edge to snap

#pragma mark Init

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) [self commonInit];
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    if (self) [self commonInit];
    return self;
}

- (void)commonInit {
    _pixelsPerSecond = 60;
    _minPixelsPerSecond = 2;
    _maxPixelsPerSecond = 10000;
    _defaultTrackHeight = 80;
    _headerHeight = 40;
    _minimumDuration = 60;
    _snapsToGrid = YES;

    _tracks = [NSMutableArray array];
    _visibleViews = [NSMutableDictionary dictionary];
    _registeredClasses = [NSMutableDictionary dictionary];
    _reuseQueues = [NSMutableDictionary dictionary];
    _selection = [NSMutableSet set];

    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.autoresizesSubviews = NO;
    self.wantsLayer = YES;
    self.layer.masksToBounds = YES;   // never paint outside our own frame

    _content = [[JFWTimelineContentView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    _content.owner = self;

    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scrollView.hasVerticalScroller = YES;
    _scrollView.hasHorizontalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.drawsBackground = NO;
    _scrollView.borderType = NSNoBorder;
    _scrollView.documentView = _content;
    _scrollView.contentView.postsBoundsChangedNotifications = YES;

    // The header is added *below* the scroll view. (With the header above it, the live window
    // composited the whole bottom area as empty; the header and scroll view never overlap, so
    // the order makes no visual difference.)
    _header = [[JFWTimelineHeaderView alloc] initWithFrame:NSZeroRect];
    _header.timelineView = self;
    [self addSubview:_header];
    [self addSubview:_scrollView];

    _playhead = [[JFWPlayheadView alloc] initWithFrame:NSZeroRect];
    _playhead.headerHeight = _headerHeight;
    [self addSubview:_playhead];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(clipViewBoundsDidChange:)
                                                 name:NSViewBoundsDidChangeNotification
                                               object:_scrollView.contentView];

    [self layoutManually];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)isFlipped { return YES; }

- (void)drawRect:(NSRect)dirtyRect {
    [[NSColor colorWithWhite:0.19 alpha:1] setFill];
    NSRectFill(dirtyRect);
}

#pragma mark Layout

/// Subviews are laid out by hand (autoresizesSubviews is off), on every size change.
- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    if (_scrollView) [self layoutManually];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (self.window) [self reloadData];
}

- (void)layoutManually {
    if (_inLayout) return;
    _inLayout = YES;
    NSRect b = self.bounds;
    CGFloat hh = _headerHeight;
    _scrollView.frame = NSMakeRect(0, hh, b.size.width, MAX(0, b.size.height - hh));
    _header.frame = NSMakeRect(0, 0, _scrollView.contentSize.width, hh);
    _playhead.frame = b;
    _playhead.headerHeight = hh;
    _playhead.labelRowHeight = JFWRulerLabelRowHeight(hh);
    [self updateContentSize];
    [self updateVisibleItems];
    [self updatePlayheadPosition];
    _inLayout = NO;
}

- (JFWTime)documentDuration {
    JFWTime d = _maxEnd + 5;
    id<JFWTimelineViewDataSource> ds = _dataSource;
    if ([ds respondsToSelector:@selector(durationOfTimelineView:)]) {
        d = [ds durationOfTimelineView:self];
    }
    return MAX(d, _minimumDuration);
}

- (void)updateContentSize {
    NSSize viewport = _scrollView.contentSize;
    CGFloat w = MAX(viewport.width, ceil([self documentDuration] * _pixelsPerSecond));
    CGFloat h = MAX(viewport.height, _totalHeight);
    NSSize cur = _content.frame.size;
    if (cur.width != w || cur.height != h) {
        [_content setFrameSize:NSMakeSize(w, h)];
    }
}

- (void)clipViewBoundsDidChange:(NSNotification *)note {
    [_header setNeedsDisplay:YES];
    [self updatePlayheadPosition];
    [self updateVisibleItems];
}

- (CGFloat)scrollOffsetX {
    return _scrollView.contentView.bounds.origin.x;
}

- (NSScrollView *)scrollView { return _scrollView; }

#pragma mark Properties

- (void)setDataSource:(id<JFWTimelineViewDataSource>)dataSource {
    _dataSource = dataSource;
    [self reloadData];
}

- (void)setDelegate:(id<JFWTimelineViewDelegate>)delegate {
    _delegate = delegate;
}

- (void)setHeaderHeight:(CGFloat)headerHeight {
    _headerHeight = headerHeight;
    [self layoutManually];
}

- (void)setDefaultTrackHeight:(CGFloat)h {
    _defaultTrackHeight = h;
    [self reloadData];
}

- (void)setMinimumDuration:(JFWTime)d {
    _minimumDuration = d;
    [self updateContentSize];
}

- (void)setSnapsToGrid:(BOOL)snapsToGrid { _snapsToGrid = snapsToGrid; }

- (double)pixelsPerSecond { return _pixelsPerSecond; }

- (void)setPixelsPerSecond:(double)pps {
    [self zoomToPixelsPerSecond:pps fallbackViewportX:_scrollView.contentView.bounds.size.width / 2];
}

#pragma mark Zoom pivot

/// A zoom *session* fixes the pivot when it begins and keeps it until it ends, so the view does
/// not jump around while the user keeps zooming (slider drag, pinch, scroll-wheel burst).
/// Zooming outside a session picks a fresh pivot for every call.
- (void)beginZoom {
    [self beginZoomWithFallbackViewportX:_scrollView.contentView.bounds.size.width / 2];
}

- (void)endZoom {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endZoom) object:nil];
    _zoomSessionActive = NO;
}

- (void)beginZoomWithFallbackViewportX:(CGFloat)fallbackViewportX {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endZoom) object:nil];
    [self resolveZoomAnchorTime:&_zoomAnchorTime viewportX:&_zoomAnchorViewportX pinToEnd:&_zoomPinToEnd
              fallbackViewportX:fallbackViewportX];
    _zoomSessionActive = YES;
}

/// Zoom with the automatic pivot (see -resolveZoomAnchorTime:...). `fallbackViewportX` is used
/// when no rule applies (viewport centre for the slider, the pointer for gestures).
- (void)zoomToPixelsPerSecond:(double)pps fallbackViewportX:(CGFloat)fallbackViewportX {
    if (!_zoomSessionActive) {
        JFWTime anchor;
        CGFloat vx;
        BOOL pinToEnd;
        [self resolveZoomAnchorTime:&anchor viewportX:&vx pinToEnd:&pinToEnd fallbackViewportX:fallbackViewportX];
        [self applyPixelsPerSecond:pps anchorTime:anchor viewportX:vx pinToEnd:pinToEnd];
        return;
    }
    [self applyPixelsPerSecond:pps anchorTime:_zoomAnchorTime viewportX:_zoomAnchorViewportX pinToEnd:_zoomPinToEnd];
}

/// Chooses what stays put while zooming, from the state *before* the zoom, in this order:
///  1. a selected item has an edge in view -> the edge closest to the viewport centre
///  2. the playhead is in view               -> the playhead
///  3. scrolled all the way to the start     -> stay left-aligned
///  4. scrolled all the way to the end       -> stay right-aligned
///  5. otherwise                             -> the fallback position
- (void)resolveZoomAnchorTime:(JFWTime *)time
                    viewportX:(CGFloat *)vx
                     pinToEnd:(BOOL *)pinToEnd
            fallbackViewportX:(CGFloat)fallbackViewportX {
    const NSRect vis = _scrollView.contentView.bounds;
    const CGFloat off = vis.origin.x, vw = vis.size.width;
    const CGFloat maxOff = MAX(0, _content.frame.size.width - vw);
    const double pps = _pixelsPerSecond;
    *pinToEnd = NO;

    if (_selection.count) {                             // 1. selection
        const CGFloat center = off + vw / 2;
        CGFloat bestDistance = CGFLOAT_MAX, bestX = 0;
        for (NSIndexPath *path in _selection) {
            JFWTimeRange r;
            if (![self cachedRange:&r forPath:path]) continue;
            const JFWTime edges[2] = { r.start, JFWTimeRangeEnd(r) };
            for (int i = 0; i < 2; i++) {
                CGFloat x = edges[i] * pps;
                if (x < off || x > off + vw) continue;  // only edges that are on screen
                CGFloat d = fabs(x - center);
                if (d < bestDistance) { bestDistance = d; bestX = x; }
            }
        }
        if (bestDistance < CGFLOAT_MAX) {
            *time = bestX / pps;
            *vx = bestX - off;
            return;
        }
    }

    const CGFloat playheadX = _currentTime * pps;       // 2. playhead
    if (playheadX >= off && playheadX <= off + vw) {
        *time = _currentTime;
        *vx = playheadX - off;
        return;
    }

    if (off <= 0.5) {                                   // 3. start (also: content narrower than the viewport)
        *time = 0;
        *vx = 0;
        return;
    }
    if (maxOff > 0 && off >= maxOff - 0.5) {            // 4. end
        *time = (off + vw) / pps;
        *vx = vw;
        *pinToEnd = YES;
        return;
    }

    *vx = fallbackViewportX;                            // 5. fallback
    *time = (off + fallbackViewportX) / pps;
}

- (void)setPixelsPerSecond:(double)pps anchorTime:(JFWTime)anchor atViewportX:(CGFloat)vx {
    [self applyPixelsPerSecond:pps anchorTime:anchor viewportX:vx pinToEnd:NO];
}

- (void)applyPixelsPerSecond:(double)pps anchorTime:(JFWTime)anchor viewportX:(CGFloat)vx pinToEnd:(BOOL)pinToEnd {
    pps = MIN(MAX(pps, _minPixelsPerSecond), _maxPixelsPerSecond);
    if (pps == _pixelsPerSecond) return;
    _pixelsPerSecond = pps;

    _inLayout = YES;   // coalesce: we update everything once at the end
    [self updateContentSize];
    CGFloat maxX = MAX(0, _content.frame.size.width - _scrollView.contentSize.width);
    CGFloat x = pinToEnd ? maxX : MIN(MAX(anchor * pps - vx, 0), maxX);
    NSClipView *clip = _scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(x, clip.bounds.origin.y)];
    [_scrollView reflectScrolledClipView:clip];
    _inLayout = NO;

    _content.needsDisplay = YES;
    _header.needsDisplay = YES;
    [self updateVisibleItems];
    [self updatePlayheadPosition];
}

- (JFWTimeRange)visibleTimeRange {
    NSRect vis = _scrollView.contentView.bounds;
    JFWTime t0 = vis.origin.x / _pixelsPerSecond;
    return JFWTimeRangeMake(t0, vis.size.width / _pixelsPerSecond);
}

#pragma mark Geometry

- (CGFloat)xForTime:(JFWTime)time { return time * _pixelsPerSecond; }
- (JFWTime)timeForX:(CGFloat)x { return x / _pixelsPerSecond; }

/// Index of the track containing content-space y (clamped); -1 if there are no tracks.
- (NSInteger)trackIndexAtY:(CGFloat)y {
    NSInteger n = (NSInteger)_tracks.count;
    if (n == 0) return -1;
    if (y <= 0) return 0;
    NSInteger lo = 0, hi = n - 1;
    while (lo < hi) {
        NSInteger mid = (lo + hi + 1) / 2;
        if (_tracks[mid]->y <= y) lo = mid; else hi = mid - 1;
    }
    return lo;
}

/// Exact frame of an item: its time range (at least 2 pt wide, widened symmetrically so a
/// zero-length range is centred on its time).
- (NSRect)contentFrameForRange:(JFWTimeRange)range track:(NSInteger)track {
    if (track < 0 || track >= (NSInteger)_tracks.count) return NSZeroRect;
    JFWTrackCache *c = _tracks[track];
    CGFloat x0 = round(range.start * _pixelsPerSecond);
    CGFloat x1 = round(JFWTimeRangeEnd(range) * _pixelsPerSecond);
    if (x1 - x0 < 2) { CGFloat mid = (x0 + x1) / 2; x0 = mid - 1; x1 = mid + 1; }
    return NSMakeRect(x0, c->y + kItemVerticalInset, x1 - x0, MAX(c->height - 2 * kItemVerticalInset, 1));
}

/// The frame actually given to an item view: the exact frame plus padding on both sides
/// (see JFWTimelineItemMetrics.h).
- (NSRect)viewFrameForExactFrame:(NSRect)f {
    return NSInsetRect(f, -kJFWItemPadding, 0);
}

- (BOOL)cachedRange:(JFWTimeRange *)outRange forPath:(NSIndexPath *)path {
    NSInteger t = path.jfw_track, i = path.jfw_item;
    if (t < 0 || t >= (NSInteger)_tracks.count) return NO;
    JFWTrackCache *c = _tracks[t];
    if (i < 0 || i >= c->count) return NO;
    JFWItemEntry e = c->entries[c->positionForIndex[i]];
    *outRange = JFWTimeRangeMake(e.start, e.end - e.start);
    return YES;
}

/// Frame for an item, honouring the live drag preview.
- (NSRect)contentFrameForPath:(NSIndexPath *)path {
    JFWDragItem *drag = _dragItems[path];
    if (drag && _dragActive) return [self contentFrameForRange:drag.curRange track:drag.curTrack];
    JFWTimeRange r;
    if (![self cachedRange:&r forPath:path]) return NSZeroRect;
    return [self contentFrameForRange:r track:path.jfw_track];
}

- (NSRect)frameOfItemAtIndexPath:(NSIndexPath *)indexPath {
    return [self contentFrameForPath:indexPath];
}

- (JFWTimelineItemView *)viewForItemAtIndexPath:(NSIndexPath *)indexPath {
    return _visibleViews[indexPath];
}

- (NSIndexPath *)indexPathOfItemAtPoint:(NSPoint)point {
    NSPoint p = [_content convertPoint:point fromView:self];
    return [self itemViewAtContentPoint:p].indexPath;
}

- (void)scrollTimeToVisible:(JFWTime)time {
    CGFloat x = time * _pixelsPerSecond;
    NSRect vis = _scrollView.contentView.bounds;
    if (x >= vis.origin.x && x <= NSMaxX(vis)) return;
    [self scrollToOffsetX:x - vis.size.width * 0.1];
}

- (void)scrollToOffsetX:(CGFloat)x {
    NSClipView *clip = _scrollView.contentView;
    CGFloat maxX = MAX(0, _content.frame.size.width - clip.bounds.size.width);
    x = MIN(MAX(x, 0), maxX);
    if (x == clip.bounds.origin.x) return;
    [clip scrollToPoint:NSMakePoint(x, clip.bounds.origin.y)];
    [_scrollView reflectScrolledClipView:clip];
}

#pragma mark Reuse

- (void)registerClass:(Class)regionViewClass forIdentifier:(NSString *)identifier {
    if (regionViewClass) _registeredClasses[identifier] = regionViewClass;
    else [_registeredClasses removeObjectForKey:identifier];
}

- (JFWTimelineItemView *)makeViewWithIdentifier:(NSString *)identifier {
    NSMutableArray *queue = _reuseQueues[identifier];
    JFWTimelineItemView *view = queue.lastObject;
    if (view) {
        [queue removeLastObject];
        view.hidden = NO;
        return view;
    }
    Class cls = _registeredClasses[identifier];
    if (!cls) return nil;
    view = [[cls alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    view.reuseIdentifier = identifier;
    return view;
}

- (void)recycleView:(JFWTimelineItemView *)view {
    [view prepareForReuse];
    NSString *ident = view.reuseIdentifier;
    if (!ident) {
        [view removeFromSuperview];
        return;
    }
    NSMutableArray *queue = _reuseQueues[ident];
    if (!queue) {
        queue = [NSMutableArray array];
        _reuseQueues[ident] = queue;
    }
    if (queue.count >= 48) {   // bound the pool
        [view removeFromSuperview];
        return;
    }
    view.hidden = YES;
    [queue addObject:view];
}

#pragma mark Reloading

- (void)rebuildCache {
    [_tracks removeAllObjects];
    _maxEnd = 0;
    id<JFWTimelineViewDataSource> ds = _dataSource;
    id<JFWTimelineViewDelegate> del = _delegate;
    CGFloat y = 0;
    NSInteger nTracks = ds ? [ds numberOfTracksInTimelineView:self] : 0;
    BOOL customHeights = [del respondsToSelector:@selector(timelineView:heightOfTrack:)];

    for (NSInteger t = 0; t < nTracks; t++) {
        JFWTrackCache *c = [[JFWTrackCache alloc] init];
        NSInteger n = [ds timelineView:self numberOfItemsInTrack:t];
        c->count = n;
        c->entries = n ? calloc((size_t)n, sizeof(JFWItemEntry)) : NULL;
        c->positionForIndex = n ? calloc((size_t)n, sizeof(NSInteger)) : NULL;
        for (NSInteger i = 0; i < n; i++) {
            JFWTimeRange r = [ds timelineView:self
                timeRangeForItemAtIndexPath:[NSIndexPath jfw_indexPathForItem:i inTrack:t]];
            c->entries[i] = (JFWItemEntry){ i, r.start, JFWTimeRangeEnd(r) };
            c->maxLength = MAX(c->maxLength, r.duration);
            _maxEnd = MAX(_maxEnd, JFWTimeRangeEnd(r));
        }
        if (n) {
            qsort(c->entries, (size_t)n, sizeof(JFWItemEntry), JFWEntryCompare);
            for (NSInteger k = 0; k < n; k++) c->positionForIndex[c->entries[k].index] = k;
        }
        c->y = y;
        c->height = customHeights ? [del timelineView:self heightOfTrack:t] : _defaultTrackHeight;
        y += c->height;
        [_tracks addObject:c];
    }
    _totalHeight = y;
}

- (void)reloadData {
    for (JFWTimelineItemView *v in _visibleViews.allValues) [self recycleView:v];
    [_visibleViews removeAllObjects];
    [self cancelDragState];

    [self rebuildCache];

    // Drop selections that no longer exist.
    NSMutableSet *valid = [NSMutableSet set];
    for (NSIndexPath *p in _selection) {
        JFWTimeRange r;
        if ([self cachedRange:&r forPath:p]) [valid addObject:p];
    }
    _selection = valid;

    [self updateContentSize];
    _content.needsDisplay = YES;
    [self updateVisibleItems];
    [self updatePlayheadPosition];
}

- (void)reloadItemAtIndexPath:(NSIndexPath *)indexPath {
    JFWTimelineItemView *v = _visibleViews[indexPath];
    if (v) {
        [_visibleViews removeObjectForKey:indexPath];
        [self recycleView:v];
    }
    [self rebuildCache];
    [self updateContentSize];
    _content.needsDisplay = YES;
    [self updateVisibleItems];
}

#pragma mark Visible item management

/// The heart of the reuse mechanism: work out which regions intersect the viewport, recycle
/// the views of those that left, ask the delegate for views of those that entered, and
/// position everything.
- (void)updateVisibleItems {
    if (_inLayout && !_tracks.count) return;
    id<JFWTimelineViewDelegate> del = _delegate;
    if (!del || _tracks.count == 0) {
        if (_visibleViews.count) {
            for (JFWTimelineItemView *v in _visibleViews.allValues) [self recycleView:v];
            [_visibleViews removeAllObjects];
        }
        return;
    }

    NSRect vis = _scrollView.contentView.bounds;
    NSInteger firstTrack = [self trackIndexAtY:vis.origin.y];
    NSInteger lastTrack = [self trackIndexAtY:NSMaxY(vis)];
    // Widen the window by the item padding: an item just outside it can still draw into it.
    const JFWTime margin = kJFWItemPadding / _pixelsPerSecond;
    JFWTime t0 = vis.origin.x / _pixelsPerSecond - margin;
    JFWTime t1 = NSMaxX(vis) / _pixelsPerSecond + margin;

    NSMutableSet<NSIndexPath *> *needed = [NSMutableSet set];
    for (NSInteger t = firstTrack; t <= lastTrack; t++) {
        JFWTrackCache *c = _tracks[t];
        if (c->y >= NSMaxY(vis) || c->y + c->height <= vis.origin.y) continue;
        if (c->count == 0) continue;

        // Binary search: first entry with start >= t0 - maxLength (nothing earlier can reach t0).
        JFWTime lowerStart = t0 - c->maxLength;
        NSInteger lo = 0, hi = c->count;
        while (lo < hi) {
            NSInteger mid = (lo + hi) / 2;
            if (c->entries[mid].start < lowerStart) lo = mid + 1; else hi = mid;
        }
        for (NSInteger k = lo; k < c->count && c->entries[k].start < t1; k++) {
            if (c->entries[k].end > t0) {
                [needed addObject:[NSIndexPath jfw_indexPathForItem:c->entries[k].index inTrack:t]];
            }
        }
    }

    // Recycle views that are no longer needed (but never one that is being dragged).
    NSMutableArray<NSIndexPath *> *gone = nil;
    for (NSIndexPath *p in _visibleViews) {
        if (![needed containsObject:p] && !_dragItems[p]) {
            if (!gone) gone = [NSMutableArray array];
            [gone addObject:p];
        }
    }
    for (NSIndexPath *p in gone) {
        [self recycleView:_visibleViews[p]];
        [_visibleViews removeObjectForKey:p];
    }

    // Add views for newly visible regions.
    for (NSIndexPath *p in needed) {
        if (_visibleViews[p]) continue;
        JFWTimelineItemView *v = [del timelineView:self viewForItemAtIndexPath:p];
        if (!v) continue;
        v.hidden = NO;
        v.indexPath = p;
        v.selected = [_selection containsObject:p];
        if (v.superview != _content) [self insertItemView:v];
        _visibleViews[p] = v;
    }

    // Position all of them (cheap: frame only; redraw happens only if the size changed).
    __block BOOL framesChanged = NO;
    [_visibleViews enumerateKeysAndObjectsUsingBlock:^(NSIndexPath *p, JFWTimelineItemView *v, BOOL *stop) {
        NSRect f = [self viewFrameForExactFrame:[self contentFrameForPath:p]];
        if (!NSEqualRects(v.frame, f)) { v.frame = f; framesChanged = YES; }
    }];
    if (framesChanged || gone.count || needed.count != _lastCursorItemCount) [self invalidateItemCursors];
    _lastCursorItemCount = needed.count;
}

/// Resizable items (regions) go below the fixed ones (markers), so markers are never hidden.
- (void)insertItemView:(JFWTimelineItemView *)v {
    if (v.isResizable) {
        for (NSView *sub in _content.subviews) {
            if ([sub isKindOfClass:[JFWTimelineItemView class]] && !((JFWTimelineItemView *)sub).isResizable) {
                [_content addSubview:v positioned:NSWindowBelow relativeTo:sub];
                return;
            }
        }
    }
    [_content addSubview:v];
}

#pragma mark Playhead

- (void)setCurrentTime:(JFWTime)currentTime {
    if (currentTime == _currentTime) return;
    _currentTime = currentTime;
    if (_followsPlayhead) {
        // Page-scroll when the playhead leaves the viewport. Only done when the *time* changes, so
        // the user can still scroll away freely while the playhead is idle.
        NSClipView *clip = _scrollView.contentView;
        CGFloat x = _currentTime * _pixelsPerSecond - clip.bounds.origin.x;
        if (x < 0 || x > clip.bounds.size.width) {
            [self scrollToOffsetX:_currentTime * _pixelsPerSecond - clip.bounds.size.width * 0.1];
        }
    }
    [self updatePlayheadPosition];
}

- (void)updatePlayheadPosition {
    NSClipView *clip = _scrollView.contentView;
    CGFloat viewportW = clip.bounds.size.width;
    CGFloat x = _currentTime * _pixelsPerSecond - clip.bounds.origin.x;

    [_playhead setPlayheadX:x + _scrollView.frame.origin.x visible:(x >= 0 && x <= viewportW)];
}

#pragma mark Scrubbing

/// Nearest item start/end (any track) within `threshold` seconds of `t`. While editing, the items
/// being dragged are skipped (they must not snap to themselves) and the playhead is a target too.
- (BOOL)nearestSnapTarget:(JFWTime *)edge toTime:(JFWTime)t within:(JFWTime)threshold
           excludeDragged:(BOOL)excludeDragged includePlayhead:(BOOL)includePlayhead {
    BOOL found = NO;
    JFWTime best = threshold;
    if (includePlayhead && fabs(_currentTime - t) <= best) {
        best = fabs(_currentTime - t);
        *edge = _currentTime;
        found = YES;
    }
    NSInteger trackIndex = -1;
    for (JFWTrackCache *c in _tracks) {
        trackIndex++;
        if (c->count == 0) continue;
        // Entries are sorted by start: nothing before `t - threshold - maxLength` can reach t.
        JFWTime lowerStart = t - threshold - c->maxLength;
        NSInteger lo = 0, hi = c->count;
        while (lo < hi) {
            NSInteger mid = (lo + hi) / 2;
            if (c->entries[mid].start < lowerStart) lo = mid + 1; else hi = mid;
        }
        for (NSInteger k = lo; k < c->count && c->entries[k].start <= t + threshold; k++) {
            if (excludeDragged && _dragItems[[NSIndexPath jfw_indexPathForItem:c->entries[k].index inTrack:trackIndex]]) continue;
            JFWTime ds = fabs(c->entries[k].start - t);
            JFWTime de = fabs(c->entries[k].end - t);
            if (ds <= best) { best = ds; *edge = c->entries[k].start; found = YES; }
            if (de <= best) { best = de; *edge = c->entries[k].end; found = YES; }
        }
    }
    return found;
}

- (void)scrubToHeaderX:(CGFloat)x modifierFlags:(NSEventModifierFlags)flags {
    CGFloat vw = _scrollView.contentSize.width;
    if (x < 0 || x > vw) {
        // Dragging beyond the edges scrolls, proportionally to how far out the pointer is.
        CGFloat excess = x < 0 ? x : x - vw;
        [self scrollToOffsetX:self.scrollOffsetX + excess * 0.5];
        x = MIN(MAX(x, 0), vw);
    }
    JFWTime t = MAX(0, [self timeForX:x + self.scrollOffsetX]);

    // Snap to a nearby item edge (same switch as item editing; Option disables it).
    // Only scrubbing snaps: -setCurrentTime: (playback) never does.
    if (_snapsToGrid && !(flags & NSEventModifierFlagOption)) {
        JFWTime edge;
        if ([self nearestSnapTarget:&edge toTime:t within:kScrubSnapPixels / _pixelsPerSecond excludeDragged:NO includePlayhead:NO]) t = edge;
    }

    id<JFWTimelineViewDelegate> del = _delegate;
    if ([del respondsToSelector:@selector(timelineView:requestedScrubTime:)]) {
        [del timelineView:self requestedScrubTime:t];
    }
}

- (NSString *)labelForTime:(JFWTime)time majorStep:(JFWTime)major {
    id<JFWTimelineViewDelegate> del = _delegate;
    if ([del respondsToSelector:@selector(timelineView:labelForTime:)]) {
        NSString *s = [del timelineView:self labelForTime:time];
        if (s) return s;
    }
    return JFWDefaultTimeLabel(time, major);
}

#pragma mark Grid drawing

- (void)drawContentInRect:(NSRect)dirty {
    // Background
    [[NSColor colorWithWhite:0.13 alpha:1] setFill];
    NSRectFill(dirty);

    // Track lanes
    NSInteger n = (NSInteger)_tracks.count;
    if (n) {
        NSInteger first = [self trackIndexAtY:dirty.origin.y];
        NSInteger last = [self trackIndexAtY:NSMaxY(dirty)];
        for (NSInteger t = first; t <= last; t++) {
            JFWTrackCache *c = _tracks[t];
            NSRect lane = NSMakeRect(dirty.origin.x, c->y, dirty.size.width, c->height);
            [[NSColor colorWithWhite:(t % 2 == 0) ? 0.175 : 0.155 alpha:1] setFill];
            NSRectFill(NSIntersectionRect(lane, dirty));
            [[NSColor colorWithWhite:0.07 alpha:1] setFill];
            NSRectFill(NSIntersectionRect(NSMakeRect(dirty.origin.x, c->y + c->height - 1, dirty.size.width, 1), dirty));
        }
    }

    // Vertical grid lines
    const double pps = _pixelsPerSecond;
    JFWGridSpec spec = JFWGridSpecForPixelsPerSecond(pps);
    double minor = spec.major / (double)spec.divisions;
    BOOL drawMinor = minor * pps >= 6.0;
    double step = drawMinor ? minor : spec.major;
    NSInteger perMajor = drawMinor ? spec.divisions : 1;
    NSInteger k0 = MAX(0, (NSInteger)floor(dirty.origin.x / pps / step));
    NSInteger k1 = (NSInteger)ceil(NSMaxX(dirty) / pps / step);
    for (NSInteger k = k0; k <= k1; k++) {
        CGFloat x = floor((double)k * step * pps) + 0.5;
        BOOL major = (k % perMajor) == 0;
        [[NSColor colorWithWhite:1 alpha:major ? 0.085 : 0.035] setFill];
        NSRectFillUsingOperation(NSMakeRect(x, dirty.origin.y, 1, dirty.size.height), NSCompositingOperationSourceOver);
    }
}

#pragma mark Selection

- (NSSet<NSIndexPath *> *)selectedItemIndexPaths {
    return [_selection copy];
}

- (void)setSelectedItemIndexPaths:(NSSet<NSIndexPath *> *)paths {
    [self applySelection:paths notify:NO];
}

- (void)deselectAll {
    [self applySelection:[NSSet set] notify:NO];
}

- (void)applySelection:(NSSet<NSIndexPath *> *)paths notify:(BOOL)notify {
    if ([_selection isEqualToSet:paths]) return;
    _selection = [paths mutableCopy];
    [_visibleViews enumerateKeysAndObjectsUsingBlock:^(NSIndexPath *p, JFWTimelineItemView *v, BOOL *stop) {
        v.selected = [self->_selection containsObject:p];
    }];
    id<JFWTimelineViewDelegate> del = _delegate;
    if (notify && [del respondsToSelector:@selector(timelineViewSelectionDidChange:)]) {
        [del timelineViewSelectionDidChange:self];
    }
}

- (void)contentSelectAll {
    NSMutableSet *all = [NSMutableSet set];
    for (NSInteger t = 0; t < (NSInteger)_tracks.count; t++) {
        for (NSInteger i = 0; i < _tracks[t]->count; i++) {
            [all addObject:[NSIndexPath jfw_indexPathForItem:i inTrack:t]];
        }
    }
    [self applySelection:all notify:YES];
}

- (void)contentDeleteSelection {
    id<JFWTimelineViewDelegate> del = _delegate;
    if (!_selection.count || ![del respondsToSelector:@selector(timelineView:didRequestDeleteItemsAtIndexPaths:)]) return;
    [del timelineView:self didRequestDeleteItemsAtIndexPaths:_selection.allObjects];
}

#pragma mark Mouse handling

/// Topmost item under the point (the subview order is the z-order).
- (JFWTimelineItemView *)itemViewAtContentPoint:(NSPoint)p {
    for (NSView *v in [_content.subviews reverseObjectEnumerator]) {
        if (v.hidden || ![v isKindOfClass:[JFWTimelineItemView class]]) continue;
        if (NSPointInRect(p, [self hitRectForView:(JFWTimelineItemView *)v])) return (JFWTimelineItemView *)v;
    }
    return nil;
}

/// What the user can click: the item's exact frame, widened (centred) to a minimum width so a
/// zero-length item is still clickable. Not the padded view frame.
- (NSRect)hitRectForView:(JFWTimelineItemView *)v {
    NSRect f = NSInsetRect(v.frame, kJFWItemPadding, 0);
    if (f.size.width < kJFWItemMinHitWidth) {
        CGFloat grow = kJFWItemMinHitWidth - f.size.width;
        f = NSInsetRect(f, -grow / 2, 0);
    }
    return f;
}

- (BOOL)canResize {
    return [_dataSource respondsToSelector:@selector(timelineView:setTimeRange:forItemAtIndexPath:)];
}
- (BOOL)canMoveInTime {
    return [self canResize] || [self canMoveAcrossTracks];
}
- (BOOL)canMoveAcrossTracks {
    return [_dataSource respondsToSelector:@selector(timelineView:moveItemAtIndexPath:toTrack:timeRange:)];
}

- (JFWDragMode)dragModeForPoint:(NSPoint)p inView:(JFWTimelineItemView *)v {
    NSRect f = [self hitRectForView:v];
    CGFloat edge = MIN(kEdgeGrabWidth, f.size.width / 3);
    if (v.isResizable && [self canResize]) {
        if (p.x - f.origin.x < edge) return JFWDragModeResizeLeft;
        if (NSMaxX(f) - p.x < edge) return JFWDragModeResizeRight;
    }
    return [self canMoveInTime] ? JFWDragModeMove : JFWDragModeNone;
}

/// Adds a resize cursor rect for the left and right edge zone of every visible resizable item.
- (void)contentAddCursorRects {
    if (![self canResize]) return;
    NSCursor *cursor = [NSCursor resizeLeftRightCursor];
    for (NSView *v in _content.subviews) {
        if (v.hidden || ![v isKindOfClass:[JFWTimelineItemView class]]) continue;
        JFWTimelineItemView *item = (JFWTimelineItemView *)v;
        if (!item.isResizable) continue;
        NSRect hit = [self hitRectForView:item];
        CGFloat edge = MIN(kEdgeGrabWidth, hit.size.width / 3);
        NSRect left = NSMakeRect(hit.origin.x, v.frame.origin.y, edge, v.frame.size.height);
        NSRect right = NSMakeRect(NSMaxX(hit) - edge, v.frame.origin.y, edge, v.frame.size.height);
        [_content addCursorRect:left cursor:cursor];
        [_content addCursorRect:right cursor:cursor];
    }
}

/// Sets the resize cursor when the pointer is in an edge zone; never sets the arrow (the cursor
/// rects take the cursor back when the pointer leaves the zone).
- (void)contentMouseMoved:(NSEvent *)event {
    NSPoint p = [_content convertPoint:event.locationInWindow fromView:nil];
    JFWTimelineItemView *hit = [self itemViewAtContentPoint:p];
    if (!hit) return;
    JFWDragMode mode = [self dragModeForPoint:p inView:hit];
    if (mode == JFWDragModeResizeLeft || mode == JFWDragModeResizeRight) {
        [[NSCursor resizeLeftRightCursor] set];
    }
}

- (void)invalidateItemCursors {
    [_content.window invalidateCursorRectsForView:_content];
}

- (void)contentMouseDown:(NSEvent *)event {
    [self cancelDragState];
    [_content.window makeFirstResponder:_content];

    NSPoint p = [_content convertPoint:event.locationInWindow fromView:nil];
    JFWTimelineItemView *hit = [self itemViewAtContentPoint:p];
    BOOL toggle = (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagShift)) != 0;

    if (!hit) {
        if (!toggle) [self applySelection:[NSSet set] notify:YES];
        return;
    }

    NSIndexPath *path = hit.indexPath;
    _clickCollapsesSelection = NO;
    if (toggle) {
        NSMutableSet *s = [_selection mutableCopy];
        if ([s containsObject:path]) { [s removeObject:path]; } else { [s addObject:path]; }
        [self applySelection:s notify:YES];
        if (![s containsObject:path]) return;
    } else if (![_selection containsObject:path]) {
        [self applySelection:[NSSet setWithObject:path] notify:YES];
    } else if (_selection.count > 1) {
        _clickCollapsesSelection = YES;   // plain click inside a multi-selection (without dragging) selects just this one
    }

    JFWDragMode mode = [self dragModeForPoint:p inView:hit];
    if (mode == JFWDragModeNone) return;

    NSArray<NSIndexPath *> *paths = (mode == JFWDragModeMove) ? _selection.allObjects : @[path];
    NSMutableArray<JFWDragItem *> *order = [NSMutableArray array];
    NSMutableDictionary *byPath = [NSMutableDictionary dictionary];
    for (NSIndexPath *ip in paths) {
        JFWTimeRange r;
        if (![self cachedRange:&r forPath:ip]) continue;
        JFWDragItem *item = [[JFWDragItem alloc] init];
        item.path = ip;
        item.origRange = item.curRange = r;
        item.origTrack = item.curTrack = ip.jfw_track;
        [order addObject:item];
        byPath[ip] = item;
        if ([ip isEqual:path]) _dragAnchor = item;
    }
    if (!_dragAnchor) return;
    _dragOrder = order;
    _dragItems = byPath;
    _dragMode = mode;
    _dragStart = p;
    _dragActive = NO;
}

/// Edge snapping while editing: a nearby item edge or the playhead wins, otherwise the grid.
/// Sets *hit when an edge/playhead was used.
- (JFWTime)snappedEdge:(JFWTime)t enabled:(BOOL)enabled hit:(BOOL *)hit {
    *hit = NO;
    if (!enabled) return t;
    JFWTime target;
    if ([self nearestSnapTarget:&target toTime:t within:kEditSnapPixels / _pixelsPerSecond
                 excludeDragged:YES includePlayhead:YES]) {
        *hit = YES;
        return target;
    }
    return [self snapped:t enabled:YES];
}

- (JFWTime)snapped:(JFWTime)t enabled:(BOOL)enabled {
    if (!enabled) return t;
    JFWGridSpec spec = JFWGridSpecForPixelsPerSecond(_pixelsPerSecond);
    double step = spec.major / (double)spec.divisions;
    return round(t / step) * step;
}

- (void)contentMouseDragged:(NSEvent *)event {
    if (_dragMode == JFWDragModeNone || !_dragAnchor) return;

    [_content autoscroll:event];
    NSPoint p = [_content convertPoint:event.locationInWindow fromView:nil];
    CGFloat dx = p.x - _dragStart.x, dy = p.y - _dragStart.y;
    if (!_dragActive) {
        if (fabs(dx) < 3 && fabs(dy) < 3) return;
        _dragActive = YES;
        _clickCollapsesSelection = NO;
        for (JFWDragItem *item in _dragOrder) {   // raise dragged regions above the others
            JFWTimelineItemView *v = _visibleViews[item.path];
            if (v) [_content addSubview:v positioned:NSWindowAbove relativeTo:nil];
        }
    }

    if (_dragMode == JFWDragModeResizeLeft || _dragMode == JFWDragModeResizeRight) {
        [[NSCursor resizeLeftRightCursor] set];   // the pointer may leave the cursor rect while dragging
    }
    BOOL snap = _snapsToGrid && !(event.modifierFlags & NSEventModifierFlagOption);
    JFWTime dt = dx / _pixelsPerSecond;

    switch (_dragMode) {
        case JFWDragModeMove: {
            JFWTime minStart = INFINITY;
            NSInteger minTrack = NSIntegerMax, maxTrack = NSIntegerMin;
            for (JFWDragItem *it in _dragOrder) {
                minStart = MIN(minStart, it.origRange.start);
                minTrack = MIN(minTrack, it.origTrack);
                maxTrack = MAX(maxTrack, it.origTrack);
            }
            // Snap the anchor item (its start or its end, whichever is closer to a target), move the
            // others by the same delta.
            JFWTime anchorStart = _dragAnchor.origRange.start;
            JFWTime anchorDur = _dragAnchor.origRange.duration;
            BOOL hitStart = NO, hitEnd = NO;
            JFWTime sStart = [self snappedEdge:anchorStart + dt enabled:snap hit:&hitStart];
            JFWTime delta = sStart - anchorStart;
            if (anchorDur > 0) {
                JFWTime sEnd = [self snappedEdge:anchorStart + anchorDur + dt enabled:snap hit:&hitEnd];
                JFWTime deltaEnd = sEnd - (anchorStart + anchorDur);
                // An edge/playhead hit beats the grid; if both ends hit, the closer one wins.
                if (hitEnd && (!hitStart || fabs(deltaEnd - dt) < fabs(delta - dt))) delta = deltaEnd;
            }
            delta = MAX(delta, -minStart);

            NSInteger trackDelta = 0;
            if ([self canMoveAcrossTracks]) {
                NSInteger now = [self trackIndexAtY:p.y];
                NSInteger start = [self trackIndexAtY:_dragStart.y];
                trackDelta = now - start;
                trackDelta = MAX(trackDelta, -minTrack);
                trackDelta = MIN(trackDelta, (NSInteger)_tracks.count - 1 - maxTrack);
            }
            for (JFWDragItem *it in _dragOrder) {
                it.curRange = JFWTimeRangeMake(it.origRange.start + delta, it.origRange.duration);
                it.curTrack = it.origTrack + trackDelta;
            }
            break;
        }
        case JFWDragModeResizeLeft: {
            JFWDragItem *it = _dragAnchor;
            JFWTime end = JFWTimeRangeEnd(it.origRange);
            BOOL hit;
            JFWTime s = [self snappedEdge:it.origRange.start + dt enabled:snap hit:&hit];
            s = MIN(MAX(s, 0), end - kMinimumItemDuration);
            it.curRange = JFWTimeRangeMake(s, end - s);
            break;
        }
        case JFWDragModeResizeRight: {
            JFWDragItem *it = _dragAnchor;
            BOOL hit;
            JFWTime e = [self snappedEdge:JFWTimeRangeEnd(it.origRange) + dt enabled:snap hit:&hit];
            e = MAX(e, it.origRange.start + kMinimumItemDuration);
            it.curRange = JFWTimeRangeMake(it.origRange.start, e - it.origRange.start);
            break;
        }
        default: break;
    }

    for (JFWDragItem *it in _dragOrder) {
        JFWTimelineItemView *v = _visibleViews[it.path];
        if (v) v.frame = [self viewFrameForExactFrame:[self contentFrameForRange:it.curRange track:it.curTrack]];
    }
}

- (void)contentMouseUp:(NSEvent *)event {
    if (_dragMode == JFWDragModeNone) return;
    if (_dragActive) {
        [self commitDrag];
    } else if (_clickCollapsesSelection && _dragAnchor) {
        NSIndexPath *only = _dragAnchor.path;
        [self cancelDragState];
        [self applySelection:[NSSet setWithObject:only] notify:YES];
    }
    [self cancelDragState];
}

/// Pushes the previewed edits to the data source, one item at a time. Because an edit
/// can change item indices ("remove + insert" semantics), the remaining paths and the
/// resulting selection are remapped after every edit.
- (void)commitDrag {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    BOOL canMove = [self canMoveAcrossTracks];
    BOOL canSet = [self canResize];

    NSArray<JFWDragItem *> *items = _dragOrder;
    NSMutableArray<NSIndexPath *> *current = [NSMutableArray array];
    for (JFWDragItem *it in items) [current addObject:it.path];

    for (NSUInteger i = 0; i < items.count; i++) {
        JFWDragItem *it = items[i];
        NSIndexPath *old = current[i];
        NSIndexPath *updated = old;
        BOOL trackChanged = it.curTrack != it.origTrack;
        BOOL rangeChanged = !JFWTimeRangeEqual(it.curRange, it.origRange);

        if (trackChanged && canMove) {
            updated = [ds timelineView:self moveItemAtIndexPath:old toTrack:it.curTrack timeRange:it.curRange] ?: old;
        } else if (rangeChanged && canSet) {
            updated = [ds timelineView:self setTimeRange:it.curRange forItemAtIndexPath:old] ?: old;
        } else if (rangeChanged && canMove) {
            updated = [ds timelineView:self moveItemAtIndexPath:old toTrack:it.curTrack timeRange:it.curRange] ?: old;
        }

        if (![updated isEqual:old]) {
            for (NSUInteger j = 0; j < current.count; j++) {
                if (j == i) continue;
                NSIndexPath *q = current[j];
                NSInteger track = q.jfw_track, idx = q.jfw_item;
                if (track == old.jfw_track && idx > old.jfw_item) idx--;           // removal
                if (track == updated.jfw_track && idx >= updated.jfw_item) idx++;   // insertion
                current[j] = [NSIndexPath jfw_indexPathForItem:idx inTrack:track];
            }
            current[i] = updated;
        }
    }

    [self cancelDragState];
    NSSet *newSelection = [NSSet setWithArray:current];
    _selection = [newSelection mutableCopy];
    [self reloadData];

    id<JFWTimelineViewDelegate> del = _delegate;
    if ([del respondsToSelector:@selector(timelineViewSelectionDidChange:)]) {
        [del timelineViewSelectionDidChange:self];
    }
}

- (void)cancelDragState {
    BOOL wasActive = _dragActive;
    _dragMode = JFWDragModeNone;
    _dragItems = nil;
    _dragOrder = nil;
    _dragAnchor = nil;
    _dragActive = NO;
    if (wasActive) [self updateVisibleItems];   // snaps previews back to the model
}

- (void)contentKeyDown:(NSEvent *)event {
    NSString *chars = event.charactersIgnoringModifiers;
    unichar c = chars.length ? [chars characterAtIndex:0] : 0;
    if (c == 27 && _dragActive) {                                   // Escape cancels a drag
        [self cancelDragState];
    } else if (c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey) {
        [self contentDeleteSelection];
    } else {
        [super keyDown:event];
    }
}

#pragma mark Zoom

- (BOOL)contentHandlesZoomForScroll:(NSEvent *)event atPoint:(NSPoint)point {
    if (!(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption))) return NO;
    if (!_zoomSessionActive || (event.phase & NSEventPhaseBegan)) {
        [self beginZoomWithFallbackViewportX:point.x - self.scrollOffsetX];
    }
    CGFloat dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.05;
    [self zoomByFactor:exp(dy) aroundContentX:point.x];

    // Fingers lifting (phase Ended) is followed by momentum events that belong to the same
    // gesture, so only the end of the momentum phase closes the session immediately; everything
    // else relies on the idle timeout.
    BOOL finished = (event.momentumPhase & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0;
    [self finishZoomGesture:finished];
    return YES;
}

- (void)contentMagnify:(NSEvent *)event atPoint:(NSPoint)point {
    if (!_zoomSessionActive || (event.phase & NSEventPhaseBegan)) {
        [self beginZoomWithFallbackViewportX:point.x - self.scrollOffsetX];
    }
    [self zoomByFactor:1.0 + event.magnification aroundContentX:point.x];
    [self finishZoomGesture:(event.phase & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0];
}

/// Ends the session when the gesture ended; otherwise arms an idle timeout (covers wheels
/// without gesture phases and missed end events).
- (void)finishZoomGesture:(BOOL)finished {
    if (finished) {
        [self endZoom];
    } else {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endZoom) object:nil];
        [self performSelector:@selector(endZoom) withObject:nil afterDelay:0.3 inModes:@[NSRunLoopCommonModes]];
    }
}

- (void)zoomByFactor:(double)factor aroundContentX:(CGFloat)cx {
    if (factor <= 0) return;
    [self zoomToPixelsPerSecond:_pixelsPerSecond * factor fallbackViewportX:cx - self.scrollOffsetX];
}

@end
