//
//  JFWTimelineHeaderView.m
//  JFWTimeLineView
//

#import "JFWTimelineHeaderView.h"
#import <QuartzCore/QuartzCore.h>
#import "JFWTimelineView+Internal.h"

static const CGFloat kHandleWidth = 17;   // odd: the 1 pt line is the centre pixel, 8 pt on each side

@implementation JFWTimelineHeaderView {
    CAShapeLayer *_handle;   // the playhead handle: a wide shield in the ruler's lower row, tip on its bottom edge
    CGFloat _playheadX;      // x of the playhead's pixel column, header coordinates
    CGFloat _handleHeight;   // height and orientation the handle's path was built for
    BOOL _handleFlipped;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        _handle = [CAShapeLayer layer];
        _handle.fillColor = [NSColor colorWithWhite:0.96 alpha:1].CGColor;
        _handle.strokeColor = [NSColor colorWithWhite:0 alpha:0.35].CGColor;
        _handle.lineWidth = 1;
        _handle.zPosition = 1;
        [self.layer addSublayer:_handle];
    }
    return self;
}

- (void)setPlayheadX:(CGFloat)x {
    _playheadX = x;
    [self layoutHandle];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [self layoutHandle];
}

/// Whether the header layer's y axis runs downward on screen. For a flipped view it normally matches
/// the view's coordinates, but `geometryFlipped` alone doesn't say (the window's root layer is
/// flipped), so ask Core Animation where layer points land relative to the root layer.
- (BOOL)layerYRunsDown {
    CALayer *root = self.window.contentView.layer;
    if (!root) return YES;
    CGPoint a = [self.layer convertPoint:CGPointZero toLayer:root];
    CGPoint b = [self.layer convertPoint:CGPointMake(0, 10) toLayer:root];
    return (b.y > a.y) == root.geometryFlipped;
}

/// Positions the handle layer (no animations) and rebuilds its path when the ruler's height or the
/// layer's orientation changed. The ruler's lower row is the handle's slot.
- (void)layoutHandle {
    const CGFloat rowH = JFWRulerLabelRowHeight(self.bounds.size.height);
    const CGFloat h = self.bounds.size.height - rowH;
    const BOOL flipped = [self layerYRunsDown];   // YES: layer y = 0 is the top of the header
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _handle.frame = CGRectMake(_playheadX - (kHandleWidth - 1) / 2, flipped ? rowH : 0, kHandleWidth, h);
    _handle.hidden = _handle.frame.origin.x > self.bounds.size.width || CGRectGetMaxX(_handle.frame) < 0;
    if (h != _handleHeight || flipped != _handleFlipped) {
        _handleHeight = h;
        _handleFlipped = flipped;
        const CGFloat r = 3, left = 0.5, right = kHandleWidth - 0.5, mid = (left + right) / 2;
        // y runs down or up depending on the layer; "top" touches the ruler divider.
        const CGFloat top = flipped ? 0.5 : h - 0.5, tip = flipped ? h - 1 : 1;
        const CGFloat shoulder = top + (tip - top) * 0.55, dir = flipped ? 1 : -1;
        CGMutablePathRef path = CGPathCreateMutable();
        CGPathMoveToPoint(path, NULL, left + r, top);
        CGPathAddLineToPoint(path, NULL, right - r, top);
        CGPathAddArcToPoint(path, NULL, right, top, right, top + dir * r, r);
        CGPathAddLineToPoint(path, NULL, right, shoulder);
        CGPathAddLineToPoint(path, NULL, mid, tip);
        CGPathAddLineToPoint(path, NULL, left, shoulder);
        CGPathAddLineToPoint(path, NULL, left, top + dir * r);
        CGPathAddArcToPoint(path, NULL, left, top, left + r, top, r);
        CGPathCloseSubpath(path);
        _handle.path = path;
        CGPathRelease(path);
    }
    [CATransaction commit];
}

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
