/**
 * @file JFWTimelineTypes.h
 * @brief Shared value types and small helpers for the timeline view.
 */

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/** @brief Time in seconds. */
typedef double JFWTime;

/** @brief A span on the timeline: a start and a duration, both in seconds. */
typedef struct JFWTimeRange {
    /** Start of the span in seconds. */
    JFWTime start;
    /** Length of the span in seconds. Zero describes a point in time (a marker). */
    JFWTime duration;
} JFWTimeRange;

/**
 * @brief Creates a time range.
 * @param start The start in seconds.
 * @param duration The length in seconds.
 * @return The range.
 */
NS_INLINE JFWTimeRange JFWTimeRangeMake(JFWTime start, JFWTime duration) {
    JFWTimeRange r = { start, duration };
    return r;
}

/**
 * @brief The end of a time range.
 * @param r The range.
 * @return `start + duration`, in seconds.
 */
NS_INLINE JFWTime JFWTimeRangeEnd(JFWTimeRange r) {
    return r.start + r.duration;
}

/**
 * @brief Whether two time ranges have the same start and duration.
 * @param a The first range.
 * @param b The second range.
 * @return YES if both fields are equal.
 */
NS_INLINE BOOL JFWTimeRangeEqual(JFWTimeRange a, JFWTimeRange b) {
    return a.start == b.start && a.duration == b.duration;
}

/**
 * @brief Track-flavoured names for the index paths that address timeline items.
 *
 * Items are addressed by track and item index, expressed as an `NSIndexPath` with the section as the track
 * and the item as the item index within the track, like `NSTableView` addresses cells by column and row.
 * `item` is AppKit's own `NSIndexPath` property; this category adds the track-flavoured names.
 */
@interface NSIndexPath (JFWTimeline)

/**
 * @brief Creates the index path of an item.
 * @param item The item's index within its track.
 * @param track The track's index.
 * @return The index path.
 */
+ (NSIndexPath *)indexPathForItem:(NSInteger)item inTrack:(NSInteger)track;

/** @brief The track of the item this path addresses. The same as `section`. */
@property (nonatomic, readonly) NSInteger track;

@end

/** @brief Grid spacing of the ruler for a zoom level. */
typedef struct JFWGridSpec {
    /** Distance between labelled ticks in seconds. */
    JFWTime major;
    /** Number of minor intervals per major interval. */
    NSInteger divisions;
} JFWGridSpec;

/**
 * @brief The grid spacing for a zoom level.
 * @param pixelsPerSecond The zoom level.
 * @return The spacing of the labelled ticks and the number of divisions between them.
 */
FOUNDATION_EXPORT JFWGridSpec JFWGridSpecForPixelsPerSecond(double pixelsPerSecond);

/**
 * @brief The default ruler label for a time, such as "1:05", "0:02.5" or "1:00:00".
 * @param time The time in seconds.
 * @param majorStep The distance between labelled ticks in seconds, which decides whether fractions are shown.
 * @return The label.
 */
FOUNDATION_EXPORT NSString *JFWDefaultTimeLabel(JFWTime time, JFWTime majorStep);

NS_ASSUME_NONNULL_END
