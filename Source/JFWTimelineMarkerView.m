//
//  JFWTimelineMarkerView.m
//  JFWTimeLineView
//

#import "JFWTimelineMarkerView.h"

static const CGFloat kMarkerSize = 14;

@implementation JFWTimelineMarkerView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) _color = [NSColor colorWithCalibratedRed:1.0 green:0.80 blue:0.25 alpha:1];
    return self;
}

- (void)setColor:(NSColor *)color {
    if ([_color isEqual:color]) return;
    _color = color;
    self.needsDisplay = YES;
}

- (void)drawItemInRect:(NSRect)rect dirtyRect:(NSRect)dirtyRect {
    CGFloat side = MIN(kMarkerSize, rect.size.height - 4);
    if (side < 4) return;
    NSPoint c = NSMakePoint(NSMidX(rect), NSMidY(rect));   // the marker's time
    CGFloat r = side / 2;

    NSBezierPath *d = [NSBezierPath bezierPath];
    [d moveToPoint:NSMakePoint(c.x, c.y - r)];
    [d lineToPoint:NSMakePoint(c.x + r, c.y)];
    [d lineToPoint:NSMakePoint(c.x, c.y + r)];
    [d lineToPoint:NSMakePoint(c.x - r, c.y)];
    [d closePath];

    NSColor *base = [self.color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: self.color;
    [(self.selected ? [base blendedColorWithFraction:0.45 ofColor:NSColor.whiteColor] : base) setFill];
    [d fill];
    if (self.selected) {
        [[NSColor colorWithWhite:1 alpha:0.95] setStroke];
        d.lineWidth = 1.5;
    } else {
        [[NSColor colorWithWhite:0 alpha:0.5] setStroke];
        d.lineWidth = 1;
    }
    [d stroke];
}

@end
