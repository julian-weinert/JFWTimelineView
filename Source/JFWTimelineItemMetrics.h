//
//  JFWTimelineItemMetrics.h
//  JFWTimeLineView
//
//  Private. Imported only by JFWTimelineView.m and JFWTimelineItemView.m.
//

#import <CoreGraphics/CoreGraphics.h>

/// Every item view is laid out this much wider than its time range on each side, so an item
/// may draw a little outside its range (a marker's diamond). The item base class hides the
/// padding from its subclasses; the timeline also uses it as its culling margin.
static const CGFloat kJFWItemPadding = 20;

/// Clicks within this width (centred on the item) hit it even when the time range is narrower
/// (a zero-length marker).
static const CGFloat kJFWItemMinHitWidth = 14;
