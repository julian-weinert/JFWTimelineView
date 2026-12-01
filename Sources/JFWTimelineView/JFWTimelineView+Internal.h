//
//  JFWTimelineView+Internal.h
//  JFWTimeLineView
//
//  Private interface between JFWTimelineView and its helper views.
//

#import "JFWTimelineView.h"

NS_ASSUME_NONNULL_BEGIN

/// The ruler has two rows: labels on top, tick marks and the playhead handle below.
static inline CGFloat JFWRulerLabelRowHeight(CGFloat headerHeight) { return round(headerHeight * 0.5); }

@interface JFWTimelineView (Internal)
/// Horizontal scroll offset of the track area.
@property (nonatomic, readonly) CGFloat scrollOffsetX;
/// Called by the header while the scrub handle is dragged. `x` is in header coordinates.
/// Snaps to nearby item edges unless Option is held (or snapsToGrid is off).
- (void)scrubToHeaderX:(CGFloat)x modifierFlags:(NSEventModifierFlags)flags;
/// Called by the header while the end marker's handle is dragged. `x` is the position of the marker's
/// line in header coordinates (the handle's grab offset already applied).
- (void)dragEndMarkerToHeaderX:(CGFloat)x modifierFlags:(NSEventModifierFlags)flags;
/// Called by the header when the end marker drag ends; the extent may shrink to the new duration now.
- (void)endMarkerDragDidEnd;
- (NSString *)labelForTime:(JFWTime)time majorStep:(JFWTime)major;
@end

NS_ASSUME_NONNULL_END
