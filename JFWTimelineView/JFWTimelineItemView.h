/**
 * @file JFWTimelineItemView.h
 * @brief The base class of everything the timeline displays.
 */

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * @brief Base class of everything the timeline displays: regions, markers, or your own subclass.
 *
 * Instances are created and recycled through `-[JFWTimelineView makeViewWithIdentifier:]`. Reuse uses AppKit's
 * own `NSView.identifier` (set by the timeline) and `-prepareForReuse`, which the timeline calls right before
 * the view goes back to the reuse queue. Reset per-item state in your override of `-prepareForReuse` and call
 * super.
 *
 * An item has a time range. The timeline lays the view out from that range alone: the frame is the range,
 * widened symmetrically to a small minimum width, so a range with zero duration (a marker) is a point in time
 * with a small footprint centred on it. There is no item "type".
 */
@interface JFWTimelineItemView : NSView

/** @brief The item this view currently represents. Maintained by the timeline. */
@property (nonatomic, strong, nullable) NSIndexPath *indexPath;

/** @brief Whether the item is selected. Maintained by the timeline. */
@property (nonatomic, assign) BOOL selected;

/**
 * @brief Whether the item is locked: it can be selected but not moved or resized.
 *
 * Maintained by the timeline from `-timelineView:isItemLockedAtIndexPath:`, when the view is created for an item
 * and on `-reloadItemAtIndexPath:` and `-reloadData`. Views draw their locked look from it; the base class draws
 * nothing, `JFWTimelineRegionView` shows a lock icon and darkens itself.
 */
@property (nonatomic, assign, getter=isLocked) BOOL locked;

/**
 * @brief Whether the user may drag the edges of the item to change its duration.
 *
 * Items that are not resizable can only be moved. The default is NO. Even a resizable view is only resized if the
 * data source allows it (`-timelineView:canResizeItemAtIndexPath:`).
 */
@property (nonatomic, readonly, getter=isResizable) BOOL resizable;

/**
 * @brief Whether the user may drag the item to another track when the data source does not say.
 *
 * Used when the data source does not implement `-timelineView:canMoveItemAtIndexPath:toTrack:`. The default is
 * YES; markers return NO, so they only move in time. Override to change the default for a view class.
 */
@property (nonatomic, readonly) BOOL allowsTrackChange;

@end

NS_ASSUME_NONNULL_END
