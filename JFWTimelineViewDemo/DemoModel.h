//
//  DemoModel.h
//  JFWTimelineViewDemo
//
//  A tiny in-memory "project": tracks containing regions. Regions inside a track are kept
//  sorted by start time, so the region index is meaningful to the timeline.
//

#import <Cocoa/Cocoa.h>
#import "JFWTimelineTypes.h"

NS_ASSUME_NONNULL_BEGIN

@interface DemoRegion : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) JFWTimeRange range;
@property (nonatomic) NSUInteger seed;   // drives the fake waveform
/// A locked region can be selected but not moved or resized.
@property (nonatomic) BOOL locked;
@end

@interface DemoTrack : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) NSColor *color;
/// Regions have a duration; markers are items with zero duration. The library does not care,
/// the demo only uses this to pick the lane height and the view.
@property (nonatomic) BOOL isMarkerLane;
/// A track that sinks: pinned to the bottom of the timeline.
@property (nonatomic) BOOL sinks;
/// The track's height in points; the timeline asks for it and the demo updates it when the user
/// drags the bottom edge of the track header.
@property (nonatomic) CGFloat height;
@property (nonatomic, strong) NSMutableArray<DemoRegion *> *regions;
/// Inserts keeping the array sorted by start time; returns the insertion index.
- (NSInteger)insertRegion:(DemoRegion *)region;
@end

@interface DemoModel : NSObject
@property (nonatomic, strong) NSMutableArray<DemoTrack *> *tracks;
/// The song length in seconds; the user changes it by dragging the end marker.
@property (nonatomic) JFWTime songDuration;
/// The end of the last item.
@property (nonatomic, readonly) JFWTime duration;
+ (instancetype)sampleModel;
@end

NS_ASSUME_NONNULL_END
