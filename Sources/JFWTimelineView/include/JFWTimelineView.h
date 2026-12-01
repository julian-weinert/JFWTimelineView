//
//  JFWTimelineView.h
//  JFWTimeLineView
//
//  A horizontal, NSTableView-like timeline control: tracks are the "rows", items are
//  the reusable "cells", time runs left to right. Content comes from a data source and a
//  delegate; item views are recycled through -makeViewWithIdentifier:.
//
//  An item is a time range in a track. A region is an item with a duration; a marker is an
//  item with zero duration (a point in time). There is no track type: any track may hold
//  either, and the delegate decides what each item looks like and how tall each track is.
//
//  The view is self-contained: it hosts its own NSScrollView, ruler/scrub header and
//  playhead. Add it to a window like any other view.
//

#import <Cocoa/Cocoa.h>
#import "JFWTimelineTypes.h"
#import "JFWTimelineItemView.h"
#import "JFWTimelineRegionView.h"
#import "JFWTimelineMarkerView.h"
#import "JFWTimelineTrackHeaderView.h"

NS_ASSUME_NONNULL_BEGIN

@class JFWTimelineView;

#pragma mark - Data source

@protocol JFWTimelineViewDataSource <NSObject>

- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)timelineView;
- (NSInteger)timelineView:(JFWTimelineView *)timelineView numberOfItemsInTrack:(NSInteger)track;
- (JFWTimeRange)timelineView:(JFWTimelineView *)timelineView timeRangeForItemAtIndexPath:(NSIndexPath *)indexPath;

@optional

/// Total length of the timeline in seconds. It sets the scrollable extent (never less than
/// -minimumDuration, except while the end marker is shown) and, when the client lets the user change
/// it (see below), the position of the end marker. If not implemented, the extent is derived from the last item plus some headroom.
- (JFWTime)durationOfTimelineView:(JFWTimelineView *)timelineView;

/// If this returns YES (and -durationOfTimelineView: is implemented), an end marker appears at the
/// end of the timeline: a line, a dimmed area beyond it, and an arrow-shaped handle in the ruler to
/// drag, like the project end marker in Logic Pro. The scrollable extent is then only a little longer
/// than the marker (and than the last item), and follows it as it moves: it lengthens as the marker is
/// dragged right, and shortens, with a short animated scroll when needed, once the drag ends.
/// -minimumDuration does not stretch it. Not implemented means NO: no marker, and the extent is
/// exactly as without this feature. Re-read on -reloadData and -noteDurationChanged.
- (BOOL)canChangeDurationOfTimelineView:(JFWTimelineView *)timelineView;

/// Whether the user may reorder this track by dragging its header (a drag of the header's empty area; the
/// bottom edge still resizes the track, the column's right edge its width). Needs track headers. Not
/// implemented means NO: no reordering. Reordering stays within the track's band (see
/// -timelineView:trackFloats:): a floating track is moved among the floating tracks, a sinking one among the
/// sinking tracks, any other among the scrolling ones.
///
/// Reordering is off unless the data source implements both this method and -timelineView:moveTrack:toIndex:.
- (BOOL)timelineView:(JFWTimelineView *)timelineView canMoveTrack:(NSInteger)track;

/// The user dropped `track`'s header at a new place. `index` is the track's index after the move, as in
/// NSTableView's moveRowAtIndex:toIndex: (the track is removed first): moving track 0 below track 2 gives
/// index 2, moving track 3 above track 1 gives index 1. Nothing is asked for a drop in place.
///
/// Like every change the client owns the logic: reorder your model and return YES. The timeline then
/// remaps the selection (the moved track's items and the tracks in between follow, and
/// -timelineViewSelectionDidChange: is sent) and calls -reloadData, which re-reads everything including the
/// float / sink answers: a client that pins tracks by index will pin different tracks afterwards.
/// Return NO to refuse the move; the model must then be unchanged and the timeline only reloads.
- (BOOL)timelineView:(JFWTimelineView *)timelineView moveTrack:(NSInteger)track toIndex:(NSInteger)index;

/// The user is dragging the end marker's handle. `duration` is the time under the marker's line,
/// at least 0, snapped like item edits (to the grid, the playhead and item edges; Option disables it,
/// and nothing snaps while the drag scrolls the view). It is sent on every drag event. The timeline
/// does not change the duration itself: store it (clamped or not) so that
/// -durationOfTimelineView: returns it, and the timeline re-reads it right after this call. If you
/// ignore it, or do not implement this method, the marker does not move.
- (void)timelineView:(JFWTimelineView *)timelineView didChangeDuration:(JFWTime)duration;

/// Editing. Items are editable only if the matching method is implemented.
///
/// The index-path return value follows "remove, then insert" semantics (like
/// -[NSTableView moveRowAtIndex:toIndex:]): return the item's index path after the
/// edit. If your model keeps items sorted, the index may change; if the edit was
/// rejected return the unchanged `indexPath` (or nil).

/// Item was moved / resized within its track.
- (nullable NSIndexPath *)timelineView:(JFWTimelineView *)timelineView
                      setTimeRange:(JFWTimeRange)timeRange
              forItemAtIndexPath:(NSIndexPath *)indexPath;

/// Item was dragged onto another track (and possibly also in time).
- (nullable NSIndexPath *)timelineView:(JFWTimelineView *)timelineView
               moveItemAtIndexPath:(NSIndexPath *)indexPath
                             toTrack:(NSInteger)track
                           timeRange:(JFWTimeRange)timeRange;

/// Whether this item may be dragged to `track` (moving it in time is unaffected). Asked while a drag
/// is in progress, once for every track the pointer proposes, never for the item's own track. If the
/// answer is NO the item stays in its current track at that position. If not implemented, the item's
/// view decides: regions may go to any track, markers to none (see -[JFWTimelineItemView
/// allowsTrackChange]). Use it, for example, to let markers move between marker lanes only.
- (BOOL)timelineView:(JFWTimelineView *)timelineView canMoveItemAtIndexPath:(NSIndexPath *)indexPath toTrack:(NSInteger)track;

@end

#pragma mark - Delegate

@protocol JFWTimelineViewDelegate <NSObject>

/// Return a configured item view, normally obtained from -makeViewWithIdentifier:.
/// The timeline sets the frame; set colour, title and any custom content here. A view whose
/// -isResizable is NO can only be moved, never resized.
- (nullable JFWTimelineItemView *)timelineView:(JFWTimelineView *)timelineView
                      viewForItemAtIndexPath:(NSIndexPath *)indexPath;

@optional

/// Optional track headers: return a configured header view for a track, normally obtained from
/// -makeViewWithIdentifier:. Implementing this shows the header column to the left of the tracks.
/// The timeline sets the frame; set title, colour and any custom content here.
- (nullable JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)timelineView viewForHeaderOfTrack:(NSInteger)track;

/// Height of a track in points. Defaults to -defaultTrackHeight. Return a small value for
/// tracks that hold markers. Asked again whenever heights are re-read (a track header resize, or
/// -noteHeightOfTracksChanged), so it must return the client's current height. Values below 1 pt
/// are treated as 1.
- (CGFloat)timelineView:(JFWTimelineView *)timelineView heightOfTrack:(NSInteger)track;

/// Floating and sinking tracks. A track that floats is pinned to the top of the track area, one that
/// sinks to the bottom, both outside the scrolling area: the scrollable area shrinks by their heights and
/// they stay put while the other tracks scroll vertically (they still follow the horizontal scroll and
/// zoom). Floating tracks are shown in track order above the scrolling ones, sinking tracks in track order
/// below them; track indices (and index paths) are unchanged, so the display order is no longer the index
/// order. If a track does both, it floats. Not implemented means NO. Re-read on -reloadData. If the pinned
/// tracks together are taller than the view, the scrolling area shrinks to nothing and they are clipped.
- (BOOL)timelineView:(JFWTimelineView *)timelineView trackFloats:(NSInteger)track;
- (BOOL)timelineView:(JFWTimelineView *)timelineView trackSinks:(NSInteger)track;

/// Track height resizing is entirely up to the client. If this returns YES, the bottom edge of the
/// track's header shows a resize cursor and can be dragged. Not implemented means NO.
- (BOOL)timelineView:(JFWTimelineView *)timelineView canChangeHeightOfTrack:(NSInteger)track;

/// The user is dragging the bottom edge of a track's header. `height` is the track's height when the
/// drag started plus the pointer's offset (at least 1 pt); it is sent on every drag event. The
/// timeline does not change the height itself: store it (clamped or not) so that
/// -timelineView:heightOfTrack: returns it, and the timeline re-reads the heights right after this
/// call. If you ignore it, the track does not resize.
- (void)timelineView:(JFWTimelineView *)timelineView didChangeHeight:(CGFloat)height ofTrack:(NSInteger)track;

/// The user is dragging the scrub handle (or clicked in the ruler). The timeline does NOT
/// move the playhead on its own; call -setCurrentTime: in response.
- (void)timelineView:(JFWTimelineView *)timelineView requestedScrubTime:(JFWTime)time;

/// The selection changed through user interaction.
- (void)timelineViewSelectionDidChange:(JFWTimelineView *)timelineView;

/// The user pressed delete with these items selected.
- (void)timelineView:(JFWTimelineView *)timelineView
didRequestDeleteItemsAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths;

/// Custom ruler label for a major tick. Return nil for the default format.
- (nullable NSString *)timelineView:(JFWTimelineView *)timelineView labelForTime:(JFWTime)time;

@end

#pragma mark - View

@interface JFWTimelineView : NSView

@property (nonatomic, weak, nullable) id<JFWTimelineViewDataSource> dataSource;
@property (nonatomic, weak, nullable) id<JFWTimelineViewDelegate> delegate;

/// Horizontal zoom. Default 60. Clamped to [minPixelsPerSecond, maxPixelsPerSecond].
/// The setter (and pinch / Cmd-scroll zoom) picks what stays in place, in this order:
/// a selected item with an edge in view -> the edge closest to the viewport centre;
/// playhead in view -> the playhead; scrolled to the start / end -> stays left / right aligned;
/// otherwise the viewport centre (the pointer for gestures).
/// The choice is made once per zoom session, see -beginZoom.
@property (nonatomic, assign) double pixelsPerSecond;
@property (nonatomic, assign) double minPixelsPerSecond;   // default 2
@property (nonatomic, assign) double maxPixelsPerSecond;   // default 10000
/// Zoom while keeping `time` at `viewportX` (points from the left edge of the track area).
/// Brackets a continuous zoom (e.g. a slider drag) so the pivot is chosen once, when zooming
/// begins, and kept until -endZoom. Pinch and Cmd/Option-scroll manage their own sessions.
/// Without a session every change of pixelsPerSecond picks the pivot afresh.
- (void)beginZoom;
- (void)endZoom;
- (void)setPixelsPerSecond:(double)pixelsPerSecond anchorTime:(JFWTime)time atViewportX:(CGFloat)viewportX;

/// Playhead position in seconds. Cheap: moves two layers (the line in the track area and the
/// handle in the ruler), no redraw, no view invalidation, no delegate calls.
/// Call from the main thread (e.g. a display link / timer callback).
@property (nonatomic, assign) JFWTime currentTime;

/// If YES the view scrolls to keep the playhead visible as it moves.
@property (nonatomic, assign) BOOL followsPlayhead;

/// Snap item edits (move and resize) to the playhead and to the edges of other items, falling
/// back to the ruler grid; snap the scrubbed playhead to nearby item edges. The items being
/// dragged do not snap to each other. Holding Option temporarily disables snapping.
@property (nonatomic, assign) BOOL snapsToGrid;

@property (nonatomic, assign) CGFloat defaultTrackHeight;  // default 80
@property (nonatomic, assign) CGFloat headerHeight;        // default 40

/// Width of the track header column (shown when the delegate provides header views). The user can
/// drag the column's right edge; the timeline then sets this property, so bindings and KVO see it.
/// The value is clamped to [minTrackHeaderWidth, maxTrackHeaderWidth].
@property (nonatomic, assign) CGFloat trackHeaderWidth;     // default 160
@property (nonatomic, assign) CGFloat minTrackHeaderWidth;  // default 80
@property (nonatomic, assign) CGFloat maxTrackHeaderWidth;  // default 400
/// Minimum scrollable length in seconds when content is shorter. Default 60. Not used while the end
/// marker is shown.
@property (nonatomic, assign) JFWTime minimumDuration;

@property (nonatomic, readonly) JFWTimeRange visibleTimeRange;
@property (nonatomic, readonly) NSScrollView *scrollView;

#pragma mark Reuse

/// Registers an NSView subclass (an item view, later also a track header view) for an identifier.
/// Views are created and recycled like NSTableView cell views, keyed on NSView.identifier.
- (void)registerClass:(nullable Class)viewClass forIdentifier:(NSString *)identifier;
- (nullable __kindof NSView *)makeViewWithIdentifier:(NSString *)identifier;

#pragma mark Reloading

/// Re-reads only the duration (-durationOfTimelineView: and -canChangeDurationOfTimelineView:) and
/// updates the scrollable extent and the end marker. Call it after changing the duration in code;
/// the end marker drag calls it for you.
- (void)noteDurationChanged;

/// Re-reads only the track heights (-timelineView:heightOfTrack:) and re-lays out the tracks, items and
/// headers. Call it after changing a height in code; the header drag calls it for you. Much cheaper
/// than -reloadData, which re-queries every item.
- (void)noteHeightOfTracksChanged;

/// Re-queries the data source and rebuilds all visible item views.
- (void)reloadData;
/// Re-queries the time range and asks the delegate for a fresh view for just this item.
- (void)reloadItemAtIndexPath:(NSIndexPath *)indexPath;

#pragma mark Geometry

- (CGFloat)xForTime:(JFWTime)time;           // in timeline-content coordinates
- (JFWTime)timeForX:(CGFloat)x;
- (NSRect)frameOfItemAtIndexPath:(NSIndexPath *)indexPath;   // coordinates of the content view of the item's band (scrolling document, or the floating / sinking strip); the time range, widened to a minimum width
- (nullable JFWTimelineItemView *)viewForItemAtIndexPath:(NSIndexPath *)indexPath;  // nil if not visible
- (nullable NSIndexPath *)indexPathOfItemAtPoint:(NSPoint)point;  // point in this view's coordinates
- (void)scrollTimeToVisible:(JFWTime)time;

#pragma mark Selection

@property (nonatomic, copy) NSSet<NSIndexPath *> *selectedItemIndexPaths;
- (void)deselectAll;

@end

NS_ASSUME_NONNULL_END
