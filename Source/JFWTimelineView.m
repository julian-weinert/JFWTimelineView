//
//  JFWTimelineView.m
//  JFWTimeLineView
//

#import <QuartzCore/QuartzCore.h>
#import "JFWTimelineView.h"
#import "JFWTimelineView+Internal.h"
#import "JFWTimelineHeaderView.h"

#pragma mark - Layout cache

typedef struct {
    NSInteger index;   // item index as known to the data source
    JFWTime start;
    JFWTime end;
    BOOL fixedTrack;   // the item's view disallows track changes (learned when the view is first shown)
} JFWItemEntry;

/// Per-track cache of item time ranges, sorted by start time. Only numbers are cached,
/// never views, so it stays cheap for thousands of regions.
@interface JFWTrackCache : NSObject {
@public
    JFWItemEntry *entries;
    NSInteger *positionForIndex;   // item index -> position in `entries`
    NSInteger count;
    JFWTime maxLength;             // longest item (bounds the visible-range scan)
    NSInteger band;                // 0 floating (top strip), 1 scrolling, 2 sinking (bottom strip)
    CGFloat y;                     // within its band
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
@property (nonatomic) BOOL fixedTrack;        // by default (the view's say) the item never changes track
@property (nonatomic) NSInteger askedTrack;   // last track the data source was asked about, and its answer
@property (nonatomic) BOOL askedAnswer;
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
@end

@implementation JFWTimelineContentView

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)drawRect:(NSRect)dirtyRect { [self.owner drawContentInRect:dirtyRect]; }

/// The resize cursor over item edges is a standard cursor rect; the owner supplies the rects.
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

#pragma mark - Track header column

/// The column left of the tracks: fills the corner above the headers and the area below the last
/// track in the ruler's colour, and hosts the synchronised header scroll view.
@interface JFWTimelineHeaderColumnView : NSView
@end

@implementation JFWTimelineHeaderColumnView
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    [[NSColor colorWithWhite:0.15 alpha:1] setFill];
    NSRectFill(dirtyRect);
    [[NSColor colorWithWhite:0.07 alpha:1] setFill];
    NSRectFill(NSMakeRect(self.bounds.size.width - 1, 0, 1, self.bounds.size.height));
}
@end

/// Document view of the header scroll view. Header views sit at their track's y, the same coordinates
/// as the tracks, so a synchronised clip origin keeps them aligned. Header views handle no mouse
/// events; unhandled events reach this view, which runs the column's own interactions.
@interface JFWTimelineHeaderDocView : NSView
@property (nonatomic, weak) JFWTimelineView *owner;
@end

@interface JFWTimelineView (HeaderDocSupport)
- (void)headerDocMouseDown:(NSEvent *)event;
- (void)headerDocMouseDragged:(NSEvent *)event;
- (void)headerDocMouseUp:(NSEvent *)event;
- (void)headerDocAddCursorRects;
@end

@implementation JFWTimelineHeaderDocView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)resetCursorRects { [super resetCursorRects]; [self.owner headerDocAddCursorRects]; }
- (void)mouseDown:(NSEvent *)e    { [self.owner headerDocMouseDown:e]; }
- (void)mouseDragged:(NSEvent *)e { [self.owner headerDocMouseDragged:e]; }
- (void)mouseUp:(NSEvent *)e      { [self.owner headerDocMouseUp:e]; }
/// Scrolling over the headers scrolls the tracks; the header scroll view only ever follows them.
- (void)scrollWheel:(NSEvent *)e  { [self.owner.scrollView scrollWheel:e]; }
@end

#pragma mark - Timeline view

@implementation JFWTimelineView {
    NSScrollView *_scrollView;
    JFWTimelineContentView *_content;
    JFWTimelineHeaderView *_header;
    JFWTimelineHeaderColumnView *_headerColumn;   // track headers: column, synchronised scroll view, document
    NSScrollView *_headerScroll;
    JFWTimelineHeaderDocView *_headerDoc;
    NSMutableDictionary<NSNumber *, NSView *> *_visibleHeaders;
    BOOL _headersEnabled;                         // the delegate provides header views
    CGFloat _lastHeaderOffsetY;
    BOOL _widthDragging;
    CGFloat _widthDragStartX, _widthDragStartWidth;
    NSInteger _heightDragTrack;                   // track whose header bottom edge is being dragged, or -1
    CGFloat _heightDragStartY, _heightDragStartHeight;
    CALayer *_playheadLine;   // 1 pt line, a sublayer of the document view, above the item layers
    CALayer *_endLine;        // end marker: a 1 pt line and a dimmed area beyond it, between the items and the playhead
    CALayer *_endShade;
    BOOL _endMarkerEnabled;   // the client lets the user change the duration (re-read on reload / noteDurationChanged)
    JFWTime _endMarkerTime;
    BOOL _endMarkerDragging;  // while the handle is dragged the extent may grow but not shrink

    NSMutableArray<JFWTrackCache *> *_tracks;     // indexed by the data source's track index
    NSArray<NSArray<NSNumber *> *> *_bandTracks;  // per band (floating, scrolling, sinking): track indices in display order
    NSArray<NSNumber *> *_displayOrder;           // all track indices in display order: floating, scrolling, sinking
    CGFloat _bandHeight[3];                       // total height of each band's tracks
    CGFloat _totalHeight;                         // the scrolling band's height
    JFWTime _maxEnd;

    NSMutableDictionary<NSIndexPath *, JFWTimelineItemView *> *_visibleViews;
    NSMutableDictionary<NSString *, Class> *_registeredClasses;
    NSMutableDictionary<NSString *, NSMutableArray<NSView *> *> *_reuseQueues;
    NSMutableSet<NSIndexPath *> *_selection;

    JFWDragMode _dragMode;
    NSMutableDictionary<NSIndexPath *, JFWDragItem *> *_dragItems;
    NSArray<JFWDragItem *> *_dragOrder;
    JFWDragItem *_dragAnchor;
    NSPoint _dragStart;
    BOOL _dragActive;
    BOOL _clickCollapsesSelection;

    BOOL _inLayout;

    // Zoom session (pivot chosen once when zooming begins)
    BOOL _zoomSessionActive;
    JFWTime _zoomAnchorTime;
    CGFloat _zoomAnchorViewportX;
    BOOL _zoomPinToEnd;
}

@synthesize pixelsPerSecond = _pixelsPerSecond;

static const CGFloat kItemVerticalInset = 2;
static const CGFloat kMinimumItemWidth = 14;   // narrower items (a zero-length marker) are widened to this, centred on their time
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
    _trackHeaderWidth = 160;
    _minTrackHeaderWidth = 80;
    _maxTrackHeaderWidth = 400;
    _minimumDuration = 60;
    _snapsToGrid = YES;

    _tracks = [NSMutableArray array];
    _visibleViews = [NSMutableDictionary dictionary];
    _registeredClasses = [NSMutableDictionary dictionary];
    _reuseQueues = [NSMutableDictionary dictionary];
    _selection = [NSMutableSet set];
    _visibleHeaders = [NSMutableDictionary dictionary];
    _heightDragTrack = -1;

    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.wantsLayer = YES;
    // Clip to our own frame. Without it AppKit's backing content layer of this view was observed
    // painting over a sibling above it (the demo's transport bar). clipsToBounds does this on 14+.
    self.layer.masksToBounds = YES;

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

    // Track header column: its own scroll view without scrollers, kept in step with the main one
    // (Apple's "synchronizing scroll views" pattern), so headers clip and scroll like the tracks.
    _headerColumn = [[JFWTimelineHeaderColumnView alloc] initWithFrame:NSZeroRect];
    _headerColumn.hidden = YES;
    _headerColumn.wantsLayer = YES;
    _headerColumn.layer.masksToBounds = YES;   // as for the timeline itself: keep its backing content layer inside its frame
    _headerDoc = [[JFWTimelineHeaderDocView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    _headerDoc.owner = self;
    _headerScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _headerScroll.hasVerticalScroller = NO;
    _headerScroll.hasHorizontalScroller = NO;
    _headerScroll.drawsBackground = NO;
    _headerScroll.borderType = NSNoBorder;
    _headerScroll.documentView = _headerDoc;
    [_headerColumn addSubview:_headerScroll];
    [self addSubview:_headerColumn];

    // The playhead line is a layer in the document view, so it scrolls with the content; its handle
    // is a layer in the header (see -updatePlayheadPosition). Moving a layer costs no view work.
    _content.wantsLayer = YES;
    _playheadLine = [CALayer layer];
    _playheadLine.backgroundColor = [NSColor colorWithWhite:1 alpha:0.9].CGColor;
    _playheadLine.zPosition = 1;   // above the item views' layers
    [_content.layer addSublayer:_playheadLine];

    _endShade = [CALayer layer];
    _endShade.backgroundColor = [NSColor colorWithWhite:0 alpha:0.35].CGColor;
    _endShade.zPosition = 0.5;   // above the items, below the end line and the playhead
    _endShade.hidden = YES;
    _endLine = [CALayer layer];
    _endLine.backgroundColor = [NSColor colorWithWhite:0.75 alpha:0.9].CGColor;
    _endLine.zPosition = 0.6;
    _endLine.hidden = YES;
    [_content.layer addSublayer:_endShade];
    [_content.layer addSublayer:_endLine];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(clipViewBoundsDidChange:)
                                                 name:NSViewBoundsDidChangeNotification
                                               object:_scrollView.contentView];

    [self layoutManually];
}

- (BOOL)isFlipped { return YES; }

#pragma mark Layout

/// The subviews (header, scroll view) are laid out by hand whenever our size changes. They have
/// no autoresizing masks, so the default autoresizing leaves them alone.
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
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
    CGFloat hh = _headerHeight, hw = [self effectiveHeaderWidth];
    _scrollView.frame = NSMakeRect(hw, hh, MAX(0, b.size.width - hw), MAX(0, b.size.height - hh));
    _header.frame = NSMakeRect(hw, 0, _scrollView.contentSize.width, hh);
    [self updateContentSize];
    [self layoutHeaderColumn];
    [self updateVisibleItems];
    [self updateVisibleTrackHeaders];
    [self updatePlayheadPosition];
    [self updateEndMarker];
    _inLayout = NO;
}

/// Width of the header column: 0 unless the delegate provides header views.
- (CGFloat)effectiveHeaderWidth {
    return _headersEnabled ? _trackHeaderWidth : 0;
}

/// Sizes the column, its scroll view (exactly as tall as the main clip view, so both reach the same
/// scroll offsets) and its document view, and brings the clip origin in step with the tracks.
- (void)layoutHeaderColumn {
    const CGFloat hw = [self effectiveHeaderWidth];
    _headerColumn.hidden = (hw <= 0);
    if (hw <= 0) return;
    const NSSize clip = _scrollView.contentSize;
    _headerColumn.frame = NSMakeRect(0, 0, hw, self.bounds.size.height);
    _headerScroll.frame = NSMakeRect(0, _headerHeight, hw, clip.height);
    _headerDoc.frame = NSMakeRect(0, 0, hw, MAX(_content.frame.size.height, clip.height));
    [self syncHeaderScroll];
}

- (void)syncHeaderScroll {
    NSClipView *c = _headerScroll.contentView;
    const CGFloat y = _scrollView.contentView.bounds.origin.y;
    if (c.bounds.origin.y != y) {
        [c scrollToPoint:NSMakePoint(0, y)];
        [_headerScroll reflectScrolledClipView:c];
    }
}

- (JFWTime)documentDuration {
    JFWTime d = _maxEnd + 5;
    id<JFWTimelineViewDataSource> ds = _dataSource;
    if ([ds respondsToSelector:@selector(durationOfTimelineView:)]) {
        d = [ds durationOfTimelineView:self];
    }
    // With the end marker the timeline is only a little longer than the marker (and than the last item,
    // which may lie past it); minimumDuration does not stretch it.
    if (_endMarkerEnabled) return MAX(d, _maxEnd);
    return MAX(d, _minimumDuration);
}

static const CGFloat kEndMarkerMargin = 48;   // how far the scrollable area reaches past the end marker, in points

/// The document width for a viewport: the duration (plus the end marker's margin, so its handle stays
/// reachable), but at least the viewport.
- (CGFloat)contentWidthForViewportWidth:(CGFloat)viewportWidth {
    const CGFloat margin = _endMarkerEnabled ? kEndMarkerMargin : 0;
    return MAX(viewportWidth, ceil([self documentDuration] * _pixelsPerSecond) + margin);
}

- (void)updateContentSize {
    NSSize viewport = _scrollView.contentSize;
    CGFloat w = [self contentWidthForViewportWidth:viewport.width];
    CGFloat h = MAX(viewport.height, _totalHeight);
    NSSize cur = _content.frame.size;
    // While the end handle is dragged left the extent follows the marker but never below what is scrolled
    // into view: shrinking past it would clamp the scroll offset, shift the content under the pointer and
    // feed that shift into the next proposal. The view settles when the drag ends (-endMarkerDragDidEnd).
    if (_endMarkerDragging) w = MAX(w, _scrollView.contentView.bounds.origin.x + viewport.width);
    if (cur.width != w || cur.height != h) {
        [_content setFrameSize:NSMakeSize(w, h)];
    }
}

- (void)clipViewBoundsDidChange:(NSNotification *)note {
    [_header setNeedsDisplay:YES];
    [self updatePlayheadPosition];
    [self updateEndMarker];
    [self updateVisibleItems];
    if (_headersEnabled && _scrollView.contentView.bounds.origin.y != _lastHeaderOffsetY) {   // vertical scroll
        _lastHeaderOffsetY = _scrollView.contentView.bounds.origin.y;
        [self syncHeaderScroll];
        [self updateVisibleTrackHeaders];
    }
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
    [self refreshHeadersEnabled];
}

/// Headers are shown when (and only when) the delegate provides header views.
- (void)refreshHeadersEnabled {
    const BOOL enabled = [_delegate respondsToSelector:@selector(timelineView:viewForHeaderOfTrack:)];
    if (enabled == _headersEnabled) return;
    _headersEnabled = enabled;
    [self layoutManually];
}

- (void)setTrackHeaderWidth:(CGFloat)width {
    width = MIN(MAX(width, _minTrackHeaderWidth), MAX(_minTrackHeaderWidth, _maxTrackHeaderWidth));
    if (width == _trackHeaderWidth) return;
    _trackHeaderWidth = width;
    [self layoutManually];
    [_headerDoc.window invalidateCursorRectsForView:_headerDoc];
}

- (void)setMinTrackHeaderWidth:(CGFloat)width {
    _minTrackHeaderWidth = MAX(width, 0);
    self.trackHeaderWidth = _trackHeaderWidth;   // re-clamp
}

- (void)setMaxTrackHeaderWidth:(CGFloat)width {
    _maxTrackHeaderWidth = width;
    self.trackHeaderWidth = _trackHeaderWidth;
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
    [self updateEndMarker];
}

- (JFWTimeRange)visibleTimeRange {
    NSRect vis = _scrollView.contentView.bounds;
    JFWTime t0 = vis.origin.x / _pixelsPerSecond;
    return JFWTimeRangeMake(t0, vis.size.width / _pixelsPerSecond);
}

#pragma mark Geometry

- (CGFloat)xForTime:(JFWTime)time { return time * _pixelsPerSecond; }
- (JFWTime)timeForX:(CGFloat)x { return x / _pixelsPerSecond; }

/// Index of the track of `band` containing band-space y (clamped to the band's first and last track); -1 if
/// the band has no tracks.
- (NSInteger)trackIndexAtY:(CGFloat)y inBand:(NSInteger)band {
    NSArray<NSNumber *> *tracks = _bandTracks[band];
    const NSInteger n = (NSInteger)tracks.count;
    if (n == 0) return -1;
    if (y <= 0) return tracks[0].integerValue;
    NSInteger lo = 0, hi = n - 1;
    while (lo < hi) {
        NSInteger mid = (lo + hi + 1) / 2;
        if (_tracks[tracks[mid].integerValue]->y <= y) lo = mid; else hi = mid - 1;
    }
    return tracks[lo].integerValue;
}

/// Frame of an item: its time range, widened symmetrically to kMinimumItemWidth when narrower, so
/// a zero-length range gets a small footprint centred on its time.
- (NSRect)contentFrameForRange:(JFWTimeRange)range track:(NSInteger)track {
    if (track < 0 || track >= (NSInteger)_tracks.count) return NSZeroRect;
    JFWTrackCache *c = _tracks[track];
    CGFloat x0 = round(range.start * _pixelsPerSecond);
    CGFloat x1 = round(JFWTimeRangeEnd(range) * _pixelsPerSecond);
    if (x1 - x0 < kMinimumItemWidth) { x0 = floor((x0 + x1) / 2 - kMinimumItemWidth / 2); x1 = x0 + kMinimumItemWidth; }
    return NSMakeRect(x0, c->y + kItemVerticalInset, x1 - x0, MAX(c->height - 2 * kItemVerticalInset, 1));
}

/// Whether the item's view keeps it in its track by default: the visible view directly, or for an item
/// that is not on screen, what its view said the last time it was shown. The data source can override
/// this per target track (see -canMoveDragItem:toTrack:).
- (BOOL)fixedTrackForPath:(NSIndexPath *)path {
    JFWTimelineItemView *v = _visibleViews[path];
    if (v) return !v.allowsTrackChange;
    NSInteger t = path.track, i = path.item;
    if (t < 0 || t >= (NSInteger)_tracks.count || i < 0 || i >= _tracks[t]->count) return NO;
    return _tracks[t]->entries[_tracks[t]->positionForIndex[i]].fixedTrack;
}

- (void)setFixedTrack:(BOOL)fixed forPath:(NSIndexPath *)path {
    NSInteger t = path.track, i = path.item;
    if (t < 0 || t >= (NSInteger)_tracks.count || i < 0 || i >= _tracks[t]->count) return;
    _tracks[t]->entries[_tracks[t]->positionForIndex[i]].fixedTrack = fixed;
}

/// Whether a dragged item may land in `track`: the data source decides if it implements
/// -timelineView:canMoveItemAtIndexPath:toTrack:, otherwise the item's view does. Its own track is
/// always fine. The answer is remembered, so the data source is asked again only when the track the
/// pointer proposes for this item changes.
- (BOOL)canMoveDragItem:(JFWDragItem *)item toTrack:(NSInteger)track {
    if (track == item.origTrack) return YES;
    if (track < 0 || track >= (NSInteger)_tracks.count) return NO;
    if (item.askedTrack == track) return item.askedAnswer;
    id<JFWTimelineViewDataSource> ds = _dataSource;
    BOOL ok = [ds respondsToSelector:@selector(timelineView:canMoveItemAtIndexPath:toTrack:)]
        ? [ds timelineView:self canMoveItemAtIndexPath:item.path toTrack:track]
        : !item.fixedTrack;
    item.askedTrack = track;
    item.askedAnswer = ok;
    return ok;
}

- (BOOL)cachedRange:(JFWTimeRange *)outRange forPath:(NSIndexPath *)path {
    NSInteger t = path.track, i = path.item;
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
    return [self contentFrameForRange:r track:path.track];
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

- (void)registerClass:(Class)viewClass forIdentifier:(NSString *)identifier {
    if (viewClass) _registeredClasses[identifier] = viewClass;
    else [_registeredClasses removeObjectForKey:identifier];
}

- (NSView *)makeViewWithIdentifier:(NSString *)identifier {
    NSMutableArray *queue = _reuseQueues[identifier];
    NSView *view = queue.lastObject;
    if (view) {
        [queue removeLastObject];
        view.hidden = NO;
        return view;
    }
    Class cls = _registeredClasses[identifier];
    if (!cls) return nil;
    view = [[cls alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    view.identifier = identifier;
    return view;
}

- (void)recycleView:(NSView *)view {
    [view prepareForReuse];
    NSString *ident = view.identifier;
    if (!ident) {
        [view removeFromSuperview];
        return;
    }
    NSMutableArray *queue = _reuseQueues[ident];
    if (!queue) {
        queue = [NSMutableArray array];
        _reuseQueues[ident] = queue;
    }
    view.hidden = YES;
    [queue addObject:view];
}

static const NSUInteger kMinimumPoolSize = 48;

/// Keeps the reuse queues from growing without bound. Called after each update pass, when the views
/// that are needed are on screen: a queue keeps at most max(48, 2 x the views of that kind in use).
/// So a dense timeline (hundreds of items visible) reuses normally, and a quiet one releases the
/// surplus. Trimming after the pass, not while recycling, means a full reload (which recycles
/// everything before asking for it again) does not throw views away only to recreate them.
- (void)trimReuseQueues {
    BOOL anyLarge = NO;
    for (NSMutableArray *queue in _reuseQueues.allValues) {
        if (queue.count > kMinimumPoolSize) { anyLarge = YES; break; }
    }
    if (!anyLarge) return;
    NSCountedSet<NSString *> *inUse = [NSCountedSet set];
    for (NSView *v in _visibleViews.allValues) if (v.identifier) [inUse addObject:v.identifier];
    for (NSView *v in _visibleHeaders.allValues) if (v.identifier) [inUse addObject:v.identifier];
    [_reuseQueues enumerateKeysAndObjectsUsingBlock:^(NSString *identifier, NSMutableArray<NSView *> *queue, BOOL *stop) {
        const NSUInteger cap = MAX(kMinimumPoolSize, 2 * [inUse countForObject:identifier]);
        while (queue.count > cap) {   // drop the longest-queued views first
            [queue.firstObject removeFromSuperview];
            [queue removeObjectAtIndex:0];
        }
    }];
}

#pragma mark Reloading

- (void)rebuildCache {
    [_tracks removeAllObjects];
    _maxEnd = 0;
    id<JFWTimelineViewDataSource> ds = _dataSource;
    NSInteger nTracks = ds ? [ds numberOfTracksInTimelineView:self] : 0;

    for (NSInteger t = 0; t < nTracks; t++) {
        JFWTrackCache *c = [[JFWTrackCache alloc] init];
        NSInteger n = [ds timelineView:self numberOfItemsInTrack:t];
        c->count = n;
        c->entries = n ? calloc((size_t)n, sizeof(JFWItemEntry)) : NULL;
        c->positionForIndex = n ? calloc((size_t)n, sizeof(NSInteger)) : NULL;
        for (NSInteger i = 0; i < n; i++) {
            JFWTimeRange r = [ds timelineView:self
                timeRangeForItemAtIndexPath:[NSIndexPath indexPathForItem:i inTrack:t]];
            c->entries[i] = (JFWItemEntry){ i, r.start, JFWTimeRangeEnd(r), NO };
            c->maxLength = MAX(c->maxLength, r.duration);
            _maxEnd = MAX(_maxEnd, JFWTimeRangeEnd(r));
        }
        if (n) {
            qsort(c->entries, (size_t)n, sizeof(JFWItemEntry), JFWEntryCompare);
            for (NSInteger k = 0; k < n; k++) c->positionForIndex[c->entries[k].index] = k;
        }
        [_tracks addObject:c];
    }
    [self assignBands];
}

/// Sorts the tracks into the floating, scrolling and sinking bands (asking the delegate) and lays them out.
- (void)assignBands {
    id<JFWTimelineViewDelegate> del = _delegate;
    const BOOL asksFloat = [del respondsToSelector:@selector(timelineView:trackFloats:)];
    const BOOL asksSink = [del respondsToSelector:@selector(timelineView:trackSinks:)];
    NSMutableArray<NSNumber *> *bands[3] = { [NSMutableArray array], [NSMutableArray array], [NSMutableArray array] };
    for (NSInteger t = 0; t < (NSInteger)_tracks.count; t++) {
        NSInteger band = 1;
        if (asksFloat && [del timelineView:self trackFloats:t]) band = 0;
        else if (asksSink && [del timelineView:self trackSinks:t]) band = 2;
        _tracks[t]->band = band;
        [bands[band] addObject:@(t)];
    }
    _bandTracks = @[ bands[0], bands[1], bands[2] ];
    _displayOrder = [[bands[0] arrayByAddingObjectsFromArray:bands[1]] arrayByAddingObjectsFromArray:bands[2]];
    [self layoutTrackHeights];
}

/// Asks for every track's height and stacks the tracks within their bands.
- (void)layoutTrackHeights {
    for (NSInteger band = 0; band < 3; band++) {
        CGFloat y = 0;
        for (NSNumber *t in _bandTracks[band]) {
            JFWTrackCache *c = _tracks[t.integerValue];
            c->y = y;
            c->height = [self heightOfTrack:t.integerValue];
            y += c->height;
        }
        _bandHeight[band] = y;
    }
    _totalHeight = _bandHeight[1];
}

/// The delegate's height for a track (or the default), never below 1 pt.
- (CGFloat)heightOfTrack:(NSInteger)track {
    id<JFWTimelineViewDelegate> del = _delegate;
    CGFloat h = [del respondsToSelector:@selector(timelineView:heightOfTrack:)]
        ? [del timelineView:self heightOfTrack:track] : _defaultTrackHeight;
    return MAX(h, 1);
}

- (void)noteHeightOfTracksChanged {
    [self layoutTrackHeights];
    [self updateContentSize];
    [self layoutHeaderColumn];
    _content.needsDisplay = YES;
    [self updateVisibleItems];
    [self updateVisibleTrackHeaders];
    [self updatePlayheadPosition];
    [self updateEndMarker];
    [_headerDoc.window invalidateCursorRectsForView:_headerDoc];
}

/// Re-reads whether the user may change the duration and what it is.
- (void)refreshEndMarkerState {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    _endMarkerEnabled = [ds respondsToSelector:@selector(durationOfTimelineView:)]
        && [ds respondsToSelector:@selector(canChangeDurationOfTimelineView:)]
        && [ds canChangeDurationOfTimelineView:self];
    _endMarkerTime = _endMarkerEnabled ? MAX([ds durationOfTimelineView:self], 0) : 0;
}

- (void)noteDurationChanged {
    [self refreshEndMarkerState];
    [self updateContentSize];
    [self updateEndMarker];
}

/// Positions the end marker: the line and the dimmed area in the document (layers, no animations)
/// and the handle in the ruler. Nothing is shown unless the client lets the user change the duration.
- (void)updateEndMarker {
    CGFloat x = 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _endLine.hidden = _endShade.hidden = !_endMarkerEnabled;
    if (_endMarkerEnabled) {
        x = floor(_endMarkerTime * _pixelsPerSecond);   // the line's pixel column, content coordinates
        const CGFloat h = _content.frame.size.height, w = _content.frame.size.width;
        _endLine.frame = CGRectMake(x, 0, 1, h);
        _endShade.frame = CGRectMake(x + 1, 0, MAX(w - x - 1, 0), h);
    }
    [CATransaction commit];
    [_header setEndMarkerX:_endMarkerEnabled ? x - self.scrollOffsetX : NAN];
}

/// The user drags the end marker's handle in the ruler. Like the scrub, dragging past the edges scrolls
/// the view; the client owns the result (see -timelineView:didChangeDuration:).
- (void)dragEndMarkerToHeaderX:(CGFloat)x modifierFlags:(NSEventModifierFlags)flags {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    if (!_endMarkerEnabled || ![ds respondsToSelector:@selector(timelineView:didChangeDuration:)]) return;
    _endMarkerDragging = YES;
    const CGFloat vw = _scrollView.contentSize.width;
    const BOOL scrollingByDrag = (x < 0 || x > vw);
    if (scrollingByDrag) {
        [self scrollToOffsetX:self.scrollOffsetX + (x < 0 ? x : x - vw) * 0.5];
        x = MIN(MAX(x, 0), vw);
    }
    JFWTime t = MAX(0, [self timeForX:x + self.scrollOffsetX]);
    BOOL hit;
    if (_snapsToGrid && !scrollingByDrag && !(flags & NSEventModifierFlagOption)) t = [self snappedEdge:t enabled:YES hit:&hit];
    [ds timelineView:self didChangeDuration:t];
    [self noteDurationChanged];
}

/// The drag ended: the extent may shrink to just past the marker now. If that would clamp the scroll offset,
/// the view scrolls there with a short animation first (not when the window is hidden or Reduce Motion is on),
/// instead of the content jumping.
- (void)endMarkerDragDidEnd {
    _endMarkerDragging = NO;
    [self refreshEndMarkerState];
    NSClipView *clip = _scrollView.contentView;
    const CGFloat offset = clip.bounds.origin.x;
    const CGFloat target = MAX(0, MIN(offset, [self contentWidthForViewportWidth:_scrollView.contentSize.width] - _scrollView.contentSize.width));
    if (target < offset - 0.5 && self.window.isVisible && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.2;
            [clip.animator setBoundsOrigin:NSMakePoint(target, clip.bounds.origin.y)];
        } completionHandler:^{
            [self noteDurationChanged];
        }];
    } else {
        [self noteDurationChanged];
    }
}

- (void)reloadData {
    for (JFWTimelineItemView *v in _visibleViews.allValues) [self recycleView:v];
    [_visibleViews removeAllObjects];
    for (NSView *v in _visibleHeaders.allValues) [self recycleView:v];
    [_visibleHeaders removeAllObjects];
    [self cancelDragState];
    [self refreshHeadersEnabled];
    [self refreshEndMarkerState];

    [self rebuildCache];

    // Drop selections that no longer exist.
    NSMutableSet *valid = [NSMutableSet set];
    for (NSIndexPath *p in _selection) {
        JFWTimeRange r;
        if ([self cachedRange:&r forPath:p]) [valid addObject:p];
    }
    _selection = valid;

    [self updateContentSize];
    [self layoutHeaderColumn];
    _content.needsDisplay = YES;
    [self updateVisibleItems];
    [self updateVisibleTrackHeaders];
    [self updatePlayheadPosition];
    [self updateEndMarker];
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
    NSInteger firstTrack = [self trackIndexAtY:vis.origin.y inBand:1];
    NSInteger lastTrack = [self trackIndexAtY:NSMaxY(vis) inBand:1];
    // Widen the window by half the minimum item width: a narrow item just outside it still reaches in.
    const JFWTime margin = kMinimumItemWidth / 2 / _pixelsPerSecond;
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
                [needed addObject:[NSIndexPath indexPathForItem:c->entries[k].index inTrack:t]];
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
        [self setFixedTrack:!v.allowsTrackChange forPath:p];
        v.selected = [_selection containsObject:p];
        if (v.superview != _content) [self insertItemView:v];
        _visibleViews[p] = v;
    }

    // Position all of them (cheap: frame only; redraw happens only if the size changed).
    __block BOOL framesChanged = NO;
    [_visibleViews enumerateKeysAndObjectsUsingBlock:^(NSIndexPath *p, JFWTimelineItemView *v, BOOL *stop) {
        NSRect f = [self contentFrameForPath:p];
        if (!NSEqualRects(v.frame, f)) { v.frame = f; framesChanged = YES; }
    }];
    if (framesChanged || gone.count) [_content.window invalidateCursorRectsForView:_content];   // rects follow the item frames
    [self trimReuseQueues];
}

#pragma mark Track headers

static const CGFloat kHeaderEdgeGrabWidth = 4;   // right edge of the column: drag to change its width

/// Like -updateVisibleItems, for the header column: asks the delegate for views of the tracks
/// intersecting the viewport, recycles the others, and positions them at their track's y.
- (void)updateVisibleTrackHeaders {
    id<JFWTimelineViewDelegate> del = _delegate;
    const CGFloat hw = [self effectiveHeaderWidth];
    if (!_headersEnabled || hw <= 0 || _tracks.count == 0) {
        if (_visibleHeaders.count) {
            for (NSView *v in _visibleHeaders.allValues) [self recycleView:v];
            [_visibleHeaders removeAllObjects];
        }
        return;
    }
    const NSRect vis = _scrollView.contentView.bounds;
    NSMutableSet<NSNumber *> *needed = [NSMutableSet set];
    for (NSInteger t = [self trackIndexAtY:vis.origin.y inBand:1]; t <= [self trackIndexAtY:NSMaxY(vis) inBand:1]; t++) {
        JFWTrackCache *c = _tracks[t];
        if (c->y >= NSMaxY(vis) || c->y + c->height <= vis.origin.y) continue;
        [needed addObject:@(t)];
    }
    BOOL changed = NO;
    for (NSNumber *k in _visibleHeaders.allKeys) {
        if ([needed containsObject:k]) continue;
        [self recycleView:_visibleHeaders[k]];
        [_visibleHeaders removeObjectForKey:k];
        changed = YES;
    }
    for (NSNumber *k in needed) {
        if (_visibleHeaders[k]) continue;
        JFWTimelineTrackHeaderView *v = [del timelineView:self viewForHeaderOfTrack:k.integerValue];
        if (!v) continue;
        v.hidden = NO;
        v.track = k.integerValue;
        if (v.superview != _headerDoc) [_headerDoc addSubview:v];
        _visibleHeaders[k] = v;
        changed = YES;
    }
    [_visibleHeaders enumerateKeysAndObjectsUsingBlock:^(NSNumber *k, NSView *v, BOOL *stop) {
        JFWTrackCache *c = self->_tracks[k.integerValue];
        NSRect f = NSMakeRect(0, c->y, hw, c->height);
        if (!NSEqualRects(v.frame, f)) v.frame = f;
    }];
    if (changed) [_headerDoc.window invalidateCursorRectsForView:_headerDoc];
    [self trimReuseQueues];
}

- (BOOL)canChangeHeightOfTrack:(NSInteger)track {
    id<JFWTimelineViewDelegate> del = _delegate;
    return [del respondsToSelector:@selector(timelineView:canChangeHeightOfTrack:)]
        && [del timelineView:self canChangeHeightOfTrack:track];
}

/// The track whose bottom edge is within the grab zone of doc-view y (and can be resized), or -1.
- (NSInteger)resizableTrackAtBottomEdgeY:(CGFloat)y {
    for (NSNumber *k in _visibleHeaders) {
        JFWTrackCache *c = _tracks[k.integerValue];
        if (fabs(y - (c->y + c->height)) <= kHeaderEdgeGrabWidth && [self canChangeHeightOfTrack:k.integerValue]) return k.integerValue;
    }
    return -1;
}

- (void)headerDocAddCursorRects {
    const CGFloat hw = [self effectiveHeaderWidth];
    if (_maxTrackHeaderWidth > _minTrackHeaderWidth) {
        [_headerDoc addCursorRect:NSMakeRect(hw - kHeaderEdgeGrabWidth, 0, kHeaderEdgeGrabWidth, _headerDoc.frame.size.height)
                           cursor:[NSCursor resizeLeftRightCursor]];
    }
    for (NSNumber *k in _visibleHeaders) {   // the bottom edge of every resizable track's header
        JFWTrackCache *c = _tracks[k.integerValue];
        if (![self canChangeHeightOfTrack:k.integerValue]) continue;
        [_headerDoc addCursorRect:NSMakeRect(0, c->y + c->height - kHeaderEdgeGrabWidth, hw - kHeaderEdgeGrabWidth, 2 * kHeaderEdgeGrabWidth)
                           cursor:[NSCursor resizeUpDownCursor]];
    }
}

- (void)headerDocMouseDown:(NSEvent *)event {
    const NSPoint p = [_headerDoc convertPoint:event.locationInWindow fromView:nil];
    _widthDragging = NO;
    _heightDragTrack = -1;
    if (p.x >= [self effectiveHeaderWidth] - kHeaderEdgeGrabWidth) {
        _widthDragging = YES;
        _widthDragStartX = [self convertPoint:event.locationInWindow fromView:nil].x;
        _widthDragStartWidth = _trackHeaderWidth;
        return;
    }
    const NSInteger t = [self resizableTrackAtBottomEdgeY:p.y];
    if (t >= 0) {
        _heightDragTrack = t;
        _heightDragStartY = p.y;
        _heightDragStartHeight = _tracks[t]->height;
    }
}

- (void)headerDocMouseDragged:(NSEvent *)event {
    if (_widthDragging) {
        self.trackHeaderWidth = _widthDragStartWidth + ([self convertPoint:event.locationInWindow fromView:nil].x - _widthDragStartX);
    } else if (_heightDragTrack >= 0 && _heightDragTrack < (NSInteger)_tracks.count) {
        // The client owns the logic: report the proposed height, then re-read the heights. If the client
        // ignores the call, heightOfTrack: still returns the old value and nothing changes.
        const CGFloat y = [_headerDoc convertPoint:event.locationInWindow fromView:nil].y;
        const CGFloat proposed = MAX(1, _heightDragStartHeight + (y - _heightDragStartY));
        id<JFWTimelineViewDelegate> del = _delegate;
        if ([del respondsToSelector:@selector(timelineView:didChangeHeight:ofTrack:)]) {
            [del timelineView:self didChangeHeight:proposed ofTrack:_heightDragTrack];
            [self noteHeightOfTracksChanged];
        }
    }
}

- (void)headerDocMouseUp:(NSEvent *)event {
    _widthDragging = NO;
    _heightDragTrack = -1;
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

/// Cheap: moves the line (a layer in the document) and the handle (a layer in the ruler) with
/// implicit animations disabled. No view frame changes, no invalidation, no layout.
- (void)updatePlayheadPosition {
    CGFloat x = floor(_currentTime * _pixelsPerSecond);   // the line's pixel column, content coordinates
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _playheadLine.frame = CGRectMake(x, 0, 1, _content.frame.size.height);
    [CATransaction commit];
    [_header setPlayheadX:x - self.scrollOffsetX];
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
            if (excludeDragged && _dragItems[[NSIndexPath indexPathForItem:c->entries[k].index inTrack:trackIndex]]) continue;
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
    const BOOL scrollingByDrag = (x < 0 || x > vw);
    if (scrollingByDrag) {
        // Dragging beyond the edges scrolls, proportionally to how far out the pointer is.
        CGFloat excess = x < 0 ? x : x - vw;
        [self scrollToOffsetX:self.scrollOffsetX + excess * 0.5];
        x = MIN(MAX(x, 0), vw);
    }
    JFWTime t = MAX(0, [self timeForX:x + self.scrollOffsetX]);

    // Snap to a nearby item edge (same switch as item editing; Option disables it). Not while the
    // drag is scrolling the view: items sweeping past would keep catching the playhead. That is decided
    // here, locally; the public snapsToGrid is never touched, so bound controls don't see it change.
    // Only scrubbing snaps: -setCurrentTime: (playback) never does.
    if (_snapsToGrid && !scrollingByDrag && !(flags & NSEventModifierFlagOption)) {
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
        NSInteger first = [self trackIndexAtY:dirty.origin.y inBand:1];
        NSInteger last = [self trackIndexAtY:NSMaxY(dirty) inBand:1];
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
            [all addObject:[NSIndexPath indexPathForItem:i inTrack:t]];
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
        if (NSPointInRect(p, v.frame)) return (JFWTimelineItemView *)v;
    }
    return nil;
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
    NSRect f = v.frame;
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
        NSRect hit = item.frame;
        CGFloat edge = MIN(kEdgeGrabWidth, hit.size.width / 3);
        [_content addCursorRect:NSMakeRect(hit.origin.x, v.frame.origin.y, edge, v.frame.size.height) cursor:cursor];
        [_content addCursorRect:NSMakeRect(NSMaxX(hit) - edge, v.frame.origin.y, edge, v.frame.size.height) cursor:cursor];
    }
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
        item.origTrack = item.curTrack = ip.track;
        item.fixedTrack = [self fixedTrackForPath:ip];
        item.askedTrack = -1;   // not asked yet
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
            if (v) [_content addSubview:v positioned:NSWindowAbove relativeTo:nil];   // above other items
        }
    }

    BOOL snap = _snapsToGrid && !(event.modifierFlags & NSEventModifierFlagOption);
    JFWTime dt = dx / _pixelsPerSecond;

    switch (_dragMode) {
        case JFWDragModeMove: {
            JFWTime minStart = INFINITY;
            for (JFWDragItem *it in _dragOrder) minStart = MIN(minStart, it.origRange.start);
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

            // The pointer proposes a track shift for the whole group. Items that may not go where the
            // pointer is stay in their track and do not limit the others; the shift is clamped so the
            // rest stay on existing tracks.
            NSInteger trackDelta = 0;
            if ([self canMoveAcrossTracks]) {
                const NSInteger last = (NSInteger)_tracks.count - 1;
                const NSInteger raw = [self trackIndexAtY:p.y inBand:1] - [self trackIndexAtY:_dragStart.y inBand:1];
                NSInteger lo = NSIntegerMax, hi = NSIntegerMin;
                if (raw != 0) {
                    for (JFWDragItem *it in _dragOrder) {
                        if (![self canMoveDragItem:it toTrack:MIN(MAX(it.origTrack + raw, 0), last)]) continue;
                        lo = MIN(lo, it.origTrack);
                        hi = MAX(hi, it.origTrack);
                    }
                }
                if (lo <= hi) trackDelta = MIN(MAX(raw, -lo), last - hi);
            }
            for (JFWDragItem *it in _dragOrder) {
                it.curRange = JFWTimeRangeMake(it.origRange.start + delta, it.origRange.duration);
                const NSInteger target = it.origTrack + trackDelta;
                it.curTrack = (trackDelta != 0 && [self canMoveDragItem:it toTrack:target]) ? target : it.origTrack;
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
        if (v) v.frame = [self contentFrameForRange:it.curRange track:it.curTrack];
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
                NSInteger track = q.track, idx = q.item;
                if (track == old.track && idx > old.item) idx--;           // removal
                if (track == updated.track && idx >= updated.item) idx++;   // insertion
                current[j] = [NSIndexPath indexPathForItem:idx inTrack:track];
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
    for (JFWDragItem *item in _dragOrder) {   // dragged items were raised; put them back in z-order
        JFWTimelineItemView *v = _visibleViews[item.path];
        if (v && wasActive) { [v removeFromSuperview]; [self insertItemView:v]; }
    }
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
