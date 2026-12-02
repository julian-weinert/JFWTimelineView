/**
 * @file JFWTimelineMarkerView.h
 * @brief A point in time, drawn as a diamond.
 */

#import "JFWTimelineItemView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 * @brief A point in time, drawn as a diamond centred on it.
 *
 * Use it for items whose time range has zero duration. Subclass and override drawing for other looks.
 */
@interface JFWTimelineMarkerView : JFWTimelineItemView

/** @brief The colour of the diamond. Set by the delegate. */
@property (nonatomic, strong) NSColor *color;

@end

NS_ASSUME_NONNULL_END
