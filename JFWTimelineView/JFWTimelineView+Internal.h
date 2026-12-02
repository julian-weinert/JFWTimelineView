/**
 * @file JFWTimelineView+Internal.h
 * @brief The private interface between JFWTimelineView and its helper views.
 */

#import "JFWTimelineView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 * @brief The height of the ruler's label row.
 *
 * The ruler has two rows: labels on top, tick marks and the playhead handle below.
 *
 * @param headerHeight The height of the whole ruler.
 * @return The height of the label row.
 */
static inline CGFloat JFWRulerLabelRowHeight(CGFloat headerHeight) { return round(headerHeight * 0.5); }

/** @brief Calls from the ruler (and tests) into the timeline view. */
@interface JFWTimelineView (Internal)

/**
 * @brief Runs the scrolling a scroll wheel event causes, so that direct events and inertia can be told apart.
 *
 * During playback a direct event (the wheel, or a trackpad with fingers down) that scrolls horizontally stops
 * following; its inertia, once the fingers have lifted, does not.
 *
 * @param event The scroll wheel event.
 * @param scroll Block that scrolls the view for the event.
 */
- (void)handleScrollWheelEvent:(NSEvent *)event passingOn:(void (^)(void))scroll;

/** @brief The horizontal scroll offset of the track area. */
@property (nonatomic, readonly) CGFloat scrollOffsetX;

/**
 * @brief Called by the ruler while the scrub handle is dragged.
 *
 * Snaps to nearby item edges unless Option is held (or `snapsToGrid` is off).
 *
 * @param x The pointer position in header coordinates.
 * @param flags The modifier flags of the event.
 */
- (void)scrubToHeaderX:(CGFloat)x modifierFlags:(NSEventModifierFlags)flags;

/**
 * @brief Called by the ruler while the end marker's handle is dragged.
 * @param x The position of the marker's line in header coordinates, with the handle's grab offset applied.
 * @param flags The modifier flags of the event.
 */
- (void)dragEndMarkerToHeaderX:(CGFloat)x modifierFlags:(NSEventModifierFlags)flags;

/** @brief Called by the ruler when the end marker drag ends; the extent may shrink to the new duration now. */
- (void)endMarkerDragDidEnd;

/**
 * @brief The ruler label for a major tick: the delegate's, or the default format.
 * @param time The time of the tick in seconds.
 * @param major The distance between labelled ticks in seconds.
 * @return The label.
 */
- (NSString *)labelForTime:(JFWTime)time majorStep:(JFWTime)major;

@end

NS_ASSUME_NONNULL_END
