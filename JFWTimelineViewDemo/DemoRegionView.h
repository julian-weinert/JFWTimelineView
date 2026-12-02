//
//  DemoRegionView.h
//  JFWTimelineViewDemo
//
//  Example region subclass: draws a deterministic fake audio waveform.
//

#import "JFWTimelineRegionView.h"

NS_ASSUME_NONNULL_BEGIN

@interface DemoRegionView : JFWTimelineRegionView
@property (nonatomic, assign) NSUInteger seed;
@end

NS_ASSUME_NONNULL_END
