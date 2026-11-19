//
//  JFWTimelineHeaderView.m
//  JFWTimeLineView
//

#import "JFWTimelineHeaderView.h"
#import "JFWTimelineView+Internal.h"

@implementation JFWTimelineHeaderView

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    JFWTimelineView *tv = self.timelineView;
    NSRect b = self.bounds;

    [[NSColor colorWithWhite:0.15 alpha:1] setFill];
    NSRectFill(dirtyRect);
    if (!tv) return;

    const double pps = tv.pixelsPerSecond;
    const CGFloat offset = tv.scrollOffsetX;
    const JFWGridSpec spec = JFWGridSpecForPixelsPerSecond(pps);
    const double minor = spec.major / (double)spec.divisions;
    const BOOL drawMinor = minor * pps >= 6.0;
    const double step = drawMinor ? minor : spec.major;
    const NSInteger perMajor = drawMinor ? spec.divisions : 1;

    static NSDictionary *labelAttrs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        labelAttrs = @{ NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightRegular],
                        NSForegroundColorAttributeName: [NSColor colorWithWhite:0.78 alpha:1] };
    });

    // Include ticks slightly outside the dirty rect so labels that start left of it still draw.
    NSInteger k0 = (NSInteger)floor((offset + dirtyRect.origin.x - 80.0) / pps / step);
    NSInteger k1 = (NSInteger)ceil((offset + NSMaxX(dirtyRect)) / pps / step);
    if (k0 < 0) k0 = 0;

    // Two rows: time labels on top; subdivision ticks (and the playhead handle) below.
    const CGFloat rowH = JFWRulerLabelRowHeight(b.size.height);
    [[NSColor colorWithWhite:0.07 alpha:1] setFill];
    NSRectFill(NSIntersectionRect(NSMakeRect(0, rowH - 1, b.size.width, 1), dirtyRect));

    for (NSInteger k = k0; k <= k1; k++) {
        JFWTime t = (double)k * step;
        CGFloat x = floor(t * pps - offset) + 0.5;
        BOOL major = (k % perMajor) == 0;
        if (major) {
            // The major line runs through both rows; the label sits in the top one.
            [[NSColor colorWithWhite:1 alpha:0.30] setFill];
            NSRectFill(NSMakeRect(x, 0, 1, b.size.height));
            NSString *label = [tv labelForTime:t majorStep:spec.major];
            [label drawAtPoint:NSMakePoint(x + 4, floor((rowH - 12) / 2)) withAttributes:labelAttrs];
        } else {
            [[NSColor colorWithWhite:1 alpha:0.22] setFill];
            NSRectFill(NSMakeRect(x, b.size.height - 8, 1, 8));
        }
    }

    [[NSColor colorWithWhite:0.07 alpha:1] setFill];
    NSRectFill(NSMakeRect(0, b.size.height - 1, b.size.width, 1));
}

#pragma mark - Scrubbing

- (void)scrubWithEvent:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    [self.timelineView scrubToHeaderX:p.x modifierFlags:event.modifierFlags];
}

- (void)mouseDown:(NSEvent *)event    { [self scrubWithEvent:event]; }
- (void)mouseDragged:(NSEvent *)event { [self scrubWithEvent:event]; }

@end
