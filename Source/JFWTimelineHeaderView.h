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
/// Moves the playhead handle. `x` is the playhead's pixel column in header coordinates.
- (void)setPlayheadX:(CGFloat)x;
/// Shows and positions the end marker's handle (the line's pixel column in header coordinates); NAN hides it.
- (void)setEndMarkerX:(CGFloat)x;
@end

NS_ASSUME_NONNULL_END
