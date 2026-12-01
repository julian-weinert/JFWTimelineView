//
//  JFWTimelineMarkerView.h
//  JFWTimeLineView
//
//  A point in time, drawn as a diamond centred on it. Use it for items whose time range has
//  zero duration. Subclass and override drawing for other looks.
//

#import "JFWTimelineItemView.h"

NS_ASSUME_NONNULL_BEGIN

@interface JFWTimelineMarkerView : JFWTimelineItemView

@property (nonatomic, strong) NSColor *color;

@end

NS_ASSUME_NONNULL_END
