//
//  JFWTimelineHeaderView.h
//  JFWTimeLineView
//
//  The ruler above the tracks: time labels, ticks, and the scrub interaction.
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@class JFWTimelineView;

@interface JFWTimelineHeaderView : NSView
@property (nonatomic, weak, nullable) JFWTimelineView *timelineView;
@end

NS_ASSUME_NONNULL_END
