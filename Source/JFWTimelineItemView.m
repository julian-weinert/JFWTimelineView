//
//  JFWTimelineItemView.m
//  JFWTimeLineView
//

#import "JFWTimelineItemView.h"
#import "JFWTimelineItemMetrics.h"

@implementation JFWTimelineItemView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) self.wantsLayer = YES;
    return self;
}

- (BOOL)isOpaque { return NO; }
- (BOOL)isFlipped { return YES; }

/// The timeline handles all mouse interaction itself (like NSTableView does for cell
/// views that don't need their own interaction), so items are transparent to hit-testing.
- (NSView *)hitTest:(NSPoint)point { return nil; }

- (BOOL)isResizable { return NO; }

- (void)setSelected:(BOOL)selected {
    if (_selected == selected) return;
    _selected = selected;
    self.needsDisplay = YES;
}

/// The timeline makes the frame wider than the time range (kJFWItemPadding on each side).
/// Shift the context so subclasses draw in time-range coordinates.
- (void)drawRect:(NSRect)dirtyRect {
    NSRect rect = NSMakeRect(0, 0, self.bounds.size.width - 2 * kJFWItemPadding, self.bounds.size.height);
    NSAffineTransform *t = [NSAffineTransform transform];
    [t translateXBy:kJFWItemPadding yBy:0];
    [NSGraphicsContext saveGraphicsState];
    [t concat];
    NSRect dirty = NSOffsetRect(dirtyRect, -kJFWItemPadding, 0);
    [self drawItemInRect:rect dirtyRect:dirty];
    [NSGraphicsContext restoreGraphicsState];
}

- (void)drawItemInRect:(NSRect)rect dirtyRect:(NSRect)dirtyRect {}

- (void)prepareForReuse {
    self.indexPath = nil;
    _selected = NO;
    self.needsDisplay = YES;
}

@end
