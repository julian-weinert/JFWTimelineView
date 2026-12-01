//
//  JFWTimelineItemView.h
//  JFWTimeLineView
//
//  Base class of everything the timeline displays: regions, markers, or your own subclass.
//  Instances are created and recycled through -[JFWTimelineView makeViewWithIdentifier:].
//
//  An item has a time range. The timeline lays the view out from that range alone: the frame is
//  the range, widened symmetrically to a small minimum width, so a range with zero duration
//  (a marker) is a point in time with a small footprint centred on it. There is no item "type".
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface JFWTimelineItemView : NSView

/// Maintained by the timeline: the item this view currently represents.
@property (nonatomic, strong, nullable) NSIndexPath *indexPath;

/// Maintained by the timeline.
@property (nonatomic, assign) BOOL selected;

/// Whether the user may drag the edges of the item to change its duration. Items that are
/// not resizable can only be moved. Default NO.
@property (nonatomic, readonly, getter=isResizable) BOOL resizable;

/// Whether the user may drag the item to another track when the data source does not say
/// (-timelineView:canMoveItemAtIndexPath:toTrack:). Default YES; markers return NO, so they only
/// move in time. Override to change the default for a view class.
@property (nonatomic, readonly) BOOL allowsTrackChange;

// Reuse uses AppKit's own NSView.identifier (set by the timeline) and -prepareForReuse, which the
// timeline calls right before the view goes back to the reuse queue. Reset per-item state in your
// override of -prepareForReuse (call super).

@end

NS_ASSUME_NONNULL_END
