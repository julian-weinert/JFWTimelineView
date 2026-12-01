//
//  JFWTimelineTypes.h
//  JFWTimeLineView
//
//  Shared value types and small helpers for the timeline view.
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/// Time in seconds.
typedef double JFWTime;

/// A span on the timeline (start + duration, in seconds).
typedef struct JFWTimeRange {
    JFWTime start;
    JFWTime duration;
} JFWTimeRange;

NS_INLINE JFWTimeRange JFWTimeRangeMake(JFWTime start, JFWTime duration) {
    JFWTimeRange r = { start, duration };
    return r;
}

NS_INLINE JFWTime JFWTimeRangeEnd(JFWTimeRange r) {
    return r.start + r.duration;
}

NS_INLINE BOOL JFWTimeRangeEqual(JFWTimeRange a, JFWTimeRange b) {
    return a.start == b.start && a.duration == b.duration;
}

/// Items are addressed by (track, item index), expressed as an NSIndexPath
/// (section == track, item == item index within the track), like NSTableView
/// addresses cells by (column,row). `item` is AppKit's own NSIndexPath property; this adds the
/// track-flavoured names.
@interface NSIndexPath (JFWTimeline)
+ (NSIndexPath *)indexPathForItem:(NSInteger)item inTrack:(NSInteger)track;
@property (nonatomic, readonly) NSInteger track;   // same as section
@end

/// Grid spacing for a given zoom level. `major` is the distance between labelled
/// ticks in seconds, `divisions` the number of minor intervals per major interval.
typedef struct JFWGridSpec {
    JFWTime major;
    NSInteger divisions;
} JFWGridSpec;

FOUNDATION_EXPORT JFWGridSpec JFWGridSpecForPixelsPerSecond(double pixelsPerSecond);

/// Default ruler label ("1:05", "0:02.5", "1:00:00").
FOUNDATION_EXPORT NSString *JFWDefaultTimeLabel(JFWTime time, JFWTime majorStep);

NS_ASSUME_NONNULL_END
