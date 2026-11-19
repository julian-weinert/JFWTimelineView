//
//  JFWTimelineRegionView.m
//  JFWTimeLineView
//

#import "JFWTimelineRegionView.h"

@implementation JFWTimelineRegionView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _color = [NSColor colorWithCalibratedRed:0.30 green:0.62 blue:0.95 alpha:1];
        _title = @"";
        _titleHeight = 15;
    }
    return self;
}

- (BOOL)isResizable { return YES; }

- (void)setColor:(NSColor *)color {
    if ([_color isEqual:color]) return;
    _color = color;
    self.needsDisplay = YES;
}

- (void)setTitle:(NSString *)title {
    NSString *t = title ?: @"";
    if ([_title isEqualToString:t]) return;
    _title = [t copy];
    self.needsDisplay = YES;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _title = @"";
}

- (NSRect)contentRectInRect:(NSRect)rect {
    CGFloat t = MIN(_titleHeight, rect.size.height);
    return NSMakeRect(rect.origin.x, rect.origin.y + t, rect.size.width, rect.size.height - t);
}

#pragma mark - Drawing

- (void)drawItemInRect:(NSRect)itemRect dirtyRect:(NSRect)dirtyRect {
    NSRect bounds = NSInsetRect(itemRect, 0.5, 0.5);
    if (bounds.size.width < 1 || bounds.size.height < 1) return;

    NSColor *base = [self.color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: self.color;
    NSColor *headerColor = self.selected ? [base blendedColorWithFraction:0.35 ofColor:NSColor.whiteColor] : base;
    NSColor *bodyColor = self.selected
        ? [base blendedColorWithFraction:0.15 ofColor:NSColor.whiteColor]
        : [base blendedColorWithFraction:0.62 ofColor:NSColor.blackColor];

    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:4 yRadius:4];

    [NSGraphicsContext saveGraphicsState];
    [shape addClip];

    // Body
    [bodyColor setFill];
    NSRectFill(itemRect);

    // Content (waveform etc.)
    NSRect content = [self contentRectInRect:itemRect];
    if (content.size.height > 0) {
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(content);
        [self drawContentInRect:content dirtyRect:NSIntersectionRect(dirtyRect, content)];
        [NSGraphicsContext restoreGraphicsState];
    }

    // Title strip (the view is flipped: top of the view is y == 0)
    CGFloat th = MIN(self.titleHeight, itemRect.size.height);
    if (th > 0) {
        NSRect strip = NSMakeRect(itemRect.origin.x, itemRect.origin.y, itemRect.size.width, th);
        [headerColor setFill];
        NSRectFill(strip);

        if (strip.size.width > 18 && self.title.length) {
            static NSDictionary *attrs;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
                ps.lineBreakMode = NSLineBreakByTruncatingTail;
                attrs = @{ NSFontAttributeName: [NSFont systemFontOfSize:10 weight:NSFontWeightSemibold],
                           NSForegroundColorAttributeName: [NSColor colorWithWhite:0.06 alpha:0.9],
                           NSParagraphStyleAttributeName: ps };
            });
            NSRect textRect = NSMakeRect(5, strip.origin.y + 1, strip.size.width - 8, th - 2);
            [self.title drawInRect:textRect withAttributes:attrs];
        }
    }
    [NSGraphicsContext restoreGraphicsState];

    // Outline
    if (self.selected) {
        [[NSColor colorWithWhite:1 alpha:0.95] setStroke];
        shape.lineWidth = 1.5;
    } else {
        [[NSColor colorWithWhite:0 alpha:0.45] setStroke];
        shape.lineWidth = 1;
    }
    [shape stroke];
}

- (void)drawContentInRect:(NSRect)contentRect dirtyRect:(NSRect)dirtyRect {
    // Default: nothing.
}

@end
