//
//  JFWTimelineTrackHeaderView.h
//  JFWTimeLineView
//
//  The reusable view shown in the track header column, one per visible track. This base class
//  draws a plain default look (colour swatch, title, dividers); subclass it for custom headers
//  (mute/solo buttons, meters, ...). The delegate returns this type, and the timeline sets the
//  frame and `track`; controls inside a header take their own clicks.
//
//  Instances are created and recycled through -[JFWTimelineView makeViewWithIdentifier:], like item
//  views, using NSView.identifier and -prepareForReuse.
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface JFWTimelineTrackHeaderView : NSView

/// Maintained by the timeline: the track this header currently represents.
@property (nonatomic, assign) NSInteger track;

/// Text shown in the header (set by the delegate).
@property (nonatomic, copy) NSString *title;

/// Colour of the swatch along the left edge. nil hides it.
@property (nonatomic, strong, nullable) NSColor *color;

@end

NS_ASSUME_NONNULL_END
