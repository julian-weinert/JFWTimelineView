/**
 * @file JFWTimelineRegionView.h
 * @brief A rounded, titled item with a coloured body.
 */

#import "JFWTimelineItemView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 * @brief A rounded, titled item with a coloured body. Regions are resizable.
 *
 * A locked item (see `locked`) shows a small lock icon left of the title and is darkened a little.
 *
 * Subclass it and override `-drawContentInRect:dirtyRect:` to draw custom content (waveforms, thumbnails, ...).
 * Instances are created and recycled through `-[JFWTimelineView makeViewWithIdentifier:]`.
 */
@interface JFWTimelineRegionView : JFWTimelineItemView

/** @brief The base colour of the region. Set by the delegate. */
@property (nonatomic, strong) NSColor *color;

/** @brief The text shown in the title strip. Set by the delegate. */
@property (nonatomic, copy) NSString *title;

/** @brief The height of the title strip. 0 hides it. */
@property (nonatomic, assign) CGFloat titleHeight;

/** @brief The area below the title strip, in view coordinates, already clipped to the rounded shape. */
@property (nonatomic, readonly) NSRect contentRect;

/**
 * @brief Draws the content of the region. Override to draw custom content.
 *
 * The graphics context is clipped to `contentRect`.
 *
 * @param contentRect The area below the title strip, in view coordinates.
 * @param dirtyRect The part of the view that needs drawing.
 */
- (void)drawContentInRect:(NSRect)contentRect dirtyRect:(NSRect)dirtyRect;

@end

NS_ASSUME_NONNULL_END
