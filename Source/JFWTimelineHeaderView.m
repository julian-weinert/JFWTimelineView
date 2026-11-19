//
//  JFWTimelineHeaderView.m
//  JFWTimeLineView
//

#import "JFWTimelineHeaderView.h"
#import <QuartzCore/QuartzCore.h>
#import "JFWTimelineView+Internal.h"

static const CGFloat kHandleWidth = 17;   // odd: the 1 pt line is the centre pixel, 8 pt on each side
static const CGFloat kEndHandleWidth = 14;   // the end marker's handle, in the label row, just left of its line

@implementation JFWTimelineHeaderView {
    CAShapeLayer *_handle;   // the playhead handle: a wide shield in the ruler's lower row, tip on its bottom edge
    CGFloat _playheadX;      // x of the playhead's pixel column, header coordinates
    CGFloat _handleHeight;   // height and orientation the handle's path was built for
    BOOL _handleFlipped;
    CALayer *_endShade;         // the ruler, dimmed beyond the end like the tracks
    CAShapeLayer *_endHandle;   // the end marker's handle
    CGFloat _endX;              // the end marker's line, header coordinates; NAN = not shown
    BOOL _draggingEnd;
    CGFloat _endGrabOffset;     // pointer to line, at mouse-down, so the handle does not jump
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

        _endX = NAN;
        _endShade = [CALayer layer];
        _endShade.backgroundColor = [NSColor colorWithWhite:0 alpha:0.35].CGColor;
        _endShade.zPosition = 0.5;
        _endShade.hidden = YES;
        [self.layer addSublayer:_endShade];
        _endHandle = [CAShapeLayer layer];
        _endHandle.fillColor = [NSColor colorWithWhite:0.72 alpha:1].CGColor;
        _endHandle.fillRule = kCAFillRuleEvenOdd;   // the grip lines are holes
        _endHandle.strokeColor = [NSColor colorWithWhite:0 alpha:0.4].CGColor;
        _endHandle.lineWidth = 1;
        _endHandle.zPosition = 1;
        _endHandle.hidden = YES;
        [self.layer addSublayer:_endHandle];
    }
    return self;
}

- (void)setPlayheadX:(CGFloat)x {
    _playheadX = x;
    [self layoutHandle];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [self layoutHandle];
    [self layoutEndHandle];
}

- (void)setEndMarkerX:(CGFloat)x {
    if (isnan(x) ? isnan(_endX) : _endX == x) return;
    _endX = x;
    [self layoutEndHandle];
    [self.window invalidateCursorRectsForView:self];   // the handle's cursor rect follows it
}

/// The end handle's frame in header coordinates: the label row, its right edge at the end line.
- (NSRect)endHandleRect {
    return NSMakeRect(_endX + 1 - kEndHandleWidth, 0, kEndHandleWidth, JFWRulerLabelRowHeight(self.bounds.size.height) - 1);
}

/// Where the user can grab the handle (a little generous).
- (NSRect)endHandleHitRect {
    return NSInsetRect([self endHandleRect], -2, 0);
}

- (void)layoutEndHandle {
    const BOOL shown = !isnan(_endX) && _endX > -kEndHandleWidth && _endX < self.bounds.size.width + kEndHandleWidth;
    const NSRect r = [self endHandleRect];
    const BOOL down = [self layerYRunsDown];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    const CGFloat shadeX = isnan(_endX) ? 0 : MAX(_endX + 1, 0);
    _endShade.hidden = isnan(_endX) || shadeX >= self.bounds.size.width;
    _endShade.frame = CGRectMake(shadeX, 0, MAX(self.bounds.size.width - shadeX, 0), self.bounds.size.height);
    _endHandle.hidden = !shown;
    if (shown) {
        // The label row is the top of the header: layer y = 0 when the layer's y axis runs down, else the far end.
        _endHandle.frame = CGRectMake(r.origin.x, down ? 0 : self.bounds.size.height - r.size.height, r.size.width, r.size.height);
        CGMutablePathRef path = CGPathCreateMutable();
        const CGFloat w = r.size.width, h = r.size.height, rad = 3;
        // rounded on the left (the side facing the song), square on the right where the line continues
        CGPathMoveToPoint(path, NULL, w, 0.5);
        CGPathAddLineToPoint(path, NULL, rad + 0.5, 0.5);
        CGPathAddArcToPoint(path, NULL, 0.5, 0.5, 0.5, rad + 0.5, rad);
        CGPathAddLineToPoint(path, NULL, 0.5, h - rad - 0.5);
        CGPathAddArcToPoint(path, NULL, 0.5, h - 0.5, rad + 0.5, h - 0.5, rad);
        CGPathAddLineToPoint(path, NULL, w, h - 0.5);
        CGPathCloseSubpath(path);
        CGPathAddRect(path, NULL, CGRectMake(w - 8, 4, 1, MAX(h - 8, 2)));   // two grip lines as holes
        CGPathAddRect(path, NULL, CGRectMake(w - 5, 4, 1, MAX(h - 8, 2)));
        _endHandle.path = path;
        CGPathRelease(path);
    }
    [CATransaction commit];
}

- (void)resetCursorRects {
    [super resetCursorRects];
    if (!isnan(_endX)) [self addCursorRect:NSIntersectionRect([self endHandleHitRect], self.bounds) cursor:[NSCursor resizeLeftRightCursor]];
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

- (void)mouseDown:(NSEvent *)event {
    const NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    _draggingEnd = !isnan(_endX) && NSPointInRect(p, [self endHandleHitRect]);   // the handle wins over a scrub
    if (_draggingEnd) {
        _endGrabOffset = _endX - p.x;
    } else {
        [self scrubWithEvent:event];
    }
}

- (void)mouseDragged:(NSEvent *)event {
    if (_draggingEnd) {
        const NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
        [self.timelineView dragEndMarkerToHeaderX:p.x + _endGrabOffset modifierFlags:event.modifierFlags];
    } else {
        [self scrubWithEvent:event];
    }
}

- (void)mouseUp:(NSEvent *)event {
    if (_draggingEnd) [self.timelineView endMarkerDragDidEnd];
    _draggingEnd = NO;
}

@end
