/**
 * @file JFWTimelineHeaderView.h
 * @brief The ruler above the tracks (private to the library).
 */

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@class JFWTimelineView;

/**
 * @brief The ruler above the tracks: time labels, ticks, and the scrub interaction.
 */
@interface JFWTimelineHeaderView : NSView

/** @brief The timeline this ruler belongs to. */
@property (nonatomic, weak, nullable) JFWTimelineView *timelineView;

/**
 * @brief Moves the playhead handle.
 * @param x The playhead's pixel column in header coordinates.
 */
- (void)setPlayheadX:(CGFloat)x;

/**
 * @brief Shows and positions the end marker's handle.
 * @param x The line's pixel column in header coordinates; NAN hides the handle.
 */
- (void)setEndMarkerX:(CGFloat)x;

@end

NS_ASSUME_NONNULL_END
