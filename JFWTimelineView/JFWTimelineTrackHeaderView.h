/**
 * @file JFWTimelineTrackHeaderView.h
 * @brief The view shown in the track header column.
 */

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * @brief The reusable view shown in the track header column, one per visible track.
 *
 * This base class draws a plain default look (colour swatch, title, dividers); subclass it for custom headers
 * (mute and solo buttons, meters, ...). The delegate returns this type, and the timeline sets the frame and
 * `track`; controls inside a header take their own clicks.
 *
 * Instances are created and recycled through `-[JFWTimelineView makeViewWithIdentifier:]`, like item views,
 * using `NSView.identifier` and `-prepareForReuse`.
 */
@interface JFWTimelineTrackHeaderView : NSView

/** @brief The track this header currently represents. Maintained by the timeline. */
@property (nonatomic, assign) NSInteger track;

/** @brief The text shown in the header. Set by the delegate. */
@property (nonatomic, copy) NSString *title;

/** @brief The colour of the swatch along the left edge. nil hides it. */
@property (nonatomic, strong, nullable) NSColor *color;

@end

NS_ASSUME_NONNULL_END
