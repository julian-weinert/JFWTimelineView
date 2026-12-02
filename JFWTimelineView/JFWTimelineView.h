/**
 * @file JFWTimelineView.h
 * @brief A horizontal timeline control for AppKit.
 */

#import <Cocoa/Cocoa.h>
#import "JFWTimelineTypes.h"
#import "JFWTimelineItemView.h"
#import "JFWTimelineRegionView.h"
#import "JFWTimelineMarkerView.h"
#import "JFWTimelineTrackHeaderView.h"

NS_ASSUME_NONNULL_BEGIN

@class JFWTimelineView;

#pragma mark - Data source

/**
 * @brief Supplies the model of a timeline view: the tracks, the items in them, and their time ranges.
 *
 * The three required methods describe the model. Every optional method switches a feature on; without it the
 * feature is off. The client owns the logic of every change: the timeline reports what the user did and
 * re-reads the model afterwards, so ignoring a callback means no change.
 */
@protocol JFWTimelineViewDataSource <NSObject>

/**
 * @brief The number of tracks.
 * @param timelineView The timeline view asking.
 * @return The number of tracks.
 */
- (NSInteger)numberOfTracksInTimelineView:(JFWTimelineView *)timelineView;

/**
 * @brief The number of items in a track.
 * @param timelineView The timeline view asking.
 * @param track The index of the track.
 * @return The number of items in the track.
 */
- (NSInteger)timelineView:(JFWTimelineView *)timelineView numberOfItemsInTrack:(NSInteger)track;

/**
 * @brief The time range of an item.
 *
 * An item with a duration is a region; an item with zero duration is a marker.
 *
 * @param timelineView The timeline view asking.
 * @param indexPath The item, addressed by track and item index.
 * @return The item's start and duration in seconds.
 */
- (JFWTimeRange)timelineView:(JFWTimelineView *)timelineView timeRangeForItemAtIndexPath:(NSIndexPath *)indexPath;

@optional

/**
 * @brief The total length of the timeline in seconds.
 *
 * It sets the scrollable extent (never less than `minimumDuration`, except while the end marker is shown) and,
 * when the client lets the user change it (see `-canChangeDurationOfTimelineView:`), the position of the end
 * marker. If not implemented, the extent is derived from the last item plus some headroom.
 *
 * @param timelineView The timeline view asking.
 * @return The duration in seconds.
 */
- (JFWTime)durationOfTimelineView:(JFWTimelineView *)timelineView;

/**
 * @brief Whether the user may change the duration by dragging the end marker.
 *
 * If this returns YES (and `-durationOfTimelineView:` is implemented), an end marker appears at the end of the
 * timeline: a line, a dimmed area beyond it, and an arrow-shaped handle in the ruler to drag, like the project
 * end marker in Logic Pro. The scrollable extent is then only a little longer than the marker (and than the
 * last item), and follows it as it moves: it lengthens as the marker is dragged right, and shortens, with a
 * short animated scroll when needed, once the drag ends. `minimumDuration` does not stretch it.
 *
 * Not implemented means NO: no marker, and the extent is exactly as without this feature. Re-read on
 * `-reloadData` and `-noteDurationChanged`.
 *
 * @param timelineView The timeline view asking.
 * @return YES to show the end marker.
 */
- (BOOL)canChangeDurationOfTimelineView:(JFWTimelineView *)timelineView;

/**
 * @brief The user is dragging the end marker's handle.
 *
 * The timeline does not change the duration itself: store it (clamped or not) so that
 * `-durationOfTimelineView:` returns it, and the timeline re-reads it right after this call. If you ignore it,
 * or do not implement this method, the marker does not move.
 *
 * @param timelineView The timeline view reporting.
 * @param duration The time under the marker's line, at least 0, snapped like item edits (to the grid, the
 *   playhead and item edges; Option disables it, and nothing snaps while the drag scrolls the view). Sent on
 *   every drag event.
 */
- (void)timelineView:(JFWTimelineView *)timelineView didChangeDuration:(JFWTime)duration;

/**
 * @brief Whether the user may reorder this track by dragging its header.
 *
 * The drag starts on the header's empty area; the bottom edge still resizes the track and the column's right
 * edge its width. Needs track headers. Reordering stays within the track's band (see
 * `-timelineView:trackFloats:`): a floating track is moved among the floating tracks, a sinking one among the
 * sinking tracks, any other among the scrolling ones.
 *
 * A track for which this returns NO stays where it is and cannot be passed either, since passing it would shift it
 * by one: a movable track is reordered only within the run of movable tracks around it. A track between two
 * immovable ones cannot be dragged at all.
 *
 * Reordering is off unless the data source implements both this method and `-timelineView:moveTrack:toIndex:`.
 *
 * @param timelineView The timeline view asking.
 * @param track The index of the track.
 * @return YES if the track may be moved.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView canMoveTrack:(NSInteger)track;

/**
 * @brief The user dropped a track's header at a new place.
 *
 * @p index is the track's index after the move, as in `NSTableView`'s `moveRowAtIndex:toIndex:` (the track is
 * removed first): moving track 0 below track 2 gives index 2, moving track 3 above track 1 gives index 1.
 * Nothing is asked for a drop in place.
 *
 * Like every change the client owns the logic: reorder your model and return YES. The timeline then remaps the
 * selection (the moved track's items and the tracks in between follow, and
 * `-timelineViewSelectionDidChange:` is sent) and calls `-reloadData`, which re-reads everything including the
 * float and sink answers: a client that pins tracks by index will pin different tracks afterwards. Return NO to
 * refuse the move; the model must then be unchanged and the timeline only reloads.
 *
 * @param timelineView The timeline view reporting.
 * @param track The index of the track that was moved.
 * @param index The track's index after the move.
 * @return YES if the model was reordered.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView moveTrack:(NSInteger)track toIndex:(NSInteger)index;

/**
 * @brief An item was moved or resized within its track.
 *
 * Items are editable only if the matching method is implemented. The return value follows "remove, then
 * insert" semantics (like `-[NSTableView moveRowAtIndex:toIndex:]`): return the item's index path after the
 * edit. If your model keeps items sorted, the index may change.
 *
 * @param timelineView The timeline view reporting.
 * @param timeRange The new time range.
 * @param indexPath The item that was edited.
 * @return The item's index path after the edit. If the edit was rejected return @p indexPath unchanged (or nil).
 */
- (nullable NSIndexPath *)timelineView:(JFWTimelineView *)timelineView
                          setTimeRange:(JFWTimeRange)timeRange
                    forItemAtIndexPath:(NSIndexPath *)indexPath;

/**
 * @brief An item was dragged onto another track, and possibly also in time.
 *
 * Items are editable only if the matching method is implemented. The return value follows "remove, then
 * insert" semantics (like `-[NSTableView moveRowAtIndex:toIndex:]`).
 *
 * @param timelineView The timeline view reporting.
 * @param indexPath The item that was moved.
 * @param track The track it was dropped on.
 * @param timeRange The new time range.
 * @return The item's index path after the edit. If the edit was rejected return @p indexPath unchanged (or nil).
 */
- (nullable NSIndexPath *)timelineView:(JFWTimelineView *)timelineView
                   moveItemAtIndexPath:(NSIndexPath *)indexPath
                               toTrack:(NSInteger)track
                             timeRange:(JFWTimeRange)timeRange;

/**
 * @brief Validates a drop onto the timeline: files from the Finder, regions from another timeline or app.
 *
 * This and `-timelineView:acceptDrop:onTrack:atTime:` are the timeline's drag and drop, for crossing the view's
 * boundary. Both must be implemented, and the client must call `-registerForDraggedTypes:` on the timeline view
 * with the pasteboard types it takes, or the timeline accepts no drops. Moving, resizing and reordering inside the
 * timeline do not use it.
 *
 * Asked on every dragging update (enter and move), modelled on `NSTableView`'s `validateDrop`. The timeline proposes
 * the track under the pointer (on a floating or sinking strip, a track of that band; below the last row, the
 * nearest one) and the time under it, snapped like item edits (to the grid, the playhead and the edges of items;
 * Command disables it, as does `snapsToGrid` being off; Option is the copy modifier of drags). The client may retarget
 * both through the pointers. The
 * returned operation drives the cursor; `NSDragOperationNone` shows the no-drop cursor and hides the drop
 * indicator, which otherwise shows the (retargeted) track and time. The pasteboard is `info.draggingPasteboard`; the
 * library defines no pasteboard type, the client reads whatever it registered for.
 *
 * Dragging near the edges scrolls the view.
 *
 * @param timelineView The timeline view asking.
 * @param info The dragging info, including the pasteboard.
 * @param track In: the proposed track. Out: the track to drop on.
 * @param time In: the proposed time in seconds, at least 0. Out: the time to drop at.
 * @return The drag operation the drop would perform, or `NSDragOperationNone` to refuse.
 */
- (NSDragOperation)timelineView:(JFWTimelineView *)timelineView
                   validateDrop:(id<NSDraggingInfo>)info
                  proposedTrack:(NSInteger *)track
                   proposedTime:(JFWTime *)time;

/**
 * @brief Takes a drop onto the timeline.
 *
 * Called on release, only if the last validation returned an operation other than none, with the validated (and
 * possibly retargeted) track and time. The client owns the logic: insert whatever the pasteboard describes into
 * your model and return YES. The timeline then calls `-reloadData`; it does not touch the selection. Return NO if
 * nothing was taken; the timeline changes nothing.
 *
 * @param timelineView The timeline view reporting.
 * @param info The dragging info, including the pasteboard.
 * @param track The track dropped on.
 * @param time The time dropped at, in seconds.
 * @return YES if the drop was taken.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView
          acceptDrop:(id<NSDraggingInfo>)info
             onTrack:(NSInteger)track
              atTime:(JFWTime)time;

/**
 * @brief The pasteboard writer for dragging an item out of the timeline.
 *
 * Dragging items out is off unless this is implemented. When the pointer leaves the timeline's bounds during a move
 * drag, the timeline cancels its own preview (the items return to their places) and starts an AppKit dragging
 * session with these writers, one dragging item per dragged item that has one, and the item views as drag images.
 * The pointer entering a timeline again, this one or another, is handled by the drop methods. Return nil for an
 * item that must not leave the timeline.
 *
 * @param timelineView The timeline view asking.
 * @param indexPath The item being dragged.
 * @return The writer, or nil if the item may not be dragged out.
 */
- (nullable id<NSPasteboardWriting>)timelineView:(JFWTimelineView *)timelineView pasteboardWriterForItemAtIndexPath:(NSIndexPath *)indexPath;

/**
 * @brief The drag operations allowed for a session that drags items out. Optional; the default is copy.
 *
 * @param timelineView The timeline view asking.
 * @param context Whether the destination is in this application or outside it.
 * @return The allowed operations.
 */
- (NSDragOperation)timelineView:(JFWTimelineView *)timelineView sourceOperationMaskForDraggingContext:(NSDraggingContext)context;

/**
 * @brief A dragging session that dragged items out has ended.
 *
 * Optional. The client owns the logic: if the operation was a move (`NSDragOperationMove`, or
 * `NSDragOperationDelete`), remove the items from your model and reload.
 *
 * @param timelineView The timeline view reporting.
 * @param indexPaths The items that were dragged.
 * @param operation The operation the destination performed, `NSDragOperationNone` if the drag was refused or
 *   cancelled.
 */
- (void)timelineView:(JFWTimelineView *)timelineView didDragItemsAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths operation:(NSDragOperation)operation;

/**
 * @brief Whether the user may select an item.
 *
 * Asked for the items the user clicks, sweeps with the rubber band, or selects with Select All. An item that
 * cannot be selected is not there for the mouse: pressing it acts like pressing empty space (it clears the
 * selection, or starts a rubber band), so it can neither be moved nor resized by dragging. It is still drawn, and
 * the client may still select it in code through `selectedItemIndexPaths`. Items that are already selected stay
 * so until the selection changes. If not implemented, every item can be selected.
 *
 * @param timelineView The timeline view asking.
 * @param indexPath The item.
 * @return YES if the user may select the item.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView canSelectItemAtIndexPath:(NSIndexPath *)indexPath;

/**
 * @brief Whether an item is locked: it can be selected, but not moved or resized.
 *
 * A convenience for the two permissions below: a locked item answers NO to `-timelineView:canMoveItemAtIndexPath:`
 * and `-timelineView:canResizeItemAtIndexPath:` whatever those say, and its view's `locked` is set so that it can
 * show it (`JFWTimelineRegionView` draws a lock icon and darkens itself). Selecting, and deleting through the
 * delegate, are not affected. The state is read when the item's view is created and on
 * `-reloadItemAtIndexPath:` and `-reloadData`; after changing it in the model, reload the item. Not implemented
 * means no item is locked.
 *
 * @param timelineView The timeline view asking.
 * @param indexPath The item.
 * @return YES if the item is locked.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView isItemLockedAtIndexPath:(NSIndexPath *)indexPath;

/**
 * @brief Whether the user may move an item: in time, and to another track.
 *
 * Asked for every item of a drag. If this returns NO the item cannot be dragged. Selected items that may not move
 * stay where they are while the others of the selection move. Resizing is separate (see
 * `-timelineView:canResizeItemAtIndexPath:`). Which tracks a movable item may go to is decided by
 * `-timelineView:canMoveItemAtIndexPath:toTrack:`. If not implemented, every item may move, as long as the
 * editing methods are implemented.
 *
 * @param timelineView The timeline view asking.
 * @param indexPath The item.
 * @return YES if the item may move.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView canMoveItemAtIndexPath:(NSIndexPath *)indexPath;

/**
 * @brief Whether the user may resize an item by dragging its left or right edge.
 *
 * Only asked for items whose view is resizable (`-[JFWTimelineItemView resizable]`: regions are, markers are
 * not). If this returns YES the item's edges show a resize cursor and can be dragged; the new range is reported
 * through `-timelineView:setTimeRange:forItemAtIndexPath:` (or `-timelineView:moveItemAtIndexPath:toTrack:timeRange:`
 * if that is the only one implemented). Resizing is off unless the data source implements this method; moving an
 * item in time only needs the editing methods.
 *
 * @param timelineView The timeline view asking.
 * @param indexPath The item.
 * @return YES if the item may be resized.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView canResizeItemAtIndexPath:(NSIndexPath *)indexPath;

/**
 * @brief The user Option-dragged items: duplicate them.
 *
 * Duplicating items by Option-dragging is off unless this is implemented. The drag works like a move: the dragged
 * items follow the pointer (and snap), slightly transparent, while the originals stay where they are, as they look,
 * and the pointer shows the copy cursor. When the user releases with Option held, this is called once for every dragged item whose track
 * or time changed, instead of the move and resize methods; the originals are not touched. Releasing without Option
 * is an ordinary move. Items that may not be moved (see `-timelineView:canMoveItemAtIndexPath:`, `locked`) cannot be
 * duplicated by dragging either.
 *
 * Like every change the client owns the logic: insert a copy into your model and return its index path, or return nil
 * to refuse. The timeline then selects the copies and calls `-reloadData`.
 *
 * Because Option duplicates, it no longer disables snapping while moving items (it still does for resizing, scrubbing
 * and the end marker): hold Command to move without snapping.
 *
 * @param timelineView The timeline view reporting.
 * @param indexPath The item that was duplicated.
 * @param track The track the copy goes to.
 * @param timeRange The time range of the copy.
 * @return The index path of the new item, or nil if no copy was made.
 */
- (nullable NSIndexPath *)timelineView:(JFWTimelineView *)timelineView duplicateItemAtIndexPath:(NSIndexPath *)indexPath toTrack:(NSInteger)track timeRange:(JFWTimeRange)timeRange;

/**
 * @brief Whether an item may be dragged to a track. Moving it in time is unaffected.
 *
 * Asked while a drag is in progress, once for every track the pointer proposes, never for the item's own
 * track. If the answer is NO the item stays in its current track at that position. If not implemented, the
 * item's view decides: regions may go to any track, markers to none (see `-[JFWTimelineItemView
 * allowsTrackChange]`). Use it, for example, to let markers move between marker lanes only.
 *
 * @param timelineView The timeline view asking.
 * @param indexPath The item being dragged.
 * @param track The track the pointer proposes.
 * @return YES if the item may go there.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView canMoveItemAtIndexPath:(NSIndexPath *)indexPath toTrack:(NSInteger)track;

@end

#pragma mark - Delegate

/**
 * @brief Supplies the views of a timeline view and receives its notifications.
 */
@protocol JFWTimelineViewDelegate <NSObject>

/**
 * @brief The view for an item.
 *
 * Return a configured item view, normally obtained from `-makeViewWithIdentifier:`. The timeline sets the
 * frame; set colour, title and any custom content here. A view whose `resizable` is NO can only be moved,
 * never resized.
 *
 * @param timelineView The timeline view asking.
 * @param indexPath The item the view is for.
 * @return The configured view, or nil to show nothing.
 */
- (nullable JFWTimelineItemView *)timelineView:(JFWTimelineView *)timelineView
                        viewForItemAtIndexPath:(NSIndexPath *)indexPath;

@optional

/**
 * @brief The header view of a track.
 *
 * Return a configured header view for a track, normally obtained from `-makeViewWithIdentifier:`. Implementing
 * this shows the header column to the left of the tracks. The timeline sets the frame; set title, colour and
 * any custom content here.
 *
 * @param timelineView The timeline view asking.
 * @param track The index of the track.
 * @return The configured header view.
 */
- (nullable JFWTimelineTrackHeaderView *)timelineView:(JFWTimelineView *)timelineView viewForHeaderOfTrack:(NSInteger)track;

/**
 * @brief The height of a track in points.
 *
 * Defaults to `defaultTrackHeight`. Return a small value for tracks that hold markers. Asked again whenever
 * heights are re-read (a track header resize, or `-noteHeightOfTracksChanged`), so it must return the
 * client's current height. Values below 1 pt are treated as 1.
 *
 * @param timelineView The timeline view asking.
 * @param track The index of the track.
 * @return The height in points.
 */
- (CGFloat)timelineView:(JFWTimelineView *)timelineView heightOfTrack:(NSInteger)track;

/**
 * @brief Whether a track floats: it is pinned to the top of the track area.
 *
 * A floating track stays outside the scrolling area. The scrollable area shrinks by its height and it stays
 * put while the other tracks scroll vertically (it still follows the horizontal scroll and zoom). Floating
 * tracks are shown in track order above the scrolling ones. Track indices (and index paths) are unchanged, so
 * the display order is no longer the index order. If a track both floats and sinks, it floats. If the pinned
 * tracks together are taller than the view, the scrolling area shrinks to nothing and they are clipped.
 *
 * Not implemented means NO. Re-read on `-reloadData`.
 *
 * @param timelineView The timeline view asking.
 * @param track The index of the track.
 * @return YES if the track floats.
 * @see -timelineView:trackSinks:
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView trackFloats:(NSInteger)track;

/**
 * @brief Whether a track sinks: it is pinned to the bottom of the track area.
 *
 * Like a floating track, but below the scrolling tracks. Sinking tracks are shown in track order. If a track
 * both floats and sinks, it floats. Not implemented means NO. Re-read on `-reloadData`.
 *
 * @param timelineView The timeline view asking.
 * @param track The index of the track.
 * @return YES if the track sinks.
 * @see -timelineView:trackFloats:
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView trackSinks:(NSInteger)track;

/**
 * @brief Whether the user may change the height of a track.
 *
 * Track height resizing is entirely up to the client. If this returns YES, the bottom edge of the track's
 * header shows a resize cursor and can be dragged. Not implemented means NO.
 *
 * @param timelineView The timeline view asking.
 * @param track The index of the track.
 * @return YES if the track may be resized.
 */
- (BOOL)timelineView:(JFWTimelineView *)timelineView canChangeHeightOfTrack:(NSInteger)track;

/**
 * @brief The user is dragging the bottom edge of a track's header.
 *
 * The timeline does not change the height itself: store it (clamped or not) so that
 * `-timelineView:heightOfTrack:` returns it, and the timeline re-reads the heights right after this call. If
 * you ignore it, the track does not resize.
 *
 * @param timelineView The timeline view reporting.
 * @param height The track's height when the drag started plus the pointer's offset, at least 1 pt. Sent on
 *   every drag event.
 * @param track The index of the track.
 */
- (void)timelineView:(JFWTimelineView *)timelineView didChangeHeight:(CGFloat)height ofTrack:(NSInteger)track;

/**
 * @brief The user is dragging the scrub handle, or clicked in the ruler.
 *
 * The timeline does not move the playhead on its own; set `currentTime` in response.
 *
 * @param timelineView The timeline view reporting.
 * @param time The requested time in seconds.
 */
- (void)timelineView:(JFWTimelineView *)timelineView requestedScrubTime:(JFWTime)time;

/**
 * @brief The selection changed through user interaction.
 * @param timelineView The timeline view reporting.
 */
- (void)timelineViewSelectionDidChange:(JFWTimelineView *)timelineView;

/**
 * @brief The user pressed delete with these items selected.
 * @param timelineView The timeline view reporting.
 * @param indexPaths The selected items.
 */
- (void)timelineView:(JFWTimelineView *)timelineView
didRequestDeleteItemsAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths;

/**
 * @brief A custom ruler label for a major tick.
 * @param timelineView The timeline view asking.
 * @param time The time of the tick in seconds.
 * @return The label, or nil for the default format.
 */
- (nullable NSString *)timelineView:(JFWTimelineView *)timelineView labelForTime:(JFWTime)time;

@end

#pragma mark - View

/**
 * @brief A horizontal, `NSTableView`-like timeline control.
 *
 * Tracks are the "rows", items are the reusable "cells", time runs left to right. Content comes from a data
 * source (`JFWTimelineViewDataSource`) and a delegate (`JFWTimelineViewDelegate`); item views are recycled
 * through `-makeViewWithIdentifier:`.
 *
 * An item is a time range in a track. A region is an item with a duration; a marker is an item with zero
 * duration (a point in time). There is no track type: any track may hold either, and the delegate decides what
 * each item looks like and how tall each track is.
 *
 * The view is self-contained: it hosts its own `NSScrollView`, ruler and playhead. Add it to a window like any
 * other view.
 */
@interface JFWTimelineView : NSView

/** @brief The object that supplies the model. Not retained. */
@property (nonatomic, weak, nullable) id<JFWTimelineViewDataSource> dataSource;

/** @brief The object that supplies the views and receives notifications. Not retained. */
@property (nonatomic, weak, nullable) id<JFWTimelineViewDelegate> delegate;

#pragma mark Zoom

/**
 * @brief The horizontal zoom in points per second. The default is 60.
 *
 * Clamped to `minPixelsPerSecond` and `maxPixelsPerSecond`. The setter (and pinch or Command-scroll zoom)
 * picks what stays in place, in this order: a selected item with an edge in view (the edge closest to the
 * viewport centre); the playhead, if in view; the start or end, if scrolled there (it stays left or right
 * aligned); otherwise the viewport centre (the pointer for gestures). The choice is made once per zoom
 * session, see `-beginZoom`.
 */
@property (nonatomic, assign) double pixelsPerSecond;

/** @brief The lowest zoom. The default is 2. */
@property (nonatomic, assign) double minPixelsPerSecond;

/** @brief The highest zoom. The default is 10000. */
@property (nonatomic, assign) double maxPixelsPerSecond;

/**
 * @brief Begins a zoom session.
 *
 * Brackets a continuous zoom (such as a slider drag) so the pivot is chosen once, when zooming begins, and
 * kept until `-endZoom`. Pinch and Command or Option-scroll manage their own sessions. Without a session every
 * change of `pixelsPerSecond` picks the pivot afresh.
 */
- (void)beginZoom;

/** @brief Ends a zoom session begun with `-beginZoom`. */
- (void)endZoom;

/**
 * @brief Zooms while keeping a time at a position in the viewport.
 * @param pixelsPerSecond The new zoom.
 * @param time The time that stays in place.
 * @param viewportX The position of that time, in points from the left edge of the track area.
 */
- (void)setPixelsPerSecond:(double)pixelsPerSecond anchorTime:(JFWTime)time atViewportX:(CGFloat)viewportX;

#pragma mark Playhead and behaviour

/**
 * @brief The playhead position in seconds.
 *
 * Cheap: moves two layers (the line in the track area and the handle in the ruler), with no redraw, no view
 * invalidation and no delegate calls. Call it from the main thread, for example from a display link or timer
 * callback.
 */
@property (nonatomic, assign) JFWTime currentTime;

/**
 * @brief The user's setting: whether the view scrolls to keep the playhead visible as it moves.
 *
 * It page-scrolls when the playhead leaves the viewport, whenever `currentTime` changes (during playback and when
 * seeking). It is the setting a "Follow" control shows and changes; it is never changed by scrolling.
 *
 * During playback (see `playing`) scrolling horizontally stops following without changing this setting, so it
 * applies again once playback stops. Setting it while playing is an explicit choice for that playback: YES
 * resumes following after a scroll, NO stops it even with `autoFollowsPlayhead`. Use `following` for what the
 * view does right now.
 */
@property (nonatomic, assign) BOOL followsPlayhead;

/**
 * @brief If YES the view always starts following the playhead when playback starts, whatever `followsPlayhead`
 * says.
 *
 * Scrolling horizontally during playback stops following as usual. If NO, playback follows `followsPlayhead`.
 * Outside playback only `followsPlayhead` counts. The default is NO.
 */
@property (nonatomic, assign) BOOL autoFollowsPlayhead;

/**
 * @brief Whether the client is playing. Set it when playback starts and stops.
 *
 * The timeline does not play anything itself; `currentTime` is moved by the client. Starting playback begins a
 * new follow session: following is on if `followsPlayhead` or `autoFollowsPlayhead` is. The user scrolling the
 * view horizontally during playback (the scroll wheel, a trackpad, the scroller, or dragging an item to the
 * edge) stops following for the rest of that playback; programmatic scrolls (`-scrollTimeToVisible:`, zoom,
 * following itself), vertical scrolls and inertia (the momentum after the fingers lift, or the springing back of the
 * rubber band) do not. Stopping playback restores the setting in
 * `followsPlayhead`, as it was.
 */
@property (nonatomic, assign, getter=isPlaying) BOOL playing;

/**
 * @brief Whether the view is following the playhead right now. Key-value observing compliant.
 *
 * While playing: `followsPlayhead` or `autoFollowsPlayhead`, unless the user scrolled away (or turned
 * `followsPlayhead` off) during this playback. Otherwise: `followsPlayhead`. A "Follow" control should show this
 * and write `followsPlayhead`.
 */
@property (nonatomic, readonly, getter=isFollowing) BOOL following;

/**
 * @brief Whether edits and scrubbing snap.
 *
 * Snaps item edits (move and resize) to the playhead and to the edges of other items, falling back to the
 * ruler grid, and snaps the scrubbed playhead to nearby item edges. The items being dragged do not snap to
 * each other. Holding Option, or Command, temporarily disables snapping; while moving items with Option-drag
 * duplication available (`-timelineView:duplicateItemAtIndexPath:toTrack:timeRange:`) only Command does.
 */
@property (nonatomic, assign) BOOL snapsToGrid;

#pragma mark Layout

/** @brief The height of a track when the delegate does not say. The default is 80. */
@property (nonatomic, assign) CGFloat defaultTrackHeight;

/** @brief The height of the ruler. The default is 40. */
@property (nonatomic, assign) CGFloat headerHeight;

/**
 * @brief The width of the track header column. The default is 160.
 *
 * Shown when the delegate provides header views. The user can drag the column's right edge; the timeline then
 * sets this property, so bindings and KVO see it. The value is clamped to `minTrackHeaderWidth` and
 * `maxTrackHeaderWidth`.
 */
@property (nonatomic, assign) CGFloat trackHeaderWidth;

/** @brief The smallest width of the track header column. The default is 80. */
@property (nonatomic, assign) CGFloat minTrackHeaderWidth;

/** @brief The largest width of the track header column. The default is 400. */
@property (nonatomic, assign) CGFloat maxTrackHeaderWidth;

/**
 * @brief The minimum scrollable length in seconds when the content is shorter. The default is 60.
 *
 * Not used while the end marker is shown.
 */
@property (nonatomic, assign) JFWTime minimumDuration;

/** @brief The time range currently visible in the track area. */
@property (nonatomic, readonly) JFWTimeRange visibleTimeRange;

/** @brief The scroll view that hosts the tracks. */
@property (nonatomic, readonly) NSScrollView *scrollView;

#pragma mark Reuse

/**
 * @brief Registers a view class for an identifier.
 *
 * Registers an `NSView` subclass (an item view or a track header view) for an identifier. Views are created
 * and recycled like `NSTableView` cell views, keyed on `NSView.identifier`.
 *
 * @param viewClass The class to instantiate, or nil to unregister.
 * @param identifier The reuse identifier.
 */
- (void)registerClass:(nullable Class)viewClass forIdentifier:(NSString *)identifier;

/**
 * @brief A recycled or new view for an identifier.
 * @param identifier The reuse identifier the class was registered with.
 * @return A view, or nil if no class is registered for the identifier.
 */
- (nullable __kindof NSView *)makeViewWithIdentifier:(NSString *)identifier;

#pragma mark Reloading

/**
 * @brief Re-reads only the duration.
 *
 * Re-reads `-durationOfTimelineView:` and `-canChangeDurationOfTimelineView:` and updates the scrollable
 * extent and the end marker. Call it after changing the duration in code; the end marker drag calls it for
 * you.
 */
- (void)noteDurationChanged;

/**
 * @brief Re-reads only the track heights.
 *
 * Re-reads `-timelineView:heightOfTrack:` and re-lays out the tracks, items and headers. Call it after
 * changing a height in code; the header drag calls it for you. Much cheaper than `-reloadData`, which
 * re-queries every item.
 */
- (void)noteHeightOfTracksChanged;

/** @brief Re-queries the data source and rebuilds all visible item views. */
- (void)reloadData;

/**
 * @brief Re-queries one item.
 *
 * Re-queries the time range and asks the delegate for a fresh view for just this item.
 *
 * @param indexPath The item.
 */
- (void)reloadItemAtIndexPath:(NSIndexPath *)indexPath;

#pragma mark Geometry

/**
 * @brief The x position of a time in timeline-content coordinates.
 * @param time The time in seconds.
 * @return The x position in points.
 */
- (CGFloat)xForTime:(JFWTime)time;

/**
 * @brief The time at an x position in timeline-content coordinates.
 * @param x The x position in points.
 * @return The time in seconds.
 */
- (JFWTime)timeForX:(CGFloat)x;

/**
 * @brief The frame of an item.
 *
 * In the coordinates of the content view of the item's band: the scrolling document, or the floating or
 * sinking strip. The time range, widened to a minimum width.
 *
 * @param indexPath The item.
 * @return The frame.
 */
- (NSRect)frameOfItemAtIndexPath:(NSIndexPath *)indexPath;

/**
 * @brief The view currently showing an item.
 * @param indexPath The item.
 * @return The view, or nil if the item is not visible.
 */
- (nullable JFWTimelineItemView *)viewForItemAtIndexPath:(NSIndexPath *)indexPath;

/**
 * @brief The item at a point.
 * @param point A point in this view's coordinates.
 * @return The item's index path, or nil if there is none.
 */
- (nullable NSIndexPath *)indexPathOfItemAtPoint:(NSPoint)point;

/**
 * @brief Scrolls horizontally until a time is visible.
 * @param time The time in seconds.
 */
- (void)scrollTimeToVisible:(JFWTime)time;

#pragma mark Selection

/** @brief The selected items. */
@property (nonatomic, copy) NSSet<NSIndexPath *> *selectedItemIndexPaths;

/** @brief Deselects all items. */
- (void)deselectAll;

@end

NS_ASSUME_NONNULL_END
