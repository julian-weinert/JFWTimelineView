//
//  JFWTimelineItemView.h
//  JFWTimeLineView
//
//  Base class of everything the timeline displays: regions, markers, or your own subclass.
//  Instances are created and recycled through -[JFWTimelineView makeViewWithIdentifier:].
//
//  An item has a time range. The timeline lays the view out from that range alone, so
//  a range with zero duration is simply a point in time (a marker); there is no item "type".
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface JFWTimelineItemView : NSView

/// Set by the timeline when the view is created through makeViewWithIdentifier:.
@property (nonatomic, copy, nullable) NSString *reuseIdentifier;

/// Maintained by the timeline: the item this view currently represents.
@property (nonatomic, strong, nullable) NSIndexPath *indexPath;

/// Maintained by the timeline.
@property (nonatomic, assign) BOOL selected;

/// Whether the user may drag the edges of the item to change its duration. Items that are
/// not resizable can only be moved. Default NO.
@property (nonatomic, readonly, getter=isResizable) BOOL resizable;

/// Called right before the view is put in the reuse queue. Reset per-item state here
/// (call super).
- (void)prepareForReuse;

/// Override this (not -drawRect:) to draw. `rect` is the item's time range: x = 0 is the
/// start time, x = rect.size.width the end time, y spans the lane. You may draw up to about
/// 20 points beyond its left and right edges (a marker is centred on x = 0); anything further
/// is clipped.
- (void)drawItemInRect:(NSRect)rect dirtyRect:(NSRect)dirtyRect;

@end

NS_ASSUME_NONNULL_END
