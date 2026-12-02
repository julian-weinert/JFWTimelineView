//
//  JFWTimelineView.m
//  JFWTimelineView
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
    NSInteger displayPosition;     // position among all tracks in display order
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

@interface JFWTimelineContentView : NSView <NSDraggingSource>
@property (nonatomic, weak) JFWTimelineView *owner;
/// 0 floating (a strip pinned above the scrolling area), 1 scrolling (the document view), 2 sinking (below).
@property (nonatomic, assign) NSInteger band;
/// Overlay layers, above the item layers: the end marker's line and dimmed area.
@property (nonatomic, readonly) CALayer *endLine, *endShade;
/// The lane of the track being dragged to a new place (see -[JFWTimelineView reorderDragged:]): a translucent row
/// that follows the pointer above the other items, below the lifted track's own items.
@property (nonatomic, readonly) CALayer *liftLayer;
@end

// Methods of JFWTimelineView used by the content view; implemented below.
@interface JFWTimelineView (ContentViewSupport)
- (void)drawContentInRect:(NSRect)dirty band:(NSInteger)band;
- (void)contentMouseDown:(NSEvent *)event inBand:(NSInteger)band;
- (void)contentMouseDragged:(NSEvent *)event;
- (void)contentMouseUp:(NSEvent *)event;
- (void)contentKeyDown:(NSEvent *)event;
- (BOOL)contentHandlesZoomForScroll:(NSEvent *)event atPoint:(NSPoint)point;
- (void)contentMagnify:(NSEvent *)event atPoint:(NSPoint)point;
- (void)contentSelectAll;
- (void)contentDeleteSelection;
- (void)contentAddCursorRectsInBand:(NSInteger)band;
- (NSDragOperation)contentDraggingUpdated:(id<NSDraggingInfo>)info inBand:(NSInteger)band;
- (void)contentDraggingExited;
- (BOOL)contentPerformDrop:(id<NSDraggingInfo>)info;
- (NSDragOperation)contentSourceOperationMaskForContext:(NSDraggingContext)context;
- (void)contentDraggedItemsEndedWithOperation:(NSDragOperation)operation;
@end

@implementation JFWTimelineContentView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _band = 1;
        self.wantsLayer = YES;
        // The end marker: a line and a dimmed area beyond it, above the items (the playhead is above all of it).
        _endShade = [CALayer layer];
        _endShade.backgroundColor = [NSColor colorWithWhite:0 alpha:0.35].CGColor;
        _endShade.zPosition = 0.5;
        _endShade.hidden = YES;
        _endLine = [CALayer layer];
        _endLine.backgroundColor = [NSColor colorWithWhite:0.75 alpha:0.9].CGColor;
        _endLine.zPosition = 0.6;
        _endLine.hidden = YES;
        _liftLayer = [CALayer layer];
        _liftLayer.backgroundColor = [NSColor colorWithWhite:0.22 alpha:0.85].CGColor;
        _liftLayer.borderColor = [NSColor colorWithWhite:0.05 alpha:0.9].CGColor;
        _liftLayer.borderWidth = 1;
        _liftLayer.zPosition = 0.1;   // above the other items (0), below the lifted ones (0.2) and the overlays
        _liftLayer.hidden = YES;
        [self.layer addSublayer:_liftLayer];
        [self.layer addSublayer:_endShade];
        [self.layer addSublayer:_endLine];
    }
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)drawRect:(NSRect)dirtyRect { [self.owner drawContentInRect:dirtyRect band:_band]; }

/// The resize cursor over item edges is a standard cursor rect; the owner supplies the rects.
- (void)resetCursorRects {
    [super resetCursorRects];
    [self.owner contentAddCursorRectsInBand:_band];
}

#pragma mark Drops and dragging out (see the data source's drop methods)

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info { return [self.owner contentDraggingUpdated:info inBand:_band]; }
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info { return [self.owner contentDraggingUpdated:info inBand:_band]; }
- (void)draggingExited:(nullable id<NSDraggingInfo>)info    { [self.owner contentDraggingExited]; }
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info    { return YES; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info       { return [self.owner contentPerformDrop:info]; }
- (void)draggingEnded:(id<NSDraggingInfo>)info              { [self.owner contentDraggingExited]; }

- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return [self.owner contentSourceOperationMaskForContext:context];
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)screenPoint operation:(NSDragOperation)operation {
    [self.owner contentDraggedItemsEndedWithOperation:operation];
}

- (void)mouseDown:(NSEvent *)e    { [self.owner contentMouseDown:e inBand:_band]; }
- (void)mouseDragged:(NSEvent *)e { [self.owner contentMouseDragged:e]; }
- (void)mouseUp:(NSEvent *)e      { [self.owner contentMouseUp:e]; }
- (void)keyDown:(NSEvent *)e      { [self.owner contentKeyDown:e]; }
- (void)selectAll:(id)sender      { [self.owner contentSelectAll]; }
- (void)delete:(id)sender         { [self.owner contentDeleteSelection]; }

- (void)scrollWheel:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (![self.owner contentHandlesZoomForScroll:event atPoint:p]) {
        [self.owner handleScrollWheelEvent:event passingOn:^{ [super scrollWheel:event]; }];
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
/// 0 floating, 1 scrolling, 2 sinking: which tracks' headers this document hosts.
@property (nonatomic, assign) NSInteger band;
@end

@interface JFWTimelineView (HeaderDocSupport)
- (void)headerDoc:(JFWTimelineHeaderDocView *)doc mouseDown:(NSEvent *)event;
- (void)headerDocMouseDragged:(NSEvent *)event;
- (void)headerDocMouseUp:(NSEvent *)event;
- (void)headerDocAddCursorRects:(JFWTimelineHeaderDocView *)doc;
@end

@implementation JFWTimelineHeaderDocView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)resetCursorRects { [super resetCursorRects]; [self.owner headerDocAddCursorRects:self]; }
- (void)mouseDown:(NSEvent *)e    { [self.owner headerDoc:self mouseDown:e]; }
- (void)mouseDragged:(NSEvent *)e { [self.owner headerDocMouseDragged:e]; }
- (void)mouseUp:(NSEvent *)e      { [self.owner headerDocMouseUp:e]; }
/// Scrolling over the headers scrolls the tracks; the header scroll view only ever follows them.
- (void)scrollWheel:(NSEvent *)e  { [self.owner handleScrollWheelEvent:e passingOn:^{ [self.owner.scrollView scrollWheel:e]; }]; }
@end

#pragma mark - Timeline view

@implementation JFWTimelineView {
    NSScrollView *_scrollView;
    JFWTimelineContentView *_content;
    JFWTimelineContentView *_dragContent;   // the band content the current drag started in
    JFWTimelineHeaderView *_header;
    CALayer *_playheadLayer;   // the playhead line over the whole track area
    CALayer *_marqueeLayer;    // the rubber band, above the playhead
    NSArray<NSPasteboardType> *_dropTypes;   // what the client registered for; the content views register only while drops are implemented
    BOOL _dropValid;                         // the last validation said yes ...
    NSInteger _dropTrack;                    // ... for this track ...
    JFWTime _dropTime;                       // ... and time
    CALayer *_dropRowLayer, *_dropLineLayer; // the drop indicator: the target track's row and a line at the time
    NSArray<NSIndexPath *> *_draggedOutPaths;
    NSMutableArray<CALayer *> *_dragGhosts;   // while Option-dragging: the originals, dimmed, where they were
    JFWTimelineHeaderColumnView *_headerColumn;   // track headers: column, synchronised scroll view, document
    NSScrollView *_headerScroll;
    JFWTimelineHeaderDocView *_headerDoc;
    JFWTimelineHeaderDocView *_headerFloatDoc, *_headerSinkDoc;   // headers of the pinned tracks, fixed in the column
    NSMutableDictionary<NSNumber *, NSView *> *_visibleHeaders;
    BOOL _headersEnabled;                         // the delegate provides header views
    CGFloat _lastHeaderOffsetY;
    CGFloat _lastScrollX;           // horizontal scroll offset at the last bounds change (to tell horizontal scrolls)
    NSInteger _internalScroll;      // > 0 while the library itself is scrolling
    BOOL _followStopped;            // during playback: the user scrolled away or turned following off
    BOOL _widthDragging;
    // Reordering tracks by dragging a header: armed on mouse down, active after a few points of movement.
    NSInteger _reorderTrack;                      // the track whose header was pressed, or -1
    NSInteger _reorderBand;
    BOOL _reorderActive;
    CGFloat _reorderStartWindowY;
    NSInteger _reorderFrom, _reorderNewPos;       // positions in the band's track list: where the track is, where it would land
    NSInteger _reorderLo, _reorderHi;             // the run of movable tracks around it: the positions it can move within
    CGFloat _reorderGrab, _reorderPointerY;       // pointer offset within the pressed header; pointer y, in the header document
    JFWTimelineHeaderDocView *_reorderDoc;        // where the press happened
    CGFloat _widthDragStartX, _widthDragStartWidth;
    NSInteger _heightDragTrack;                   // track whose header bottom edge is being dragged, or -1
    CGFloat _heightDragStartY, _heightDragStartHeight;
    JFWTimelineContentView *_floatContent;   // the pinned strips: floating subviews of the scroll view, created
    JFWTimelineContentView *_sinkContent;    // only while a band has tracks (see -refreshPinnedBands)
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
    // Drag selection (a press on empty space): armed on mouse down, active after a few points of movement.
    BOOL _marqueeArmed, _marqueeActive, _marqueeToggle;
    NSPoint _marqueeAnchor;                 // in _dragContent's coordinates, so it scrolls with the content
    NSSet<NSIndexPath *> *_marqueeBase;     // the selection the rubber band adds to (toggles) with Command / Shift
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
static const CGFloat kOverscrollMargin = 1000;   // how far beyond the content's right edge the end marker's dimming reaches (elastic overscroll)
static const CGFloat kMinimumItemWidth = 14;   // narrower items (a zero-length marker) are widened to this, centred on their time
static const CGFloat kEdgeGrabWidth = 8;
static const JFWTime kMinimumItemDuration = 0.05;
static const CGFloat kEditSnapPixels = 8;    // same for moving and resizing items
static const CGFloat kScrubSnapPixels = 8;   // how close (in points) the scrub position must be to a region edge to snap

static BOOL JFWLayerYRunsDown(NSView *view);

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
    _reorderTrack = -1;

    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.wantsLayer = YES;
    // Clip to our own frame. Without it AppKit's backing content layer of this view was observed
    // painting over a sibling above it (the demo's transport bar). clipsToBounds does this on 14+.
    self.layer.masksToBounds = YES;

    // The playhead line: one layer above everything, spanning the track area (the floating, scrolling and sinking
    // bands alike), positioned from the scroll offset in -updatePlayheadPosition. Its handle is in the ruler.
    _playheadLayer = [CALayer layer];
    _playheadLayer.backgroundColor = [NSColor colorWithWhite:1 alpha:0.9].CGColor;
    _playheadLayer.zPosition = 100;   // above every subview's layer
    _playheadLayer.hidden = YES;
    [self.layer addSublayer:_playheadLayer];

    // The rubber band of a drag selection: one layer over the track area, above the playhead.
    _marqueeLayer = [CALayer layer];
    _marqueeLayer.backgroundColor = [NSColor.controlAccentColor colorWithAlphaComponent:0.15].CGColor;
    _marqueeLayer.borderColor = [NSColor.controlAccentColor colorWithAlphaComponent:0.9].CGColor;
    _marqueeLayer.borderWidth = 1;
    _marqueeLayer.zPosition = 101;   // above the playhead (100)
    _marqueeLayer.hidden = YES;
    [self.layer addSublayer:_marqueeLayer];

    // The drop indicator of a drag onto the timeline: the target row, tinted, and a line at the drop time.
    _dropRowLayer = [CALayer layer];
    _dropRowLayer.backgroundColor = [NSColor.controlAccentColor colorWithAlphaComponent:0.18].CGColor;
    _dropRowLayer.borderColor = [NSColor.controlAccentColor colorWithAlphaComponent:0.7].CGColor;
    _dropRowLayer.borderWidth = 1;
    _dropRowLayer.zPosition = 99;   // above the items, below the playhead
    _dropRowLayer.hidden = YES;
    [self.layer addSublayer:_dropRowLayer];
    _dropLineLayer = [CALayer layer];
    _dropLineLayer.backgroundColor = NSColor.controlAccentColor.CGColor;
    _dropLineLayer.zPosition = 99;
    _dropLineLayer.hidden = YES;
    [self.layer addSublayer:_dropLineLayer];

    _content = [[JFWTimelineContentView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    _content.owner = self;
    _content.band = 1;

    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scrollView.hasVerticalScroller = YES;
    _scrollView.hasHorizontalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.horizontalScrollElasticity = NSScrollElasticityAllowed;   // rubber-band both ways, even when everything fits
    _scrollView.verticalScrollElasticity = NSScrollElasticityAllowed;
    _scrollView.drawsBackground = NO;
    _scrollView.borderType = NSNoBorder;
    _scrollView.documentView = _content;
    _scrollView.contentView.postsBoundsChangedNotifications = YES;
    _scrollView.automaticallyAdjustsContentInsets = NO;   // the insets reserve room for the pinned strips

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
    _headerDoc.band = 1;
    _headerScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _headerScroll.hasVerticalScroller = NO;
    _headerScroll.verticalScrollElasticity = NSScrollElasticityAllowed;   // lets the clip view take the tracks' rubber-band offsets
    _headerScroll.hasHorizontalScroller = NO;
    _headerScroll.drawsBackground = NO;
    _headerScroll.borderType = NSNoBorder;
    _headerScroll.documentView = _headerDoc;
    [_headerColumn addSubview:_headerScroll];
    [self addSubview:_headerColumn];

    // (The playhead line and the end marker are layers of the content views; their handles are layers
    // in the header, see -updatePlayheadPosition and -updateEndMarker.)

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
    // Pinned tracks' headers sit in strips above and below the synchronised scroll view.
    const CGFloat topH = [self floatingHeight], bottomH = [self sinkingHeight];
    const CGFloat middle = MAX(clip.height - topH - bottomH, 0);
    _headerScroll.frame = NSMakeRect(0, _headerHeight + topH, hw, middle);
    _headerDoc.frame = NSMakeRect(0, 0, hw, MAX(_content.frame.size.height, middle));
    for (NSInteger band = 0; band < 3; band += 2) {
        JFWTimelineHeaderDocView *doc = [self headerDocForBand:band create:(band == 0 ? topH : bottomH) > 0];
        const CGFloat h = band == 0 ? topH : bottomH;
        doc.hidden = h <= 0;
        doc.frame = NSMakeRect(0, band == 0 ? _headerHeight : _headerHeight + topH + middle, hw, h);
    }
    [self syncHeaderScroll];
}

- (void)syncHeaderScroll {
    NSClipView *c = _headerScroll.contentView;
    const CGFloat y = _scrollView.contentView.bounds.origin.y + _scrollView.contentInsets.top;   // the first row below the floating strip
    if (c.bounds.origin.y != y) {
        [c scrollToPoint:NSMakePoint(0, y)];   // not constrained (the header scroll view allows elasticity): the headers follow the rubber band too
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

/// The pinned strips' heights: the floating band above the scrolling area, the sinking band below it.
- (CGFloat)floatingHeight { return _floatContent ? _bandHeight[0] : 0; }
- (CGFloat)sinkingHeight { return _sinkContent ? _bandHeight[2] : 0; }

/// The content view of a band (nil for a pinned band without tracks).
- (JFWTimelineContentView *)contentViewForBand:(NSInteger)band {
    return band == 0 ? _floatContent : band == 2 ? _sinkContent : _content;
}

/// The content views that exist, floating first.
- (NSArray<JFWTimelineContentView *> *)bandContents {
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:3];
    if (_floatContent) [a addObject:_floatContent];
    [a addObject:_content];
    if (_sinkContent) [a addObject:_sinkContent];
    return a;
}

/// Creates or removes the pinned strips to match which bands have tracks. A strip is a floating subview of
/// the scroll view: AppKit keeps it fixed along the vertical axis while the document scrolls, and moves it
/// with the horizontal scroll, so the items inside use the same x coordinates as the scrolling tracks.
- (void)refreshPinnedBands {
    for (NSInteger band = 0; band < 3; band += 2) {
        const BOOL needed = _bandTracks[band].count > 0;
        JFWTimelineContentView *strip = band == 0 ? _floatContent : _sinkContent;
        if (needed && !strip) {
            strip = [[JFWTimelineContentView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
            strip.owner = self;
            strip.band = band;
            strip.layer.masksToBounds = YES;   // without it the strip's backing layer paints over the ruler and the document
            [_scrollView addFloatingSubview:strip forAxis:NSEventGestureAxisVertical];
            if (band == 0) _floatContent = strip; else _sinkContent = strip;
        } else if (!needed && strip) {
            [strip removeFromSuperview];
            if (band == 0) _floatContent = nil; else _sinkContent = nil;
        }
    }
    [self updateDragRegistration];   // new strips take drops too
}

- (void)updateContentSize {
    NSSize viewport = _scrollView.contentSize;
    CGFloat w = [self contentWidthForViewportWidth:viewport.width];
    // The pinned strips take their height from the scrolling area (which may shrink to nothing).
    const CGFloat topH = [self floatingHeight], bottomH = [self sinkingHeight];
    const CGFloat middle = MAX(viewport.height - topH - bottomH, 0);
    CGFloat h = MAX(middle, _totalHeight);
    NSEdgeInsets insets = NSEdgeInsetsMake(topH, 0, bottomH, 0);
    if (!NSEdgeInsetsEqual(_scrollView.contentInsets, insets)) {
        _scrollView.contentInsets = insets;
        _scrollView.scrollerInsets = NSEdgeInsetsMake(0, 0, -bottomH, 0);   // the horizontal scroller below the sinking strip
    }
    NSSize cur = _content.frame.size;
    // While the end handle is dragged left the extent follows the marker but never below what is scrolled
    // into view: shrinking past it would clamp the scroll offset, shift the content under the pointer and
    // feed that shift into the next proposal. The view settles when the drag ends (-endMarkerDragDidEnd).
    if (_endMarkerDragging) w = MAX(w, _scrollView.contentView.bounds.origin.x + viewport.width);
    if (cur.width != w || cur.height != h) {
        _internalScroll++;   // a shorter extent can clamp the scroll offset: not the user's doing
        [_content setFrameSize:NSMakeSize(w, h)];
        _internalScroll--;
    }
    // Floating strips: x in document coordinates, y relative to the scrolling area at rest.
    if (_floatContent) _floatContent.frame = NSMakeRect(0, -topH, w + kOverscrollMargin, topH);
    if (_sinkContent) _sinkContent.frame = NSMakeRect(0, middle, w + kOverscrollMargin, bottomH);
}

/// A scroll wheel event on the tracks. During playback a direct one (the wheel, or a trackpad with fingers down, not
/// the momentum after they lift) that moves mainly sideways stops following, when the event arrives: scroll views
/// may move the content later or elsewhere than inside the event, so the scrolling itself is not what is watched.
- (void)handleScrollWheelEvent:(NSEvent *)event passingOn:(void (^)(void))scroll {
    const BOOL direct = event.momentumPhase == NSEventPhaseNone;
    if (direct && _playing && !_followStopped && event.scrollingDeltaX != 0 && fabs(event.scrollingDeltaX) >= fabs(event.scrollingDeltaY)) {
        [self willChangeValueForKey:@"following"];
        _followStopped = YES;
        [self didChangeValueForKey:@"following"];
    }
    scroll();
}

/// Whether a horizontal scroll that is happening now comes from a mouse press or drag (the scroller, autoscrolling a
/// drag); the wheel is handled by -handleScrollWheelEvent:passingOn:.
- (BOOL)userIsScrollingDirectly {
    const NSEventType type = NSApp.currentEvent.type;
    return type == NSEventTypeLeftMouseDown || type == NSEventTypeLeftMouseDragged;
}

- (void)clipViewBoundsDidChange:(NSNotification *)note {
    const CGFloat scrollX = _scrollView.contentView.bounds.origin.x;
    if (scrollX != _lastScrollX) {
        _lastScrollX = scrollX;
        // A horizontal scroll with the mouse (the scroller, a drag at the edge) stops following until playback stops.
        // Not the library's own scrolls, and not inertia or the springing back of the rubber band (the wheel itself is
        // handled where its events arrive).
        if (_playing && _internalScroll == 0 && !_inLayout && !_followStopped && [self userIsScrollingDirectly]) {
            [self willChangeValueForKey:@"following"];
            _followStopped = YES;
            [self didChangeValueForKey:@"following"];
        }
    }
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

#pragma mark Drag and drop

/// The content views take drops only while the data source implements both drop methods; the types are the ones the
/// client registered.
- (void)updateDragRegistration {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    const BOOL on = _dropTypes.count && [ds respondsToSelector:@selector(timelineView:validateDrop:proposedTrack:proposedTime:)]
        && [ds respondsToSelector:@selector(timelineView:acceptDrop:onTrack:atTime:)];
    for (JFWTimelineContentView *c in [self bandContents]) {
        if (on) [c registerForDraggedTypes:_dropTypes]; else [c unregisterDraggedTypes];
    }
}

- (void)registerForDraggedTypes:(NSArray<NSPasteboardType> *)types {
    _dropTypes = [types copy];
    [self updateDragRegistration];
}

- (void)unregisterDraggedTypes {
    _dropTypes = nil;
    [self updateDragRegistration];
}

- (void)hideDropIndicator {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _dropRowLayer.hidden = _dropLineLayer.hidden = YES;
    [CATransaction commit];
}

/// Shows the drop indicator on a track at a time.
- (void)showDropIndicatorOnTrack:(NSInteger)track atTime:(JFWTime)time {
    JFWTrackCache *c = _tracks[track];
    JFWTimelineContentView *content = [self contentViewForBand:c->band];
    const NSRect area = _scrollView.frame;
    const NSRect row = NSIntersectionRect([self convertRect:NSMakeRect(0, c->y, content.frame.size.width, c->height) fromView:content], area);
    const NSRect line = NSIntersectionRect([self convertRect:NSMakeRect(time * _pixelsPerSecond - 1, c->y, 2, c->height) fromView:content], area);
    const BOOL down = JFWLayerYRunsDown(self);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _dropRowLayer.hidden = NSIsEmptyRect(row);
    if (!NSIsEmptyRect(row)) _dropRowLayer.frame = CGRectMake(row.origin.x, down ? row.origin.y : self.bounds.size.height - NSMaxY(row), row.size.width, row.size.height);
    _dropLineLayer.hidden = NSIsEmptyRect(line);
    if (!NSIsEmptyRect(line)) _dropLineLayer.frame = CGRectMake(line.origin.x, down ? line.origin.y : self.bounds.size.height - NSMaxY(line), line.size.width, line.size.height);
    [CATransaction commit];
}

/// Scrolls the view while a drag hovers near its edges (on every dragging update).
- (void)autoscrollForDragAtWindowPoint:(NSPoint)windowPoint {
    NSClipView *clip = _scrollView.contentView;
    const NSPoint p = [clip convertPoint:windowPoint fromView:nil];
    const CGFloat zone = 30;
    const NSSize size = clip.bounds.size;
    if (p.x < zone) [self scrollToOffsetX:self.scrollOffsetX - MAX((zone - p.x) / 2, 1)];
    else if (p.x > size.width - zone) [self scrollToOffsetX:self.scrollOffsetX + MAX((p.x - (size.width - zone)) / 2, 1)];
    const NSEdgeInsets insets = _scrollView.contentInsets;
    const CGFloat topEdge = insets.top, bottomEdge = size.height - insets.bottom;
    CGFloat dy = 0;
    if (p.y < topEdge + zone && p.y >= topEdge - zone) dy = -MAX((topEdge + zone - p.y) / 2, 1);
    else if (p.y > bottomEdge - zone && p.y <= bottomEdge + zone) dy = MAX((p.y - (bottomEdge - zone)) / 2, 1);
    if (dy != 0) {
        NSRect target = clip.bounds;
        target.origin.y += dy;
        [clip scrollToPoint:[clip constrainBoundsRect:target].origin];
        [_scrollView reflectScrolledClipView:clip];
    }
}

/// Asks the data source on every dragging update (see -timelineView:validateDrop:proposedTrack:proposedTime:).
- (NSDragOperation)contentDraggingUpdated:(id<NSDraggingInfo>)info inBand:(NSInteger)band {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    _dropValid = NO;
    if (![ds respondsToSelector:@selector(timelineView:validateDrop:proposedTrack:proposedTime:)]
        || ![ds respondsToSelector:@selector(timelineView:acceptDrop:onTrack:atTime:)]) {
        [self hideDropIndicator];
        return NSDragOperationNone;
    }
    [self autoscrollForDragAtWindowPoint:info.draggingLocation];
    JFWTimelineContentView *content = [self contentViewForBand:band];
    const NSPoint p = [content convertPoint:info.draggingLocation fromView:nil];
    NSInteger track = [self trackIndexAtY:p.y inBand:band];
    if (track < 0) {   // a band without tracks
        [self hideDropIndicator];
        return NSDragOperationNone;
    }
    const BOOL snap = _snapsToGrid && !(NSEvent.modifierFlags & NSEventModifierFlagCommand);   // Option is the copy modifier of drags
    BOOL hit;
    JFWTime time = [self snappedEdge:MAX(0, p.x / _pixelsPerSecond) enabled:snap hit:&hit];
    const NSDragOperation operation = [ds timelineView:self validateDrop:info proposedTrack:&track proposedTime:&time];
    track = MIN(MAX(track, 0), (NSInteger)_tracks.count - 1);
    time = MAX(time, 0);
    if (operation == NSDragOperationNone) {
        [self hideDropIndicator];
        return NSDragOperationNone;
    }
    _dropValid = YES;
    _dropTrack = track;
    _dropTime = time;
    [self showDropIndicatorOnTrack:track atTime:time];
    return operation;
}

- (void)contentDraggingExited {
    _dropValid = NO;
    [self hideDropIndicator];
}

/// Takes the drop the last validation approved.
- (BOOL)contentPerformDrop:(id<NSDraggingInfo>)info {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    const BOOL valid = _dropValid;
    [self contentDraggingExited];
    if (!valid || ![ds respondsToSelector:@selector(timelineView:acceptDrop:onTrack:atTime:)]) return NO;
    const BOOL taken = [ds timelineView:self acceptDrop:info onTrack:_dropTrack atTime:_dropTime];
    if (taken) [self reloadData];
    return taken;
}

- (NSDragOperation)contentSourceOperationMaskForContext:(NSDraggingContext)context {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    if ([ds respondsToSelector:@selector(timelineView:sourceOperationMaskForDraggingContext:)]) {
        return [ds timelineView:self sourceOperationMaskForDraggingContext:context];
    }
    return NSDragOperationCopy;
}

- (void)contentDraggedItemsEndedWithOperation:(NSDragOperation)operation {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    NSArray<NSIndexPath *> *paths = _draggedOutPaths;
    _draggedOutPaths = nil;
    if (paths.count && [ds respondsToSelector:@selector(timelineView:didDragItemsAtIndexPaths:operation:)]) {
        [ds timelineView:self didDragItemsAtIndexPaths:paths operation:operation];
    }
}

/// During a move drag, when the pointer leaves the timeline: hands the dragged items to AppKit as a dragging session
/// (if the data source has pasteboard writers for them) and cancels the timeline's own drag. Returns whether it did.
- (BOOL)beginExternalDragIfLeftBounds:(NSEvent *)event {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    if (![ds respondsToSelector:@selector(timelineView:pasteboardWriterForItemAtIndexPath:)]) return NO;
    if (NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds)) return NO;
    NSMutableArray<NSDraggingItem *> *items = [NSMutableArray array];
    NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
    JFWTimelineContentView *source = _dragContent;
    for (JFWDragItem *it in _dragOrder) {
        JFWTimelineItemView *v = _visibleViews[it.path];
        id<NSPasteboardWriting> writer = v ? [ds timelineView:self pasteboardWriterForItemAtIndexPath:it.path] : nil;
        if (!writer) continue;
        NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
        [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
        NSImage *image = [[NSImage alloc] initWithSize:v.bounds.size];
        [image addRepresentation:rep];
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:writer];
        [item setDraggingFrame:[source convertRect:v.bounds fromView:v] contents:image];
        [items addObject:item];
        [paths addObject:it.path];
    }
    if (!items.count) return NO;
    [self cancelDragState];   // the items return to their places
    _draggedOutPaths = paths;
    [source beginDraggingSessionWithItems:items event:event source:source];
    return YES;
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
    [self invalidateHeaderCursorRects];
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

/// Like -enumerateTracksInBand:..., but for the rows as displayed: while tracks are reordered those of the band
/// are displaced (see -reorderPreviewYOfTrack:), so each is tested at its displayed position.
- (void)enumerateDisplayedTracksInBand:(NSInteger)band fromY:(CGFloat)y0 toY:(CGFloat)y1
                            usingBlock:(void (^)(NSInteger track, JFWTrackCache *cache))block {
    if (!(_reorderActive && band == _reorderBand)) {
        [self enumerateTracksInBand:band fromY:y0 toY:y1 usingBlock:block];
        return;
    }
    for (NSNumber *t in _bandTracks[band]) {
        JFWTrackCache *c = _tracks[t.integerValue];
        const CGFloat y = [self reorderPreviewYOfTrack:t.integerValue];
        if (y + c->height > y0 && y < y1) block(t.integerValue, c);
    }
}

/// Calls `block` for each track of `band` whose rows intersect [y0, y1), in band coordinates, top to bottom.
- (void)enumerateTracksInBand:(NSInteger)band fromY:(CGFloat)y0 toY:(CGFloat)y1
                   usingBlock:(void (^)(NSInteger track, JFWTrackCache *cache))block {
    NSArray<NSNumber *> *tracks = _bandTracks[band];
    const NSInteger n = (NSInteger)tracks.count;
    if (n == 0) return;
    NSInteger lo = 0, hi = n - 1;   // the last track starting at or before y0
    while (lo < hi) {
        NSInteger mid = (lo + hi + 1) / 2;
        if (_tracks[tracks[mid].integerValue]->y <= y0) lo = mid; else hi = mid - 1;
    }
    for (NSInteger k = lo; k < n; k++) {
        JFWTrackCache *c = _tracks[tracks[k].integerValue];
        if (c->y >= y1) break;
        if (c->y + c->height <= y0) continue;
        block(tracks[k].integerValue, c);
    }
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
    for (JFWTimelineContentView *c in [self bandContents]) {
        NSPoint p = [c convertPoint:point fromView:self];
        JFWTimelineItemView *v = [self itemViewAtContentPoint:p inContent:c];
        if (v) return v.indexPath;
    }
    return nil;
}

// The playhead and end marker layers of the scrolling band (every band's content has its own).
- (CALayer *)playheadLine { return _playheadLayer; }
- (CALayer *)endLine { return _content.endLine; }
- (CALayer *)endShade { return _content.endShade; }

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
    _internalScroll++;
    [clip scrollToPoint:NSMakePoint(x, clip.bounds.origin.y)];
    [_scrollView reflectScrolledClipView:clip];
    _internalScroll--;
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
    view.alphaValue = 1;
    view.layer.zPosition = 0;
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
- (void)assignBands {   // (also creates or removes the pinned strips)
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
    for (NSInteger pos = 0; pos < (NSInteger)_displayOrder.count; pos++) _tracks[_displayOrder[pos].integerValue]->displayPosition = pos;
    [self refreshPinnedBands];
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
    [self invalidateHeaderCursorRects];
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
    x = floor(_endMarkerTime * _pixelsPerSecond);   // the line's pixel column, content coordinates
    for (JFWTimelineContentView *c in [self bandContents]) {
        c.endLine.hidden = c.endShade.hidden = !_endMarkerEnabled;
        if (_endMarkerEnabled) {
            const CGFloat h = c.frame.size.height, w = c.frame.size.width;
            c.endLine.frame = CGRectMake(x, 0, 1, h);
            // Past the content's right edge too: the elastic overscroll shows what lies beyond it. (A pinned strip
            // is wider than the document for the same reason, see -updateContentSize.)
            c.endShade.frame = CGRectMake(x + 1, 0, MAX(w - x - 1, 0) + kOverscrollMargin, h);
        }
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
        _internalScroll++;   // the animated scroll is ours, until it ends
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.2;
            [clip.animator setBoundsOrigin:NSMakePoint(target, clip.bounds.origin.y)];
        } completionHandler:^{
            self->_internalScroll--;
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
    [self updateDragRegistration];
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
    // Widen the window by half the minimum item width: a narrow item just outside it still reaches in.
    const JFWTime margin = kMinimumItemWidth / 2 / _pixelsPerSecond;
    JFWTime t0 = vis.origin.x / _pixelsPerSecond - margin;
    JFWTime t1 = NSMaxX(vis) / _pixelsPerSecond + margin;

    // Each band is culled against its own visible rows: the scrolling band against the part of the clip
    // view not covered by the pinned strips, the strips against their whole height.
    const NSEdgeInsets insets = _scrollView.contentInsets;
    NSMutableSet<NSIndexPath *> *needed = [NSMutableSet set];
    for (NSInteger band = 0; band < 3; band++) {
        const CGFloat y0 = band == 1 ? vis.origin.y + insets.top : 0;
        const CGFloat y1 = band == 1 ? NSMaxY(vis) - insets.bottom : _bandHeight[band];
        [self enumerateDisplayedTracksInBand:band fromY:y0 toY:y1 usingBlock:^(NSInteger t, JFWTrackCache *c) {
            if (c->count == 0) return;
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
        }];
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
    NSMutableSet<NSIndexPath *> *fresh = [NSMutableSet set];
    for (NSIndexPath *p in needed) {
        if (_visibleViews[p]) continue;
        [fresh addObject:p];
        JFWTimelineItemView *v = [del timelineView:self viewForItemAtIndexPath:p];
        if (!v) continue;
        v.hidden = NO;
        v.indexPath = p;
        [self setFixedTrack:!v.allowsTrackChange forPath:p];
        v.selected = [_selection containsObject:p];
        v.locked = [self itemLockedAtPath:p];
        JFWTimelineContentView *content = [self contentViewForBand:_tracks[p.track]->band];
        if (v.superview != content) [self insertItemView:v inContent:content];
        _visibleViews[p] = v;
    }

    // Position all of them (cheap: frame only; redraw happens only if the size changed).
    __block BOOL framesChanged = NO;
    [_visibleViews enumerateKeysAndObjectsUsingBlock:^(NSIndexPath *p, JFWTimelineItemView *v, BOOL *stop) {
        NSRect f = [self contentFrameForPath:p];
        const BOOL lifted = self->_reorderActive && p.track == self->_reorderTrack;
        if (self->_reorderActive) f.origin.y += [self reorderPreviewYOfTrack:p.track] - self->_tracks[p.track]->y;   // the whole track moves
        if (!NSEqualRects(v.frame, f)) {
            if (self->_reorderActive && !lifted && ![fresh containsObject:p]) {   // displaced tracks slide, the lifted one follows the pointer
                [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) { ctx.duration = 0.15; ctx.allowsImplicitAnimation = YES; v.frame = f; }];
            } else {
                v.frame = f;
            }
            framesChanged = YES;
        }
        const CGFloat alpha = lifted ? 0.75 : 1, z = lifted ? 0.2 : 0;
        if (v.alphaValue != alpha) v.alphaValue = alpha;
        if (v.layer.zPosition != z) v.layer.zPosition = z;
    }];
    if (framesChanged || gone.count) {   // rects follow the item frames
        for (JFWTimelineContentView *c in [self bandContents]) [c.window invalidateCursorRectsForView:c];
    }
    [self trimReuseQueues];
}

#pragma mark Track headers

static const CGFloat kHeaderEdgeGrabWidth = 4;   // right edge of the column: drag to change its width

/// Like -updateVisibleItems, for the header column: asks the delegate for views of the tracks
/// intersecting the viewport, recycles the others, and positions them at their track's y.
- (JFWTimelineHeaderDocView *)headerDocForBand:(NSInteger)band create:(BOOL)create {
    if (band == 1) return _headerDoc;
    JFWTimelineHeaderDocView *__strong *slot = band == 0 ? &_headerFloatDoc : &_headerSinkDoc;
    if (!*slot && create) {
        *slot = [[JFWTimelineHeaderDocView alloc] initWithFrame:NSZeroRect];
        (*slot).owner = self;
        (*slot).band = band;
        [_headerColumn addSubview:*slot];
    }
    return *slot;
}

- (NSArray<JFWTimelineHeaderDocView *> *)headerDocs {
    NSMutableArray *a = [NSMutableArray arrayWithObject:_headerDoc];
    if (_headerFloatDoc) [a addObject:_headerFloatDoc];
    if (_headerSinkDoc) [a addObject:_headerSinkDoc];
    return a;
}

- (void)invalidateHeaderCursorRects {
    for (NSView *d in [self headerDocs]) [d.window invalidateCursorRectsForView:d];
}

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
    const NSEdgeInsets insets = _scrollView.contentInsets;
    NSMutableSet<NSNumber *> *needed = [NSMutableSet set];
    for (NSInteger band = 0; band < 3; band++) {
        const CGFloat y0 = band == 1 ? vis.origin.y + insets.top : 0;
        const CGFloat y1 = band == 1 ? NSMaxY(vis) - insets.bottom : _bandHeight[band];
        [self enumerateDisplayedTracksInBand:band fromY:y0 toY:y1 usingBlock:^(NSInteger t, JFWTrackCache *c) { [needed addObject:@(t)]; }];
    }
    BOOL changed = NO;
    NSMutableSet<NSNumber *> *fresh = [NSMutableSet set];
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
        JFWTimelineHeaderDocView *doc = [self headerDocForBand:_tracks[k.integerValue]->band create:YES];
        if (v.superview != doc) [doc addSubview:v];
        _visibleHeaders[k] = v;
        [fresh addObject:k];
        changed = YES;
    }
    [_visibleHeaders enumerateKeysAndObjectsUsingBlock:^(NSNumber *k, NSView *v, BOOL *stop) {
        JFWTrackCache *c = self->_tracks[k.integerValue];
        const BOOL lifted = self->_reorderActive && k.integerValue == self->_reorderTrack;
        NSRect f = NSMakeRect(0, [self reorderPreviewYOfTrack:k.integerValue], hw, c->height);
        if (!NSEqualRects(v.frame, f)) {
            if (self->_reorderActive && !lifted && ![fresh containsObject:k]) {   // the others slide; the pressed one follows the pointer
                [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) { ctx.duration = 0.15; ctx.allowsImplicitAnimation = YES; v.frame = f; }];   // model value set at once
            } else {
                v.frame = f;
            }
        }
        v.alphaValue = lifted ? 0.75 : 1;
        if (lifted && v.superview.subviews.lastObject != v) [v.superview addSubview:v positioned:NSWindowAbove relativeTo:nil];   // above the others
    }];
    if (changed) [self invalidateHeaderCursorRects];
    [self trimReuseQueues];
}

- (BOOL)canChangeHeightOfTrack:(NSInteger)track {
    id<JFWTimelineViewDelegate> del = _delegate;
    return [del respondsToSelector:@selector(timelineView:canChangeHeightOfTrack:)]
        && [del timelineView:self canChangeHeightOfTrack:track];
}

/// The track whose bottom edge is within the grab zone of doc-view y (and can be resized), or -1.
- (NSInteger)resizableTrackAtBottomEdgeY:(CGFloat)y inBand:(NSInteger)band {
    for (NSNumber *k in _visibleHeaders) {
        JFWTrackCache *c = _tracks[k.integerValue];
        if (c->band != band) continue;
        if (fabs(y - (c->y + c->height)) <= kHeaderEdgeGrabWidth && [self canChangeHeightOfTrack:k.integerValue]) return k.integerValue;
    }
    return -1;
}

- (void)headerDocAddCursorRects:(JFWTimelineHeaderDocView *)doc {
    const CGFloat hw = [self effectiveHeaderWidth];
    if (_maxTrackHeaderWidth > _minTrackHeaderWidth) {
        [doc addCursorRect:NSMakeRect(hw - kHeaderEdgeGrabWidth, 0, kHeaderEdgeGrabWidth, doc.frame.size.height)
                    cursor:[NSCursor resizeLeftRightCursor]];
    }
    for (NSNumber *k in _visibleHeaders) {   // the bottom edge of every resizable track's header
        JFWTrackCache *c = _tracks[k.integerValue];
        if (c->band != doc.band || ![self canChangeHeightOfTrack:k.integerValue]) continue;
        [doc addCursorRect:NSMakeRect(0, c->y + c->height - kHeaderEdgeGrabWidth, hw - kHeaderEdgeGrabWidth, 2 * kHeaderEdgeGrabWidth)
                           cursor:[NSCursor resizeUpDownCursor]];
    }
}

- (void)headerDoc:(JFWTimelineHeaderDocView *)doc mouseDown:(NSEvent *)event {
    const NSPoint p = [doc convertPoint:event.locationInWindow fromView:nil];
    _widthDragging = NO;
    _heightDragTrack = -1;
    [self endReorder];
    if (p.x >= [self effectiveHeaderWidth] - kHeaderEdgeGrabWidth) {
        _widthDragging = YES;
        _widthDragStartX = [self convertPoint:event.locationInWindow fromView:nil].x;
        _widthDragStartWidth = _trackHeaderWidth;
        return;
    }
    const NSInteger t = [self resizableTrackAtBottomEdgeY:p.y inBand:doc.band];
    if (t >= 0) {
        _heightDragTrack = t;
        _heightDragStartY = [self convertPoint:event.locationInWindow fromView:nil].y;   // not the doc: a pinned strip moves while it resizes
        _heightDragStartHeight = _tracks[t]->height;
        return;
    }
    // Elsewhere in a header: the start of a drag that reorders tracks, if the client allows moving this one.
    const NSInteger track = [self trackIndexAtY:p.y inBand:doc.band];
    NSArray<NSNumber *> *list = _bandTracks[doc.band];
    id<JFWTimelineViewDataSource> ds = _dataSource;
    if (track >= 0 && p.y >= 0 && p.y < _bandHeight[doc.band] && list.count > 1
        && [ds respondsToSelector:@selector(timelineView:moveTrack:toIndex:)]   // both methods are needed: off by default
        && [ds respondsToSelector:@selector(timelineView:canMoveTrack:)] && [ds timelineView:self canMoveTrack:track]) {
        // A track that may not move stays where it is, and cannot be passed either (that would shift it by one):
        // the track moves within the run of movable tracks around it.
        const NSInteger from = (NSInteger)[list indexOfObject:@(track)];
        NSInteger lo = from, hi = from;
        while (lo > 0 && [ds timelineView:self canMoveTrack:list[lo - 1].integerValue]) lo--;
        while (hi < (NSInteger)list.count - 1 && [ds timelineView:self canMoveTrack:list[hi + 1].integerValue]) hi++;
        if (lo == hi) return;   // boxed in by tracks that cannot move
        _reorderTrack = track;
        _reorderBand = doc.band;
        _reorderDoc = doc;
        _reorderStartWindowY = event.locationInWindow.y;
        _reorderLo = lo;
        _reorderHi = hi;
        _reorderFrom = _reorderNewPos = from;
        _reorderGrab = p.y - _tracks[track]->y;
        _reorderPointerY = p.y;
    }
}

/// Position of the track's header while a reorder is shown (band coordinates). The pressed header follows the
/// pointer inside its band; the headers between its old and its new place slide apart by its height.
- (CGFloat)reorderPreviewYOfTrack:(NSInteger)t {
    JFWTrackCache *c = _tracks[t];
    if (!_reorderActive || c->band != _reorderBand) return c->y;
    JFWTrackCache *dragged = _tracks[_reorderTrack];
    if (t == _reorderTrack) {   // follows the pointer, inside the run of movable tracks
        NSArray<NSNumber *> *list = _bandTracks[_reorderBand];
        JFWTrackCache *first = _tracks[list[_reorderLo].integerValue], *last = _tracks[list[_reorderHi].integerValue];
        return MIN(MAX(_reorderPointerY - _reorderGrab, first->y), MAX(last->y + last->height - dragged->height, first->y));
    }
    NSInteger bandStart = 0;
    for (NSInteger b = 0; b < _reorderBand; b++) bandStart += (NSInteger)_bandTracks[b].count;
    const NSInteger k = c->displayPosition - bandStart;   // position in the band's list
    if (_reorderFrom < _reorderNewPos && k > _reorderFrom && k <= _reorderNewPos) return c->y - dragged->height;
    if (_reorderNewPos < _reorderFrom && k >= _reorderNewPos && k < _reorderFrom) return c->y + dragged->height;
    return c->y;
}

/// Shows the lifted track's lane (a translucent row) in its band's content at the pointer, hides it elsewhere.
- (void)updateReorderLift {
    for (JFWTimelineContentView *c in [self bandContents]) {
        const BOOL here = _reorderActive && c.band == _reorderBand;
        c.liftLayer.hidden = !here;
        if (!here) continue;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        c.liftLayer.frame = CGRectMake(0, [self reorderPreviewYOfTrack:_reorderTrack], c.frame.size.width, _tracks[_reorderTrack]->height);
        [CATransaction commit];
    }
}

/// Ends the reorder state. Headers and items keep the positions they have until the next update pass.
- (void)endReorder {
    for (JFWTimelineContentView *c in [self bandContents]) c.liftLayer.hidden = YES;
    _reorderTrack = -1;
    _reorderActive = NO;
    _reorderDoc = nil;
}

- (void)reorderDragged:(NSEvent *)event {
    if (!_reorderActive && fabs(event.locationInWindow.y - _reorderStartWindowY) < 3) return;
    _reorderActive = YES;
    // The scrolling band scrolls when the pointer leaves its visible rows (like other drags: on drag events).
    if (_reorderBand == 1) {
        const CGFloat y = [_reorderDoc convertPoint:event.locationInWindow fromView:nil].y;
        NSClipView *clip = _scrollView.contentView;
        const NSEdgeInsets insets = _scrollView.contentInsets;
        const CGFloat top = clip.bounds.origin.y + insets.top, bottom = NSMaxY(clip.bounds) - insets.bottom;
        const CGFloat delta = y < top ? -MIN(top - y, 30) : y > bottom ? MIN(y - bottom, 30) : 0;
        if (delta != 0) {
            NSRect target = clip.bounds;
            target.origin.y += delta;
            [clip scrollToPoint:[clip constrainBoundsRect:target].origin];
            [_scrollView reflectScrolledClipView:clip];
        }
    }
    _reorderPointerY = [_reorderDoc convertPoint:event.locationInWindow fromView:nil].y;
    // The dragged header passes a neighbour once its leading edge (the top when moving up, the bottom when moving
    // down) crosses the neighbour's middle. An edge, not the header's own middle, so the first and the last track
    // of a band can always be passed: the header stops at the band's ends, but its edge reaches every middle,
    // whatever the heights are.
    NSArray<NSNumber *> *list = _bandTracks[_reorderBand];
    const CGFloat top = [self reorderPreviewYOfTrack:_reorderTrack], bottom = top + _tracks[_reorderTrack]->height;
    NSInteger newPos = _reorderFrom;
    for (NSInteger k = _reorderFrom - 1; k >= _reorderLo; k--) {
        JFWTrackCache *c = _tracks[list[k].integerValue];
        if (top >= c->y + c->height / 2) break;
        newPos = k;
    }
    if (newPos == _reorderFrom) {
        for (NSInteger k = _reorderFrom + 1; k <= _reorderHi; k++) {
            JFWTrackCache *c = _tracks[list[k].integerValue];
            if (bottom <= c->y + c->height / 2) break;
            newPos = k;
        }
    }
    _reorderNewPos = newPos;
    [self updateReorderLift];
    [self updateVisibleTrackHeaders];   // moves the pressed header and slides the others apart
    [self updateVisibleItems];          // and the same for the tracks themselves
}

/// Maps selected items to the track indices after moving track `from` to `to`.
- (NSSet<NSIndexPath *> *)selectionAfterMovingTrack:(NSInteger)from toIndex:(NSInteger)to {
    NSMutableSet *mapped = [NSMutableSet set];
    for (NSIndexPath *p in _selection) {
        NSInteger t = p.track;
        if (t == from) t = to;
        else if (from < to && t > from && t <= to) t--;
        else if (from > to && t >= to && t < from) t++;
        [mapped addObject:[NSIndexPath indexPathForItem:p.item inTrack:t]];
    }
    return mapped;
}

- (void)reorderDropped {
    const NSInteger track = _reorderTrack;
    NSArray<NSNumber *> *list = _bandTracks[_reorderBand];
    const NSInteger to = (_reorderActive && _reorderNewPos != _reorderFrom) ? list[_reorderNewPos].integerValue : -1;
    const BOOL wasActive = _reorderActive;
    [self endReorder];
    if (to < 0) {   // dropped in place: nothing to ask; the headers return to their rows
        if (wasActive) { [self updateVisibleTrackHeaders]; [self updateVisibleItems]; }
        return;
    }
    id<JFWTimelineViewDataSource> ds = _dataSource;
    if ([ds respondsToSelector:@selector(timelineView:moveTrack:toIndex:)] && [ds timelineView:self moveTrack:track toIndex:to]) {
        [self applySelection:[self selectionAfterMovingTrack:track toIndex:to] notify:YES];
    }
    [self reloadData];   // the track structure may have changed either way
}

- (void)headerDocMouseDragged:(NSEvent *)event {
    if (_reorderTrack >= 0) {
        [self reorderDragged:event];
    } else if (_widthDragging) {
        self.trackHeaderWidth = _widthDragStartWidth + ([self convertPoint:event.locationInWindow fromView:nil].x - _widthDragStartX);
    } else if (_heightDragTrack >= 0 && _heightDragTrack < (NSInteger)_tracks.count) {
        // The client owns the logic: report the proposed height, then re-read the heights. If the client
        // ignores the call, heightOfTrack: still returns the old value and nothing changes.
        const CGFloat y = [self convertPoint:event.locationInWindow fromView:nil].y;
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
    if (_reorderTrack >= 0) [self reorderDropped];
}

/// Resizable items (regions) go below the fixed ones (markers), so markers are never hidden.
- (void)insertItemView:(JFWTimelineItemView *)v inContent:(JFWTimelineContentView *)content {
    if (v.isResizable) {
        for (NSView *sub in content.subviews) {
            if ([sub isKindOfClass:[JFWTimelineItemView class]] && !((JFWTimelineItemView *)sub).isResizable) {
                [content addSubview:v positioned:NSWindowBelow relativeTo:sub];
                return;
            }
        }
    }
    [content addSubview:v];
}

#pragma mark Playhead

+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    return [key isEqualToString:@"following"] ? NO : [super automaticallyNotifiesObserversForKey:key];
}

- (BOOL)isFollowing {
    if (_playing) return (_followsPlayhead || _autoFollowsPlayhead) && !_followStopped;
    return _followsPlayhead;
}

- (void)setFollowsPlayhead:(BOOL)followsPlayhead {
    [self willChangeValueForKey:@"following"];
    _followsPlayhead = followsPlayhead;
    if (_playing) _followStopped = !followsPlayhead;   // an explicit choice for this playback: YES resumes, NO stops
    [self didChangeValueForKey:@"following"];
}

- (void)setAutoFollowsPlayhead:(BOOL)autoFollowsPlayhead {
    [self willChangeValueForKey:@"following"];
    _autoFollowsPlayhead = autoFollowsPlayhead;
    [self didChangeValueForKey:@"following"];
}

- (void)setPlaying:(BOOL)playing {
    if (playing == _playing) return;
    [self willChangeValueForKey:@"following"];
    _playing = playing;
    _followStopped = NO;   // every playback starts afresh; stopping restores the user's setting
    [self didChangeValueForKey:@"following"];
}

- (void)setCurrentTime:(JFWTime)currentTime {
    if (currentTime == _currentTime) return;
    _currentTime = currentTime;
    if (self.following) {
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

/// Whether layer y runs down the screen for this view's layer (AppKit's backing layers of flipped views, and the
/// window's root layer, do not say by `geometryFlipped` alone: ask where layer points land).
static BOOL JFWLayerYRunsDown(NSView *view) {
    CALayer *root = view.window.contentView.layer;
    if (!root || !view.layer) return YES;
    CGPoint a = [view.layer convertPoint:CGPointZero toLayer:root];
    CGPoint b = [view.layer convertPoint:CGPointMake(0, 10) toLayer:root];
    return (b.y > a.y) == root.geometryFlipped;
}

/// Cheap: moves the line (one layer over the track area) and the handle (a layer in the ruler) with implicit
/// animations disabled. No view frame changes, no invalidation, no layout. The line is hidden while the playhead is
/// outside the visible part of the timeline.
- (void)updatePlayheadPosition {
    const CGFloat x = floor(_currentTime * _pixelsPerSecond);   // the line's pixel column, content coordinates
    const CGFloat relative = x - self.scrollOffsetX;            // in the clip view
    const NSSize clip = _scrollView.contentSize;
    const CGFloat scale = self.window.backingScaleFactor ?: 1;
    const NSRect area = _scrollView.frame;                      // the track area in this view
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _playheadLayer.hidden = !(relative >= 0 && relative < clip.width);
    const CGFloat top = JFWLayerYRunsDown(self) ? area.origin.y : self.bounds.size.height - area.origin.y - clip.height;
    _playheadLayer.frame = CGRectMake(area.origin.x + floor(relative * scale) / scale, top, 1, clip.height);
    [CATransaction commit];
    [_header setPlayheadX:relative];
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

- (void)drawContentInRect:(NSRect)dirty band:(NSInteger)band {
    // Background
    [[NSColor colorWithWhite:0.13 alpha:1] setFill];
    NSRectFill(dirty);

    // Track lanes of this band, alternating by display position
    [self enumerateTracksInBand:band fromY:dirty.origin.y toY:NSMaxY(dirty) usingBlock:^(NSInteger t, JFWTrackCache *c) {
        NSRect lane = NSMakeRect(dirty.origin.x, c->y, dirty.size.width, c->height);
        [[NSColor colorWithWhite:(c->displayPosition % 2 == 0) ? 0.175 : 0.155 alpha:1] setFill];
        NSRectFill(NSIntersectionRect(lane, dirty));
        [[NSColor colorWithWhite:0.07 alpha:1] setFill];
        NSRectFill(NSIntersectionRect(NSMakeRect(dirty.origin.x, c->y + c->height - 1, dirty.size.width, 1), dirty));
    }];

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

/// Whether the user may select this item (-timelineView:canSelectItemAtIndexPath:, YES if not implemented).
- (BOOL)canSelectItemAtPath:(NSIndexPath *)path {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    return ![ds respondsToSelector:@selector(timelineView:canSelectItemAtIndexPath:)] || [ds timelineView:self canSelectItemAtIndexPath:path];
}

- (void)contentSelectAll {
    NSMutableSet *all = [NSMutableSet set];
    for (NSInteger t = 0; t < (NSInteger)_tracks.count; t++) {
        for (NSInteger i = 0; i < _tracks[t]->count; i++) {
            NSIndexPath *p = [NSIndexPath indexPathForItem:i inTrack:t];
            if ([self canSelectItemAtPath:p]) [all addObject:p];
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
- (JFWTimelineItemView *)itemViewAtContentPoint:(NSPoint)p inContent:(JFWTimelineContentView *)content {
    for (NSView *v in [content.subviews reverseObjectEnumerator]) {
        if (v.hidden || ![v isKindOfClass:[JFWTimelineItemView class]]) continue;
        if (NSPointInRect(p, v.frame)) return (JFWTimelineItemView *)v;
    }
    return nil;
}

- (BOOL)canSetTimeRange {
    return [_dataSource respondsToSelector:@selector(timelineView:setTimeRange:forItemAtIndexPath:)];
}
- (BOOL)canMoveInTime {
    return [self canSetTimeRange] || [self canMoveAcrossTracks];
}
/// Whether the user may resize this item: its view is resizable (regions are, markers are not), the new range
/// can be applied, and the data source says yes. Off unless the data source implements
/// -timelineView:canResizeItemAtIndexPath:.
- (BOOL)canResizeItemView:(JFWTimelineItemView *)v {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    return v.isResizable && v.indexPath && [self canMoveInTime] && ![self itemLockedAtPath:v.indexPath]
        && [ds respondsToSelector:@selector(timelineView:canResizeItemAtIndexPath:)]
        && [ds timelineView:self canResizeItemAtIndexPath:v.indexPath];
}
/// Whether the data source says this item is locked (not implemented: no item is).
- (BOOL)itemLockedAtPath:(NSIndexPath *)path {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    return [ds respondsToSelector:@selector(timelineView:isItemLockedAtIndexPath:)] && [ds timelineView:self isItemLockedAtIndexPath:path];
}
/// Whether the user may move this item at all (in time, or to another track): editing is implemented, the item is
/// not locked and the data source does not forbid it (-timelineView:canMoveItemAtIndexPath:, YES if not implemented).
- (BOOL)canMoveItemAtPath:(NSIndexPath *)path {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    if (![self canMoveInTime] || [self itemLockedAtPath:path]) return NO;
    return ![ds respondsToSelector:@selector(timelineView:canMoveItemAtIndexPath:)] || [ds timelineView:self canMoveItemAtIndexPath:path];
}
- (BOOL)canMoveAcrossTracks {
    return [_dataSource respondsToSelector:@selector(timelineView:moveItemAtIndexPath:toTrack:timeRange:)];
}

- (JFWDragMode)dragModeForPoint:(NSPoint)p inView:(JFWTimelineItemView *)v {
    NSRect f = v.frame;
    CGFloat edge = MIN(kEdgeGrabWidth, f.size.width / 3);
    if ([self canResizeItemView:v]) {
        if (p.x - f.origin.x < edge) return JFWDragModeResizeLeft;
        if (NSMaxX(f) - p.x < edge) return JFWDragModeResizeRight;
    }
    return [self canMoveItemAtPath:v.indexPath] ? JFWDragModeMove : JFWDragModeNone;
}

/// Adds a resize cursor rect for the left and right edge zone of every visible resizable item.
- (void)contentAddCursorRectsInBand:(NSInteger)band {
    JFWTimelineContentView *content = [self contentViewForBand:band];
    NSCursor *cursor = [NSCursor resizeLeftRightCursor];
    for (NSView *v in content.subviews) {
        if (v.hidden || ![v isKindOfClass:[JFWTimelineItemView class]]) continue;
        JFWTimelineItemView *item = (JFWTimelineItemView *)v;
        if (![self canResizeItemView:item]) continue;
        NSRect hit = item.frame;
        CGFloat edge = MIN(kEdgeGrabWidth, hit.size.width / 3);
        [content addCursorRect:NSMakeRect(hit.origin.x, v.frame.origin.y, edge, v.frame.size.height) cursor:cursor];
        [content addCursorRect:NSMakeRect(NSMaxX(hit) - edge, v.frame.origin.y, edge, v.frame.size.height) cursor:cursor];
    }
}

- (void)contentMouseDown:(NSEvent *)event inBand:(NSInteger)band {
    [self cancelDragState];
    JFWTimelineContentView *content = [self contentViewForBand:band];
    [content.window makeFirstResponder:content];
    _dragContent = content;

    NSPoint p = [content convertPoint:event.locationInWindow fromView:nil];
    JFWTimelineItemView *hit = [self itemViewAtContentPoint:p inContent:content];
    if (hit && ![self canSelectItemAtPath:hit.indexPath]) hit = nil;   // an item that cannot be selected is not there for the mouse
    BOOL toggle = (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagShift)) != 0;

    if (!hit) {
        if (!toggle) [self applySelection:[NSSet set] notify:YES];
        _marqueeArmed = YES;
        _marqueeToggle = toggle;
        _marqueeAnchor = p;
        _marqueeBase = [_selection copy];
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
        if (mode == JFWDragModeMove && ![self canMoveItemAtPath:ip]) continue;   // selected items that may not move stay where they are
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

/// Paths of the items intersecting `rect` (in _dragContent's coordinates), over all three bands. Only the part
/// of the scrolling band that is not covered by a pinned strip counts.
- (NSSet<NSIndexPath *> *)pathsInMarqueeRect:(NSRect)rect {
    NSMutableSet *paths = [NSMutableSet set];
    const NSEdgeInsets insets = _scrollView.contentInsets;
    const NSRect clip = _scrollView.contentView.bounds;
    for (NSInteger band = 0; band < 3; band++) {
        JFWTimelineContentView *c = [self contentViewForBand:band];
        if (!c) continue;
        NSRect r = [c convertRect:rect fromView:_dragContent];
        if (band == 1) r = NSIntersectionRect(r, NSMakeRect(clip.origin.x, clip.origin.y + insets.top, clip.size.width, clip.size.height - insets.top - insets.bottom));
        else r = NSIntersectionRect(r, c.bounds);
        if (NSIsEmptyRect(r)) continue;
        const JFWTime margin = kMinimumItemWidth / 2 / _pixelsPerSecond;
        const JFWTime t0 = NSMinX(r) / _pixelsPerSecond - margin, t1 = NSMaxX(r) / _pixelsPerSecond + margin;
        [self enumerateTracksInBand:band fromY:NSMinY(r) toY:NSMaxY(r) usingBlock:^(NSInteger t, JFWTrackCache *tc) {
            for (NSInteger k = 0; k < tc->count; k++) {   // sorted by start: stop at the first one past the rectangle
                const JFWItemEntry e = tc->entries[k];
                if (e.start >= t1) break;
                if (e.end <= t0) continue;
                const NSRect f = [self contentFrameForRange:JFWTimeRangeMake(e.start, e.end - e.start) track:t];
                if (NSMaxX(f) > NSMinX(r) && NSMinX(f) < NSMaxX(r) && NSMaxY(f) > NSMinY(r) && NSMinY(f) < NSMaxY(r)) {
                    NSIndexPath *path = [NSIndexPath indexPathForItem:e.index inTrack:t];
                    if ([self canSelectItemAtPath:path]) [paths addObject:path];
                }
            }
        }];
    }
    return paths;
}

- (void)showMarqueeRect:(NSRect)rect {   // NSZeroRect hides it
    // `rect` is in the coordinates of the content view the drag started in; the layer is in this view's, clipped to the
    // track area (the bands are not distinguished: it is one rectangle over the floating, scrolling and sinking tracks).
    const NSRect r = NSIsEmptyRect(rect) ? NSZeroRect : NSIntersectionRect([self convertRect:rect fromView:_dragContent], _scrollView.frame);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _marqueeLayer.hidden = NSIsEmptyRect(r);
    if (!NSIsEmptyRect(r)) {
        const CGFloat top = JFWLayerYRunsDown(self) ? r.origin.y : self.bounds.size.height - NSMaxY(r);
        _marqueeLayer.frame = CGRectMake(r.origin.x, top, r.size.width, r.size.height);
    }
    [CATransaction commit];
}

- (void)marqueeDragged:(NSEvent *)event {
    [_content autoscroll:event];
    const NSPoint p = [_dragContent convertPoint:event.locationInWindow fromView:nil];
    if (!_marqueeActive && fabs(p.x - _marqueeAnchor.x) < 3 && fabs(p.y - _marqueeAnchor.y) < 3) return;
    _marqueeActive = YES;
    const NSRect rect = NSMakeRect(MIN(p.x, _marqueeAnchor.x), MIN(p.y, _marqueeAnchor.y),
                                   fabs(p.x - _marqueeAnchor.x), fabs(p.y - _marqueeAnchor.y));
    NSSet<NSIndexPath *> *inside = [self pathsInMarqueeRect:rect];
    NSMutableSet *result = [_marqueeBase mutableCopy];
    if (_marqueeToggle) {   // Command / Shift: items inside the band flip, like a click
        for (NSIndexPath *ip in inside) { if ([result containsObject:ip]) [result removeObject:ip]; else [result addObject:ip]; }
    } else {
        result = [inside mutableCopy];
    }
    [self applySelection:result notify:YES];
    [self showMarqueeRect:rect];
}

- (void)endMarquee {
    if (_marqueeActive) [self showMarqueeRect:NSZeroRect];
    _marqueeArmed = _marqueeActive = NO;
    _marqueeBase = nil;
}

- (void)contentMouseDragged:(NSEvent *)event {
    if (_marqueeArmed) { [self marqueeDragged:event]; return; }
    if (_dragMode == JFWDragModeNone || !_dragAnchor) return;

    if (_dragActive && _dragMode == JFWDragModeMove && [self beginExternalDragIfLeftBounds:event]) return;   // dragging out
    [_content autoscroll:event];   // only the scrolling band's content can scroll; pinned strips just follow x
    NSPoint p = [_dragContent convertPoint:event.locationInWindow fromView:nil];
    CGFloat dx = p.x - _dragStart.x, dy = p.y - _dragStart.y;
    if (!_dragActive) {
        if (fabs(dx) < 3 && fabs(dy) < 3) return;
        _dragActive = YES;
        _clickCollapsesSelection = NO;
        for (JFWDragItem *item in _dragOrder) {   // raise dragged regions above the others
            JFWTimelineItemView *v = _visibleViews[item.path];
            if (v) [v.superview addSubview:v positioned:NSWindowAbove relativeTo:nil];   // above other items
        }
    }

    // Option duplicates a moved item when the data source can duplicate; then only Command disables snapping.
    const BOOL canDuplicate = _dragMode == JFWDragModeMove && [self canDuplicateItems];
    const NSEventModifierFlags flags = event.modifierFlags;
    BOOL snap = _snapsToGrid && !(flags & NSEventModifierFlagCommand) && !((flags & NSEventModifierFlagOption) && !canDuplicate);
    [self setDragGhostsVisible:canDuplicate && (flags & NSEventModifierFlagOption)];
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
            // Tracks are counted in display positions within a band: a drag never moves an item out of
            // its band (a floating or sinking track stays pinned), and the pointer's row sets the shift.
            NSInteger shift = 0;
            if ([self canMoveAcrossTracks]) {
                NSInteger raw = 0;
                const NSInteger band = _dragContent.band;
                NSArray<NSNumber *> *list = _bandTracks[band];
                NSInteger a = [list indexOfObject:@([self trackIndexAtY:p.y inBand:band])];
                NSInteger b = [list indexOfObject:@([self trackIndexAtY:_dragStart.y inBand:band])];
                if (a != NSNotFound && b != NSNotFound) raw = a - b;
                NSInteger lo = NSIntegerMin, hi = NSIntegerMax;   // the shifts every moving item can take
                if (raw != 0) {
                    for (JFWDragItem *it in _dragOrder) {
                        NSArray<NSNumber *> *l = _bandTracks[_tracks[it.origTrack]->band];
                        const NSInteger pos = (NSInteger)[l indexOfObject:@(it.origTrack)];
                        const NSInteger want = MIN(MAX(pos + raw, 0), (NSInteger)l.count - 1);
                        if (![self canMoveDragItem:it toTrack:l[want].integerValue]) continue;
                        lo = MAX(lo, -pos);
                        hi = MIN(hi, (NSInteger)l.count - 1 - pos);
                    }
                }
                if (lo <= hi && lo != NSIntegerMin) shift = MIN(MAX(raw, lo), hi);
            }
            for (JFWDragItem *it in _dragOrder) {
                it.curRange = JFWTimeRangeMake(it.origRange.start + delta, it.origRange.duration);
                it.curTrack = it.origTrack;
                if (shift == 0) continue;
                NSArray<NSNumber *> *l = _bandTracks[_tracks[it.origTrack]->band];
                const NSInteger target = l[[l indexOfObject:@(it.origTrack)] + shift].integerValue;
                if ([self canMoveDragItem:it toTrack:target]) it.curTrack = target;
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
    if (_marqueeArmed) { [self endMarquee]; return; }
    if (_dragMode == JFWDragModeNone) return;
    if (_dragActive) {
        [self commitDragDuplicating:_dragMode == JFWDragModeMove && [self canDuplicateItems] && (event.modifierFlags & NSEventModifierFlagOption)];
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
- (BOOL)canDuplicateItems {
    return [_dataSource respondsToSelector:@selector(timelineView:duplicateItemAtIndexPath:toTrack:timeRange:)];
}

/// Option-drag release: asks the data source for a copy of every dragged item that changed track or time; the
/// originals stay. The copies become the selection.
- (void)commitDuplicatingDrag {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    NSMutableArray<NSIndexPath *> *originals = [NSMutableArray array], *copies = [NSMutableArray array];
    for (JFWDragItem *it in _dragOrder) [originals addObject:it.path];
    for (JFWDragItem *it in _dragOrder) {
        if (it.curTrack == it.origTrack && JFWTimeRangeEqual(it.curRange, it.origRange)) continue;   // dropped where it was
        NSIndexPath *copy = [ds timelineView:self duplicateItemAtIndexPath:it.path toTrack:it.curTrack timeRange:it.curRange];
        if (!copy) continue;
        for (NSMutableArray<NSIndexPath *> *list in @[ originals, copies ]) {   // an insertion shifts later items of its track
            for (NSUInteger j = 0; j < list.count; j++) {
                NSIndexPath *q = list[j];
                if (q.track == copy.track && q.item >= copy.item) list[j] = [NSIndexPath indexPathForItem:q.item + 1 inTrack:q.track];
            }
        }
        [copies addObject:copy];
    }
    [self cancelDragState];
    if (!copies.count) return;
    _selection = [NSMutableSet setWithArray:copies];
    [self reloadData];
    id<JFWTimelineViewDelegate> del = _delegate;
    if ([del respondsToSelector:@selector(timelineViewSelectionDidChange:)]) [del timelineViewSelectionDidChange:self];
}

/// While Option-dragging: leaves the originals behind where they were (an image of each, as it looks) and makes the
/// dragged copies slightly transparent, with the copy cursor. Hiding restores both.
- (void)setDragGhostsVisible:(BOOL)visible {
    if (visible == (_dragGhosts != nil)) return;
    if (!visible) {
        for (CALayer *g in _dragGhosts) [g removeFromSuperlayer];
        _dragGhosts = nil;
        for (JFWDragItem *it in _dragOrder) { _visibleViews[it.path].alphaValue = 1; _visibleViews[it.path].layer.zPosition = 0; }
        [NSCursor.arrowCursor set];
        return;
    }
    _dragGhosts = [NSMutableArray array];
    for (JFWDragItem *it in _dragOrder) {
        JFWTimelineItemView *v = _visibleViews[it.path];
        if (!v) continue;
        NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
        [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
        JFWTimelineContentView *content = [self contentViewForBand:_tracks[it.origTrack]->band];
        const NSRect f = [self contentFrameForRange:it.origRange track:it.origTrack];
        CALayer *ghost = [CALayer layer];
        ghost.contents = (__bridge id)rep.CGImage;
        ghost.contentsScale = self.window.backingScaleFactor ?: 1;
        ghost.zPosition = 0.05;    // above the content view's own drawing layer (lanes, grid) and the items (0), below the dragged copies
        v.alphaValue = 0.7;        // the dragged copy ...
        v.layer.zPosition = 0.2;   // ... above its original
        const CGFloat top = JFWLayerYRunsDown(content) ? f.origin.y : content.bounds.size.height - NSMaxY(f);
        ghost.frame = CGRectMake(f.origin.x, top, f.size.width, f.size.height);
        [content.layer addSublayer:ghost];
        [_dragGhosts addObject:ghost];
    }
    [NSCursor.dragCopyCursor set];
}

- (void)commitDragDuplicating:(BOOL)duplicating {
    if (duplicating) { [self commitDuplicatingDrag]; return; }
    [self commitDrag];
}

- (void)commitDrag {
    id<JFWTimelineViewDataSource> ds = _dataSource;
    BOOL canMove = [self canMoveAcrossTracks];
    BOOL canSet = [self canSetTimeRange];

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
    [self endMarquee];
    [self endReorder];
    BOOL wasActive = _dragActive;
    [self setDragGhostsVisible:NO];
    for (JFWDragItem *item in _dragOrder) {   // dragged items were raised; put them back in z-order
        JFWTimelineItemView *v = _visibleViews[item.path];
        if (v && wasActive) { JFWTimelineContentView *c = (JFWTimelineContentView *)v.superview; [v removeFromSuperview]; [self insertItemView:v inContent:c]; }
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
