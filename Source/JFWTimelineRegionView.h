//
//  JFWTimelineRegionView.h
//  JFWTimeLineView
//
//  A rounded, titled item with a coloured body. Regions are resizable.
//  Subclass it and override -drawContentInRect: to draw custom content (waveforms,
//  thumbnails, ...). Instances are created and recycled through
//  -[JFWTimelineView makeViewWithIdentifier:].
//

#import "JFWTimelineItemView.h"

NS_ASSUME_NONNULL_BEGIN

@interface JFWTimelineRegionView : JFWTimelineItemView

/// Base colour of the region (set by the delegate).
@property (nonatomic, strong) NSColor *color;

/// Text shown in the title strip (set by the delegate).
@property (nonatomic, copy) NSString *title;

/// Height of the title strip. 0 hides it.
@property (nonatomic, assign) CGFloat titleHeight;

/// Override to draw region content. The rect is the area below the title strip, in item coordinates, and the context is clipped to it.
- (void)drawContentInRect:(NSRect)contentRect dirtyRect:(NSRect)dirtyRect;

@end

NS_ASSUME_NONNULL_END
