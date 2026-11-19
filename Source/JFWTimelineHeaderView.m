//
//  JFWTimelineHeaderView.m
//  JFWTimeLineView
//

#import "JFWTimelineHeaderView.h"
#import "JFWTimelineView+Internal.h"

/// The playhead handle: a wide shield, 17 pt (the 1 pt line is the centre pixel, 8 pt on each side),
/// filling the ruler's lower row, with its tip on the ruler's bottom edge.
@interface JFWPlayheadHandleView : NSView
@end

@implementation JFWPlayheadHandleView
static const CGFloat kHandleWidth = 17;

- (BOOL)isFlipped { return YES; }

- (void)drawRect:(NSRect)dirtyRect {
    const CGFloat r = 3, left = 0.5, right = kHandleWidth - 0.5, mid = (left + right) / 2;
    const CGFloat top = 0.5, tip = self.bounds.size.height - 1, shoulder = top + (tip - top) * 0.55;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(left + r, top)];
    [p lineToPoint:NSMakePoint(right - r, top)];
    [p appendBezierPathWithArcFromPoint:NSMakePoint(right, top) toPoint:NSMakePoint(right, top + r) radius:r];
    [p lineToPoint:NSMakePoint(right, shoulder)];
    [p lineToPoint:NSMakePoint(mid, tip)];
    [p lineToPoint:NSMakePoint(left, shoulder)];
    [p lineToPoint:NSMakePoint(left, top + r)];
    [p appendBezierPathWithArcFromPoint:NSMakePoint(left, top) toPoint:NSMakePoint(left + r, top) radius:r];
    [p closePath];
    [[NSColor colorWithWhite:0.96 alpha:1] setFill];
    [p fill];
    [[NSColor colorWithWhite:0 alpha:0.35] setStroke];
    p.lineWidth = 1;
    [p stroke];
}
@end

@implementation JFWTimelineHeaderView {
    JFWPlayheadHandleView *_handle;
    CGFloat _playheadX;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _handle = [[JFWPlayheadHandleView alloc] initWithFrame:NSMakeRect(0, 0, kHandleWidth, 10)];
        [self addSubview:_handle];
    }
    return self;
}

- (void)setPlayheadX:(CGFloat)x {
    _playheadX = x;
    [self layoutHandle];
}

- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    [self layoutHandle];
}

- (void)layoutHandle {
    CGFloat rowH = JFWRulerLabelRowHeight(self.bounds.size.height);
    NSRect f = NSMakeRect(_playheadX - (kHandleWidth - 1) / 2, rowH, kHandleWidth, self.bounds.size.height - rowH);
    _handle.hidden = f.origin.x > self.bounds.size.width || NSMaxX(f) < 0;
    if (!NSEqualRects(_handle.frame, f)) _handle.frame = f;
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
